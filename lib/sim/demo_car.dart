/// A simulated petrol car driving laps of a small circuit.
///
/// It exists so every screen can be used without an adapter: the demo ELM327
/// emulator answers PIDs from it, and the demo GPS reports its position, so
/// the lap timer, gauges, fault codes and logs all run on consistent data.
library;

import 'dart:math' as math;

import '../gps/geo.dart';

class FreezeFrame {
  const FreezeFrame({
    required this.dtc,
    required this.rpm,
    required this.speed,
    required this.coolant,
    required this.load,
    required this.stft,
    required this.ltft,
    required this.map,
    required this.iat,
  });
  final String dtc;
  final double rpm, speed, coolant, load, stft, ltft, map, iat;
}

class _Circuit {
  _Circuit() {
    // Control points in metres (east, north); a closed spline passes through
    // them. Roughly 2.2 km with a long straight, a hairpin and some esses.
    const pts = [
      (0.0, 0.0), (420.0, 0.0), (610.0, 25.0), (690.0, 140.0),
      (640.0, 280.0), (500.0, 300.0), (400.0, 235.0), (310.0, 330.0),
      (170.0, 385.0), (30.0, 335.0), (-75.0, 210.0), (-95.0, 85.0),
    ];
    final dense = <(double, double)>[];
    final n = pts.length;
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n], p1 = pts[i];
      final p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
      for (var k = 0; k < 40; k++) {
        final t = k / 40;
        dense.add((_cr(p0.$1, p1.$1, p2.$1, p3.$1, t),
            _cr(p0.$2, p1.$2, p2.$2, p3.$2, t)));
      }
    }
    // Resample by arc length every [step] metres.
    final cum = <double>[0];
    for (var i = 1; i <= dense.length; i++) {
      final a = dense[i - 1], b = dense[i % dense.length];
      cum.add(cum.last + math.sqrt(math.pow(b.$1 - a.$1, 2) + math.pow(b.$2 - a.$2, 2)));
    }
    length = cum.last;
    final count = (length / step).floor();
    var j = 0;
    for (var i = 0; i < count; i++) {
      final s = i * step;
      while (cum[j + 1] < s) {
        j++;
      }
      final a = dense[j], b = dense[(j + 1) % dense.length];
      final f = (s - cum[j]) / (cum[j + 1] - cum[j]);
      xs.add(a.$1 + (b.$1 - a.$1) * f);
      ys.add(a.$2 + (b.$2 - a.$2) * f);
    }
    _buildSpeedProfile();
  }

  static const double step = 2.0;
  late final double length;
  final xs = <double>[];
  final ys = <double>[];
  final vmax = <double>[];

  static double _cr(double p0, double p1, double p2, double p3, double t) {
    final t2 = t * t, t3 = t2 * t;
    return 0.5 *
        ((2 * p1) +
            (-p0 + p2) * t +
            (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 +
            (-p0 + 3 * p1 - 3 * p2 + p3) * t3);
  }

  static double accel(double v) => math.max(1.2, 6.0 - 0.085 * v);
  static const double brake = 9.5;
  static const double lateral = 10.0;
  static const double topSpeed = 55.0; // ~198 km/h

  void _buildSpeedProfile() {
    final n = xs.length;
    final curv = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final a = i - 3, b = i, c = i + 3;
      final ax = xs[a % n], ay = ys[a % n];
      final bx = xs[b], by = ys[b];
      final cx = xs[c % n], cy = ys[c % n];
      final cross = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
      final ab = math.sqrt(math.pow(bx - ax, 2) + math.pow(by - ay, 2));
      final bc = math.sqrt(math.pow(cx - bx, 2) + math.pow(cy - by, 2));
      final ca = math.sqrt(math.pow(ax - cx, 2) + math.pow(ay - cy, 2));
      curv[i] = (2 * cross.abs()) / math.max(1e-6, ab * bc * ca);
    }
    for (var i = 0; i < n; i++) {
      var sum = 0.0;
      for (var k = -4; k <= 4; k++) {
        sum += curv[(i + k) % n];
      }
      final k = sum / 9;
      vmax.add(math.min(topSpeed, math.sqrt(lateral / math.max(k, 1e-5))));
    }
    // Forward (acceleration-limited) then backward (braking-limited) passes,
    // twice around so the wrap at the start line is consistent.
    for (var lap = 0; lap < 2; lap++) {
      for (var i = 0; i < n; i++) {
        final prev = vmax[(i - 1) % n];
        final lim = math.sqrt(prev * prev + 2 * accel(prev) * step);
        if (vmax[i] > lim) vmax[i] = lim;
      }
    }
    for (var lap = 0; lap < 2; lap++) {
      for (var i = n - 1; i >= 0; i--) {
        final next = vmax[(i + 1) % n];
        final lim = math.sqrt(next * next + 2 * brake * step);
        if (vmax[i] > lim) vmax[i] = lim;
      }
    }
  }

  double speedAt(double s) {
    final f = (s % length) / step;
    final i = f.floor() % vmax.length;
    final t = f - f.floor();
    return vmax[i] + (vmax[(i + 1) % vmax.length] - vmax[i]) * t;
  }

  (double, double, double) poseAt(double s) {
    final f = (s % length) / step;
    final i = f.floor() % xs.length;
    final j = (i + 1) % xs.length;
    final t = f - f.floor();
    final x = xs[i] + (xs[j] - xs[i]) * t;
    final y = ys[i] + (ys[j] - ys[i]) * t;
    final heading =
        (math.atan2(xs[j] - xs[i], ys[j] - ys[i]) * 180 / math.pi + 360) % 360;
    return (x, y, heading);
  }
}

