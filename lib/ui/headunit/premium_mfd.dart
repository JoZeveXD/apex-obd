/// "OBD Dash · premium MFD": ENGINE dials with peak hold, DRIVING (G-force,
/// gear, inputs) and HISTORY traces. Laid out on the design's 1280 × 720 grid
/// and scaled by [s].
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../obd/limits.dart';
import '../../obd/live_data.dart';
import '../../obd/metrics.dart';
import 'hu_model.dart' show DotLabel, metricAvailable;

abstract final class Pm {
  static const accent = Color(0xFFFF6A2B);
  static const warn = Color(0xFFFFC23D);
  static const danger = Color(0xFFFF3B3B);
  static const text = Color(0xFFE6E8EA);
  static const dim = Color(0xFF868C92);
  static const faint = Color(0xFF5E646A);
  static const line = Color(0xFF1C2023);
  static const tickOn = Color(0xFF9AA0A6);
  static const tickOff = Color(0xFF3A3F44);
  static const tickRed = Color(0xFF7A2E22);
  static const label = 'DashLabel';
  static const thin = 'DashThin';

  static Color? healthColor(Health h) => switch (h) {
        Health.ok => null,
        Health.warn => warn,
        Health.danger => danger,
      };
}

/// One gauge of this design: its scale and its own thresholds (metric units).
class _Gauge {
  const _Gauge(this.key, this.label, this.min, this.max, this.limits);
  final String key;
  final String label;
  final double min;
  final double max;
  final Limits limits;
}

const _dials = [
  _Gauge('boost', 'BOOST', -100, 150, Limits(warnHigh: 120, dangerHigh: 135)), // kPa above baro
  _Gauge('oil_temp', 'OIL', 40, 150, Limits(warnHigh: 125, dangerHigh: 135)),
  _Gauge('coolant', 'COOLANT', 40, 130, Limits(warnHigh: 105, dangerHigh: 112)),
];

// The design's third readout is transmission temperature, which is not a
// standard OBD PID (it needs a make-specific one). Fuel level stands in.
const _readouts = [
  _Gauge('iat', 'INTAKE', 0, 80, Limits(warnHigh: 55, dangerHigh: 65)),
  _Gauge('fuel_level', 'FUEL', 0, 100, Limits(warnLow: 15, dangerLow: 7)),
  _Gauge('voltage', 'BATTERY', 10, 16, Limits(warnHigh: 15, dangerHigh: 15.6, warnLow: 12, dangerLow: 11.5)),
];

const premiumKeys = [
  'boost', 'map', 'baro', 'oil_temp', 'coolant', 'iat', 'fuel_level', 'voltage',
  'rpm', 'speed', 'throttle', 'load',
];

/// What one gauge shows right now.
class _Value {
  const _Value(this.text, this.unit, this.fraction, this.health, this.dim, this.peak);
  final String text;
  final String unit;
  final double fraction;
  final Health health;
  final bool dim;
  final String? peak;
}

_Value _value(AppController app, _Gauge g, DateTime now) {
  final m = Metrics.byKey[g.key]!;
  final imp = app.settings.imperial;
  final r = app.live[g.key];
  final s = app.session;
  if (s != null && !metricAvailable(m, s, app.live)) {
    return const _Value('N/A', '', 0, Health.ok, true, null);
  }
  String fmt(double v) {
    if (g.key == 'boost') return imp ? (v * 0.145038).toStringAsFixed(1) : (v / 100).toStringAsFixed(2);
    if (g.key == 'voltage') return v.toStringAsFixed(1);
    return m.convert(v, imp).round().toString();
  }

  final unit = g.key == 'boost' ? (imp ? 'psi' : 'bar') : m.displayUnit(imp);
  final peak = app.peaks[g.key];
  if (r == null) return _Value('--', unit, 0, Health.ok, true, peak == null ? null : fmt(peak));
  final stale = !app.connected || now.difference(r.time) > LiveData.staleAfter;
  final f = ((r.value - g.min) / (g.max - g.min)).clamp(0.0, 1.0);
  return _Value(fmt(r.value), unit, f, stale ? Health.ok : g.limits.of(r.value), stale,
      peak == null ? null : fmt(peak));
}

