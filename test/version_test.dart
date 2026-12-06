// The installed version on the menu, read from Android over "apex/app"
// (mocked here), so you can tell which build is running.
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/app_version.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/ui/app_scope.dart';
import 'package:apex_obd/ui/pages/menu_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Size, UniqueKey;
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('apex/app');

Future<void> _menu(WidgetTester tester, AppController app) async {
  tester.view.physicalSize = const Size(2340, 1080);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(controller: app, child: MaterialApp(home: MenuPage(key: UniqueKey()))));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('reads the version Android reports, or none without Android', () async {
    expect(await loadAppVersion(), isNull);
    messenger.setMockMethodCallHandler(_channel, (call) async => call.method == 'version' ? '0.4.0' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    expect(await loadAppVersion(), '0.4.0');
  });

  testWidgets('the menu shows it next to its title', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings)..version = '0.4.0';
    await _menu(tester, app);
    expect(find.text('MENU'), findsOneWidget);
    expect(find.text('v0.4.0'), findsOneWidget);

    // Unknown version: nothing shown, not "vnull".
    await _menu(tester, AppController(settings));
    expect(find.textContaining('vnull'), findsNothing);
    expect(find.textContaining(RegExp(r'^v\d')), findsNothing);
  });
}
