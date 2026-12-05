// Drives the whole app in demo mode on a phone-sized screen. Fails on layout
// overflows or exceptions in any tab. With `--update-goldens` it also writes
// screenshots to test/goldens/ when SCREENSHOTS=1 (real fonts are loaded so
// they are readable):
//   SCREENSHOTS=1 flutter test test/app_smoke_test.dart --update-goldens
// They are not compared otherwise: the demo car moves, so pixels differ per run.
import 'dart:io';

import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  final dir = '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/development/flutter'}'
      '/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final file = File('$dir/$f');
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await load('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

final _screenshots = Platform.environment['SCREENSHOTS'] == '1';

Future<void> _shot(String name) async {
  if (!_screenshots) return;
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  testWidgets('demo mode: every tab renders without errors', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = await tester.runAsync(Settings.load);
    final app = AppController(settings!);
    // Plugins (path_provider, geolocator, wakelock) do not exist in widget
    // tests; the app must tolerate that, which is itself worth checking.
    await tester.pumpWidget(ApexApp(controller: app));
    await tester.pump();
    expect(find.text('Not connected'), findsOneWidget);
    await _shot('0_disconnected');

    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    expect(app.state, LinkState.connected);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));
    await tester.pump();
    expect(find.text('RPM'), findsWidgets);
    await _shot('1_dashboard');

    // Track tab.
    await tester.tap(find.text('Track'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();
    expect(find.textContaining('Demo GPS'), findsOneWidget);
    await _shot('2_track');

    // Codes tab: scan.
    await tester.tap(find.text('Codes'));
    await tester.pump();
    expect(find.text('Scan for codes'), findsOneWidget);
    // The demo adapter replies on real timers, so the scan runs in real time
    // (what the button calls) rather than through a fake-clock tap.
    await tester.runAsync(app.readCodes);
    await tester.pump();
    expect(find.text('P0301'), findsOneWidget);
    expect(find.text('Cylinder 1 misfire detected'), findsOneWidget);
    await _shot('3_codes');

    // Clear asks for confirmation; cancelling sends nothing.
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear fault codes?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(app.dtcReport!.codes, hasLength(4));

    // Logs tab (no recordings in a test environment).
    await tester.tap(find.text('Logs'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();

    // Connect screen while connected.
    await tester.tap(find.byType(ActionChip));
    await tester.pumpAndSettle();
    expect(find.textContaining('Connected to Demo car'), findsOneWidget);
    expect(find.text('APEXDEMO000000001'), findsOneWidget);
    await _shot('4_connected');

    await tester.runAsync(app.disconnect);
    await tester.pump();
  });
}
