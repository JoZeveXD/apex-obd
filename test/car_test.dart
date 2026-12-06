// Android Auto: the car side (android/.../CarDisplay.kt) is mocked on the
// "apex/car" channel. Checks the handshake, the car's Theme and Display
// buttons, and that the app shows a tap-free dash while the car draws, with
// the phone's screens kept as they were.
// Screenshots: SCREENSHOTS=1 flutter test test/car_test.dart --update-goldens
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/car/car_bridge.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/ui/car_view.dart';
import 'package:apex_obd/ui/dash_shell.dart';
import 'package:apex_obd/ui/headunit/classic_dash.dart';
import 'package:apex_obd/ui/headunit/gt3_dash.dart';
import 'package:apex_obd/ui/headunit/pods_dash.dart';
import 'package:apex_obd/ui/headunit/premium_mfd.dart';
import 'package:apex_obd/ui/headunit/street_dash.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

const _channel = MethodChannel('apex/car');

/// Pretends to be the car side: answers "hello" with [car] and records what
/// Dart sends.
List<MethodCall> _mockCar({required bool car}) {
  final calls = <MethodCall>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
    calls.add(call);
    return call.method == 'hello' ? car : null;
  });
  addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
  return calls;
}

/// A message from the car side to Dart.
Future<void> _fromCar(String method, Object? arguments) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name, const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)), (_) {});

Map<Object?, Object?> _lastTheme(List<MethodCall> calls) =>
    calls.lastWhere((c) => c.method == 'theme').arguments as Map<Object?, Object?>;

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await tester.pump(const Duration(milliseconds: 300));
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

