import 'package:material_ui/material_ui.dart';

import 'app/app_controller.dart';
import 'app/settings.dart';
import 'ui/app_scope.dart';
import 'ui/headunit/head_unit_screen.dart';
import 'ui/home_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
          home: const StartScreen(),
        ),
      );
}

/// Picks the first screen once, at launch: the head-unit dash on a
/// landscape screen at least tablet-sized (or when forced in settings),
/// otherwise the phone layout.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});
  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  bool? _headUnit;

  static bool looksLikeHeadUnit(Size size) =>
      size.width > size.height && size.shortestSide >= 450;

  @override
  Widget build(BuildContext context) {
    _headUnit ??= switch (AppScope.of(context).settings.headUnitMode) {
      HeadUnitMode.always => true,
      HeadUnitMode.never => false,
      HeadUnitMode.auto => looksLikeHeadUnit(MediaQuery.sizeOf(context)),
    };
    return _headUnit! ? const HeadUnitScreen() : const HomeShell();
  }
}
