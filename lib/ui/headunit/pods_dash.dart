/// "Analog pods": six half-circle gauges in a 3 × 2 grid, in the style of an
/// aftermarket gauge display. Each pod has a black tick band with colour
/// zones, a filled sweep for the value, a shaded dome and seven-segment
/// digits, all drawn here (no image assets). Tap a pod for the menu;
/// long-press it to choose what it shows, or long-press its bottom edge for
/// the small readout.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/settings.dart';
import '../../obd/limits.dart';
import '../../obd/live_data.dart';
import '../../obd/metrics.dart';
import '../gauge_picker.dart';
import 'hu_model.dart' show DotLabel, metricAvailable;

abstract final class Pod {
  static const cardTop = Color(0xFF1B2733);
  static const cardBottom = Color(0xFF0B1117);
  static const border = Color(0xFF4A5F72);
  static const band = Color(0xFF030507);
  static const rim = Color(0xFF6F8394);
  static const white = Color(0xFFF2F5F7);
  static const dim = Color(0xFF8D9AA6);
  static const marker = Color(0xFFE9DD8A);
  static const amber = Color(0xFFF2B33D);
  static const orange = Color(0xFFF07A2E);
  static const red = Color(0xFFE8452C);
  static const cyan = Color(0xFF2CC3E6);
  static const green = Color(0xFFA2D98C);
  static const fillLo = Color(0xFF3A86D4);
  static const fillHi = Color(0xFFF0F6FC);

  /// Labels and tick numbers: a heavy sans, as on the hardware displays.
  static const font = 'Roboto';
}

/// Default main gauge and small readout ('' = none) of each pod.
const podDefaults = [
  ('boost', ''),
  ('voltage', ''),
  ('oil_temp', ''),
  ('rpm', 'throttle'),
  ('afr', ''),
  ('coolant', ''),
];

String _main(Settings st, int i) {
  final k = st.gauge('pods.$i', podDefaults[i].$1);
  return Metrics.byKey.containsKey(k) ? k : podDefaults[i].$1;
}

String? _sub(Settings st, int i) {
  final k = st.gauge('pods.$i.sub', podDefaults[i].$2);
  return Metrics.byKey.containsKey(k) ? k : null;
}

/// Metrics the pods dash polls. RPM and speed are always read, for the gear
/// estimate and trip figures.
List<String> podsKeys(Settings st) => {
  'rpm',
  'speed',
  for (var i = 0; i < 6; i++) ...[_main(st, i), ?_sub(st, i)],
}.toList();

// ------------------------------------------------------------- scales --

class PodZone {
  const PodZone(this.from, this.to, this.color, [this.toColor]);
  final double from;
  final double to;
  final Color color;

  /// When set, the zone fades from [color] to this.
  final Color? toColor;

  Color colorAt(double v) {
    final c2 = toColor;
    if (c2 == null || to == from) return color;
    return Color.lerp(color, c2, ((v - from) / (to - from)).clamp(0.0, 1.0))!;
  }
}

/// How one pod draws a metric, in the units it shows.
class PodScale {
  const PodScale({
    required this.min,
    required this.max,
    required this.tick,
    required this.labelEvery,
    required this.unit,
    required this.decimals,
    this.zones = const [],
    this.divisor = 1,
    this.marker,
  });

  final double min;
  final double max;

  /// Distance between ticks, and how many ticks between numbers.
  final double tick;
  final int labelEvery;

  /// Unit line above the value ('' for none).
  final String unit;
  final int decimals;
  final List<PodZone> zones;

  /// Shown value = converted value / divisor (1000 for RPM ×1000).
  final double divisor;

  /// Where the pale marker sits on the band (0 on a scale that crosses it,
  /// otherwise the start).
  final double? marker;

  double fraction(double shown) => ((shown - min) / (max - min)).clamp(0.0, 1.0);

  PodZone? zoneAt(double shown) {
    for (final z in zones) {
      if (shown >= z.from && shown <= z.to) return z;
    }
    return null;
  }
}

/// Warning thresholds per metric (metric units). Oil temperature follows the
/// hardware display; the rest are the app's usual limits.
Limits? podLimits(String key) => switch (key) {
  'oil_temp' => const Limits(warnHigh: 120, dangerHigh: 135),
  _ => defaultLimits[key],
};

