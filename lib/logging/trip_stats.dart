import 'dart:math' as math;

/// Running totals for one recording: distance, time, speed and fuel.
class TripStats {
  DateTime? _start;
  DateTime? _last;
  double? _lastSpeed;
  double? _lastFuel;

  Duration elapsed = Duration.zero;
  Duration moving = Duration.zero;
  Duration idle = Duration.zero;
  double distanceKm = 0;
  double fuelL = 0;
  bool fuelKnown = false;
  double maxSpeedKmh = 0;
  double maxRpm = 0;
  double? maxCoolantC;

  /// Integrates one sample. Gaps over 5 s are not integrated across, so a
  /// dropped connection does not invent distance.
  void add(DateTime t, {double? speedKmh, double? rpm, double? fuelLph, double? coolantC}) {
    _start ??= t;
    final last = _last;
    if (last != null) {
      final dt = t.difference(last).inMicroseconds / 1e6;
      if (dt > 0 && dt <= 5) {
        if (speedKmh != null && _lastSpeed != null) {
          distanceKm += (speedKmh + _lastSpeed!) / 2 * dt / 3600;
          if (speedKmh > 2) {
            moving += Duration(microseconds: (dt * 1e6).round());
          } else if ((rpm ?? 0) > 300) {
            idle += Duration(microseconds: (dt * 1e6).round());
          }
        }
        if (fuelLph != null && _lastFuel != null) {
          fuelL += (fuelLph + _lastFuel!) / 2 * dt / 3600;
          fuelKnown = true;
        }
      }
    }
    _last = t;
    _lastSpeed = speedKmh;
    _lastFuel = fuelLph;
    elapsed = t.difference(_start!);
    if (speedKmh != null) maxSpeedKmh = math.max(maxSpeedKmh, speedKmh);
    if (rpm != null) maxRpm = math.max(maxRpm, rpm);
    if (coolantC != null) maxCoolantC = math.max(maxCoolantC ?? coolantC, coolantC);
  }

  double get avgSpeedKmh =>
      moving.inMilliseconds == 0 ? 0 : distanceKm / (moving.inMilliseconds / 3600000);

  /// L/100 km, only once there is enough distance for it to mean anything.
  double? get economyL100 =>
      fuelKnown && distanceKm > 0.2 ? fuelL / distanceKm * 100 : null;

  Map<String, Object?> toJson() => {
        'elapsedS': elapsed.inMilliseconds / 1000,
        'movingS': moving.inMilliseconds / 1000,
        'idleS': idle.inMilliseconds / 1000,
        'distanceKm': distanceKm,
        'fuelL': fuelKnown ? fuelL : null,
        'economyL100': economyL100,
        'maxSpeedKmh': maxSpeedKmh,
        'avgSpeedKmh': avgSpeedKmh,
        'maxRpm': maxRpm,
        'maxCoolantC': maxCoolantC,
      };
}
