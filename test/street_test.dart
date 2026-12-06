// The Street spec theme on its own, on a 1280 × 720 screen with the demo car:
// its three displays, swiping between them, long-press to change a readout.
// Screenshots: SCREENSHOTS=1 flutter test test/street_test.dart --update-goldens
import 'dart:math' as math;

import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/ui/app_scope.dart';
import 'package:apex_obd/ui/headunit/street_dash.dart';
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
                  // Like the real shell: poll whatever the display shows now.
                  if (app.screenKeys != null) app.screenKeys = streetKeys(app.settings);
                  return StreetDash(app: app, s: math.min(box.maxWidth / 1280, box.maxHeight / 720), onMenu: onMenu);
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

Future<void> _wait(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

Future<void> _swipeLeft(WidgetTester tester) async {
  await tester.fling(find.byType(PageView), const Offset(-700, 0), 1500);
  await tester.pumpAndSettle();
}

void main() {
  test('the tach follows the shift point, not a fixed race scale', () {
    final street = StreetTach(6800);
    expect((street.top, street.amber, street.red, street.thousands), (8000.0, 5200.0, 6400.0, 8));
    expect(street.lit(3000), St.white);
    expect(street.lit(6000), St.amber);
    expect(street.lit(6600), St.red);
    expect(street.number(7, St.unit), St.red);
    expect(street.number(6, St.unit), St.unit);
    // A high-revving engine gets the designs' 9000 rpm scale.
    expect(StreetTach(8200).top, 9000.0);
    expect(StreetTach(5500).top, 7000.0);
  });

  test('each display polls only what it shows', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    expect(streetLayout(settings), StreetLayout.bar);
    expect(streetKeys(settings),
        containsAll(['rpm', 'speed', 'oil_temp', 'coolant', 'boost', 'iat', 'fuel_level', 'throttle', 'voltage']));
    settings.setStreetPage(1);
    final ring = streetKeys(settings);
    expect(ring, containsAll(['rpm', 'speed', 'oil_temp', 'coolant', 'boost', 'fuel_level']));
    expect(ring, isNot(contains('throttle')));
    expect(ring, isNot(contains('iat')));
    // Displays keep their own choices.
    settings.setGauge('street.ring.l0', 'maf');
    expect(streetSlot(settings, StreetLayout.ring, 'l0'), 'maf');
    expect(streetSlot(settings, StreetLayout.bar, 'l0'), 'oil_temp');
    settings.resetGauges(DashTheme.street);
    expect(streetSlot(settings, StreetLayout.ring, 'l0'), 'oil_temp');
    expect(settings.streetPage, 1, reason: 'a reset keeps the display you are on');
  });

  testWidgets('Street spec: three displays, swipe, long-press, tap for menu', (tester) async {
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
    await _shot(tester, 'street_0_idle');

    app.screenKeys = streetKeys(settings);
    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    await _wait(tester, 9000);
    expect(find.textContaining('NO LINK'), findsNothing);

    // BAR: every readout is live.
    for (final label in ['OIL', 'WATER', 'BOOST', 'INTAKE', 'FUEL', 'THROTTLE', 'BATT', 'RPM', 'KM/H']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    final now = DateTime.now();
    for (final slot in streetDefaults[StreetLayout.bar]!.keys) {
      final key = streetSlot(settings, StreetLayout.bar, slot);
      if (key == 'gear') continue; // the middle: not an engine metric
      expect(streetRead(app, key, now).live, isTrue, reason: slot);
    }
    expect(find.text('N/A'), findsNothing);
    await _shot(tester, 'street_1_bar');

    // Tap: menu.
    await tester.tapAt(const Offset(640, 300));
    await tester.pump();
    expect(menus, 1);

    // Long-press the oil bar: show mass air flow instead.
    await tester.longPress(find.text('OIL'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bar tach · left 1'), findsOneWidget);
    await tester.tap(find.text('Mass air flow'));
    await tester.pumpAndSettle();
    expect(settings.gauge('street.bar.l0', ''), 'maf');
    expect(streetKeys(settings), contains('maf'));
    expect(find.text('MAF'), findsOneWidget);
    expect(find.text('OIL'), findsNothing);
    await _wait(tester, 1500);
    expect(app.live.fresh('maf'), isNotNull);

    // Swipe to RING: its own readouts, so oil is still there.
    await _swipeLeft(tester);
    expect(settings.streetPage, 1);
    expect(find.text('OIL'), findsOneWidget);
    expect(find.text('THROTTLE'), findsNothing, reason: 'RING has no bottom row');
    expect(streetKeys(settings), isNot(contains('maf')));
    await _wait(tester, 1500);
    await _shot(tester, 'street_2_ring');

    // The speed on RING can be changed too; DEFAULT keeps it as speed.
    await tester.longPress(find.text('KM/H'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ring · under the middle'), findsOneWidget);
    await tester.tap(find.text('DEFAULT'));
    await tester.pumpAndSettle();
    expect(settings.gauges.containsKey('street.ring.speed'), isFalse);

    // Swipe to ARC.
    await _swipeLeft(tester);
    expect(settings.streetPage, 2);
    expect(find.text('THROTTLE'), findsOneWidget);
    await _wait(tester, 1000);
    await _shot(tester, 'street_3_arc');

    // Past the shift point the RPM turns red (and the tach flashes).
    app.live.update({0x0C: 7200}, DateTime.now());
    await tester.pump();
    expect(find.text('7200'), findsOneWidget);
    final rpmText = tester.widget<Text>(find.text('7200'));
    expect(rpmText.style!.color, St.red);
    await _shot(tester, 'street_4_shift');

    // Imperial units.
    settings.setImperial(true);
    await _wait(tester, 500);
    expect(find.text('MPH'), findsOneWidget);
    expect(find.text('°F'), findsWidgets);
    expect(find.text('psi'), findsOneWidget);
    await _shot(tester, 'street_5_imperial');
    settings.setImperial(false);

    // The display and the choices survive a restart.
    final again = (await tester.runAsync(Settings.load))!;
    expect(again.streetPage, 2);
    expect(again.gauge('street.bar.l0', ''), 'maf');

    await tester.runAsync(app.disconnect);
    await tester.pump();
  });

  testWidgets('preview mode: the current display, no swiping or touches', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'streetPage': 1});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);
    await tester.pumpWidget(MaterialApp(home: StreetDash(app: app, s: 1)));
    expect(find.byType(GestureDetector), findsNothing);
    expect(find.byType(PageView), findsNothing);
    expect(find.text('NO LINK'), findsOneWidget);
    expect(find.text('THROTTLE'), findsNothing, reason: 'shows RING, the saved display');
    expect(find.text('FUEL'), findsOneWidget);
  });

  testWidgets('follows a display change made elsewhere (the car\'s Display button)', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);
    await tester.pumpWidget(_Harness(app: app, onMenu: () {}));
    double page() => tester.widget<PageView>(find.byType(PageView)).controller!.page!;
    expect(page(), 0);
    settings.setStreetPage(2);
    await tester.pump();
    await tester.pump();
    expect(page(), 2);
    expect(settings.streetPage, 2);
  });
}
