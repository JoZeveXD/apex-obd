import 'package:apex_obd/gps/geo.dart';
import 'package:apex_obd/logging/trip_stats.dart';
import 'package:apex_obd/sim/demo_car.dart';
import 'package:apex_obd/track/lap_timer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 2, 10);

  GpsFix at(LocalFrame f, double x, double y, double seconds) {
    final (lat, lon) = f.toLatLon(x, y);
    return GpsFix(time: t0.add(Duration(microseconds: (seconds * 1e6).round())), lat: lat, lon: lon);
  }

  test('crossing time is interpolated between 1 Hz fixes', () {
    // Line at origin, facing east. Car drives east at 20 m/s, 1 Hz fixes,
    // round a 1 km loop modelled as going out and coming back past the line.
    final frame = LocalFrame(51.0, -1.0);
    final timer = LapTimer(minLap: const Duration(seconds: 10))
      ..line = const StartLine(name: 't', lat: 51.0, lon: -1.0, bearing: 90);

    // Approach: x = -15 at t=0, x = 5 at t=1 -> crosses at t = 0.75.
    expect(timer.addFix(at(frame, -15, 0, 0)), isNull);
    expect(timer.addFix(at(frame, 5, 0, 1)), isNull);
    expect(timer.lapStart, t0.add(const Duration(milliseconds: 750)));

    // Wrong-direction crossing (driving back west) is ignored.
    timer.addFix(at(frame, 5, 100, 20));
    timer.addFix(at(frame, 5, -100, 25)); // far off to the side, no crossing
    // Come round again: x = -3 at t=60.0, x = 17 at t=61.0 -> crosses at 60.15.
    timer.addFix(at(frame, -100, 0, 55));
    timer.addFix(at(frame, -3, 0, 60));
    final lap = timer.addFix(at(frame, 17, 0, 61));
    expect(lap, isNotNull);
    expect(lap!.time.inMilliseconds, 60150 - 750);
    expect(timer.laps, hasLength(1));
  });

  test('minimum lap time rejects wobbles across the line', () {
    final frame = LocalFrame(51.0, -1.0);
    final timer = LapTimer(minLap: const Duration(seconds: 20))
      ..line = const StartLine(name: 't', lat: 51.0, lon: -1.0, bearing: 90);
    timer.addFix(at(frame, -5, 0, 0));
    timer.addFix(at(frame, 5, 0, 1));
    timer.addFix(at(frame, -5, 1, 2)); // reversing
    final lap = timer.addFix(at(frame, 5, 1, 3));
    expect(lap, isNull);
    expect(timer.laps, isEmpty);
  });

  test('demo car laps are timed consistently with 5 Hz GPS', () {
    var clock = Duration.zero;
    final car = DemoCar(elapsed: () => clock);
    final timer = LapTimer(minLap: const Duration(seconds: 20))
      ..line = StartLine(
          name: 'Demo',
          lat: car.startLineLat,
          lon: car.startLineLon,
          bearing: car.startLineHeading);
    for (var i = 0; i < 5 * 60 * 6; i++) {
      clock += const Duration(milliseconds: 200);
      car.update();
      timer.addFix(GpsFix(
          time: t0.add(clock),
          lat: car.lat,
          lon: car.lon,
          speedMps: car.speedKmh / 3.6));
    }
    expect(timer.laps.length, greaterThanOrEqualTo(3));
    expect(timer.laps.length, car.completedLaps - 1);
    for (final lap in timer.laps) {
      expect(lap.time.inSeconds, inInclusiveRange(50, 120));
      expect(lap.distanceM, closeTo(car.circuitLength, car.circuitLength * 0.02));
      expect(lap.maxSpeedKmh, greaterThan(120));
    }
    // Live delta exists part-way through a lap after a best lap is set.
    expect(timer.delta(), isNotNull);
    expect(timer.delta()!.inSeconds.abs(), lessThan(10));
  });

  test('finished lap is held for 5 s with its gap to the previous best', () {
    final frame = LocalFrame(51.0, -1.0);
    final timer = LapTimer(minLap: const Duration(seconds: 10))
      ..line = const StartLine(name: 't', lat: 51.0, lon: -1.0, bearing: 90);
    // Cross at 0.5 s, 60.5 s (lap 1: 60.0 s) and 118.5 s (lap 2: 58.0 s).
    for (final (a, b) in [(0.0, 1.0), (60.0, 61.0), (118.0, 119.0)]) {
      timer.addFix(at(frame, -100, 0, a - 5));
      timer.addFix(at(frame, -10, 0, a));
      timer.addFix(at(frame, 10, 0, b));
    }
    expect(timer.laps.map((l) => l.time.inMilliseconds), [60000, 58000]);
    final crossed = t0.add(const Duration(milliseconds: 118500));
    final held = timer.justFinished(crossed.add(const Duration(seconds: 2)));
    expect(held?.number, 2);
    expect(timer.isBest(held!), isTrue);
    expect(timer.gapToPreviousBest(held), const Duration(seconds: -2));
    expect(timer.gapToPreviousBest(timer.laps.first), isNull);
    expect(timer.justFinished(crossed.add(const Duration(seconds: 6))), isNull);
  });

  test('trip stats integrate distance and fuel, ignoring gaps', () {
    final s = TripStats();
    for (var i = 0; i <= 3600; i++) {
      s.add(t0.add(Duration(seconds: i)), speedKmh: 60, rpm: 2000, fuelLph: 6);
    }
    expect(s.distanceKm, closeTo(60, 0.01));
    expect(s.fuelL, closeTo(6, 0.01));
    expect(s.economyL100, closeTo(10, 0.01));
    // A 60 s gap adds nothing.
    s.add(t0.add(const Duration(seconds: 3660)), speedKmh: 60, fuelLph: 6);
    expect(s.distanceKm, closeTo(60, 0.01));
  });
}
