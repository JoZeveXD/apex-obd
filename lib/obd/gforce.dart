/// G-force worked out from the car's own motion, so it needs no sensor in
/// the head unit and no calibration for how the screen is mounted:
///  - longitudinal (accelerating / braking) from the change in speed;
///  - lateral (cornering) from speed × how fast the GPS heading turns.
/// Positive longitudinal is accelerating; positive lateral is turning right.
library;

import 'dart:math' as math;

import '../gps/geo.dart';
import 'glide.dart';

class GForce {
  static const _g = 9.80665;

  double lon = 0;
  double lat = 0;
  double max = 0;

  /// Recent (lat, lon) points for the trail, oldest first (5 s at 5 Hz).
  final List<(double, double)> trail = [];

  final List<(DateTime, double)> _speeds = []; // (time, m/s)
  GpsFix? _lastFix;
  double? _lastHeading;
  DateTime? _lastTrail;
  DateTime? _latAt;

  // The dot as drawn, gliding between samples (see [dot]).
  Glide _dotLat = Glide(0), _dotLon = Glide(0);

  /// Where to draw the dot at [now] as (lat, lon): on its way to the newest
  /// sample, so it moves on every frame.
  (double, double) dot([DateTime? now]) {
    now ??= DateTime.now();
    return (_dotLat.at(now), _dotLon.at(now));
  }

  /// Whether the dot is still on its way to the newest sample.
  bool moving([DateTime? now]) {
    now ??= DateTime.now();
    return _dotLat.moving(now) || _dotLon.moving(now);
  }

  void reset() {
    _dotLat = Glide(0);
    _dotLon = Glide(0);
    lon = 0;
    lat = 0;
    max = 0;
    trail.clear();
    _speeds.clear();
    _lastFix = null;
    _lastHeading = null;
    _lastTrail = null;
    _latAt = null;
  }

  void resetMax() => max = 0;

  /// Feeds a vehicle speed reading (OBD, whole km/h).
  void addSpeed(DateTime t, double kmh) {
    _speeds.add((t, kmh / 3.6));
    // Keep ~1.5 s: whole-km/h readings need a window to give a usable slope.
    while (_speeds.length > 2 && t.difference(_speeds.first.$1) > const Duration(milliseconds: 1500)) {
      _speeds.removeAt(0);
    }
    final first = _speeds.first;
    final dt = t.difference(first.$1).inMicroseconds / 1e6;
    if (dt >= 0.4) {
      final a = (kmh / 3.6 - first.$2) / dt;
      lon = lon * 0.5 + (a / _g).clamp(-2.0, 2.0) * 0.5;
    }
    _sample(t);
  }

  /// Feeds a GPS fix (heading and speed).
  void addFix(GpsFix f) {
    final prev = _lastFix;
    _lastFix = f;
    final v = f.speedMps ?? 0;
    double? heading = f.headingDeg;
    if (heading == null && prev != null && distanceM(prev.lat, prev.lon, f.lat, f.lon) > 2) {
      heading = bearingDeg(prev.lat, prev.lon, f.lat, f.lon);
    }
    final lastH = _lastHeading;
    _lastHeading = heading;
    if (prev == null || heading == null || lastH == null || v < 4) {
      if (v < 4) lat *= 0.5;
      return;
    }
    final dt = f.time.difference(prev.time).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 3) return;
    var dh = heading - lastH;
    if (dh > 180) dh -= 360;
    if (dh < -180) dh += 360;
    final omega = dh * math.pi / 180 / dt; // rad/s, positive = turning right
    lat = lat * 0.4 + (v * omega / _g).clamp(-2.0, 2.0) * 0.6;
    _latAt = f.time;
    _sample(f.time);
  }

  void _sample(DateTime t) {
    // Lateral fades out if GPS stops arriving, rather than freezing mid-corner.
    final latAt = _latAt;
    if (latAt != null && t.difference(latAt) > const Duration(seconds: 3)) lat = 0;
    max = math.max(max, math.sqrt(lat * lat + lon * lon));
    // The screen's clock, not the GPS fix's: the dot is drawn against it.
    final wall = DateTime.now();
    _dotLat.set(lat, wall);
    _dotLon.set(lon, wall);
    final last = _lastTrail;
    if (last == null || t.difference(last) >= const Duration(milliseconds: 200)) {
      trail.add((lat, lon));
      if (trail.length > 25) trail.removeAt(0);
      _lastTrail = t;
    }
  }
}

/// The last 30 s of a few signals, sampled at 5 Hz, for history traces.
class TraceHistory {
  static const capacity = 150;
  final List<Map<String, double?>> samples = [];
  DateTime? _last;

  void maybeAdd(DateTime t, Map<String, double?> values) {
    final last = _last;
    if (last != null && t.difference(last) < const Duration(milliseconds: 200)) return;
    _last = t;
    samples.add(values);
    if (samples.length > capacity) samples.removeAt(0);
  }

  void clear() {
    samples.clear();
    _last = null;
  }

  double? maxOf(String key) {
    double? m;
    for (final s in samples) {
      final v = s[key];
      if (v != null && (m == null || v > m)) m = v;
    }
    return m;
  }
}