/// Zones from warning limits, converted to the units shown.
List<PodZone> _zonesFrom(Limits? l, double Function(double) conv, double min, double max) {
  if (l == null) return const [];
  return [
    if (l.dangerLow != null) PodZone(min, conv(l.dangerLow!), Pod.red, Pod.orange),
    if (l.warnLow != null) PodZone(l.dangerLow == null ? min : conv(l.dangerLow!), conv(l.warnLow!), Pod.amber),
    if (l.warnHigh != null) PodZone(conv(l.warnHigh!), l.dangerHigh == null ? max : conv(l.dangerHigh!), Pod.amber),
    if (l.dangerHigh != null) PodZone(conv(l.dangerHigh!), max, Pod.orange, Pod.red),
  ];
}

/// A tidy step for about [n] numbers across [range].
double _niceStep(double range, int n) {
  final raw = range / n;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (m * mag >= raw) return m * mag;
  }
  return 10 * mag;
}

PodScale podScale(String key, bool imperial, int shiftRpm) {
  final m = Metrics.byKey[key]!;
  double conv(double v) => m.convert(v, imperial);
  final unit = m.displayUnit(imperial);
  switch (key) {
    case 'boost':
      return imperial
          ? const PodScale(
              min: -30,
              max: 30,
              tick: 5,
              labelEvery: 3,
              unit: 'PSI',
              decimals: 0,
              marker: 0,
              zones: [PodZone(15, 22, Pod.amber), PodZone(22, 30, Pod.orange, Pod.red)],
            )
          : const PodScale(
              min: -1,
              max: 2,
              tick: 0.25,
              labelEvery: 2,
              unit: 'BAR',
              decimals: 2,
              divisor: 100,
              marker: 0,
              zones: [PodZone(1, 1.5, Pod.amber), PodZone(1.5, 2, Pod.orange, Pod.red)],
            );
    case 'rpm':
      final top = shiftRpm > 8400 ? 10.0 : 9.0;
      return PodScale(
        min: 0,
        max: top,
        tick: 0.5,
        labelEvery: 2,
        unit: 'x1000',
        decimals: 1,
        divisor: 1000,
        zones: [
          PodZone((shiftRpm - 600) / 1000, shiftRpm / 1000, Pod.amber),
          PodZone(shiftRpm / 1000, top, Pod.orange, Pod.red),
        ],
      );
    case 'afr':
      return const PodScale(
        min: 8,
        max: 16,
        tick: 1,
        labelEvery: 2,
        unit: '',
        decimals: 1,
        zones: [
          PodZone(8, 10.5, Pod.cyan),
          PodZone(10.5, 12, Pod.amber),
          PodZone(12, 13.8, Pod.green),
          PodZone(13.8, 16, Pod.orange, Pod.red),
        ],
      );
    case 'voltage':
      return PodScale(
        min: 8,
        max: 16,
        tick: 1,
        labelEvery: 2,
        unit: 'V',
        decimals: 1,
        zones: _zonesFrom(podLimits(key), conv, 8, 16),
      );
    case 'coolant' || 'oil_temp':
      final (lo, hi, tick) = imperial ? (0.0, 300.0, 20.0) : (0.0, 150.0, 10.0);
      return PodScale(
        min: lo,
        max: hi,
        tick: tick,
        labelEvery: 3,
        unit: unit,
        decimals: 0,
        zones: _zonesFrom(podLimits(key), conv, lo, hi),
      );
  }
  // Anything else: the metric's own range, rounded to tidy numbers.
  final (rawLo, rawHi) = m.displayRange(imperial);
  final step = _niceStep(rawHi - rawLo, 6);
  final lo = (rawLo / step).floor() * step;
  final hi = (rawHi / step).ceil() * step;
  return PodScale(
    min: lo,
    max: hi,
    tick: step / 2,
    labelEvery: 2,
    unit: unit,
    decimals: m.displayDecimals(imperial),
    zones: _zonesFrom(podLimits(key), conv, lo, hi),
  );
}

/// Caption under the value, as the hardware writes it.
String podLabel(Metric m) => switch (m.key) {
  'coolant' => 'WATER TEMP',
  'oil_temp' => 'OIL TEMP',
  'voltage' => 'BATTERY',
  'throttle' => 'TPS',
  'iat' => 'INTAKE TEMP',
  'fuel_level' => 'FUEL',
  'economy' => 'ECONOMY',
  'fuel_flow' => 'FUEL FLOW',
  _ => m.short.toUpperCase(),
};

// ------------------------------------------------------------- values --

