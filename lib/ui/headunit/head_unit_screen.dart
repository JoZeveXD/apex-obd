/// Full-screen landscape dash for Android head units (and tablets), built
/// from the "OBD Dash · head unit mockup" design. Everything is laid out on
/// the mockup's 1280 × 720 grid and scaled to the actual screen.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../obd/limits.dart';
import '../../obd/transport/transport.dart';
import '../app_scope.dart';
import '../home_shell.dart';
import 'gt3_dash.dart';
import 'premium_mfd.dart';
import 'hu_model.dart';
import 'hu_settings.dart';

class HeadUnitScreen extends StatefulWidget {
  const HeadUnitScreen({super.key});
  @override
  State<HeadUnitScreen> createState() => _HeadUnitScreenState();
}

class _HeadUnitScreenState extends State<HeadUnitScreen> {
  AppController? _app;
  Timer? _tick;
  late final PageController _pages;
  int _page = 0;
  int _ticks = 0;

  static const _hero = ['rpm', 'speed', 'coolant', 'oil_temp'];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_app != null) return;
    final app = AppScope.of(context);
    _app = app;
    _page = app.settings.dashPage.clamp(0, 2);
    _pages = PageController(initialPage: _page);
    _enterFullScreen();
    _pageShown(app);
    // Staleness has to be re-evaluated even when no new data arrives; the
    // GT3 page also runs a lap clock and flashing shift lights.
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _ticks++;
      if (mounted && (_page > 0 || _ticks % 5 == 0)) setState(() {});
    });
    // A head unit boots with the ignition: reconnect to the last adapter.
    final last = app.settings.lastAdapter;
    if (app.state == LinkState.idle && last != null && last.kind != TransportKind.demo) {
      app.connect(last);
    }
  }

  /// Which metrics the page in front needs polled.
  List<String> _keys(AppController app) => switch (_page) {
        1 => gt3Keys(app.settings.gt3Slots),
        2 => premiumKeys,
        _ => [..._hero, ...app.settings.headUnitTiles],
      };

  void _pageShown(AppController app) {
    app.screenKeys = _keys(app);
    if (_page == 1 && gt3NeedsGps(app.settings.gt3Slots)) app.ensureGps();
    if (_page == 2) app.ensureGps(); // lateral G comes from the GPS heading
  }

  void _enterFullScreen() {
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _pages.dispose();
    _app?.screenKeys = null;
    SystemChrome.setPreferredOrientations([]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _openApp() async {
    final app = _app!;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    app.screenKeys = null;
    await nav.push(MaterialPageRoute<void>(builder: (_) => const HomeShell()));
    if (!mounted) return;
    _pageShown(app);
    _enterFullScreen();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      backgroundColor: _page == 0 ? Hu.bg : Colors.black,
      body: ListenableBuilder(
        listenable: Listenable.merge([app, app.live, app.settings, app.recorder]),
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final s = math.min(box.maxWidth / 1280, box.maxHeight / 720);
          // Tiles or slots may have changed in settings.
          if (app.screenKeys != null) app.screenKeys = _keys(app);
          return PageView(
            controller: _pages,
            onPageChanged: (i) {
              setState(() => _page = i);
              app.settings.setDashPage(i);
              _pageShown(app);
            },
            children: [
              ColoredBox(
                color: Hu.bg,
                child: _Dash(
                  app: app,
                  s: s,
                  onSettings: () => showHeadUnitSettings(context, s),
                  onApp: _openApp,
                ),
              ),
              ColoredBox(
                color: Colors.black,
                child: SafeArea(
                  child: Gt3Dash(
                    app: app,
                    s: s,
                    onSet: () => showGt3Display(
                      context,
                      app,
                      s,
                      onAdapter: () {
                        Navigator.pop(context);
                        showHeadUnitSettings(context, s);
                      },
                      onApp: () {
                        Navigator.pop(context);
                        _openApp();
                      },
                    ).then((_) => _pageShown(app)),
                  ),
                ),
              ),
              PremiumMfd(
                app: app,
                s: s,
                onTab: (i) => setState(() => app.premiumTab = i),
                onMenu: () => showPremiumMenu(
                  context,
                  app,
                  s,
                  onSettings: () => showHeadUnitSettings(context, s),
                  onApp: _openApp,
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _Dash extends StatelessWidget {
  const _Dash({required this.app, required this.s, required this.onSettings, required this.onApp});
  final AppController app;
  final double s;
  final VoidCallback onSettings;
  final VoidCallback onApp;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final rpm = buildTile(app, 'rpm', now);
    final speed = buildTile(app, 'speed', now);
    final side = [buildTile(app, 'coolant', now), buildTile(app, 'oil_temp', now)];
    final tiles = [for (final k in app.settings.headUnitTiles) buildTile(app, k, now)];
    final banner = buildBanner(app, [rpm, ...side, ...tiles]);
    final n = tiles.length;
    final cols = math.max(1, math.min(n, 6));
    final rows = math.max(1, (n / 6).ceil());
    final gap = 12 * s;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.all(16 * s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 44 * s, child: _TopBar(app: app, s: s, onSettings: onSettings, onApp: onApp)),
            if (banner != null) ...[
              SizedBox(height: gap),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 16 * s, vertical: 8 * s),
                decoration: BoxDecoration(color: banner.background, borderRadius: BorderRadius.circular(8 * s)),
                child: Text(banner.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: Hu.label, fontSize: 22 * s, fontWeight: FontWeight.w700, color: banner.foreground)),
              ),
            ],
            SizedBox(height: gap),
            Expanded(
              flex: 13,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 5, child: _RpmCard(vm: rpm, s: s)),
                  SizedBox(width: gap),
                  Expanded(flex: 4, child: _SpeedCard(vm: speed, s: s)),
                  SizedBox(width: gap),
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _Tile(vm: side[0], s: s, valueSize: 52, messageSize: 30)),
                        SizedBox(height: gap),
                        Expanded(child: _Tile(vm: side[1], s: s, valueSize: 52, messageSize: 30)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (n > 0) ...[
              SizedBox(height: gap),
              Expanded(
                flex: 7 * rows,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var r = 0; r < rows; r++) ...[
                      if (r > 0) SizedBox(height: gap),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var c = 0; c < cols; c++) ...[
                              if (c > 0) SizedBox(width: gap),
                              Expanded(
                                child: r * cols + c < n
                                    ? _Tile(vm: tiles[r * cols + c], s: s, valueSize: 38, messageSize: 22)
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
            ],
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.app, required this.s, required this.onSettings, required this.onApp});
  final AppController app;
  final double s;
  final VoidCallback onSettings;
  final VoidCallback onApp;

  @override
  Widget build(BuildContext context) {
    final session = app.session;
    final (Color dot, String label) = switch (app.state) {
      LinkState.connected => (Hu.accent, '${app.spec?.label ?? 'Adapter'} · ${session?.protocolName ?? ''}'),
      LinkState.connecting => (Hu.warn, 'Connecting to ${app.spec?.label ?? 'adapter'}…'),
      LinkState.reconnecting => (Hu.danger, 'Link lost · reconnecting (#${app.reconnectAttempt})'),
      LinkState.failed => (Hu.danger, app.message ?? 'Not connected'),
      LinkState.idle => (Hu.dim, 'Not connected · open SETTINGS to pick an adapter'),
    };
    final stats = app.connected && session != null
        ? '${app.live.pidsPerSecond.round()} PID/s · ${session.avgRequestMs.round()} ms · batch ${session.batchSize}'
        : null;
    return Row(
      children: [
        Container(
          width: 12 * s,
          height: 12 * s,
          decoration: BoxDecoration(color: dot, borderRadius: BorderRadius.circular(6 * s)),
        ),
        SizedBox(width: 16 * s),
        Expanded(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: Hu.label, fontSize: 20 * s, color: Hu.text)),
        ),
        if (stats != null) ...[
          SizedBox(width: 16 * s),
          Text(stats, style: TextStyle(fontFamily: Hu.mono, fontSize: 17 * s, color: Hu.dim)),
        ],
        if (app.recorder.recording) ...[
          SizedBox(width: 16 * s),
          DotLabel('REC',
              dotColor: Hu.danger,
              style: TextStyle(
                  fontFamily: Hu.label, fontSize: 18 * s, fontWeight: FontWeight.w700, color: Hu.danger)),
        ],
        SizedBox(width: 16 * s),
        _HuButton(label: 'APP', s: s, onTap: onApp),
        SizedBox(width: 12 * s),
        _HuButton(label: 'SETTINGS', s: s, onTap: onSettings),
      ],
    );
  }
}

class _HuButton extends StatelessWidget {
  const _HuButton({required this.label, required this.s, required this.onTap});
  final String label;
  final double s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8 * s),
          side: const BorderSide(color: Hu.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8 * s),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20 * s, vertical: 10 * s),
            child: Text(label,
                style: TextStyle(
                    fontFamily: Hu.label,
                    fontSize: 18 * s,
                    fontWeight: FontWeight.w500,
                    color: Hu.text)),
          ),
        ),
      );
}

