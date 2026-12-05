// The Premium MFD on a 1280 × 720 head unit with the demo car.
// Screenshots: SCREENSHOTS=1 flutter test test/premium_test.dart --update-goldens
import 'package:apex_obd/app/app_controller.dart';
import 'package:apex_obd/app/settings.dart';
import 'package:apex_obd/main.dart';
import 'package:apex_obd/obd/transport/transport.dart';
import 'package:apex_obd/ui/headunit/gt3_dash.dart';
import 'package:apex_obd/ui/headunit/premium_mfd.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

Future<void> _shot(WidgetTester tester, String name) async {
  if (!screenshotsEnabled) return;
  await tester.pump(const Duration(milliseconds: 300));
  await expectLater(find.byType(ApexApp), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  testWidgets('Premium MFD: engine dials, driving, history, reset, menu', (tester) async {
    await tester.runAsync(loadTestFonts);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'dashPage': 2});
    final settings = (await tester.runAsync(Settings.load))!;
    final app = AppController(settings);

    await tester.pumpWidget(ApexApp(controller: app));
    await tester.pump();
    expect(find.byType(PremiumMfd), findsOneWidget);
    expect(find.text('NO LINK'), findsOneWidget);
    expect(find.text('ENGINE'), findsOneWidget);

    final ok = await tester.runAsync(() => app.connect(const TransportSpec.demo()));
    expect(ok, isTrue, reason: app.message);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 12)));
    await tester.pump(const Duration(milliseconds: 150));

    // ENGINE: three dials with peaks, three readouts.
    for (final label in ['BOOST', 'OIL', 'COOLANT', 'INTAKE', 'FUEL', 'BATTERY']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.textContaining('PID/s'), findsOneWidget);
    expect(app.peaks['coolant'], isNotNull);
    expect(find.textContaining(RegExp(r'^MAX [−-]?\d')), findsNWidgets(3));
    await _shot(tester, 'pm_1_engine');

    // DRIVING: G-force from speed changes and the demo GPS heading.
    await tester.tap(find.text('DRIVING'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('G-FORCE'), findsOneWidget);
    expect(find.text('THROTTLE'), findsOneWidget);
    expect(app.gforce.max, greaterThan(0.2), reason: 'the demo car accelerates and corners hard');
    await _shot(tester, 'pm_2_driving');

    // HISTORY: 30 s traces filled at 5 Hz.
    await tester.tap(find.text('HISTORY'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(app.history.samples.length, greaterThan(40));
    expect(find.textContaining('Last 30 s'), findsOneWidget);
    await _shot(tester, 'pm_3_history');

    // RESET clears the peaks (they refill from the next readings).
    await tester.tap(find.text('ENGINE'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('RESET'));
    expect(app.peaks, isEmpty);
    expect(app.gforce.max, 0);

    // MENU opens and closes.
    await tester.tap(find.text('MENU'));
    await tester.pumpAndSettle();
    expect(find.text('ADAPTER & SETTINGS'), findsOneWidget);
    expect(find.text('START RECORDING'), findsOneWidget);
    await tester.tap(find.text('CLOSE'));
    await tester.pumpAndSettle();

    // Swipe right goes back to the GT3 dash.
    await tester.fling(find.byType(PremiumMfd), const Offset(800, 0), 2000);
    await tester.pumpAndSettle();
    expect(find.byType(Gt3Dash), findsOneWidget);
    expect(settings.dashPage, 1);

    await tester.runAsync(app.disconnect);
    await tester.pump();
  });
}