/// Which module of the demo car reports its gear (PID A4); real cars rarely
/// do, so by default none does and the app learns the gear instead.
enum GearReport { none, engine, transmission }

class DemoCar {
  DemoCar({Duration Function()? elapsed, int seed = 7})
      : _elapsed = elapsed ?? (Stopwatch()..start()).elapsedFn,
        _rng = math.Random(seed) {
    final (x, y, h) = _circuit.poseAt(startLineS);
    final (lat, lon) = frame.toLatLon(x, y);
    startLineLat = lat;
    startLineLon = lon;
    startLineHeading = h;
    _s = startLineS - 60; // grid slot just behind the line
    _updatePose();
  }

  final Duration Function() _elapsed;
  final math.Random _rng;
  static final _circuit = _Circuit();

  /// Somewhere quiet; the demo track is fictional.
  final frame = LocalFrame(51.6012, -1.9043);

  /// Start/finish line on the main straight.
  static const double startLineS = 150;
  late final double startLineLat;
  late final double startLineLon;
  late final double startLineHeading;

  double get circuitLength => _circuit.length;

  Duration _last = Duration.zero;
  double _s = 0;
  double _v = 0;
  double _pace = 0.985;
  int _lapIndex = 0;
  double _waiting = 3.0;

  // Engine and vehicle state, metric units.
  double speedKmh = 0, rpm = 850, throttle = 0, pedal = 0, load = 20;
  double mapKpa = 32, mafGs = 2.5, timing = 12, lambda = 1.0, lambdaMeasured = 1.0, o2Volts = 0.45;
  double coolant = 46, oil = 40, iat = 24, catTemp = 420;
  final double ambient = 18, baro = 101;
  double voltage = 14.2, fuelLevel = 63, stft = 0, ltft = 3.1;
  double runTime = 0, odometer = 48231.4, distSinceClear = 812;
  double distWithMil = 37, torquePct = 8;
  int gear = 1;

  /// Which module reports [gear] over OBD. Tests set [defaultGearReport]
  /// to try the other cases through the app's own demo connection.
  GearReport gearReport = defaultGearReport;
  static GearReport defaultGearReport = GearReport.none;
  double lat = 0, lon = 0, heading = 0;

  // Fault memory.
  final stored = <String>['P0301', 'P0420'];
  final pending = <String>['P0171'];
  final permanent = <String>['P0420'];
  bool mil = true;
  bool monitorsReset = false;
  FreezeFrame? freezeFrame = const FreezeFrame(
      dtc: 'P0301', rpm: 2140, speed: 62, coolant: 88, load: 41.2,
      stft: -4.7, ltft: 3.1, map: 54, iat: 24);

  static const _ratios = [3.62, 2.19, 1.54, 1.21, 1.0, 0.84];
  static const _finalDrive = 4.1;
  static const _wheelRadius = 0.315;
  static const _displacementL = 2.0;

  /// The gearbox ratio of [gear].
  double get gearRatio => _ratios[gear - 1];

  double _rpmInGear(double v, int g) =>
      v * 60 * _finalDrive * _ratios[g - 1] / (2 * math.pi * _wheelRadius);

  void clearCodes() {
    stored.clear();
    pending.clear();
    mil = false;
    monitorsReset = true;
    freezeFrame = null;
    distSinceClear = 0;
  }