class PremiumMfd extends StatelessWidget {
  const PremiumMfd({
    super.key,
    required this.app,
    required this.s,
    required this.onTab,
    required this.onMenu,
  });
  final AppController app;
  final double s;
  final ValueChanged<int> onTab;
  final VoidCallback onMenu;

  TextStyle _t(double size,
          {Color color = Pm.text, FontWeight w = FontWeight.w400, double spacing = 0, String family = Pm.label}) =>
      TextStyle(fontFamily: family, fontSize: size * s, color: color, fontWeight: w, letterSpacing: spacing * size * s);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final tab = app.premiumTab.clamp(0, 2);
    final link = switch (app.state) {
      LinkState.connected => ('${app.live.pidsPerSecond.round()} PID/s', Pm.dim),
      LinkState.connecting || LinkState.reconnecting => ('CONNECTING', Pm.warn),
      _ => ('NO LINK', Pm.danger),
    };
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -1),
          radius: 1.3,
          colors: [Color(0xFF14171A), Color(0xFF08090A), Color(0xFF050607)],
          stops: [0, 0.6, 1],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(36 * s, 22 * s, 36 * s, 26 * s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 40 * s,
                child: Row(children: [
                  for (final (i, label) in [(0, 'ENGINE'), (1, 'DRIVING'), (2, 'HISTORY')]) ...[
                    if (i > 0) SizedBox(width: 36 * s),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTab(i),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: _t(20, color: tab == i ? Pm.text : Pm.faint, spacing: 0.22)),
                          SizedBox(height: 6 * s),
                          Container(width: 28 * s, height: 2 * s, color: tab == i ? Pm.accent : Colors.transparent),
                        ],
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (app.recorder.recording) ...[
                    DotLabel('REC', dotColor: Pm.danger, style: _t(16, color: Pm.danger, w: FontWeight.w500, spacing: 0.18)),
                    SizedBox(width: 36 * s),
                  ],
                  Text(link.$1, style: _t(17, color: link.$2, w: FontWeight.w300, spacing: 0.08)),
                  SizedBox(width: 36 * s),
                  Text('${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
                      style: _t(22, w: FontWeight.w300, spacing: 0.04, family: Pm.thin)),
                  SizedBox(width: 36 * s),
                  GestureDetector(
                    onTap: app.resetPeaks,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8 * s),
                      child: Text('RESET', style: _t(16, color: Pm.dim, w: FontWeight.w500, spacing: 0.18)),
                    ),
                  ),
                  SizedBox(width: 28 * s),
                  GestureDetector(
                    onTap: onMenu,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8 * s),
                      child: Text('MENU', style: _t(16, color: Pm.dim, w: FontWeight.w500, spacing: 0.18)),
                    ),
                  ),
                ]),
              ),
              SizedBox(height: 18 * s),
              Expanded(
                child: switch (tab) {
                  1 => _driving(now),
                  2 => _history(),
                  _ => _engine(now),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------- ENGINE --

  Widget _engine(DateTime now) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _dials.length; i++) ...[
                  if (i > 0) SizedBox(width: 24 * s),
                  Expanded(child: _dial(_dials[i], _value(app, _dials[i], now))),
                ],
              ],
            ),
          ),
          SizedBox(height: 18 * s),
          Container(
            height: 110 * s,
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Pm.line))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _readouts.length; i++)
                  Expanded(child: _readout(_readouts[i], _value(app, _readouts[i], now), first: i == 0)),
              ],
            ),
          ),
        ],
      );

  Widget _dial(_Gauge g, _Value v) {
    final color = Pm.healthColor(v.health);
    final warnF = (((g.limits.warnHigh ?? g.max) - g.min) / (g.max - g.min)).clamp(0.0, 1.0);
    return LayoutBuilder(builder: (context, box) {
      final d = math.min(box.maxWidth, box.maxHeight);
      final k = d / 200;
      return Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: d,
            height: d,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: v.text == '--' || v.text == 'N/A' ? 0 : v.fraction),
              duration: const Duration(milliseconds: 160),
              builder: (context, f, _) => CustomPaint(
                painter: _DialPainter(fraction: f, warnFrom: warnF, arc: color ?? Pm.accent, dim: v.dim),
              ),
            ),
          ),
          // Text follows the screen scale, as in the design; only the ring
          // follows the dial's size. Shrinks if a narrow screen makes the
          // ring too small for it.
          SizedBox(
            width: 120 * k,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(g.label, style: _t(16, color: Pm.dim, spacing: 0.24)),
                  Opacity(
                    opacity: v.dim ? 0.45 : 1,
                    child: Text(v.text,
                        style: _t(76, color: color ?? Pm.text, w: FontWeight.w200, family: Pm.thin)
                            .copyWith(height: 1.05)),
                  ),
                  Text(v.unit, style: _t(17, color: Pm.dim, w: FontWeight.w300)),
                  SizedBox(height: 8 * s),
                  Text('MAX ${v.peak ?? '--'}', style: _t(14, color: Pm.dim, spacing: 0.16)),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _readout(_Gauge g, _Value v, {required bool first}) {
    final color = Pm.healthColor(v.health);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 24 * s),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: first ? Colors.transparent : Pm.line)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(g.label, style: _t(16, color: Pm.dim, spacing: 0.22)),
              SizedBox(height: 8 * s),
              _Bar(fraction: v.dim ? 0 : v.fraction, color: color ?? Pm.tickOn, s: s),
            ],
          ),
        ),
        SizedBox(width: 20 * s),
        Opacity(
          opacity: v.dim ? 0.45 : 1,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(v.text, style: _t(44, color: color ?? Pm.text, w: FontWeight.w300, family: Pm.thin)),
              SizedBox(width: 6 * s),
              Text(v.unit, style: _t(17, color: Pm.dim, w: FontWeight.w300)),
            ],
          ),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------ DRIVING --

  Widget _driving(DateTime now) {
    final g = app.gforce;
    final imp = app.settings.imperial;
    final speed = app.live.fresh('speed', now);
    final gear = app.currentGear;
    final thr = app.live.fresh('throttle', now);
    final load = app.live.fresh('load', now);
    final rpm = app.live.fresh('rpm', now);
    final rpmWarn = defaultLimits['rpm']?.warnHigh ?? 6200;
    String sign(double v) => '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(2)}';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 470 * s,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Text('G-FORCE', style: _t(16, color: Pm.dim, spacing: 0.24)),
                const Spacer(),
                Text('from speed + GPS', style: _t(14, color: Pm.dim, w: FontWeight.w300)),
              ]),
              SizedBox(height: 10 * s),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(painter: _GPainter(lat: g.lat, lon: g.lon, trail: List.of(g.trail))),
                  ),
                ),
              ),
              SizedBox(height: 10 * s),
              Row(children: [
                Text('LAT ${sign(g.lat)}', style: _t(18, w: FontWeight.w300, spacing: 0.06)),
                const Spacer(),
                Text('LON ${sign(g.lon)}', style: _t(18, w: FontWeight.w300, spacing: 0.06)),
                const Spacer(),
                Text('MAX ${g.max.toStringAsFixed(2)}', style: _t(18, color: Pm.dim, w: FontWeight.w300, spacing: 0.06)),
              ]),
            ],
          ),
        ),
        SizedBox(width: 40 * s),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Row(children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('GEAR', style: _t(16, color: Pm.dim, spacing: 0.24)),
                      Text(gear == null ? '–' : '$gear',
                          style: _t(170, color: gear == null ? Pm.dim : Pm.accent, w: FontWeight.w200, family: Pm.thin)
                              .copyWith(height: 1)),
                    ],
                  ),
                  SizedBox(width: 48 * s),
                  Container(width: 1, margin: EdgeInsets.symmetric(vertical: 30 * s), color: Pm.line),
                  SizedBox(width: 48 * s),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            speed == null ? '--' : (imp ? speed * 0.621371 : speed).round().toString(),
                            style: _t(150, w: FontWeight.w200, family: Pm.thin).copyWith(height: 1),
                          ),
                        ),
                        Text(imp ? 'MPH' : 'KM/H', style: _t(18, color: Pm.dim, w: FontWeight.w300, spacing: 0.16)),
                      ],
                    ),
                  ),
                ]),
              ),
              SizedBox(height: 24 * s),
              for (final (label, frac, text, color) in [
                ('THROTTLE', (thr ?? 0) / 100, thr == null ? '--' : '${thr.round()}%', Pm.accent),
                ('LOAD', (load ?? 0) / 100, load == null ? '--' : '${load.round()}%', Pm.tickOn),
                ('RPM', (rpm ?? 0) / 7000, rpm == null ? '--' : '${rpm.round()}',
                    rpm != null && rpm > rpmWarn ? Pm.danger : Pm.tickOn),
              ]) ...[
                Row(children: [
                  SizedBox(width: 130 * s, child: Text(label, style: _t(16, color: Pm.dim, spacing: 0.22))),
                  Expanded(child: _Bar(fraction: frac.clamp(0.0, 1.0), color: color, s: s)),
                  SizedBox(
                    width: 100 * s,
                    child: Text(text,
                        textAlign: TextAlign.right, style: _t(30, w: FontWeight.w300, family: Pm.thin)),
                  ),
                ]),
                SizedBox(height: 22 * s),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ HISTORY --

  Widget _history() {
    final h = app.history;
    final imp = app.settings.imperial;
    String boost(double? v) =>
        v == null ? '--' : imp ? (v * 0.145038).toStringAsFixed(1) : (v / 100).toStringAsFixed(2);
    String whole(double? v) => v == null ? '--' : v.round().toString();
    final last = h.samples.isEmpty ? const <String, double?>{} : h.samples.last;
    final rows = [
      ('RPM', 'rpm', Pm.text, 'rpm', 0.0, 7500.0, whole),
      ('BOOST', 'boost', Pm.accent, imp ? 'psi' : 'bar', -100.0, 150.0, boost),
      ('THROTTLE', 'throttle', Pm.warn, '%', 0.0, 100.0, whole),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, key, color, unit, lo, hi, fmt) in rows)
          Expanded(
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 10 * s),
              margin: EdgeInsets.only(bottom: 6 * s),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Pm.line))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 180 * s,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: _t(16, color: color, spacing: 0.22)),
                        Text(fmt(last[key]), style: _t(44, w: FontWeight.w200, family: Pm.thin).copyWith(height: 1.1)),
                        Text('$unit · max ${fmt(h.maxOf(key))}', style: _t(15, color: Pm.dim, w: FontWeight.w300)),
                      ],
                    ),
                  ),
                  SizedBox(width: 28 * s),
                  Expanded(
                    child: CustomPaint(
                      painter: _TracePainter(
                        values: [for (final x in h.samples) x[key]],
                        lo: lo,
                        hi: hi,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Text('Last 30 s · 5 Hz · only on-screen PIDs are polled', style: _t(15, color: Pm.dim, w: FontWeight.w300)),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color, required this.s});
  final double fraction;
  final Color color;
  final double s;
  @override
  Widget build(BuildContext context) => Container(
        height: 3 * s,
        color: Pm.line,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(widthFactor: fraction, child: Container(color: color)),
      );
}