Future<void> _wait(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('handshake, theme reports and the car buttons', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    final app = AppController(settings);
    final calls = _mockCar(car: true);
    final bridge = CarBridge(app);
    await bridge.start();
    expect(app.carMode.value, isTrue, reason: 'the car screen was already open');
    expect(_lastTheme(calls), {'theme': 'classic', 'title': 'Classic', 'displays': 1});

    // Theme steps through every theme and wraps round.
    bridge.action('nextTheme');
    expect(settings.theme, DashTheme.gt3);
    expect(_lastTheme(calls)['theme'], 'gt3');
    for (var i = 0; i < DashTheme.values.length - 1; i++) {
      bridge.action('nextTheme');
    }
    expect(settings.theme, DashTheme.classic);

    // Display: nothing to step through on Classic.
    bridge.action('nextDisplay');
    expect(settings.streetPage, 0);
    expect(app.premiumTab, 0);

    // Street spec: bar → ring → arc → bar, and the car is told to show the button.
    settings.setTheme(DashTheme.street);
    expect(_lastTheme(calls), {'theme': 'street', 'title': 'Street spec', 'displays': 3});
    bridge.action('nextDisplay');
    expect(streetLayout(settings), StreetLayout.ring);
    bridge.action('nextDisplay');
    expect(streetLayout(settings), StreetLayout.arc);
    bridge.action('nextDisplay');
    expect(streetLayout(settings), StreetLayout.bar);

    // Premium MFD: its three pages.
    settings.setTheme(DashTheme.premium);
    expect(_lastTheme(calls)['displays'], 3);
    bridge.action('nextDisplay');
    bridge.action('nextDisplay');
    expect(app.premiumTab, 2);
    bridge.action('nextDisplay');
    expect(app.premiumTab, 0);

    // The same buttons, pressed on the car.
    final reports = calls.where((c) => c.method == 'theme').length;
    settings.setStreetPage(2); // not a theme change: no report
    expect(calls.where((c) => c.method == 'theme').length, reports);
    await _fromCar('action', 'nextTheme');
    expect(settings.theme, DashTheme.pods);
    await _fromCar('carMode', false);
    expect(app.carMode.value, isFalse, reason: 'the phone screen opened');
    bridge.dispose();
  });

  test('without the car side nothing breaks', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    final app = AppController(settings);
    final bridge = CarBridge(app);
    await bridge.start();
    expect(app.carMode.value, isFalse);
    settings.setTheme(DashTheme.street);
    bridge.action('nextDisplay');
    expect(settings.streetPage, 1);
    bridge.dispose();
  });

  testWidgets('the car screen gets a dash with nothing to tap; the phone keeps its place', (tester) async {
    await tester.runAsync(loadTestFonts);
    // A common wide car screen: 1920 × 720 at 240 dpi, with the car's buttons
    // taking a strip on the right (the stable area Android Auto reports).
    tester.view.physicalSize = const Size(1920, 720);
    tester.view.devicePixelRatio = 1.5;
    tester.view.padding = const FakeViewPadding(right: 150);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);
    _mockCar(car: false);
    final bridge = CarBridge(app);
    await tester.runAsync(bridge.start);
    addTearDown(bridge.dispose);

    await tester.pumpWidget(ApexApp(controller: app));
    await tester.pump();
    expect(find.byType(CarDashView), findsNothing);
    expect(find.text('THEMES'), findsOneWidget);

    // The phone is on the menu when the car takes over.
    await tester.tap(find.text('MENU'));
    await tester.pumpAndSettle();
    expect(find.text('FAULT CODES'), findsOneWidget);

    await tester.runAsync(() => _fromCar('carMode', true));
    await tester.pump();
    expect(find.byType(CarDashView), findsOneWidget);
    expect(find.text('FAULT CODES'), findsNothing, reason: 'the phone screens are hidden');
    expect(find.byType(ClassicDash), findsOneWidget);
    expect(find.text('THEMES'), findsNothing);
    expect(find.text('MENU'), findsNothing);
    // Clear of the car's buttons.
    expect(tester.getTopRight(find.byType(ClassicDash)).dx, lessThanOrEqualTo(1280 - 100));

    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    await _wait(tester, 6000);
    expect(app.screenKeys, dashKeys(settings), reason: 'the car dash polls what it shows');
    expect(find.text('RPM · rpm'), findsOneWidget);
    await _shot(tester, 'car_1_classic');

    // The car's Theme button.
    await tester.runAsync(() => _fromCar('action', 'nextTheme'));
    await _wait(tester, 300);
    expect(find.byType(Gt3Dash), findsOneWidget);
    expect(find.text('MENU'), findsNothing);
    await _shot(tester, 'car_2_gt3');

    settings.setTheme(DashTheme.premium);
    await _wait(tester, 300);
    expect(find.byType(PremiumMfd), findsOneWidget);
    expect(find.text('RESET'), findsNothing);
    expect(find.text('MENU'), findsNothing);
    await tester.runAsync(() => _fromCar('action', 'nextDisplay'));
    await _wait(tester, 300);
    expect(app.premiumTab, 1);
    await _shot(tester, 'car_3_premium');

    // Street spec: the Display button moves to the ring.
    settings.setTheme(DashTheme.street);
    await tester.runAsync(() => _fromCar('action', 'nextDisplay'));
    await _wait(tester, 300);
    expect(find.byType(StreetDash), findsOneWidget);
    expect(streetLayout(settings), StreetLayout.ring);
    expect(app.screenKeys, streetKeys(settings));
    await _shot(tester, 'car_4_street');

    // Every theme draws on the car (it sits outside the phone's navigator).
    settings.setTheme(DashTheme.pods);
    await _wait(tester, 300);
    expect(find.byType(PodsDash), findsOneWidget);

    // The phone opens again: back on its menu, where it was.
    await tester.runAsync(() => _fromCar('carMode', false));
    await tester.pumpAndSettle();
    expect(find.byType(CarDashView), findsNothing);
    expect(find.text('FAULT CODES'), findsOneWidget);
    await tester.runAsync(app.disconnect);
    await tester.pump(const Duration(seconds: 1));
  });
}
