// Drives the whole app in demo mode on a phone held in landscape (the app
// is landscape-only): the dash, the menu and every page. Fails on layout
// overflows or exceptions. Screenshots (SCREENSHOTS=1 ... --update-goldens)
// go to test/goldens/; they are not compared, since the demo car moves.
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/ui/headunit/classic_dash.dart';
import 'package:apex_obd/ui/headunit/street_dash.dart';
import 'package:apex_obd/ui/kit.dart';
import 'package:apex_obd/ui/pages/logs_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await tester.pump(const Duration(milliseconds: 300));
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

Future<void> _wait(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

Future<void> _open(WidgetTester tester, String tile) async {
  await tester.tap(find.text(tile));
  await tester.pumpAndSettle();
}

/// The page's back button (dash previews have their own MENU buttons).
Future<void> _back(WidgetTester tester, [String label = 'MENU']) async {
  await tester.tap(find.widgetWithText(HuButton, label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('phone in landscape: dash, menu and every page', (tester) async {
    await tester.runAsync(loadTestFonts);
    tester.view.physicalSize = const Size(2340, 1080);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);
    // Plugins (path_provider, geolocator, wakelock) do not exist in widget
    // tests; the app must tolerate that, which is itself worth checking.
    await tester.pumpWidget(ApexApp(controller: app));
    await tester.pump();
    expect(find.byType(ClassicDash), findsOneWidget, reason: 'phones open the same dash');
    expect(find.textContaining('Not connected'), findsOneWidget);

    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    expect(app.state, LinkState.connected);
    await _wait(tester, 6000);
    expect(find.text('RPM · rpm'), findsOneWidget);
    await _shot(tester, 'phone_1_dash');

    // Menu.
    await _open(tester, 'MENU');
    expect(find.text('FAULT CODES'), findsOneWidget);
    await _shot(tester, 'phone_2_menu');

    // Track: demo GPS, lap clock, map.
    await _open(tester, 'TRACK');
    await _wait(tester, 2000);
    expect(find.textContaining('Demo GPS'), findsOneWidget);
    expect(find.text('MARK LINE HERE'), findsOneWidget);
    await _shot(tester, 'phone_3_track');
    await _back(tester);

    // Fault codes: scan, then clear asks first and cancelling sends nothing.
    await _open(tester, 'FAULT CODES');
    expect(find.text('SCAN FOR CODES'), findsOneWidget);
    // The demo adapter replies on real timers, so run the scan in real time.
    await tester.runAsync(app.readCodes);
    await tester.pump();
    expect(find.text('P0301'), findsOneWidget);
    expect(find.text('Cylinder 1 misfire detected'), findsOneWidget);
    expect(find.text('Check-engine light ON'), findsOneWidget);
    await _shot(tester, 'phone_4_codes');
    await tester.tap(find.text('CLEAR CODES'));
    await tester.pumpAndSettle();
    expect(find.text('Clear fault codes?'), findsOneWidget);
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(app.dtcReport!.codes, hasLength(4));
    await _back(tester);
    expect(find.textContaining('4 codes'), findsOneWidget, reason: 'the menu tile shows the result');

    // Logs (no recordings in a test environment).
    await _open(tester, 'LOGS');
    await _wait(tester, 300);
    expect(find.byType(LogsPage), findsOneWidget);
    await _back(tester);

    // Adapter: what the car reported.
    await _open(tester, 'ADAPTER');
    expect(find.text('APEXDEMO000000001'), findsOneWidget);
    expect(find.text('Demo car'), findsOneWidget);
    await _shot(tester, 'phone_5_adapter');
    await _back(tester);

    // Settings: every tab.
    await _open(tester, 'SETTINGS');
    for (final tab in ['Layout', 'Vehicle & laps', 'Adapter log', 'About', 'Units & log']) {
      await tester.tap(find.text(tab));
      await tester.pump();
      if (tab == 'Layout') {
        expect(find.text('Mass air flow'), findsOneWidget);
        await _shot(tester, 'phone_6_settings_layout');
      }
    }
    await tester.tap(find.text('Imperial (°F, mph, psi)'));
    await tester.pump();
    expect(settings.imperial, isTrue);
    await _back(tester);

    // Themes: five live previews fit on a phone.
    await _open(tester, 'THEMES');
    await _wait(tester, 1000);
    expect(find.text('ANALOG PODS'), findsOneWidget);
    expect(find.text('STREET SPEC'), findsOneWidget);
    await _shot(tester, 'phone_7_themes');
    await _back(tester);

    await _open(tester, 'BACK TO DASH');
    expect(find.text('SPEED · mph'), findsOneWidget);

    // THEMES straight from the dash: switch to Street spec, which polls its
    // own readouts, and swipe to its second display.
    await _open(tester, 'THEMES');
    await _open(tester, 'STREET SPEC');
    expect(settings.theme, DashTheme.street);
    expect(find.byType(StreetDash), findsOneWidget);
    expect(app.screenKeys, containsAll(streetKeys(settings)));
    await _wait(tester, 1500);
    await _shot(tester, 'phone_8_street');
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 1500);
    await tester.pumpAndSettle();
    expect(settings.streetPage, 1);
    await _wait(tester, 300);
    expect(app.screenKeys, containsAll(streetKeys(settings)));

    await tester.runAsync(app.disconnect);
    await tester.pump();
  });
}
