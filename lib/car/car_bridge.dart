/// Talks to the Android Auto side (android/.../CarDisplay.kt) over the
/// "apex/car" channel: whether the dash is being drawn on the car screen,
/// which theme is in use (for the car's buttons), and the car's buttons.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app/app_controller.dart';
import '../app/settings.dart';
import '../ui/dash_shell.dart' show DashThemeInfo;

/// What the car's "Display" button steps through, per theme. Themes not
/// listed have one display and get no button.
int carDisplays(DashTheme theme) => switch (theme) {
      DashTheme.street => 3, // bar, ring, arc
      DashTheme.premium => 3, // ENGINE, DRIVING, HISTORY
      _ => 1,
    };

class CarBridge {
  CarBridge(this.app, {MethodChannel? channel}) : _channel = channel ?? const MethodChannel('apex/car');

  final AppController app;
  final MethodChannel _channel;
  DashTheme? _reported;

  Settings get _st => app.settings;

  /// Starts listening. Does nothing where there is no Android Auto side
  /// (tests, other platforms).
  Future<void> start() async {
    _channel.setMethodCallHandler(_onCall);
    _st.addListener(_report);
    try {
      final car = await _channel.invokeMethod<bool>('hello');
      app.carMode.value = car ?? false;
      _report();
    } on MissingPluginException {
      // No car side here.
    } on PlatformException catch (e) {
      debugPrint('car bridge: $e');
    }
  }

  void dispose() {
    _st.removeListener(_report);
    _channel.setMethodCallHandler(null);
  }

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'carMode':
        app.carMode.value = call.arguments == true;
      case 'action':
        action(call.arguments as String);
    }
  }

  /// One of the car's buttons: "nextTheme" or "nextDisplay".
  void action(String name) {
    switch (name) {
      case 'nextTheme':
        const all = DashTheme.values;
        _st.setTheme(all[(_st.theme.index + 1) % all.length]);
      case 'nextDisplay':
        final n = carDisplays(_st.theme);
        if (n < 2) return;
        if (_st.theme == DashTheme.street) {
          _st.setStreetPage((_st.streetPage + 1) % n);
        } else if (_st.theme == DashTheme.premium) {
          app.premiumTab = (app.premiumTab + 1) % n;
        }
    }
  }

  /// Tells the car side the theme in use, so it shows the right buttons.
  void _report() {
    final t = _st.theme;
    if (t == _reported) return;
    _reported = t;
    _channel.invokeMethod<void>('theme', {
      'theme': t.name,
      'title': t.title,
      'displays': carDisplays(t),
    }).catchError((Object _) {}, test: (e) => e is MissingPluginException || e is PlatformException);
  }
}