/// The design's dial: 41 ticks over 270°, a thin track, the value arc and a
/// dot at its end (viewBox 200, track radius 78).
class _DialPainter extends CustomPainter {
  _DialPainter({required this.fraction, required this.warnFrom, required this.arc, required this.dim});
  final double fraction;
  final double warnFrom;
  final Color arc;
  final bool dim;

  static const _start = 135 * math.pi / 180;
  static const _sweep = 270 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 200;
    final c = size.center(Offset.zero);
    for (var i = 0; i <= 40; i++) {
      final a = _start + _sweep * i / 40;
      final major = i % 5 == 0;
      final r1 = 88 * k, r2 = (major ? 96 : 92) * k;
      final f = i / 40;
      final color = f >= warnFrom ? Pm.tickRed : (f <= fraction && fraction > 0 ? Pm.tickOn : Pm.tickOff);
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * r1,
        c + Offset(math.cos(a), math.sin(a)) * r2,
        Paint()
          ..color = color
          ..strokeWidth = (major ? 1.6 : 0.8) * k,
      );
    }
    final rect = Rect.fromCircle(center: c, radius: 78 * k);
    canvas.drawArc(
        rect,
        _start,
        _sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * k
          ..color = Pm.line);
    if (fraction > 0) {
      final color = dim ? arc.withValues(alpha: 0.45) : arc;
      canvas.drawArc(
          rect,
          _start,
          _sweep * fraction,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5 * k
            ..strokeCap = StrokeCap.round
            ..color = color);
      final a = _start + _sweep * fraction;
      canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * 78 * k, 4.5 * k,
          Paint()..color = dim ? Pm.text.withValues(alpha: 0.45) : Pm.text);
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.fraction != fraction || old.arc != arc || old.dim != dim || old.warnFrom != warnFrom;
}

