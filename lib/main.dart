import 'package:material_ui/material_ui.dart';

import 'app/app_controller.dart';
import 'app/app_version.dart';
import 'app/settings.dart';
import 'car/car_bridge.dart';
import 'ui/app_scope.dart';
import 'ui/car_view.dart';
import 'ui/dash_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  enterDashMode();
  final settings = await Settings.load();
  final app = AppController(settings)..version = await loadAppVersion();
  CarBridge(app).start(); // Android Auto
  runApp(ApexApp(controller: app));
}

class ApexApp extends StatelessWidget {
  const ApexApp({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => AppScope(
        controller: controller,
        child: MaterialApp(
          title: 'Apex OBD',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: const DashShell(),
          // While the dash is on the Android Auto screen, the car gets a dash
          // of its own; the phone's screens stay as they were, hidden, for
          // when the phone is opened again.
          builder: (context, phone) => ValueListenableBuilder<bool>(
            valueListenable: controller.carMode,
            builder: (context, car, _) => Stack(fit: StackFit.expand, children: [
              Offstage(offstage: car, child: TickerMode(enabled: !car, child: phone!)),
              if (car) const CarDashView(),
            ]),
          ),
        ),
      );
}
