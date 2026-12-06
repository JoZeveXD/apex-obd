/// The app's main screen: the chosen gauge theme, full screen and in
/// landscape on every device. MENU leads to everything else; THEMES (or
/// MENU → THEMES) switches the gauges.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/settings.dart';
import '../obd/transport/transport.dart';
import 'app_scope.dart';
import 'dash_frames.dart';
import 'headunit/classic_dash.dart';
import 'headunit/gt3_dash.dart';
import 'headunit/pods_dash.dart';
import 'headunit/premium_mfd.dart';
import 'headunit/street_dash.dart';
import 'pages/menu_page.dart';
import 'pages/themes_page.dart';

extension DashThemeInfo on DashTheme {
  String get title => switch (this) {
        DashTheme.classic => 'Classic',
        DashTheme.gt3 => 'GT3 race',
        DashTheme.premium => 'Premium MFD',
        DashTheme.pods => 'Analog pods',
        DashTheme.street => 'Street spec',
      };

  String get blurb => switch (this) {
        DashTheme.classic => 'The original head-unit layout: RPM arc, big speed, coolant, oil and up to 12 tiles '
            'that turn amber and red at their limits.',
        DashTheme.gt3 => 'Race display: shift lights, learned gear, lap times, live delta to your best lap '
            'and fuel laps left.',
        DashTheme.premium => 'Fine-lined dials with peak hold, a G-force plot with gear and inputs, and '
            '30-second history traces.',
        DashTheme.pods => 'Six analogue half-circle gauges with colour zones and digital readouts.',
        DashTheme.street => 'Three race displays tuned for the road: bar-graph tach, segmented ring and round arc, '
            'scaled to your shift point. Swipe between them.',
      };
}

/// Metrics [theme] (default: the one in use) polls.
List<String> dashKeys(Settings st, [DashTheme? theme]) => switch (theme ?? st.theme) {
      DashTheme.classic => classicKeys(st),
      DashTheme.gt3 => gt3Keys(st),
      DashTheme.premium => premiumKeys(st),
      DashTheme.pods => podsKeys(st),
      DashTheme.street => streetKeys(st),
    };

/// Whether the theme in use needs GPS (lap slots, lateral G).
bool dashNeedsGps(Settings st) => switch (st.theme) {
      DashTheme.gt3 => gt3NeedsGps(st.gt3Slots),
      DashTheme.premium => true,
      _ => false,
    };

/// One dash at scale [s]. With no [onMenu] it is a preview: it fills its
/// box but nothing in it reacts to touch.
Widget buildDash(
  AppController app,
  DashTheme theme,
  double s, {
  VoidCallback? onMenu,
  VoidCallback? onThemes,
  VoidCallback? onGt3Set,
  ValueChanged<int>? onPremiumTab,
}) =>
    switch (theme) {
      DashTheme.classic => ClassicDash(app: app, s: s, onMenu: onMenu, onThemes: onThemes),
      DashTheme.gt3 => ColoredBox(
          color: Colors.black,
          child: SafeArea(child: Gt3Dash(app: app, s: s, onSet: onGt3Set, onMenu: onMenu)),
        ),
      DashTheme.premium => PremiumMfd(app: app, s: s, onTab: onPremiumTab, onMenu: onMenu),
      DashTheme.pods => PodsDash(app: app, s: s, onMenu: onMenu),
      DashTheme.street => StreetDash(app: app, s: s, onMenu: onMenu),
    };

/// Locks the app to landscape and hides the system bars. Does nothing when
/// only the Android Auto screen is open (there is no phone window).
void enterDashMode() {
  SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]).ignore();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky).ignore();
}

class DashShell extends StatefulWidget {
  const DashShell({super.key});
  @override
  State<DashShell> createState() => _DashShellState();
}

class _DashShellState extends State<DashShell> with SingleTickerProviderStateMixin {
  AppController? _app;
  Timer? _tick;
  DashFrames? _frames;
  int _ticks = 0;
  bool _current = true;
  DashTheme? _gpsCheckedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_app != null) return;
    final app = AppScope.of(context);
    _app = app;
    enterDashMode();
    // Staleness has to be re-evaluated even when no new data arrives; the
    // GT3 dash also runs a lap clock and flashing shift lights.
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _ticks++;
      // The car screen draws its own dash (see CarDashView).
      if (!mounted || !_current || app.carMode.value) return;
      if (app.settings.theme != DashTheme.classic || _ticks % 5 == 0) setState(() {});
    });
    // Gauges glide between readings at up to 60 fps.
    _frames = DashFrames(
      vsync: this,
      readings: app.live,
      moving: app.gaugesMoving,
      redraw: () {
        if (!mounted || !_current || app.carMode.value) return false;
        setState(() {});
        return true;
      },
    );
    // A head unit boots with the ignition: reconnect to the last adapter.
    final last = app.settings.lastAdapter;
    if (app.state == LinkState.idle && last != null && last.kind != TransportKind.demo) {
      app.connect(last);
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _frames?.dispose();
    _app?.screenKeys = null;
    super.dispose();
  }

  /// Polls what the dash shows, and starts GPS when the theme needs it.
  void _syncKeys(AppController app) {
    final st = app.settings;
    app.screenKeys = dashKeys(st);
    app.historyKeys = premiumTraceKeys(st);
    if (_gpsCheckedFor != st.theme) {
      _gpsCheckedFor = st.theme;
      if (dashNeedsGps(st)) WidgetsBinding.instance.addPostFrameCallback((_) => app.ensureGps());
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) enterDashMode();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    _current = ModalRoute.of(context)?.isCurrent ?? true;
    if (!_current) _gpsCheckedFor = null; // check again on return
    return Scaffold(
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: Listenable.merge([app, app.live, app.settings, app.recorder]),
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final s = math.min(box.maxWidth / 1280, box.maxHeight / 720);
          if (_current && !app.carMode.value) _syncKeys(app);
          return buildDash(
            app,
            app.settings.theme,
            s,
            onMenu: () => _open(const MenuPage()),
            onThemes: () => _open(const ThemesPage(fromMenu: false)),
            onGt3Set: () => showGt3Display(context, app, s),
            onPremiumTab: (i) => setState(() => app.premiumTab = i),
          );
        }),
      ),
    );
  }
}
