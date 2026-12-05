// The classic dash (the original head-unit mockup) on a 1280 × 720 screen,
// driven by the demo car: live values, warnings, long-press to change
// gauges, THEMES, MENU and a dropped link.
// Screenshots: SCREENSHOTS=1 flutter test test/classic_test.dart --update-goldens
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/ui/headunit/classic_dash.dart';
import 'package:apex_obd/ui/headunit/gt3_dash.dart';
import 'package:apex_obd/ui/pages/menu_page.dart';
import 'package:apex_obd/ui/pages/themes_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await tester.pump(const Duration(milliseconds: 300)); // let the arc animate
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

Future<void> _wait(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

void main() {
  testWidgets('classic dash: live, warnings, long-press gauges, themes, menu, link lost', (tester) async {
    await tester.runAsync(loadTestFonts);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);

    await tester.pumpWidget(ApexApp(controller: app));
    await tester.pump();
    expect(find.byType(ClassicDash), findsOneWidget);
    expect(find.textContaining('Not connected'), findsOneWidget);
    expect(find.text('THEMES'), findsOneWidget);
    expect(find.text('MENU'), findsOneWidget);
    await _shot(tester, 'classic_0_idle');

    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    await _wait(tester, 7000);
    expect(find.text('RPM · rpm'), findsOneWidget);
    expect(find.text('SPEED · km/h'), findsOneWidget);
    expect(find.text('COOLANT'), findsOneWidget);
    expect(find.text('OIL'), findsOneWidget);
    expect(find.text('CONSUMPTION'), findsOneWidget);
    expect(find.textContaining('PID/s'), findsOneWidget);
    expect(find.text('N/A'), findsNothing);
    expect(find.text('NO DATA'), findsNothing);
    await _shot(tester, 'classic_1_live');

    // Warning: inject readings the way a hot engine would send them.
    app.live.update({0x05: 108, 0x42: 11.6}, DateTime.now());
    await tester.pump();
    expect(find.textContaining('DANGER'), findsNothing);
    expect(find.textContaining('COOLANT 108°C  ·  HIGH'), findsOneWidget);
    expect(find.textContaining('+1 more'), findsOneWidget);
    await _shot(tester, 'classic_2_warning');

    // Long-press the arc: show manifold pressure instead of RPM.
    await tester.longPress(find.text('RPM · rpm'));
    await tester.pumpAndSettle();
    expect(find.text('ARC GAUGE'), findsOneWidget);
    expect(find.text('SHOWING'), findsOneWidget);
    await _shot(tester, 'classic_3_picker');
    await tester.tap(find.text('Intake manifold pressure'));
    await tester.pumpAndSettle();
    expect(settings.gauges['classic.arc'], 'map');
    expect(app.screenKeys, contains('map'));
    expect(find.text('MAP · kPa'), findsOneWidget);
    expect((await tester.runAsync(Settings.load))!.gauges['classic.arc'], 'map', reason: 'kept after a restart');

    // DEFAULT puts RPM back.
    await tester.longPress(find.text('MAP · kPa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DEFAULT'));
    await tester.pumpAndSettle();
    expect(find.text('RPM · rpm'), findsOneWidget);
    expect(settings.gauges, isEmpty);

    // A bottom tile: swap consumption for mass air flow, which starts being polled.
    await tester.longPress(find.text('CONSUMPTION'));
    await tester.pumpAndSettle();
    expect(find.text('BOTTOM TILE 3'), findsOneWidget);
    await tester.tap(find.text('Mass air flow'));
    await tester.pumpAndSettle();
    expect(settings.headUnitTiles[2], 'maf');
    expect(find.text('MAF'), findsOneWidget);
    await _wait(tester, 1500);
    expect(app.live.fresh('maf'), isNotNull);
    await _shot(tester, 'classic_4_changed');

    // ...and remove it.
    await tester.longPress(find.text('MAF'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('REMOVE TILE'));
    await tester.pumpAndSettle();
    expect(settings.headUnitTiles, hasLength(5));
    expect(find.text('MAF'), findsNothing);

    // THEMES: live previews of every dash. Pick the GT3 dash.
    await tester.tap(find.text('THEMES'));
    await tester.pumpAndSettle();
    expect(find.byType(ThemesPage), findsOneWidget);
    for (final title in ['CLASSIC', 'GT3 RACE', 'PREMIUM MFD', 'ANALOG PODS', 'STREET SPEC']) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text('IN USE'), findsOneWidget);
    expect(find.text('Classic'), findsOneWidget, reason: 'the info card names the theme in use');
    await _wait(tester, 1500); // the previews' extra PIDs get polled
    await _shot(tester, 'classic_5_themes');
    await tester.tap(find.text('GT3 RACE'));
    await tester.pumpAndSettle();
    expect(settings.theme, DashTheme.gt3);
    expect(find.byType(Gt3Dash), findsOneWidget);
    expect(app.screenKeys, isNot(contains('maf')));

    // From the GT3 dash: MENU → THEMES → back to the classic dash.
    await tester.tap(find.text('MENU'));
    await tester.pumpAndSettle();
    expect(find.byType(MenuPage), findsOneWidget);
    for (final tile in ['THEMES', 'TRACK', 'FAULT CODES', 'LOGS', 'ADAPTER', 'SETTINGS', 'START REC', 'BACK TO DASH']) {
      expect(find.text(tile), findsOneWidget, reason: tile);
    }
    await _shot(tester, 'classic_6_menu');
    await tester.tap(find.text('THEMES'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CLASSIC'));
    await tester.pumpAndSettle();
    expect(settings.theme, DashTheme.classic);
    expect(find.byType(ClassicDash), findsOneWidget);

    // Link drops: last values stay, dimmed, with a red banner.
    await tester.runAsync(() => app.session!.elm.transport.close());
    await _wait(tester, 300);
    expect(app.state, LinkState.failed);
    expect(find.textContaining('Link lost · showing last values'), findsOneWidget);
    await _shot(tester, 'classic_7_link_lost');

    await tester.runAsync(app.disconnect);
    await tester.pump();
  });
}
