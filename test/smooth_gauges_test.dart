// Gauges glide between readings and are redrawn at up to 60 fps: the OBD
// adapter sends about ten readings a second, and a needle that jumps to each
// one moves at 10 fps. Numbers still show the readings themselves.
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/obd/gforce.dart';
import 'package:apex_obd/obd/glide.dart';
import 'package:apex_obd/obd/live_data.dart';
import 'package:apex_obd/obd/metrics.dart';
import 'package:apex_obd/obd/pids.dart';
import 'package:apex_obd/ui/dash_frames.dart';
import 'package:apex_obd/ui/headunit/hu_model.dart';
import 'package:apex_obd/ui/headunit/street_dash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final t0 = DateTime(2026, 12, 6, 12);
DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

/// Hosts a [DashFrames] and counts its redraws.
class _Host extends StatefulWidget {
  const _Host({required this.readings, required this.moving, required this.onRedraw, this.onScreen});
  final Listenable readings;
  final bool Function() moving;
  final VoidCallback onRedraw;
  final bool Function()? onScreen;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final DashFrames frames = DashFrames(
    vsync: this,
    readings: widget.readings,
    moving: widget.moving,
    redraw: () {
      if (!(widget.onScreen?.call() ?? true)) return false;
      widget.onRedraw();
      return true;
    },
  );

  @override
  void initState() {
    super.initState();
    frames; // start listening
  }

  @override
  void dispose() {
    frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  group('a gauge glides to each new reading', () {
    test('over the time since the previous one, arriving as the next comes in', () {
      final g = Glide(0)..set(1000, at(0));
      expect(g.at(at(0)), 1000, reason: 'the first reading is drawn straight away');
      g.set(2000, at(100));
      expect(g.at(at(100)), 1000);
      expect(g.at(at(150)), 1500);
      expect(g.moving(at(150)), isTrue);
      expect(g.at(at(200)), 2000);
      expect(g.moving(at(200)), isFalse);
    });

    test('a reading mid-glide carries on from where the gauge is, with no jump', () {
      final g = Glide(0)
        ..set(1000, at(0))
        ..set(2000, at(100));
      expect(g.at(at(150)), 1500);
      g.set(3000, at(150));
      expect(g.at(at(150)), 1500);
      expect(g.at(at(175)), 2250);
      expect(g.at(at(200)), 3000);
    });

    test('slow sensors still get there quickly; after a stale gap it jumps', () {
      final g = Glide(0)
        ..set(80, at(0))
        ..set(90, at(2000));
      expect(g.at(at(2125)), 85);
      expect(g.at(at(2000 + Glide.maxSpan.inMilliseconds)), 90);
      g.set(50, at(9000));
      expect(g.at(at(9000)), 50);
      expect(g.moving(at(9000)), isFalse);
    });

    test('an unchanged reading is not a move', () {
      final g = Glide(0)
        ..set(40, at(0))
        ..set(40, at(100));
      expect(g.moving(at(120)), isFalse);
    });
  });

  test('live data: numbers use the reading, gauges the gliding value', () {
    final live = LiveData()
      ..update({Pids.rpm.pid: 1000, Pids.map.pid: 101.3}, at(0))
      ..update({Pids.rpm.pid: 2000, Pids.map.pid: 151.3}, at(100));
    expect(live['rpm']!.value, 2000);
    expect(live.fresh('rpm', at(150)), 2000);
    expect(live.shown('rpm', at(150)), 1500);
    expect(live.shownReading('rpm', at(150))!.time, at(100), reason: 'goes stale with the reading');
    expect(live.shown('boost', at(150)), closeTo(25, 1e-9), reason: 'worked-out values glide too');
    expect(live.gliding(at(150)), isTrue);
    expect(live.gliding(at(200)), isFalse);
    expect(live.shown('rpm', at(100 + 5000)), isNull, reason: 'stale, like fresh()');
    live.clear();
    expect(live.shown('rpm', at(0)), isNull);
  });

  test('the dashes draw the gliding value and print the reading', () async {
    SharedPreferences.setMockInitialValues({});
    final app = AppController(await Settings.load());
    final now = DateTime.now();
    app.live
      ..update({Pids.rpm.pid: 1000}, now.subtract(const Duration(milliseconds: 100)))
      ..update({Pids.rpm.pid: 2000}, now);
    final later = now.add(const Duration(milliseconds: 50));
    final (lo, hi) = Metrics.byKey['rpm']!.displayRange(false);
    final tile = buildTile(app, 'rpm', later);
    expect(tile.text, '2000');
    expect(tile.fraction, closeTo((1500 - lo) / (hi - lo), 1e-9));
    final street = streetRead(app, 'rpm', later);
    expect(street.text, '2000');
    expect(street.fraction, lessThan(streetRead(app, 'rpm', now.add(const Duration(seconds: 1))).fraction));
    expect(app.gaugesMoving(later), isTrue);
    expect(app.gaugesMoving(now.add(const Duration(seconds: 1))), isFalse);
  });

  test('the G-force dot glides too', () {
    final g = GForce();
    final t = DateTime.now();
    g.addSpeed(t, 0);
    g.addSpeed(t.add(const Duration(milliseconds: 500)), 36); // hard acceleration
    final soon = DateTime.now().add(const Duration(seconds: 1));
    expect(g.lon, greaterThan(0));
    expect(g.dot(soon), (g.lat, g.lon));
    expect(g.moving(soon), isFalse);
  });

  group('redraws at up to 60 fps', () {
    Future<int> redrawsInOneSecond(WidgetTester tester, double screenHz) async {
      final readings = ValueNotifier(0);
      var redraws = 0;
      await tester.pumpWidget(_Host(readings: readings, moving: () => true, onRedraw: () => redraws++));
      readings.value++;
      final frame = Duration(microseconds: (1e6 / screenHz).round());
      for (var i = 0; i < screenHz.round(); i++) {
        await tester.pump(frame);
      }
      return redraws;
    }

    for (final hz in [60.0, 90.0, 120.0, 144.0]) {
      testWidgets('on a ${hz.round()} Hz screen', (tester) async {
        expect(await redrawsInOneSecond(tester, hz), inInclusiveRange(58, 61));
      });
    }

    testWidgets('every frame on a slower screen (a 30 Hz car display)', (tester) async {
      expect(await redrawsInOneSecond(tester, 30), inInclusiveRange(29, 31));
    });
  });

  testWidgets('stops asking for frames once every gauge has arrived, starts again on a reading', (tester) async {
    final readings = ValueNotifier(0);
    var moving = true, redraws = 0;
    await tester.pumpWidget(_Host(readings: readings, moving: () => moving, onRedraw: () => redraws++));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'nothing until a reading arrives');
    readings.value++;
    expect(tester.binding.hasScheduledFrame, isTrue);
    for (var i = 0; i < 10; i++) {
      await tester.pump(DashFrames.frame);
    }
    expect(redraws, 10);
    moving = false;
    await tester.pump(DashFrames.frame);
    expect(redraws, 11, reason: 'one last frame at the reading');
    expect(tester.binding.hasScheduledFrame, isFalse);
    readings.value++;
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'the reading did not change anything');
    moving = true;
    readings.value++;
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('no frames while the dash is not on screen', (tester) async {
    final readings = ValueNotifier(0);
    var redraws = 0;
    await tester.pumpWidget(
        _Host(readings: readings, moving: () => true, onRedraw: () => redraws++, onScreen: () => false));
    readings.value++;
    await tester.pump(DashFrames.frame);
    await tester.pump(DashFrames.frame);
    expect(redraws, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