enum PodState { value, waiting, unsupported }

/// What one pod shows right now.
class PodVm {
  const PodVm({
    required this.metric,
    required this.scale,
    required this.label,
    required this.state,
    required this.text,
    required this.fraction,
    required this.dim,
    required this.health,
    required this.fill,
  });

  final Metric metric;
  final PodScale scale;
  final String label;
  final PodState state;
  final String text;
  final double fraction;
  final bool dim;
  final Health health;

  /// Colour of the value sweep: a zone's colour, or null for the normal
  /// blue-to-white sweep.
  final Color? fill;
}

PodVm buildPod(AppController app, String key, DateTime now) {
  final m = Metrics.byKey[key]!;
  final imp = app.settings.imperial;
  final scale = podScale(key, imp, app.settings.shiftRpm);
  final session = app.session;
  final r = app.live[key];
  if (session != null && !metricAvailable(m, session, app.live)) {
    return PodVm(
      metric: m,
      scale: scale,
      label: podLabel(m),
      state: PodState.unsupported,
      text: 'N/A',
      fraction: 0,
      dim: true,
      health: Health.ok,
      fill: null,
    );
  }
  if (r == null) {
    return PodVm(
      metric: m,
      scale: scale,
      label: podLabel(m),
      state: PodState.waiting,
      text: '--',
      fraction: 0,
      dim: true,
      health: Health.ok,
      fill: null,
    );
  }
  final stale = !app.connected || now.difference(r.time) > LiveData.staleAfter;
  final shown = m.convert(r.value, imp) / scale.divisor;
  // The needle and its colour glide between readings; the number is the reading.
  final drawn = m.convert(app.live.shownReading(key, now)!.value, imp) / scale.divisor;
  final zone = scale.zoneAt(drawn);
  return PodVm(
    metric: m,
    scale: scale,
    label: podLabel(m),
    state: PodState.value,
    text: shown.toStringAsFixed(scale.decimals),
    fraction: scale.fraction(drawn),
    dim: stale,
    health: stale ? Health.ok : (podLimits(key)?.of(r.value) ?? Health.ok),
    fill: zone?.colorAt(drawn),
  );
}

// --------------------------------------------------------------- dash --

class PodsDash extends StatelessWidget {
  const PodsDash({super.key, required this.app, required this.s, this.onMenu});
  final AppController app;
  final double s;

  /// Null in theme previews: nothing reacts to touch.
  final VoidCallback? onMenu;

  void _pickMain(BuildContext context, int i) {
    final st = app.settings;
    final key = _main(st, i);
    pickGauge(
      context,
      app,
      title: 'Pod ${i + 1} · ${podLabel(Metrics.byKey[key]!)}',
      current: key,
      onPick: (k) => st.setGauge('pods.$i', k),
      onReset: () => st.setGauge('pods.$i', null),
    );
  }

