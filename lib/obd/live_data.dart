import 'package:flutter/foundation.dart';

import 'glide.dart';
import 'metrics.dart';
import 'pids.dart';

class Reading {
  const Reading(this.value, this.time);
  final double value;
  final DateTime time;
}

/// Latest value of every metric, plus how fast the poll loop is running.
class LiveData extends ChangeNotifier {
  final Map<String, Reading> _values = {};

  /// Where each gauge is drawn on its way to the newest reading (see [shownReading]).
  final Map<String, Glide> _glides = {};

  double pollHz = 0;

  /// Values received per second, smoothed.
  double pidsPerSecond = 0;
  DateTime? _lastCycle;

  /// Engine displacement in litres, for the speed-density fuel estimate on
  /// cars without a MAF sensor. Null means unknown: no estimate is shown.
  double? displacementL;

  static const staleAfter = Duration(seconds: 4);

  Reading? operator [](String key) => _values[key];

  /// The value if it is recent enough to trust, else null.
  double? fresh(String key, [DateTime? now]) {
    final r = _values[key];
    if (r == null) return null;
    if ((now ?? DateTime.now()).difference(r.time) > staleAfter) return null;
    return r.value;
  }

  /// The reading for drawing a needle, bar, arc or shift light: on its way
  /// from the previous reading to this one, so gauges move smoothly between
  /// readings instead of jumping ten times a second. Numbers and warnings
  /// use the readings themselves ([operator []], [fresh]).
  Reading? shownReading(String key, [DateTime? now]) {
    final r = _values[key];
    final g = _glides[key];
    if (r == null || g == null) return r;
    return Reading(g.at(now ?? DateTime.now()), r.time);
  }

  /// Like [fresh], for drawing (see [shownReading]).
  double? shown(String key, [DateTime? now]) {
    now ??= DateTime.now();
    final r = shownReading(key, now);
    if (r == null || now.difference(r.time) > staleAfter) return null;
    return r.value;
  }

  /// Whether any gauge is still on its way to its newest reading.
  bool gliding([DateTime? now]) {
    now ??= DateTime.now();
    for (final g in _glides.values) {
      if (g.moving(now)) return true;
    }
    return false;
  }

  void _set(String key, double value, DateTime now) {
    _values[key] = Reading(value, now);
    (_glides[key] ??= Glide(value)).set(value, now);
  }

  void clear() {
    _values.clear();
    _glides.clear();
    pollHz = 0;
    pidsPerSecond = 0;
    _lastCycle = null;
    notifyListeners();
  }

  /// Keeps the values (they go stale and dim) but stops the rate readouts,
  /// for when the link drops and the screen should show the last readings.
  void pause() {
    pollHz = 0;
    pidsPerSecond = 0;
    _lastCycle = null;
    notifyListeners();
  }

  void update(Map<int, double> byPid, DateTime now) {
    for (final e in byPid.entries) {
      final def = Pids.byPid[e.key];
      if (def != null) _set(def.key, e.value, now);
    }
    _derive(now);
    final last = _lastCycle;
    if (last != null) {
      final dt = now.difference(last).inMicroseconds / 1e6;
      if (dt > 0) {
        final hz = 1 / dt;
        pollHz = pollHz == 0 ? hz : pollHz * 0.85 + hz * 0.15;
        final rate = byPid.length / dt;
        pidsPerSecond = pidsPerSecond == 0 ? rate : pidsPerSecond * 0.85 + rate * 0.15;
      }
    }
    _lastCycle = now;
    notifyListeners();
  }

  void _derive(DateTime now) {
    final flow = fuelFlowLph(now);
    if (flow != null) {
      _set(Metrics.fuelFlow.key, flow, now);
      final speed = fresh('speed', now);
      if (speed != null && speed > 3) {
        _set(Metrics.economy.key, flow / speed * 100, now);
      }
    }
    final map = fresh('map', now), baro = fresh('baro', now) ?? 101.3;
    if (map != null) _set(Metrics.boost.key, map - baro, now);
    // Measured (wideband) lambda when the car has one, else what the ECU asks for.
    final lambda = fresh('lambda_b1s1_i', now) ?? fresh('lambda_b1s1', now) ?? fresh('cmd_lambda', now);
    if (lambda != null) _set(Metrics.afr.key, lambda * 14.7, now);
  }

  /// Fuel flow in L/h, best source first:
  /// 1. the ECU's own fuel rate (PID 5E);
  /// 2. MAF air flow / air-fuel ratio (using commanded lambda when known);
  /// 3. speed-density from MAP, IAT and RPM, only if the displacement is set.
  double? fuelFlowLph(DateTime now) {
    final ecu = fresh('fuel_rate', now);
    if (ecu != null) return ecu;
    final lambda = fresh('cmd_lambda', now) ?? 1.0;
    var maf = fresh('maf', now);
    if (maf == null) {
      final disp = displacementL;
      final mapKpa = fresh('map', now);
      final iat = fresh('iat', now);
      final rpm = fresh('rpm', now);
      if (disp == null || mapKpa == null || iat == null || rpm == null) return null;
      const ve = 0.85;
      final rho = mapKpa * 1000 / (287.05 * (iat + 273.15)); // kg/m³
      maf = rho * (disp / 1000) * ve * rpm / 120 * 1000; // g/s
    }
    const stoich = 14.7, petrolDensity = 745.0; // g/L
    return maf / (stoich * lambda) / petrolDensity * 3600;
  }
}
