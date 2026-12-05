import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';

/// Makes the [AppController] reachable from any widget.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.controller, required super.child});
  final AppController controller;

  static AppController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.controller;

  @override
  bool updateShouldNotify(AppScope old) => old.controller != controller;
}