  void _pickSub(BuildContext context, int i) {
    final st = app.settings;
    final sub = _sub(st, i);
    pickGauge(
      context,
      app,
      title: 'Pod ${i + 1} · small readout${sub == null ? ' (none)' : ''}',
      current: sub ?? '',
      onPick: (k) => st.setGauge('pods.$i.sub', k),
      onReset: () => st.setGauge('pods.$i.sub', null),
      onRemove: sub == null ? null : () => st.setGauge('pods.$i.sub', ''),
      removeLabel: 'NO READOUT',
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final st = app.settings;
    final gap = 10 * s;
    final interactive = onMenu != null;

    Widget pod(int i) {
      final main = buildPod(app, _main(st, i), now);
      final subKey = _sub(st, i);
      final sub = subKey == null ? null : buildPod(app, subKey, now);
      final face = RepaintBoundary(
        child: CustomPaint(
          painter: PodPainter(vm: main, sub: sub, imperial: st.imperial),
          child: const SizedBox.expand(),
        ),
      );
      if (!interactive) return face;
      return Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onMenu,
            onLongPress: () => _pickMain(context, i),
            child: face,
          ),
          // The bottom edge holds the small readout: long-press it to change it.
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: 0.24,
              widthFactor: 1,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onMenu,
                onLongPress: () => _pickSub(context, i),
              ),
            ),
          ),
        ],
      );
    }

    final status = switch (app.state) {
      _ when app.recorder.recording => ('REC', Pod.red),
      LinkState.connected => null,
      LinkState.connecting || LinkState.reconnecting => ('CONNECTING', Pod.amber),
      _ => (interactive ? 'NO LINK · TAP A GAUGE FOR THE MENU' : 'NO LINK', Pod.dim),
    };

    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.all(gap),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var row = 0; row < 2; row++) ...[
                    if (row > 0) SizedBox(height: gap),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var col = 0; col < 3; col++) ...[
                            if (col > 0) SizedBox(width: gap),
                            Expanded(child: pod(row * 3 + col)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (status != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 12 * s, vertical: 3 * s),
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(6 * s),
                        border: Border.all(color: status.$2.withValues(alpha: 0.6)),
                      ),
                      child: DotLabel(
                        status.$1,
                        dotColor: status.$2,
                        style: TextStyle(
                          fontFamily: Pod.font,
                          fontSize: 14 * s,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.08 * 14 * s,
                          color: status.$2,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ painting --

/// One pod, laid out from its card size. Radii are in units of R, the
/// outer radius of the tick band.
class PodPainter extends CustomPainter {
  PodPainter({required this.vm, required this.sub, required this.imperial});
  final PodVm vm;
  final PodVm? sub;
  final bool imperial;

  static double _angle(double f) => math.pi + f * math.pi;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = math.min(w / 2.55, h / 2.12);
    final c = Offset(w / 2, (h - 2.01 * r) / 2 + 1.27 * r);
    final sc = vm.scale;

    // Card.
    final card = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(0.09 * r));
    canvas.drawRRect(
      card,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Pod.cardTop, Pod.cardBottom],
        ).createShader(Offset.zero & size),
    );
    final alert = switch (vm.health) {
      Health.danger => Pod.red,
      Health.warn => Pod.amber,
      Health.ok => null,
    };
    canvas.drawRRect(
      card.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = alert == null ? 1.8 : math.max(2.5, 0.02 * r)
        ..color = alert ?? Pod.border,
    );

    // Dome: the shaded bowl inside the band.
    final dome = Rect.fromCircle(center: c, radius: 0.84 * r);
    canvas.drawArc(
      dome,
      math.pi,
      math.pi,
      true,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, 0.45),
          radius: 1.1,
          colors: const [Color(0xFF04070A), Color(0xFF0A1016), Color(0xFF1B2935), Color(0xFF26353F)],
          stops: const [0, 0.5, 0.85, 1],
        ).createShader(dome),
    );

    // Band, its silver rim and the colour zones.
    Paint stroke(double width, Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    final bandRect = Rect.fromCircle(center: c, radius: 0.92 * r);
    canvas.drawArc(bandRect, math.pi, math.pi, false, stroke(0.16 * r, Pod.band));
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: 1.0 * r),
      math.pi,
      math.pi,
      false,
      stroke(math.max(1, 0.012 * r), Pod.rim),
    );
    for (final z in sc.zones) {
      final a0 = _angle(sc.fraction(z.from)), a1 = _angle(sc.fraction(z.to));
      if (a1 <= a0) continue;
      final p = stroke(0.13 * r, z.color);
      if (z.toColor != null) {
        p.shader = SweepGradient(
          center: Alignment.center,
          startAngle: a0,
          endAngle: a1,
          colors: [z.color, z.toColor!],
        ).createShader(bandRect);
      }
      canvas.drawArc(bandRect, a0, a1 - a0, false, p);
    }
    final mk = sc.marker ?? sc.min;
    final mf = sc.fraction(mk);
    final mw = 0.035 * math.pi;
    canvas.drawArc(bandRect, _angle(mf) - (mf > 0 ? mw / 2 : 0), mw, false, stroke(0.13 * r, Pod.marker));

    // Value sweep, inside the band.
    if (vm.state == PodState.value && vm.fraction > 0.002) {
      final a1 = _angle(vm.fraction);
      final fillRect = Rect.fromCircle(center: c, radius: 0.7175 * r);
      final p = stroke(0.235 * r, Pod.fillHi);
      final f = vm.fill;
      final lo = f == null ? Pod.fillLo : Color.lerp(f, Colors.black, 0.15)!;
      final hi = f ?? Pod.fillHi;
      p.shader = SweepGradient(
        center: Alignment.center,
        startAngle: math.pi,
        endAngle: math.max(a1, math.pi + 0.01),
        colors: [lo, hi],
      ).createShader(fillRect);
      canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: vm.dim ? 0.45 : 1));
      canvas.drawArc(fillRect, math.pi, a1 - math.pi, false, p);
      canvas.restore();
    }

    // Ticks and their numbers.
    final n = ((sc.max - sc.min) / sc.tick).round();
    for (var i = 0; i <= n; i++) {
      final f = i / n;
      final a = _angle(f);
      final dir = Offset(math.cos(a), math.sin(a));
      final end = i == 0 || i == n;
      final major = i % sc.labelEvery == 0;
      final (r1, r2, tw) = end
          ? (1.0 * r, 0.845 * r, 0.045 * r)
          : major
          ? (0.985 * r, 0.865 * r, 0.036 * r)
          : (0.975 * r, 0.885 * r, 0.026 * r);
      canvas.drawLine(c + dir * r1, c + dir * r2, stroke(tw, Pod.white)..strokeCap = StrokeCap.butt);
      if (!major && !end) continue;
      final value = sc.min + sc.tick * i;
      final text = _tickText(value);
      final at = end ? c + Offset((f == 0 ? -1.03 : 1.03) * r, 0.15 * r) : c + dir * (1.16 * r);
      _text(canvas, text, at, 0.15 * r, weight: FontWeight.w800);
    }

    // Unit, value, caption.
    final hasSub = sub != null;
    final unitLine = hasSub && vm.metric.key != 'rpm' ? '${vm.label} ${sc.unit}'.trim() : sc.unit;
    if (unitLine.isNotEmpty) {
      // Kept inside the value sweep's inner edge.
      _text(canvas, unitLine, c + Offset(0, -0.17 * r), 0.17 * r, weight: FontWeight.w800, maxWidth: 1.08 * r);
    }
    final valueAt = c + Offset(0, 0.235 * r);
    _value(canvas, vm, valueAt, 0.30 * r, align: 0);
    if (!hasSub) {
      _text(
        canvas,
        vm.label,
        c + Offset(0, 0.58 * r),
        0.155 * r,
        weight: FontWeight.w900,
        spacing: 0.01 * r,
        maxWidth: 1.9 * r,
      );
    } else {
      final sb = sub!;
      _text(
        canvas,
        sb.label,
        c + Offset(-1.12 * r, 0.40 * r),
        0.15 * r,
        weight: FontWeight.w900,
        spacing: 0.01 * r,
        align: -1,
        maxWidth: 0.9 * r,
      );
      final unit = sb.state == PodState.value || sb.state == PodState.waiting ? sb.scale.unit : '';
      final unitW = unit.isEmpty ? 0.0 : _measure(unit == 'x1000' ? '' : unit, 0.15 * r, FontWeight.w800) + 0.05 * r;
      final right = c + Offset(1.12 * r, 0.58 * r);
      if (unit.isNotEmpty && unit != 'x1000') {
        _text(canvas, unit, right + Offset(0, 0.02 * r), 0.15 * r, weight: FontWeight.w800, align: 1);
      }
      _value(canvas, sb, right - Offset(unitW, 0), 0.2 * r, align: 1);
    }
  }

  String _tickText(double v) {
    final rounded = (v * 100).round() / 100;
    if (rounded == rounded.roundToDouble()) return rounded.round().toString();
    return rounded.toStringAsFixed((rounded * 10) == (rounded * 10).roundToDouble() ? 1 : 2);
  }

  /// The value: seven-segment digits, or a word for N/A.
  void _value(Canvas canvas, PodVm v, Offset at, double height, {required int align}) {
    if (v.state == PodState.unsupported) {
      _text(canvas, v.text, at, height * 0.62, weight: FontWeight.w800, color: Pod.dim, align: align);
      return;
    }
    final color = Pod.white.withValues(alpha: v.dim ? 0.45 : 1);
    final width = SevenSegment.measure(v.text, height);
    final left = switch (align) {
      -1 => at.dx,
      1 => at.dx - width,
      _ => at.dx - width / 2,
    };
    SevenSegment.paint(canvas, v.text, Offset(left, at.dy - height / 2), height, color);
  }

  double _measure(String text, double size, FontWeight weight) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: Pod.font, fontSize: size, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return tp.width;
  }

  /// Draws [text] centred on [at] (or starting / ending there for align
  /// -1 / 1), shrunk to [maxWidth] if needed.
  void _text(
    Canvas canvas,
    String text,
    Offset at,
    double size, {
    FontWeight weight = FontWeight.w700,
    Color color = Pod.white,
    double spacing = 0,
    int align = 0,
    double? maxWidth,
  }) {
    var tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: Pod.font,
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: spacing,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    if (maxWidth != null && tp.width > maxWidth) {
      final k = maxWidth / tp.width;
      tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: Pod.font,
            fontSize: size * k,
            fontWeight: weight,
            color: color,
            letterSpacing: spacing * k,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    }
    final dx = switch (align) {
      -1 => at.dx,
      1 => at.dx - tp.width,
      _ => at.dx - tp.width / 2,
    };
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(PodPainter old) =>
      old.vm.text != vm.text ||
      old.vm.fraction != vm.fraction ||
      old.vm.dim != vm.dim ||
      old.vm.health != vm.health ||
      old.vm.metric != vm.metric ||
      old.vm.state != vm.state ||
      old.vm.scale.unit != vm.scale.unit ||
      old.vm.scale.max != vm.scale.max ||
      old.sub?.text != sub?.text ||
      old.sub?.metric != sub?.metric ||
      old.sub?.dim != sub?.dim ||
      old.imperial != imperial;
}

