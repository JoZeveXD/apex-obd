import 'dart:math' as math;

import 'package:apex_obd/gps/geo.dart';
import 'package:apex_obd/obd/gforce.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 5, 12);

  test('longitudinal G from whole-km/h speed readings', () {
    final g = GForce();
    // 3 m/s² (0.31 g) from 20 km/h, read at 10 Hz and rounded like OBD.
    for (var i = 0; i <= 40; i++) {
      final v = 20 / 3.6 + 3.0 * i / 10;
      g.addSpeed(t0.add(Duration(milliseconds: i * 100)), (v * 3.6).roundToDouble());
    }
    expect(g.lon, closeTo(3.0 / 9.80665, 0.04));
    // Braking at 6 m/s² (0.61 g).
    final base = 20 / 3.6 + 12.0;
    for (var i = 1; i <= 20; i++) {
      final v = base - 6.0 * i / 10;
      g.addSpeed(t0.add(Duration(milliseconds: 4000 + i * 100)), (v * 3.6).roundToDouble());
    }
    expect(g.lon, closeTo(-6.0 / 9.80665, 0.06));
  });

  test('lateral G from speed and GPS heading rate', () {
    final g = GForce();
    final frame = LocalFrame(51, -1);
    // Circle of radius 50 m at 20 m/s, clockwise (right turn): a = v²/r = 8 m/s².
    const r = 50.0, v = 20.0;
    for (var i = 0; i < 30; i++) {
      final t = i * 0.2;
      final theta = v / r * t; // radians travelled
      final (lat, lon) = frame.toLatLon(r * math.sin(theta), r * math.cos(theta) - r);
      final heading = (90 + theta * 180 / math.pi) % 360;
      g.addFix(GpsFix(
        time: t0.add(Duration(milliseconds: (t * 1000).round())),
        lat: lat,
        lon: lon,
        speedMps: v,
        headingDeg: heading,
      ));
    }
    expect(g.lat, closeTo(8 / 9.80665, 0.03));
    expect(g.max, greaterThan(0.75));
    expect(g.trail, isNotEmpty);
    g.resetMax();
    expect(g.max, 0);
  });

  test('history keeps 30 s at 5 Hz and its maximum', () {
    final h = TraceHistory();
    for (var i = 0; i < 400; i++) {
      h.maybeAdd(t0.add(Duration(milliseconds: i * 100)), {'rpm': i.toDouble()});
    }
    expect(h.samples.length, TraceHistory.capacity);
    expect(h.maxOf('rpm'), 398);
    expect(h.maxOf('boost'), isNull);
  });
}
