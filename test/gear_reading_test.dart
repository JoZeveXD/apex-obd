// The car's own gear reading (PID A4) and swapping the dash's big gear for
// the speed. The demo car can report its gear from the engine or the
// transmission module, to try both paths through the real parser.
// Screenshots: SCREENSHOTS=1 flutter test test/gear_reading_test.dart --update-goldens
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/elm327.dart';
import 'package:apex_obd/obd/obd_session.dart';
import 'package:apex_obd/obd/pids.dart';
import 'package:apex_obd/obd/transport/demo_transport.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/sim/demo_car.dart';
import 'package:apex_obd/ui/headunit/street_dash.dart';
import 'package:apex_obd/ui/pages/adapter_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

Future<ObdSession> _session(DemoCar car) async {
  final transport = DemoTransport(car, fast: true);
  await transport.open();
  final session = ObdSession(Elm327(transport)..attach());
  await session.initialize((_) {});
  return session;
}

Future<void> _wait(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await tester.pump(const Duration(milliseconds: 300));
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

/// The app on a 1280 × 720 head unit, connected to the demo car, on [theme].
Future<AppController> _app(WidgetTester tester, DashTheme theme) async {
  await tester.runAsync(loadTestFonts);
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final settings = (await tester.runAsync(Settings.load))!;
  settings.setTheme(theme);
  final app = AppController(settings);
  await tester.pumpWidget(ApexApp(controller: app));
  await tester.pump();
  final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
  expect(ok, isTrue, reason: app.message);
  addTearDown(() async {
    await tester.runAsync(app.disconnect);
    await tester.pump(const Duration(seconds: 1));
  });
  return app;
}

void main() {
  test('PID A4: the gear in the top half of byte B, 0 for neutral', () {
    expect(Pids.gear.decode([0x03, 0x30, 0x05, 0xDC]), 3);
    expect(Pids.gear.decode([0x01, 0x00, 0x00, 0x00]), 0);
    expect(Pids.gear.decode([0x02, 0x30, 0x05, 0xDC]), -1, reason: 'ratio only, no gear');
  });

  group('finding and reading the gear', () {
    var clock = const Duration(seconds: 20);
    DemoCar car0() => DemoCar(elapsed: () => clock);

    test('from the transmission module', () async {
      final car = car0()..gearReport = GearReport.transmission;
      final session = await _session(car);
      addTearDown(session.close);
      expect(session.gearEcu, '7E9');
      final gear = await session.readGear();
      expect(gear, car.speedKmh < 2 ? 0 : car.gear);
      // Back to the engine afterwards.
      final values = await session.poll([Pids.rpm, Pids.speed]);
      expect(values.keys, containsAll([0x0C, 0x0D]));
    });

    test('from the engine, with the other readings', () async {
      final car = car0()..gearReport = GearReport.engine;
      final session = await _session(car);
      addTearDown(session.close);
      expect(session.gearEcu, '7E8');
      final values = await session.poll([Pids.rpm, Pids.gear]);
      expect(values[Pids.gear.pid], car.speedKmh < 2 ? 0 : car.gear);
      expect(await session.readGear(), isNull, reason: 'comes with the normal poll');
    });

    test('most cars: no module reports it', () async {
      final session = await _session(car0());
      addTearDown(session.close);
      expect(session.gearEcu, isNull);
      expect(await session.readGear(), isNull);
    });
  });

  test('the car\'s gear wins over the learned one; neutral reads N', () async {
    SharedPreferences.setMockInitialValues({});
    final app = AppController(await Settings.load());
    expect(app.currentGear, isNull);
    final now = DateTime.now();
    app.live.update({Pids.gear.pid: 4, Pids.rpm.pid: 2400, Pids.speed.pid: 80}, now);
    expect(app.currentGear, 4);
    expect(app.gearText, '4');
    app.live.update({Pids.gear.pid: 0}, now);
    expect(app.gearText, 'N');
    app.live.update({Pids.gear.pid: -1}, now);
    expect(app.reportedGear, isNull, reason: 'not reported: back to learning');
    app.live.update({Pids.gear.pid: 15}, now);
    expect(app.reportedGear, isNull, reason: 'undefined codes (reverse?) are not shown as a gear');
  });

  testWidgets('the app polls the transmission\'s gear and shows it', (tester) async {
    DemoCar.defaultGearReport = GearReport.transmission;
    addTearDown(() => DemoCar.defaultGearReport = GearReport.none);
    final app = await _app(tester, DashTheme.street);
    await _wait(tester, 5000);
    expect(app.session!.gearEcu, '7E9');
    expect(app.reportedGear, isNotNull);
    expect(app.screenKeys, contains('gear'));

    // The Adapter page says where the gear comes from.
    await tester.pumpWidget(ApexApp(controller: app));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const AdapterPage()));
    await tester.pumpAndSettle();
    expect(find.text('reported by the transmission (7E9, PID A4)'), findsOneWidget);
  });

  testWidgets('Street spec: long-press the gear to show the speed instead', (tester) async {
    final app = await _app(tester, DashTheme.street);
    final st = app.settings;
    await _wait(tester, 6000);
    expect(find.text('KM/H'), findsOneWidget, reason: 'speed under the gear');
    expect(find.text('GEAR'), findsNothing);

    // Long-press the middle: the picker offers the gear and every reading.
    await tester.longPressAt(const Offset(640, 380));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bar tach · middle · GEAR'), findsOneWidget);
    expect(find.text('Gear'), findsOneWidget);
    await tester.tap(find.text('Vehicle speed'));
    await tester.pumpAndSettle();
    expect(streetSlot(st, StreetLayout.bar, 'middle'), 'speed');
    expect(streetSlot(st, StreetLayout.bar, 'speed'), 'gear', reason: 'the gear moves under it');
    await _wait(tester, 300);
    expect(find.text('KM/H'), findsOneWidget, reason: 'now in the middle');
    expect(find.text('GEAR'), findsOneWidget);
    await _shot(tester, 'gear_1_street_speed');

    // No gear on this car? Pick something else for under the middle.
    st.setGauge('street.bar.speed', 'coolant');
    await _wait(tester, 300);
    expect(find.text('GEAR'), findsNothing);
    // Other displays keep the gear.
    expect(streetSlot(st, StreetLayout.ring, 'middle'), 'gear');
    // DEFAULT puts the gear back.
    st.resetGauges(DashTheme.street);
    expect(streetSlot(st, StreetLayout.bar, 'middle'), 'gear');
    expect(streetSlot(st, StreetLayout.bar, 'speed'), 'speed');
  });

  testWidgets('GT3: the big gear box can show the speed', (tester) async {
    final app = await _app(tester, DashTheme.gt3);
    final st = app.settings;
    await _wait(tester, 6000);
    expect(find.text('GEAR'), findsNothing);

    await tester.longPressAt(const Offset(640, 330));
    await tester.pumpAndSettle();
    expect(find.text('CENTRE · BIG NUMBER'), findsOneWidget);
    expect(find.text('Gear'), findsOneWidget);
    await tester.tap(find.text('Vehicle speed'));
    await tester.pumpAndSettle();
    expect(st.gauge('gt3.middle', 'gear'), 'speed');
    await _wait(tester, 300);
    expect(find.text('GEAR'), findsOneWidget, reason: 'the gear moved to the bottom number');
    expect(find.text('KM/H'), findsOneWidget, reason: 'the speed is in the box');
    await _shot(tester, 'gear_2_gt3_speed');

    st.resetGauges(DashTheme.gt3);
    await _wait(tester, 300);
    expect(find.text('GEAR'), findsNothing);
  });
}