BoxDecoration _cardDecoration(TileVm vm, double s) => BoxDecoration(
      color: Hu.cardColor(vm.health),
      borderRadius: BorderRadius.circular(12 * s),
      border: Border.all(
        color: Hu.borderColor(vm.health),
        width: math.max(1, (vm.health == Health.ok ? 1 : 2) * s),
      ),
    );

class _RpmCard extends StatelessWidget {
  const _RpmCard({required this.vm, required this.s});
  final TileVm vm;
  final double s;

  @override
  Widget build(BuildContext context) {
    final limits = defaultLimits['rpm'];
    final redFrom = (limits?.dangerHigh ?? 6800) / vm.metric.max;
    final arcColor = vm.health == Health.ok ? Hu.accent : Hu.valueColor(vm.health);
    return Container(
      decoration: _cardDecoration(vm, s),
      child: LayoutBuilder(builder: (context, box) {
        final d = math.min(box.maxWidth, box.maxHeight) * 0.94;
        // Text scales with the dial (379 px at the mockup's one-row layout),
        // so a second row of tiles shrinks both instead of overlapping them.
        final k = math.min(s, d / 379);
        return Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: d,
              height: d,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: vm.state == TileState.value ? vm.fraction : 0),
                duration: const Duration(milliseconds: 140),
                builder: (context, f, _) => CustomPaint(
                  painter: _ArcPainter(fraction: f, redFrom: redFrom, color: arcColor, dim: vm.dim),
                ),
              ),
            ),
            Opacity(
              opacity: vm.dim ? 0.4 : 1,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(vm.text,
                      style: TextStyle(
                          fontFamily: Hu.mono,
                          fontWeight: FontWeight.w700,
                          fontSize: (vm.showValue ? 84 : 40) * k,
                          height: 1,
                          color: vm.showValue ? Hu.valueColor(vm.health) : Hu.warn)),
                  SizedBox(height: 6 * k),
                  Text('RPM · rpm', style: TextStyle(fontFamily: Hu.label, fontSize: 22 * k, color: Hu.dim)),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// The mockup's arc: a 240° ring opening at the bottom, track, red zone and
/// value, drawn as in its 320 × 320 SVG (radius 140, stroke 22).
class _ArcPainter extends CustomPainter {
  _ArcPainter({required this.fraction, required this.redFrom, required this.color, required this.dim});
  final double fraction;
  final double redFrom;
  final Color color;
  final bool dim;

  static const _start = 150 * math.pi / 180;
  static const _sweep = 240 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 320;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: 140 * k);
    Paint stroke(Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22 * k
      ..color = c;
    canvas.drawArc(rect, _start, _sweep, false, stroke(Hu.line));
    canvas.drawArc(rect, _start + _sweep * redFrom, _sweep * (1 - redFrom), false,
        stroke(Hu.danger.withValues(alpha: 0.55)));
    if (fraction > 0) {
      canvas.drawArc(rect, _start, _sweep * fraction, false,
          stroke(dim ? color.withValues(alpha: 0.4) : color));
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.fraction != fraction || old.color != color || old.dim != dim || old.redFrom != redFrom;
}

class _SpeedCard extends StatelessWidget {
  const _SpeedCard({required this.vm, required this.s});
  final TileVm vm;
  final double s;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Hu.card,
          borderRadius: BorderRadius.circular(12 * s),
          border: Border.all(color: Hu.line, width: math.max(1, s)),
        ),
        alignment: Alignment.center,
        child: Opacity(
          opacity: vm.dim ? 0.4 : 1,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: EdgeInsets.all(8 * s),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(vm.text,
                      style: TextStyle(
                          fontFamily: Hu.mono,
                          fontWeight: FontWeight.w700,
                          fontSize: (vm.showValue ? 150 : 48) * s,
                          height: 1,
                          color: vm.showValue ? Hu.text : Hu.warn)),
                  SizedBox(height: 8 * s),
                  Text('SPEED · ${vm.unit}',
                      style: TextStyle(fontFamily: Hu.label, fontSize: 22 * s, color: Hu.dim)),
                ],
              ),
            ),
          ),
        ),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.vm, required this.s, required this.valueSize, required this.messageSize});
  final TileVm vm;
  final double s;
  final double valueSize;
  final double messageSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(14 * s),
      decoration: _cardDecoration(vm, s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(vm.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: Hu.label, fontSize: 16 * s, fontWeight: FontWeight.w500, color: Hu.dim)),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: vm.showValue
                  ? Opacity(
                      opacity: vm.dim ? 0.4 : 1,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(vm.text,
                              style: TextStyle(
                                  fontFamily: Hu.mono,
                                  fontWeight: FontWeight.w700,
                                  fontSize: valueSize * s,
                                  color: Hu.valueColor(vm.health))),
                          SizedBox(width: 6 * s),
                          Text(vm.unit, style: TextStyle(fontFamily: Hu.label, fontSize: 18 * s, color: Hu.dim)),
                        ],
                      ),
                    )
                  : Text(vm.text,
                      style: TextStyle(
                          fontFamily: Hu.label,
                          fontSize: messageSize * s,
                          fontWeight: FontWeight.w700,
                          color: Hu.warn)),
            ),
          ),
          Container(
            height: 6 * s,
            decoration: BoxDecoration(color: Hu.line, borderRadius: BorderRadius.circular(3 * s)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: vm.state == TileState.value ? vm.fraction : 0,
              child: Container(
                decoration: BoxDecoration(
                  color: Hu.barColor(vm.health).withValues(alpha: vm.dim ? 0.4 : 1),
                  borderRadius: BorderRadius.circular(3 * s),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
