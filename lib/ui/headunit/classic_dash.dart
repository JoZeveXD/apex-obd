/// The classic dash, from the "OBD Dash · head unit mockup" design: an arc
/// gauge, a big number, two side tiles and up to 12 bottom tiles. Laid out
/// on the mockup's 1280 × 720 grid and scaled by [s]. Long-press any gauge
/// to choose what it shows.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/settings.dart';
import '../../obd/limits.dart';
import '../../obd/metrics.dart';
import '../gauge_picker.dart';
import '../kit.dart' show CarScreen, LinkStatus;
import 'hu_model.dart';

/// Changeable gauges above the bottom row, with what they show by default.
const classicSlots = {
  'classic.arc': ('ARC GAUGE', 'rpm'),
  'classic.big': ('BIG NUMBER', 'speed'),
  'classic.side0': ('RIGHT TILE · TOP', 'coolant'),
  'classic.side1': ('RIGHT TILE · BOTTOM', 'oil_temp'),
};

String _key(Settings st, String slot) {
  final k = st.gauge(slot, classicSlots[slot]!.$2);
  return Metrics.byKey.containsKey(k) ? k : classicSlots[slot]!.$2;
}

/// Metrics the classic dash polls.
List<String> classicKeys(Settings st) => [
      for (final slot in classicSlots.keys) _key(st, slot),
      ...st.headUnitTiles,
    ];

class ClassicDash extends StatelessWidget {
  const ClassicDash({super.key, required this.app, required this.s, this.onMenu, this.onThemes});
  final AppController app;
  final double s;
  final VoidCallback? onMenu;
  final VoidCallback? onThemes;

  void _pickSlot(BuildContext context, String slot) {
    final st = app.settings;
    pickGauge(
      context,
      app,
      title: classicSlots[slot]!.$1,
      current: _key(st, slot),
      onPick: (k) => st.setGauge(slot, k),
      onReset: () => st.setGauge(slot, null),
    );
  }

  void _pickTile(BuildContext context, int i) {
    final st = app.settings;
    void set(List<String> Function(List<String>) f) => st.setHeadUnitTiles(f(List.of(st.headUnitTiles)));
    pickGauge(
      context,
      app,
      title: 'BOTTOM TILE ${i + 1}',
      current: st.headUnitTiles[i],
      onPick: (k) => set((l) => l..[i] = k),
      onRemove: () => set((l) => l..removeAt(i)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final st = app.settings;
    final arc = buildTile(app, _key(st, 'classic.arc'), now);
    final big = buildTile(app, _key(st, 'classic.big'), now);
    final side = [buildTile(app, _key(st, 'classic.side0'), now), buildTile(app, _key(st, 'classic.side1'), now)];
    final tiles = [for (final k in st.headUnitTiles) buildTile(app, k, now)];
    final banner = buildBanner(app, [arc, big, ...side, ...tiles]);
    final n = tiles.length;
    final cols = math.max(1, math.min(n, 6));
    final rows = math.max(1, (n / 6).ceil());
    final gap = 12 * s;
    final live = onMenu != null; // previews are not interactive

    Widget press(Widget child, VoidCallback onLongPress) =>
        live ? GestureDetector(onLongPress: onLongPress, child: child) : child;

    return ColoredBox(
      color: Hu.bg,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(16 * s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44 * s,
                child: Row(children: [
                  Expanded(child: LinkStatus(app: app, s: s)),
                  if (!CarScreen.of(context)) ...[
                    SizedBox(width: 16 * s),
                    _TopButton(label: 'THEMES', s: s, onTap: onThemes),
                    SizedBox(width: 12 * s),
                    _TopButton(label: 'MENU', s: s, onTap: onMenu),
                  ],
                ]),
              ),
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
                    Expanded(
                      flex: 5,
                      child: press(_ArcCard(vm: arc, s: s, imperial: st.imperial), () => _pickSlot(context, 'classic.arc')),
                    ),
                    SizedBox(width: gap),
                    Expanded(flex: 4, child: press(_BigCard(vm: big, s: s), () => _pickSlot(context, 'classic.big'))),
                    SizedBox(width: gap),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < 2; i++) ...[
                            if (i > 0) SizedBox(height: gap),
                            Expanded(
                              child: press(_Tile(vm: side[i], s: s, valueSize: 52, messageSize: 30),
                                  () => _pickSlot(context, 'classic.side$i')),
                            ),
                          ],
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
                                      ? press(_Tile(vm: tiles[r * cols + c], s: s, valueSize: 38, messageSize: 22),
                                          () => _pickTile(context, r * cols + c))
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
      ),
    );
  }
}

class _TopButton extends StatelessWidget {
  const _TopButton({required this.label, required this.s, required this.onTap});
  final String label;
  final double s;
  final VoidCallback? onTap;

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
                style: TextStyle(fontFamily: Hu.label, fontSize: 18 * s, fontWeight: FontWeight.w500, color: Hu.text)),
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

/// Where the arc's red zone starts, as a fraction of the scale.
double _redFrom(Metric m, bool imperial) {
  final danger = defaultLimits[m.key]?.dangerHigh;
  if (danger == null) return 1;
  final (lo, hi) = m.displayRange(imperial);
  return ((m.convert(danger, imperial) - lo) / (hi - lo)).clamp(0.0, 1.0);
}

class _ArcCard extends StatelessWidget {
  const _ArcCard({required this.vm, required this.s, required this.imperial});
  final TileVm vm;
  final double s;
  final bool imperial;

  @override
  Widget build(BuildContext context) {
    final arcColor = vm.health == Health.ok ? Hu.accent : Hu.valueColor(vm.health);
    final redFrom = _redFrom(vm.metric, imperial);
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
              // The arc glides between readings (see buildTile).
              child: CustomPaint(
                painter: _ArcPainter(
                    fraction: vm.state == TileState.value ? vm.fraction : 0,
                    redFrom: redFrom,
                    color: arcColor,
                    dim: vm.dim),
              ),
            ),
            SizedBox(
              width: d * 0.66,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Opacity(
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
                      Text('${vm.label} · ${vm.unit}',
                          style: TextStyle(fontFamily: Hu.label, fontSize: 22 * k, color: Hu.dim)),
                    ],
                  ),
                ),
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
    if (redFrom < 1) {
      canvas.drawArc(rect, _start + _sweep * redFrom, _sweep * (1 - redFrom), false,
          stroke(Hu.danger.withValues(alpha: 0.55)));
    }
    if (fraction > 0) {
      canvas.drawArc(rect, _start, _sweep * fraction, false, stroke(dim ? color.withValues(alpha: 0.4) : color));
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.fraction != fraction || old.color != color || old.dim != dim || old.redFrom != redFrom;
}

class _BigCard extends StatelessWidget {
  const _BigCard({required this.vm, required this.s});
  final TileVm vm;
  final double s;

  @override
  Widget build(BuildContext context) => Container(
        decoration: _cardDecoration(vm, s),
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
                          color: vm.showValue ? Hu.valueColor(vm.health) : Hu.warn)),
                  SizedBox(height: 8 * s),
                  Text('${vm.label} · ${vm.unit}',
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
                          fontFamily: Hu.label, fontSize: messageSize * s, fontWeight: FontWeight.w700, color: Hu.warn)),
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
