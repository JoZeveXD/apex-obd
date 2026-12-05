/// GPS lap timing against a start/finish line.
///
/// The line is a short segment across the track, perpendicular to the
/// direction of travel. A lap ends when the path between two consecutive GPS
/// fixes crosses it in the right direction; the exact crossing time is
/// interpolated between the fixes, so a 1 Hz GPS still gives laps to roughly
/// a hundredth of a second rather than to the nearest second.
library;

import 'dart:math' as math;

import '../gps/geo.dart';

class StartLine {
  const StartLine({
    required this.name,
    required this.lat,
    required this.lon,
    required this.bearing,
    this.width = 30,
  });

  final String name;
  final double lat;
  final double lon;

  /// Direction of travel across the line, degrees clockwise from north.
  final double bearing;

  /// Line length in metres; wide enough for GPS error across a track.
  final double width;

  Map<String, Object> toJson() =>
      {'name': name, 'lat': lat, 'lon': lon, 'bearing': bearing, 'width': width};

  factory StartLine.fromJson(Map<String, dynamic> j) => StartLine(
        name: j['name'] as String,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        bearing: (j['bearing'] as num).toDouble(),
        width: (j['width'] as num?)?.toDouble() ?? 30,
      );
}

class Lap {
  Lap({
    required this.number,
    required this.time,
    required this.maxSpeedKmh,
    required this.distanceM,
    required this.endedAt,
  });
  final int number;
  final Duration time;
  final double maxSpeedKmh;
  final double distanceM;
  final DateTime endedAt;

  Map<String, Object> toJson() => {
        'n': number,
        'ms': time.inMilliseconds,
        'maxKmh': maxSpeedKmh,
        'distM': distanceM,
        'end': endedAt.toIso8601String(),
      };

  factory Lap.fromJson(Map<String, dynamic> j) => Lap(
        number: j['n'] as int,
        time: Duration(milliseconds: j['ms'] as int),
        maxSpeedKmh: (j['maxKmh'] as num).toDouble(),
        distanceM: (j['distM'] as num).toDouble(),
        endedAt: DateTime.parse(j['end'] as String),
      );
}

/// (distance into lap in metres, time into lap in seconds)
typedef _TracePoint = (double, double);

class LapTimer {
  LapTimer({this.minLap = const Duration(seconds: 20)});

  StartLine? _line;
  LocalFrame? _frame;
  Duration minLap;

  final List<Lap> laps = [];
  DateTime? lapStart;
  GpsFix? _prev;
  double _lapDist = 0;
  double _lapMaxSpeed = 0;
  List<_TracePoint> _trace = [];
  List<_TracePoint>? _bestTrace;

  StartLine? get line => _line;
  set line(StartLine? value) {
    _line = value;
    _frame = value == null ? null : LocalFrame(value.lat, value.lon);
    reset();
  }

  void reset() {
    laps.clear();
    lapStart = null;
    _prev = null;
    _lapDist = 0;
    _lapMaxSpeed = 0;
    _trace = [];
    _bestTrace = null;
  }

  int get currentLapNumber => lapStart == null ? 0 : laps.length + 1;
  Lap? get lastLap => laps.isEmpty ? null : laps.last;
  Lap? get bestLap =>
      laps.isEmpty ? null : laps.reduce((a, b) => a.time <= b.time ? a : b);

  Duration? elapsed(DateTime now) =>
      lapStart == null ? null : now.difference(lapStart!);

  /// The lap that ended less than [hold] ago, so a dash can show its time
  /// for a few seconds after crossing the line, as race dashes do.
  Lap? justFinished(DateTime now, {Duration hold = const Duration(seconds: 5)}) {
    final last = lastLap;
    if (last == null) return null;
    final since = now.difference(last.endedAt);
    return since >= Duration.zero && since < hold ? last : null;
  }

  /// [lap]'s time minus the best lap before it: negative means a new best.
  /// Null for the first timed lap, which has nothing to compare against.
  Duration? gapToPreviousBest(Lap lap) {
    final before = laps.where((l) => l.number < lap.number);
    if (before.isEmpty) return null;
    final best = before.reduce((a, b) => a.time <= b.time ? a : b);
    return lap.time - best.time;
  }

