// The head-unit dash on a 1280 × 720 landscape screen, driven by the demo
// car. Screenshots (SCREENSHOTS=1 ... --update-goldens) go to test/goldens/.
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/ui/headunit/head_unit_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await tester.pump(const Duration(milliseconds: 300)); // let the RPM arc animate
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  testWidgets('head unit dash: idle, live, warnings, settings, link lost', (tester) async {
    await tester.runAsync(loadTestFonts);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);

    await tester.pumpWidget(ApexApp(controller: app));
    await tester.pump();
    // Landscape and tablet-sized: opens straight into the head-unit dash.
    expect(find.byType(HeadUnitScreen), findsOneWidget);
    expect(find.textContaining('Not connected'), findsOneWidget);
    expect(find.text('SETTINGS'), findsOneWidget);
    await _shot(tester, 'hu_0_idle');

    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 7)));
    await tester.pump();
    expect(find.text('RPM · rpm'), findsOneWidget);
    expect(find.text('SPEED · km/h'), findsOneWidget);
    expect(find.text('COOLANT'), findsOneWidget);
    expect(find.text('CONSUMPTION'), findsOneWidget);
    expect(find.textContaining('PID/s'), findsOneWidget);
    expect(find.text('OIL'), findsOneWidget);
    expect(find.text('N/A'), findsNothing);
    expect(find.text('NO DATA'), findsNothing);
    await _shot(tester, 'hu_1_live');

    // Warning and danger: inject readings the way a hot engine would send them.
    app.live.update({0x05: 108, 0x42: 11.6}, DateTime.now());
    await tester.pump();
    expect(find.textContaining('DANGER'), findsNothing);
    expect(find.textContaining('COOLANT 108°C  ·  HIGH'), findsOneWidget);
    expect(find.textContaining('+1 more'), findsOneWidget);
    await _shot(tester, 'hu_2_warning');

    // Settings panel, Layout tab.
    await tester.tap(find.text('SETTINGS'));
    await tester.pumpAndSettle();
    expect(find.text('CONNECTION'), findsOneWidget);
    expect(find.textContaining('Connected · polling Demo car'), findsOneWidget);
    await _shot(tester, 'hu_3_settings_adapter');
    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();
    expect(find.text('Mass air flow'), findsOneWidget);
    await tester.tap(find.text('Mass air flow'));
    await tester.pump();
    expect(settings.headUnitTiles, contains('maf'));
    await _shot(tester, 'hu_4_settings_layout');
    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(find.text('MAF'), findsOneWidget);

    // Link drops: last values stay, dimmed, with a red banner.
    await tester.runAsync(() => app.session!.elm.transport.close());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    expect(app.state, LinkState.failed);
    expect(find.textContaining('Link lost · showing last values'), findsOneWidget);
    await _shot(tester, 'hu_5_link_lost');

    await tester.runAsync(app.disconnect);
    await tester.pump();
  });
}