  /// Advances the simulation to the current time.
  void update() {
    final now = _elapsed();
    var dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (dt <= 0) return;
    if (dt > 5) dt = 5; // e.g. app was paused
    while (dt > 0) {
      final step = math.min(dt, 0.02);
      _step(step);
      dt -= step;
    }
  }

  void _step(double dt) {
    runTime += dt;
    final prevV = _v;
    if (_waiting > 0) {
      _waiting -= dt;
      _v = 0;
    } else {
      final target = _circuit.speedAt(_s) * _pace;
      if (_v < target) {
        _v = math.min(target, _v + _Circuit.accel(_v) * dt);
      } else {
        _v = target;
      }
      final before = _s;
      _s += _v * dt;
      if (before % _circuit.length < startLineS &&
          _s % _circuit.length >= startLineS) {
        _lapIndex++;
        _pace = 0.965 + _rng.nextDouble() * 0.03;
      }
    }
    final a = (_v - prevV) / dt;

    // Driver inputs.
    if (_waiting > 0) {
      pedal = 0;
    } else if (a > 0.6) {
      pedal = 96;
    } else if (a < -1.0) {
      pedal = 0;
    } else {
      pedal = math.min(55, 18 + _v * 0.6);
    }
    throttle = pedal * 0.92 + 4;

    // Gearbox.
    if (_v < 0.5) {
      gear = 1;
    } else {
      if (_rpmInGear(_v, gear) > 6900 && gear < 6) gear++;
      while (gear > 1 &&
          a < -1 &&
          _rpmInGear(_v, gear - 1) < 6200 &&
          _rpmInGear(_v, gear) < 3500) {
        gear--;
      }
    }
    var r = _rpmInGear(_v, gear);
    if (_v < 6 && pedal > 50) r = math.max(r, 2200); // clutch slip pulling away
    rpm = math.max(820 + _rng.nextDouble() * 40, r);
    speedKmh = _v * 3.6;

    // Engine.
    final open = throttle / 100;
    mapKpa = rpm < 1000 && pedal < 1 ? 31 : baro * (0.27 + 0.71 * open);
    if (a < -1 && rpm > 1500) mapKpa = 22; // overrun, fuel cut
    load = math.min(100, mapKpa / baro * 100 * 0.97);
    iat = ambient + 5 + 12 * math.exp(-_v / 12);
    final rho = mapKpa * 1000 / (287.05 * (iat + 273.15));
    mafGs = rho * _displacementL / 1000 * 0.88 * rpm / 120 * 1000;
    lambda = open > 0.85 ? 0.87 : 1.0;
    stft = (_rng.nextDouble() - 0.5) * 6;
    // Wideband sensor: follows the target, goes lean on overrun fuel cut.
    final target = a < -1 && rpm > 1500 ? 1.3 : lambda;
    lambdaMeasured += (target * (1 + stft / 300) - lambdaMeasured) * math.min(1, dt * 4);
    o2Volts = open > 0.85
        ? 0.86
        : 0.45 + 0.4 * math.sin(runTime * 2 * math.pi * 1.2);
    timing = (8 + 24 * (1 - open) + rpm / 900).clamp(-10, 45).toDouble();
    torquePct = a < -1 ? -5 : open * 92;
    coolant += (89 - coolant) * (1 - math.exp(-dt / 70)) + open * dt * 0.02;
    oil += (coolant + 10 * open - oil) * dt / 160;
    catTemp += (380 + 420 * open + rpm / 25 - catTemp) * dt / 20;
    voltage = 14.15 + (_rng.nextDouble() - 0.5) * 0.08;

    final fuelLph = mafGs / (14.7 * lambda) / 745 * 3600;
    fuelLevel = math.max(0, fuelLevel - fuelLph * dt / 3600 / 50 * 100);
    final km = _v * dt / 1000;
    odometer += km;
    distSinceClear += km;
    if (mil) distWithMil += km;

    _updatePose();
  }

  void _updatePose() {
    final (x, y, h) = _circuit.poseAt(_s);
    final (la, lo) = frame.toLatLon(x, y);
    lat = la;
    lon = lo;
    heading = h;
  }

  int get completedLaps => _lapIndex;

  /// The circuit outline as lat/lon, for drawing.
  List<(double, double)> outline() => [
        for (var i = 0; i < _circuit.xs.length; i += 4)
          frame.toLatLon(_circuit.xs[i], _circuit.ys[i]),
      ];
}

extension on Stopwatch {
  Duration Function() get elapsedFn => () => elapsed;
}
