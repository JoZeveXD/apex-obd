import 'package:apex_obd/obd/gear_estimator.dart';
import 'package:apex_obd/sim/demo_car.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 2, 12);

  test('learns the demo car gears from OBD-resolution RPM and speed', () {
    var clock = Duration.zero;
    final car = DemoCar(elapsed: () => clock);
    final g = GearEstimator();
    // What OBD delivers: speed in whole km/h, RPM in quarter steps, ~10 Hz.
    double obdSpeed() => car.speedKmh.roundToDouble();
    double obdRpm() => (car.rpm * 4).round() / 4;

    expect(g.gearFor(rpm: 3000, speedKmh: 50), isNull, reason: 'nothing learned yet');
    for (var i = 0; i < 10 * 120; i++) {
      clock += const Duration(milliseconds: 100);
      car.update();
      g.add(t0.add(clock), rpm: obdRpm(), speedKmh: obdSpeed());
    }
    expect(g.trusted, isTrue);
    expect(g.learnedGears, 5, reason: 'the demo circuit never needs 6th');

    var known = 0, right = 0, total = 0;
    for (var i = 0; i < 10 * 60; i++) {
      clock += const Duration(milliseconds: 100);
      car.update();
      g.add(t0.add(clock), rpm: obdRpm(), speedKmh: obdSpeed());
      final est = g.gearFor(rpm: obdRpm(), speedKmh: obdSpeed());
      total++;
      if (est != null) {
        known++;
        if (est == car.gear) right++;
      }
    }
    expect(known / total, greaterThan(0.85), reason: 'should know the gear most of the time');
    expect(right / known, greaterThan(0.97), reason: 'and almost never be wrong when it does');
  });

  test('learned gears survive a save and restore (next drive)', () {
    var clock = Duration.zero;
    final car = DemoCar(elapsed: () => clock);
    final g = GearEstimator();
    for (var i = 0; i < 10 * 90; i++) {
      clock += const Duration(milliseconds: 100);
      car.update();
      g.add(t0.add(clock), rpm: car.rpm, speedKmh: car.speedKmh.roundToDouble());
    }
    expect(g.trusted, isTrue);
    final saved = g.toJson();

    final next = GearEstimator()..restore(saved);
    expect(next.trusted, isTrue, reason: 'no need to pull away again before showing gears');
    expect(next.learnedGears, g.learnedGears);
    // 3rd gear on the demo car: 1.54 ratio, ~40 rpm per km/h.
    final rpm3 = 100 / 3.6 * 60 * 4.1 * 1.54 / (2 * 3.14159 * 0.315);
    expect(next.gearFor(rpm: rpm3, speedKmh: 100), 3);
    expect((GearEstimator()..restore(null)).trusted, isFalse);
  });

  test('does not number gears when 1st was never seen pulling away', () {
    final g = GearEstimator();
    var t = t0;
    // Cruising in two gears (ratios 40 and 28 rpm per km/h), never from a stop.
    for (var i = 0; i < 100; i++) {
      t = t.add(const Duration(milliseconds: 100));
      g.add(t, rpm: 40.0 * 60, speedKmh: 60);
    }
    for (var i = 0; i < 100; i++) {
      t = t.add(const Duration(milliseconds: 100));
      g.add(t, rpm: 28.0 * 90, speedKmh: 90);
    }
    expect(g.learnedGears, 2);
    expect(g.trusted, isFalse);
    expect(g.gearFor(rpm: 2400, speedKmh: 60), isNull);
  });
}