/// G-force circle: rings at 1/3, 2/3 and 1.0 g, a 5-second trail and the dot.
class _GPainter extends CustomPainter {
  _GPainter({required this.lat, required this.lon, required this.trail});
  final double lat;
  final double lon;
  final List<(double, double)> trail;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 220;
    final c = size.center(Offset.zero);
    Offset p(double la, double lo) => c + Offset(la.clamp(-1.1, 1.1) * 100 * k, -lo.clamp(-1.1, 1.1) * 100 * k);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, k);
    canvas.drawCircle(c, 100 * k, ring..color = const Color(0xFF2A2F33));
    canvas.drawCircle(c, 66.7 * k, ring..color = Pm.line);
    canvas.drawCircle(c, 33.3 * k, ring..color = Pm.line);
    canvas.drawLine(c + Offset(-100 * k, 0), c + Offset(100 * k, 0), ring..color = Pm.line);
    canvas.drawLine(c + Offset(0, -100 * k), c + Offset(0, 100 * k), ring..color = Pm.line);
    if (trail.length > 1) {
      final path = Path()..moveTo(p(trail.first.$1, trail.first.$2).dx, p(trail.first.$1, trail.first.$2).dy);
      for (final t in trail.skip(1)) {
        final o = p(t.$1, t.$2);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 * k
            ..color = Pm.accent.withValues(alpha: 0.4));
    }
    final dot = p(lat, lon);
    canvas.drawCircle(
        dot,
        10 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 * k
          ..color = Pm.accent);
    canvas.drawCircle(dot, 3.5 * k, Paint()..color = Pm.accent);
  }

  @override
  bool shouldRepaint(_GPainter old) => true;
}

