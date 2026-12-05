// The GT3 race dash on a 1280 × 720 head unit with the demo car.
// Screenshots: SCREENSHOTS=1 flutter test test/gt3_test.dart --update-goldens
import 'dart:io';

import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/gps/geo.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/sim/demo_car.dart';
import 'package:apex_obd/track/lap_timer.dart';
import 'package:apex_obd/ui/headunit/classic_dash.dart';
import 'package:apex_obd/ui/headunit/gt3_dash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await tester.pump(const Duration(milliseconds: 300));
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

/// GPS fixes of a separate demo car going round the circuit, 5 per second.
/// With [untilLaps], stops right after that many laps are complete.
List<GpsFix> _laps(StartLine line, {double? seconds, int? untilLaps}) {
  var clock = Duration.zero;
  final car = DemoCar(elapsed: () => clock);
  final probe = LapTimer()..line = line;
  final fixes = <GpsFix>[];
  final t0 = DateTime(2026, 12, 4, 12);
  for (var i = 0; i < 5 * 600; i++) {
    clock += const Duration(milliseconds: 200);
    car.update();
    final f = GpsFix(time: t0.add(clock), lat: car.lat, lon: car.lon, speedMps: car.speedKmh / 3.6);
    fixes.add(f);
    probe.addFix(f);
    if (seconds != null && clock.inMilliseconds >= seconds * 1000) break;
    if (untilLaps != null && probe.laps.length >= untilLaps) break;
  }
  return fixes;
}

/// Feeds [fixes] to the app's lap timer, shifted so the last one is [lag] ago.
void _replay(AppController app, List<GpsFix> fixes, {Duration lag = Duration.zero}) {
  app.resetLaps(); // forget the live demo's lap so time runs forward only
  final shift = DateTime.now().subtract(lag).difference(fixes.last.time);
  for (final f in fixes) {
    app.lapTimer.addFix(GpsFix(time: f.time.add(shift), lat: f.lat, lon: f.lon, speedMps: f.speedMps));
  }
}

void main() {
  testWidgets('GT3 dash: laps, lap hold, display panel, presets, REC, long-press, gears saved', (tester) async {
    await tester.runAsync(loadTestFonts);
    final tmp = Directory.systemTemp.createTempSync('apex_gt3');
    addTearDown(() => tmp.deleteSync(recursive: true));
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'dashPage': 1, 'tankL': 50.0});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);

    await tester.pumpWidget(ApexApp(controller: app));
    await tester.pump();
    expect(find.byType(Gt3Dash), findsOneWidget);
    expect(find.text('NO LINK · SET'), findsOneWidget);

    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 15)));
    expect(app.gears.learnedGears, greaterThanOrEqualTo(2), reason: 'gears learned while pulling away');

    // Laps for the lap slots: stop the live demo GPS and replay recorded laps.
    await tester.runAsync(app.gps.stop);
    final line = app.lapTimer.line!;
    _replay(app, _laps(line, seconds: 150));
    app.lapFuels.addAll([1.12, 1.08]); // what two laps of fuel-flow integration give
    await tester.pump(const Duration(milliseconds: 150)); // one tick of the dash clock
    expect(app.lapTimer.laps.length, 2);
    expect(find.text('TRACK · SET'), findsOneWidget);
    expect(find.text('LAP TIME'), findsOneWidget);
    await _shot(tester, 'gt3_1_track');

    // Just across the line: the finished lap and its gap stay up for 5 s.
    _replay(app, _laps(line, untilLaps: 2), lag: const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 150));
    final done = app.lapTimer.lastLap!;
    expect(done.number, 2);
    expect(find.text('LAP 2'), findsOneWidget);
    final gap = app.lapTimer.gapToPreviousBest(done)!;
    final gapText = '${gap.isNegative ? '−' : '+'}${(gap.inMilliseconds.abs() / 1000).toStringAsFixed(2)}';
    expect(find.text(gapText), findsOneWidget);
    await _shot(tester, 'gt3_4_lap_done');

    // DISPLAY panel: lap controls, then the street preset.
    await tester.tap(find.text('TRACK · SET'));
    await tester.pumpAndSettle();
    expect(find.text('1 · PICK A SLOT'), findsOneWidget);
    expect(find.text('LINE: DEMO CIRCUIT'), findsOneWidget);
    await _shot(tester, 'gt3_2_display');
    await tester.tap(find.text('RESET LAPS'));
    await tester.pump();
    expect(app.lapTimer.laps, isEmpty);
    expect(find.text('Laps cleared.'), findsOneWidget);
    await tester.tap(find.text('STREET'));
    await tester.pump();
    expect(settings.gt3Slots, Settings.gt3Street);
    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(find.text('STREET · SET'), findsOneWidget);
    expect(find.text('RANGE'), findsOneWidget);
    await _shot(tester, 'gt3_3_street');

    // Recording from the dash.
    await tester.runAsync(app.startRecording);
    await tester.pump();
    expect(find.text('REC'), findsOneWidget);
    await _shot(tester, 'gt3_5_rec');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.runAsync(app.stopRecording);
    await tester.pump();
    expect(find.text('REC'), findsNothing);
    // The street preset added ambient temperature: it must now be polled.
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();
    expect(app.live.fresh('ambient'), isNotNull);
    expect(find.text('18'), findsOneWidget);
    expect(tmp.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.csv')), isNotEmpty);

    // Long-press a slot for engine data, and a bottom panel for another metric.
    await tester.longPress(find.text('RANGE'));
    await tester.pumpAndSettle();
    expect(find.text('SLOT · LEFT · TOP'), findsOneWidget);
    expect(find.text('Lap time'), findsOneWidget, reason: 'dash data is offered too');
    await tester.tap(find.text('Coolant temperature'));
    await tester.pumpAndSettle();
    expect(settings.gt3Slots[0], 'coolant');
    expect(find.text('COOLANT'), findsOneWidget);
    await tester.longPress(find.text('WATER'));
    await tester.pumpAndSettle();
    expect(find.text('BOTTOM PANEL 1'), findsOneWidget);
    await tester.tap(find.text('Mass air flow'));
    await tester.pumpAndSettle();
    expect(settings.gauges['gt3.panel0'], 'maf');
    expect(find.text('MAF'), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    expect(app.live.fresh('maf'), isNotNull);
    await _shot(tester, 'gt3_6_custom');

    // No swiping between dashes any more: MENU → THEMES switches.
    await tester.fling(find.byType(Gt3Dash), const Offset(800, 0), 2000);
    await tester.pumpAndSettle();
    expect(find.byType(Gt3Dash), findsOneWidget);
    await tester.tap(find.text('MENU'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('THEMES'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CLASSIC'));
    await tester.pumpAndSettle();
    expect(find.byType(ClassicDash), findsOneWidget);
    expect(settings.theme, DashTheme.classic);

    // Disconnecting keeps this car's learned gears for next time.
    await tester.runAsync(app.disconnect);
    await tester.pump();
    expect(settings.gearProfile('APEXDEMO000000001'), isNotEmpty);
  });
}
