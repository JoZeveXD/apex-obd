/// THEMES: pick the gauge theme for the main screen, from live previews.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/settings.dart';
import '../app_scope.dart';
import '../dash_shell.dart';
import '../headunit/premium_mfd.dart' show premiumTraceKeys;
import '../kit.dart';

class ThemesPage extends StatefulWidget {
  const ThemesPage({super.key, this.fromMenu = true});

  /// Opened from the menu (back goes to the menu) or straight from the dash.
  final bool fromMenu;

  @override
  State<ThemesPage> createState() => _ThemesPageState();
}

class _ThemesPageState extends State<ThemesPage> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // The previews are live: keep their clocks and staleness moving.
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _use(AppController app, DashTheme theme) {
    app.settings.setTheme(theme);
    Navigator.popUntil(context, (r) => r.isFirst);
  }

  Future<void> _reset(AppController app) async {
    final theme = app.settings.theme;
    final ok = await showHuConfirm(
      context,
      title: 'Reset ${theme.title} gauges?',
      body: 'Every gauge you changed on the ${theme.title} dash goes back to what it showed at first.',
      confirm: 'RESET',
    );
    if (ok) app.settings.resetGauges(theme);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = pageScale(context);
    // Poll what every preview shows while this page is in front.
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      app.screenKeys = {for (final t in DashTheme.values) ...dashKeys(app.settings, t)}.toList();
      app.historyKeys = premiumTraceKeys(app.settings);
    }
    return HuPage(
      title: 'THEMES',
      backLabel: widget.fromMenu ? 'MENU' : 'DASH',
      showDash: widget.fromMenu,
      body: ListenableBuilder(
        listenable: Listenable.merge([app, app.live, app.settings]),
        builder: (context, _) {
          final current = app.settings.theme;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Two per row, so the previews stay large.
                    for (var r = 0; r < (DashTheme.values.length / 2).ceil(); r++) ...[
                      if (r > 0) SizedBox(height: 14 * s),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var c = 0; c < 2; c++) ...[
                              if (c > 0) SizedBox(width: 14 * s),
                              Expanded(
                                child: r * 2 + c < DashTheme.values.length
                                    ? _ThemeCard(
                                        app: app,
                                        theme: DashTheme.values[r * 2 + c],
                                        inUse: DashTheme.values[r * 2 + c] == current,
                                        s: s,
                                        onTap: () => _use(app, DashTheme.values[r * 2 + c]),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(height: 14 * s),
              Row(children: [
                Expanded(
                  child: Text(
                    'Tap a theme to use it. On the dash, long-press any gauge to choose what it shows.',
                    style: huText(s, 17, color: Hu.dim),
                  ),
                ),
                SizedBox(width: 16 * s),
                HuButton('RESET ${current.title.toUpperCase()} GAUGES', s: s, onTap: () => _reset(app)),
              ]),
            ],
          );
        },
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.app,
    required this.theme,
    required this.inUse,
    required this.s,
    required this.onTap,
  });
  final AppController app;
  final DashTheme theme;
  final bool inUse;
  final double s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => HuCard(
        s: s,
        onTap: onTap,
        border: inUse ? Hu.accent : Hu.line,
        padding: EdgeInsets.all(12 * s),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 3,
              child: LayoutBuilder(builder: (context, box) {
                // The real dash, drawn small on the design's 16:9 grid.
                final ps = math.min(box.maxWidth / 1280, box.maxHeight / 720);
                return Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8 * s),
                    child: SizedBox(
                      width: 1280 * ps,
                      height: 720 * ps,
                      child: IgnorePointer(
                        child: MediaQuery.removePadding(
                          context: context,
                          removeTop: true,
                          removeBottom: true,
                          removeLeft: true,
                          removeRight: true,
                          child: buildDash(app, theme, ps),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
            SizedBox(width: 16 * s),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(theme.title.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: huText(s, 24, weight: FontWeight.w700, spacing: 0.04)),
                  SizedBox(height: 6 * s),
                  Expanded(
                    child: Text(theme.blurb,
                        overflow: TextOverflow.fade, style: huText(s, 16, color: Hu.dim, height: 1.3)),
                  ),
                  Text(inUse ? 'IN USE' : 'TAP TO USE',
                      style: huText(s, 16, color: inUse ? Hu.accent : Hu.dim, weight: FontWeight.w500, spacing: 0.06)),
                ],
              ),
            ),
          ],
        ),
      );
}
