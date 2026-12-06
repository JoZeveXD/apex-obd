import 'package:flutter/services.dart';

/// The installed app's version as Android reports it (the one Settings →
/// Apps shows), e.g. "0.4.0". Null where there is no Android side (tests).
Future<String?> loadAppVersion() async {
  try {
    return await const MethodChannel('apex/app').invokeMethod<String>('version');
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
