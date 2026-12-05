import 'package:material_ui/material_ui.dart';

import 'app/app_controller.dart';
import 'app/settings.dart';
import 'ui/app_scope.dart';
import 'ui/dash_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  enterDashMode();
  final settings = await Settings.load();
  runApp(ApexApp(controller: AppController(settings)));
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
        ),
      );
}