/// A 30-second line over [TraceHistory.capacity] slots; gaps where no value.
class _TracePainter extends CustomPainter {
  _TracePainter({required this.values, required this.lo, required this.hi, required this.color});
  final List<double?> values;
  final double lo;
  final double hi;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const slots = 150;
    final offset = slots - values.length; // newest at the right edge
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    Path? path;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        if (path != null) canvas.drawPath(path, paint);
        path = null;
        continue;
      }
      final x = (offset + i) / (slots - 1) * size.width;
      final y = size.height - ((v - lo) / (hi - lo)).clamp(0.0, 1.0) * size.height;
      if (path == null) {
        path = Path()..moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (path != null) canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_TracePainter old) => true;
}

/// The Premium MFD's MENU: adapter/settings, phone layout, recording.
Future<void> showPremiumMenu(BuildContext context, AppController app, double s,
        {required VoidCallback onSettings, required VoidCallback onApp}) =>
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (dialogContext) {
        TextStyle t(double size, {Color color = Pm.text}) =>
            TextStyle(fontFamily: Pm.label, fontSize: size * s, color: color, letterSpacing: 0.18 * size * s);
        Widget item(String label, VoidCallback onTap, {Color color = Pm.text}) => InkWell(
              onTap: onTap,
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 18 * s, horizontal: 24 * s),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Pm.line))),
                child: Text(label, style: t(18, color: color)),
              ),
            );
        return Dialog(
          backgroundColor: const Color(0xFF0B0D0F),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14 * s), side: const BorderSide(color: Pm.line)),
          child: SizedBox(
            width: 460 * s,
            child: ListenableBuilder(
              listenable: app.recorder,
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(24 * s, 20 * s, 24 * s, 12 * s),
                    child: Align(alignment: Alignment.centerLeft, child: Text('MENU', style: t(16, color: Pm.dim))),
                  ),
                  item('ADAPTER & SETTINGS', () {
                    Navigator.pop(dialogContext);
                    onSettings();
                  }),
                  item('PHONE LAYOUT', () {
                    Navigator.pop(dialogContext);
                    onApp();
                  }),
                  item(app.recorder.recording ? 'STOP RECORDING' : 'START RECORDING',
                      () => app.recorder.recording ? app.stopRecording() : app.startRecording(),
                      color: Pm.danger),
                  item('CLOSE', () => Navigator.pop(dialogContext), color: Pm.dim),
                ],
              ),
            ),
          ),
        );
      },
    );
