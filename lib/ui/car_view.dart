/// The dash as drawn on the Android Auto screen: the theme in use, live, with
/// nothing on it to tap. The car's own buttons change theme and display (see
/// lib/car/car_bridge.dart).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/settings.dart';
import 'app_scope.dart';
import 'dash_frames.dart';
import 'dash_shell.dart';
import 'headunit/premium_mfd.dart' show premiumTraceKeys;
import 'kit.dart' show CarScreen;

class CarDashView extends StatefulWidget {
  const CarDashView({super.key});
  @override
  State<CarDashView> createState() => _CarDashViewState();
}

class _CarDashViewState extends State<CarDashView> with SingleTickerProviderStateMixin {
  Timer? _tick;
  DashFrames? _frames;
  int _ticks = 0;
  DashTheme? _gpsCheckedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_tick != null) return;
    final app = AppScope.of(context);
    // Same refresh as the phone dash: staleness, lap clock, shift lights.
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _ticks++;
      if (!mounted) return;
      if (app.settings.theme != DashTheme.classic || _ticks % 5 == 0) setState(() {});
    });
    // Gauges glide between readings at up to 60 fps.
    _frames = DashFrames(
      vsync: this,
      readings: app.live,
      moving: app.gaugesMoving,
      redraw: () {
        if (!mounted) return false;
        setState(() {});
        return true;
      },
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    _frames?.dispose();
    super.dispose();
  }

  /// Polls what the car dash shows, and starts GPS when the theme needs it.
  void _syncKeys(AppController app) {
    final st = app.settings;
    app.screenKeys = dashKeys(st);
    app.historyKeys = premiumTraceKeys(st);
    if (_gpsCheckedFor != st.theme) {
      _gpsCheckedFor = st.theme;
      if (dashNeedsGps(st)) WidgetsBinding.instance.addPostFrameCallback((_) => app.ensureGps());
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Material(
      color: Colors.black,
      // Keeps clear of the car's buttons (the stable area Android Auto reports).
      child: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([app, app.live, app.settings, app.recorder]),
          builder: (context, _) => LayoutBuilder(builder: (context, box) {
            final s = math.min(box.maxWidth / 1280, box.maxHeight / 720);
            _syncKeys(app);
            return CarScreen(child: buildDash(app, app.settings.theme, s));
          }),
        ),
      ),
    );
  }
}