/// Seven-segment digits with bevelled segments, like an LCD readout.
/// Handles 0–9, '-', '.' and spaces.
abstract final class SevenSegment {
  static const _segments = {
    '0': 'abcdef',
    '1': 'bc',
    '2': 'abged',
    '3': 'abgcd',
    '4': 'fgbc',
    '5': 'afgcd',
    '6': 'afgedc',
    '7': 'abc',
    '8': 'abcdefg',
    '9': 'abcdfg',
    '-': 'g',
  };

  static const _t = 0.16; // segment thickness, as a fraction of the height

  /// Width of one character: a '1' and the point are narrow, so "14" and
  /// "-1" read as one number rather than leaving a digit-wide hole.
  static double _width(String ch, double h) => switch (ch) {
    '.' => 0.2 * h,
    '1' => 0.3 * h,
    _ => 0.58 * h,
  };
  static double _gap(double h) => 0.12 * h;

  static double measure(String text, double h) {
    var w = 0.0;
    var first = true;
    for (final ch in text.split('')) {
      if (!first) w += _gap(h);
      first = false;
      w += _width(ch, h);
    }
    return w;
  }

  static void paint(Canvas canvas, String text, Offset topLeft, double h, Color color) {
    final paint = Paint()..color = color;
    var x = topLeft.dx;
    var first = true;
    for (final ch in text.split('')) {
      if (!first) x += _gap(h);
      first = false;
      final cw = _width(ch, h);
      if (ch == '.') {
        final t = _t * h;
        canvas.drawRect(Rect.fromLTWH(x + (cw - t) / 2, topLeft.dy + h - t, t, t), paint);
        x += cw;
        continue;
      }
      final segs = _segments[ch] ?? '';
      for (final s in segs.split('')) {
        if (s.isEmpty) continue;
        canvas.drawPath(_segment(s, Offset(x, topLeft.dy), cw, h), paint);
      }
      x += cw;
    }
  }

