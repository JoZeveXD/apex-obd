import 'dart:io';

import 'package:flutter/services.dart';

/// Loads real fonts so golden screenshots show text instead of boxes.
Future<void> loadTestFonts() async {
  final sdk = Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/development/flutter';
  final material = '$sdk/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var any = false;
    for (final p in paths) {
      final file = File(p);
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      any = true;
    }
    if (any) await loader.load();
  }

  await load('Roboto', [
    for (final w in ['Regular', 'Medium', 'Bold', 'Black']) '$material/Roboto-$w.ttf',
  ]);
  await load('MaterialIcons', ['$material/MaterialIcons-Regular.otf']);
  await load('DashLabel', ['assets/fonts/RobotoCondensed-Regular.ttf', 'assets/fonts/RobotoCondensed-Bold.ttf']);
  await load('DashMono', ['assets/fonts/JetBrainsMonoNerdFont-Regular.ttf', 'assets/fonts/JetBrainsMonoNerdFont-Bold.ttf']);
  await load('DashRace', ['assets/fonts/JetBrainsMonoNerdFont-Bold.ttf']);
  await load('DashThin', ['assets/fonts/Roboto-Thin.ttf', 'assets/fonts/Roboto-Light.ttf']);
}

final bool screenshotsEnabled = Platform.environment['SCREENSHOTS'] == '1';