  bool isBest(Lap lap) => identical(bestLap, lap);

  /// Time gained (negative) or lost (positive) against the best lap at the
  /// same distance into the lap.
  Duration? delta() {
    final best = _bestTrace;
    if (best == null || best.length < 2 || _trace.isEmpty) return null;
    final (dist, t) = _trace.last;
    if (dist > best.last.$1) return null;
    var lo = 0, hi = best.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (best[mid].$1 <= dist) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final (d0, t0) = best[lo];
    final (d1, t1) = best[hi];
    final bestT = d1 == d0 ? t0 : t0 + (t1 - t0) * (dist - d0) / (d1 - d0);
    return Duration(microseconds: ((t - bestT) * 1e6).round());
  }

  /// Feeds one GPS fix. Returns the lap that just finished, if any.
  Lap? addFix(GpsFix fix) {
    final prev = _prev;
    _prev = fix;
    final frame = _frame;
    final line = _line;
    if (prev == null || frame == null || line == null) return null;

    final (x1, y1) = frame.toXY(prev.lat, prev.lon);
    final (x2, y2) = frame.toXY(fix.lat, fix.lon);
    final segLen = math.sqrt(math.pow(x2 - x1, 2) + math.pow(y2 - y1, 2));
    final dt = fix.time.difference(prev.time).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 5 || segLen > 150) return null; // gap or GPS jump
    final speedKmh = fix.speedKmh ?? segLen / dt * 3.6;

    final u = _crossing(x1, y1, x2, y2, line);
    if (u == null) {
      _advance(segLen, fix.time, speedKmh);
      return null;
    }

    final crossTime = prev.time.add(Duration(microseconds: (dt * u * 1e6).round()));
    Lap? finished;
    final start = lapStart;
    if (start != null) {
      final time = crossTime.difference(start);
      if (time < minLap) {
        // Too short to be a lap (e.g. wobbling across the line in the pits).
        _advance(segLen, fix.time, speedKmh);
        return null;
      }
      _lapDist += segLen * u;
      _trace.add((_lapDist, time.inMicroseconds / 1e6));
      finished = Lap(
        number: laps.length + 1,
        time: time,
        maxSpeedKmh: math.max(_lapMaxSpeed, speedKmh),
        distanceM: _lapDist,
        endedAt: crossTime,
      );
      final best = bestLap;
      laps.add(finished);
      if (best == null || finished.time < best.time) _bestTrace = _trace;
    }
    lapStart = crossTime;
    _lapDist = segLen * (1 - u);
    _lapMaxSpeed = speedKmh;
    _trace = [(0, 0), (_lapDist, fix.time.difference(crossTime).inMicroseconds / 1e6)];
    return finished;
  }

  void _advance(double segLen, DateTime t, double speedKmh) {
    final start = lapStart;
    if (start == null) return;
    _lapDist += segLen;
    _lapMaxSpeed = math.max(_lapMaxSpeed, speedKmh);
    _trace.add((_lapDist, t.difference(start).inMicroseconds / 1e6));
  }

  /// Fraction along P1->P2 where it crosses the line in the direction of
  /// travel, or null if it does not.
  static double? _crossing(double x1, double y1, double x2, double y2, StartLine line) {
    final b = line.bearing * math.pi / 180;
    final dirX = math.sin(b), dirY = math.cos(b);
    // Moving the right way across the line?
    if ((x2 - x1) * dirX + (y2 - y1) * dirY <= 0) return null;
    final half = line.width / 2;
    final ax = -dirY * half, ay = dirX * half; // line endpoints A and -A
    final bx = dirY * half, by = -dirX * half;
    final rX = x2 - x1, rY = y2 - y1;
    final sX = bx - ax, sY = by - ay;
    final denom = rX * sY - rY * sX;
    if (denom.abs() < 1e-9) return null;
    final qpX = ax - x1, qpY = ay - y1;
    final t = (qpX * sY - qpY * sX) / denom; // along P1->P2
    final v = (qpX * rY - qpY * rX) / denom; // along the line
    if (t < 0 || t > 1 || v < 0 || v > 1) return null;
    return t;
  }
}