  static Path _segment(String s, Offset o, double w, double h) {
    final t = _t * h, g = 0.022 * h;
    final left = o.dx + t / 2, right = o.dx + w - t / 2;
    final top = o.dy + t / 2, mid = o.dy + h / 2, bottom = o.dy + h - t / 2;
    Path horiz(double y) => Path()
      ..moveTo(left + g, y)
      ..lineTo(left + g + t / 2, y - t / 2)
      ..lineTo(right - g - t / 2, y - t / 2)
      ..lineTo(right - g, y)
      ..lineTo(right - g - t / 2, y + t / 2)
      ..lineTo(left + g + t / 2, y + t / 2)
      ..close();
    Path vert(double x, double y0, double y1) => Path()
      ..moveTo(x, y0 + g)
      ..lineTo(x + t / 2, y0 + g + t / 2)
      ..lineTo(x + t / 2, y1 - g - t / 2)
      ..lineTo(x, y1 - g)
      ..lineTo(x - t / 2, y1 - g - t / 2)
      ..lineTo(x - t / 2, y0 + g + t / 2)
      ..close();
    return switch (s) {
      'a' => horiz(top),
      'g' => horiz(mid),
      'd' => horiz(bottom),
      'f' => vert(left, top, mid),
      'b' => vert(right, top, mid),
      'e' => vert(left, mid, bottom),
      _ => vert(right, mid, bottom), // c
    };
  }
}
