// The Analog pods theme on its own, on a 1280 × 720 screen with the demo car.
// Screenshots: SCREENSHOTS=1 flutter test test/pods_test.dart --update-goldens
import 'dart:math' as math;

import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/obd/glide.dart';
import 'package:apex_obd/obd/limits.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/ui/app_scope.dart';
import 'package:apex_obd/ui/headunit/pods_dash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

class _Harness extends StatelessWidget {
  const _Harness({required this.app, required this.onMenu});
  final AppController app;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) => AppScope(
    controller: app,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([app, app.live, app.settings, app.recorder]),
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) {
              // Like the real shell: poll whatever the pods show now.
              if (app.screenKeys != null) app.screenKeys = podsKeys(app.settings);
              return PodsDash(app: app, s: math.min(box.maxWidth / 1280, box.maxHeight / 720), onMenu: onMenu);
            },
          ),
        ),
      ),
    ),
  );
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await expectLater(find.byType(_Harness), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  test('scales: tidy ticks, zones from limits, units follow settings', () {
    final boostPsi = podScale('boost', true, 6800);
    expect((boostPsi.min, boostPsi.max, boostPsi.unit), (-30.0, 30.0, 'PSI'));
    expect(boostPsi.zoneAt(25)!.colorAt(25), isNot(Pod.amber));
    final boostBar = podScale('boost', false, 6800);
    expect((boostBar.unit, boostBar.divisor), ('BAR', 100.0));
    final rpm = podScale('rpm', false, 6800);
    expect((rpm.max, rpm.unit), (9.0, 'x1000'));
    expect(rpm.zoneAt(6.5)!.color, Pod.amber);
    final coolant = podScale('coolant', false, 6800);
    expect(coolant.zoneAt(108)!.color, Pod.amber);
    expect(coolant.zoneAt(90), isNull);
    expect(podScale('coolant', true, 6800).unit, '°F');
    final afr = podScale('afr', false, 6800);
    expect(afr.zoneAt(14.7)!.color, isNot(Pod.green));
    expect(afr.zoneAt(12.5)!.color, Pod.green);
    // A metric with no table entry still gets round numbers.
    final load = podScale('load', false, 6800);
    expect((load.min, load.max), (0.0, 100.0));
    final iat = podScale('iat', false, 6800);
    expect(((iat.max - iat.min) / (iat.tick * iat.labelEvery)).round(), inInclusiveRange(4, 7));
    expect(podLimits('oil_temp')!.of(130), Health.warn);
  });

  test('seven-segment width grows with digits and is narrow for a point', () {
    expect(SevenSegment.measure('8.0', 100), lessThan(SevenSegment.measure('880', 100)));
    expect(SevenSegment.measure('8.0', 100), greaterThan(SevenSegment.measure('80', 100)));
    expect(SevenSegment.measure('-8', 100), SevenSegment.measure('88', 100));
  });

  testWidgets('Analog pods: live gauges, long-press to change, tap for menu', (tester) async {
    await tester.runAsync(loadTestFonts);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);
    var menus = 0;

    await tester.pumpWidget(_Harness(app: app, onMenu: () => menus++));
    await tester.pump();
    expect(find.textContaining('NO LINK'), findsOneWidget);
    await _shot(tester, 'pods_0_idle');

    app.screenKeys = podsKeys(settings);
    expect(app.screenKeys, containsAll(['boost', 'voltage', 'oil_temp', 'rpm', 'afr', 'coolant', 'throttle']));
    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 10)));
    await tester.pump();
    expect(find.textContaining('NO LINK'), findsNothing);

    // Every default pod has a live value; AFR comes from the wideband sensor.
    final now = DateTime.now();
    for (final key in ['boost', 'voltage', 'oil_temp', 'rpm', 'afr', 'coolant', 'throttle']) {
      expect(buildPod(app, key, now).state, PodState.value, reason: key);
    }
    expect(app.live['lambda_b1s1_i'], isNotNull);
    expect(app.live['afr']!.value, inInclusiveRange(10, 20));
    await _shot(tester, 'pods_1_live');

    // The photo's units: PSI boost.
    settings.setImperial(true);
    await tester.pump();
    expect(buildPod(app, 'boost', DateTime.now()).scale.unit, 'PSI');
    await _shot(tester, 'pods_2_imperial');
    settings.setImperial(false);

    // A hot engine: the water temp pod is in its amber zone. Dated a moment
    // ago so the needle has already glided there (see lib/obd/glide.dart).
    app.live.update({0x05: 108}, DateTime.now().subtract(Glide.maxSpan));
    await tester.pump();
    final hot = buildPod(app, 'coolant', DateTime.now());
    expect(hot.health, Health.warn);
    expect(hot.fill, Pod.amber);
    await _shot(tester, 'pods_3_warning');

    // Tap: menu.
    const cardW = (1280 - 40) / 3, cardH = (720 - 30) / 2;
    Offset centre(int i) => Offset(10 + (i % 3) * (cardW + 10) + cardW / 2, 10 + (i ~/ 3) * (cardH + 10) + cardH * 0.4);
    Offset bottom(int i) => Offset(10 + (i % 3) * (cardW + 10) + cardW / 2, 10 + (i ~/ 3) * (cardH + 10) + cardH - 20);
    await tester.tapAt(centre(1));
    await tester.pump();
    expect(menus, 1);

    // Long-press the first pod: choose intake air temperature instead of boost.
    await tester.longPressAt(centre(0));
    await tester.pumpAndSettle();
    expect(find.text('CHOOSE DATA'), findsOneWidget);
    await _shot(tester, 'pods_4_picker');
    await tester.tap(find.text('Intake air temperature'));
    await tester.pumpAndSettle();
    expect(settings.gauge('pods.0', ''), 'iat');
    expect(podsKeys(settings), contains('iat'));
    expect(podsKeys(settings), isNot(contains('boost')));

    // Long-press the bottom of the RPM pod: remove its TPS readout.
    await tester.longPressAt(bottom(3));
    await tester.pumpAndSettle();
    expect(find.textContaining('small readout'), findsOneWidget);
    await tester.tap(find.text('NO READOUT'));
    await tester.pumpAndSettle();
    expect(settings.gauge('pods.3.sub', 'x'), '');
    expect(podsKeys(settings), isNot(contains('throttle')));

    // ...and give the water temp pod a battery readout.
    await tester.longPressAt(bottom(5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Control module voltage'));
    await tester.pumpAndSettle();
    expect(settings.gauge('pods.5.sub', ''), 'voltage');
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();
    await _shot(tester, 'pods_5_changed');

    await tester.runAsync(app.disconnect);
    await tester.pump();
  });

  testWidgets('preview mode ignores touches', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);
    await tester.pumpWidget(MaterialApp(home: PodsDash(app: app, s: 1)));
    expect(find.byType(GestureDetector), findsNothing);
    expect(find.text('NO LINK'), findsOneWidget);
  });
}
