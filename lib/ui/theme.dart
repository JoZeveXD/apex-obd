import 'package:material_ui/material_ui.dart';

import 'kit.dart';

/// Material defaults in the head-unit mockup's colours, for the few stock
/// widgets the app uses (text fields, progress bars, snack bars).
ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Hu.accent, brightness: Brightness.dark).copyWith(
    primary: Hu.accent,
    onPrimary: Colors.black,
    surface: Hu.card,
    onSurface: Hu.text,
    error: Hu.danger,
    outline: Hu.line,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: Hu.label,
    scaffoldBackgroundColor: Hu.bg,
    textSelectionTheme: const TextSelectionThemeData(cursorColor: Hu.accent),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
