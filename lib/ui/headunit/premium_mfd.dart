/// "OBD Dash · premium MFD": ENGINE dials with peak hold, DRIVING (G-force,
/// gear, inputs) and HISTORY traces. Laid out on the design's 1280 × 720 grid
/// and scaled by [s]. Long-press a dial, readout, bar, trace or the speed to
/// choose what it shows.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/settings.dart';
import '../../obd/limits.dart';
import '../../obd/live_data.dart';
import '../../obd/metrics.dart';
import '../gauge_picker.dart';
import '../kit.dart' show CarScreen;
import 'hu_model.dart' show DotLabel, buildTile, huLabel, metricAvailable;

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

/// Every design gauge, for keeping its own scale and limits wherever it is used.
final _designGauges = {for (final g in [..._dials, ..._readouts]) g.key: g};

/// The gauge in [slot]: the design's own if it shows a design metric,
/// otherwise built from the metric's range and default limits.
_Gauge _gaugeIn(Settings st, String slot, String fallback) {
  var key = st.gauge(slot, fallback);
  final m = Metrics.byKey[key];
  if (m == null) key = fallback;
  return _designGauges[key] ??
      _Gauge(key, huLabel(Metrics.byKey[key]!), Metrics.byKey[key]!.min, Metrics.byKey[key]!.max,
          defaultLimits[key] ?? const Limits());
}

_Gauge _dialIn(Settings st, int i) => _gaugeIn(st, 'premium.dial$i', _dials[i].key);
_Gauge _readoutIn(Settings st, int i) => _gaugeIn(st, 'premium.readout$i', _readouts[i].key);

const _barDefaults = ['throttle', 'load', 'rpm'];
const _traceDefaults = ['rpm', 'boost', 'throttle'];

String _metricIn(Settings st, String slot, String fallback) {
  final k = st.gauge(slot, fallback);
  return Metrics.byKey.containsKey(k) ? k : fallback;
}

/// The three signals the HISTORY tab draws.
List<String> premiumTraceKeys(Settings st) =>
    [for (var i = 0; i < 3; i++) _metricIn(st, 'premium.trace$i', _traceDefaults[i])];

/// Metrics the Premium MFD polls.
List<String> premiumKeys(Settings st) => [
      'rpm', 'speed', 'gear',
      for (var i = 0; i < 3; i++) _dialIn(st, i).key,
      for (var i = 0; i < 3; i++) _readoutIn(st, i).key,
      _metricIn(st, 'premium.speed', 'speed'),
      for (var i = 0; i < 3; i++) _metricIn(st, 'premium.bar$i', _barDefaults[i]),
      ...premiumTraceKeys(st),
    ];

/// A value in the way this design writes it: boost in bar, battery to one
/// decimal, temperatures whole; other metrics at their usual precision.
String _fmt(String key, double v, bool imp) {
  final m = Metrics.byKey[key]!;
  if (key == 'boost') return imp ? (v * 0.145038).toStringAsFixed(1) : (v / 100).toStringAsFixed(2);
  if (key == 'voltage') return v.toStringAsFixed(1);
  if (m.displayDecimals(imp) == 0) return m.convert(v, imp).round().toString();
  return m.format(v, imp);
}

String _unit(String key, bool imp) => key == 'boost' ? (imp ? 'psi' : 'bar') : Metrics.byKey[key]!.displayUnit(imp);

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
  String fmt(double v) => _fmt(g.key, v, imp);
  final unit = _unit(g.key, imp);
  final peak = app.peaks[g.key];
  if (r == null) return _Value('--', unit, 0, Health.ok, true, peak == null ? null : fmt(peak));
  final stale = !app.connected || now.difference(r.time) > LiveData.staleAfter;
  // The dial glides between readings; the number is the reading.
  final f = ((app.live.shownReading(g.key, now)!.value - g.min) / (g.max - g.min)).clamp(0.0, 1.0);
  return _Value(fmt(r.value), unit, f, stale ? Health.ok : g.limits.of(r.value), stale,
      peak == null ? null : fmt(peak));
}

class PremiumMfd extends StatelessWidget {
  const PremiumMfd({
    super.key,
    required this.app,
    required this.s,
    this.onTab,
    this.onMenu,
  });
  final AppController app;
  final double s;
  final ValueChanged<int>? onTab;

  /// Null in a preview: nothing reacts to touch.
  final VoidCallback? onMenu;

  bool get _live => onMenu != null;

  Widget _press(BuildContext context, Widget child, String slot, String title, String current) => _live
      ? GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => pickGauge(
            context,
            app,
            title: title,
            current: current,
            onPick: (k) => app.settings.setGauge(slot, k),
            onReset: () => app.settings.setGauge(slot, null),
          ),
          child: child,
        )
      : child;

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
                      onTap: onTab == null ? null : () => onTab!(i),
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
                  if (!CarScreen.of(context)) ...[
                    SizedBox(width: 36 * s),
                    GestureDetector(
                      onTap: _live ? app.resetPeaks : null,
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
                  ],
                ]),
              ),
              SizedBox(height: 18 * s),
              Expanded(
                child: switch (tab) {
                  1 => _driving(context, now),
                  2 => _history(context),
                  _ => _engine(context, now),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------- ENGINE --

  Widget _engine(BuildContext context, DateTime now) {
    final st = app.settings;
    final dials = [for (var i = 0; i < 3; i++) _dialIn(st, i)];
    final readouts = [for (var i = 0; i < 3; i++) _readoutIn(st, i)];
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < dials.length; i++) ...[
                  if (i > 0) SizedBox(width: 24 * s),
                  Expanded(
                    child: _press(context, _dial(dials[i], _value(app, dials[i], now)), 'premium.dial$i',
                        'DIAL ${i + 1}', dials[i].key),
                  ),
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
                for (var i = 0; i < readouts.length; i++)
                  Expanded(
                    child: _press(context, _readout(readouts[i], _value(app, readouts[i], now), first: i == 0),
                        'premium.readout$i', 'READOUT ${i + 1}', readouts[i].key),
                  ),
              ],
            ),
          ),
        ],
      );
  }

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
            child: CustomPaint(
              painter: _DialPainter(
                  fraction: v.text == '--' || v.text == 'N/A' ? 0 : v.fraction,
                  warnFrom: warnF,
                  arc: color ?? Pm.accent,
                  dim: v.dim),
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

  Widget _driving(BuildContext context, DateTime now) {
    final g = app.gforce;
    final dot = g.dot(now);
    final st = app.settings;
    final imp = st.imperial;
    final speedKey = _metricIn(st, 'premium.speed', 'speed');
    final speedVm = buildTile(app, speedKey, now);
    final gear = app.gearText;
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
                    child: CustomPaint(painter: _GPainter(lat: dot.$1, lon: dot.$2, trail: List.of(g.trail))),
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
                      Text(gear ?? '–',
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
                        _press(
                          context,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Opacity(
                                  opacity: speedVm.dim ? 0.45 : 1,
                                  child: Text(
                                    speedVm.text,
                                    style: _t(150, color: Pm.healthColor(speedVm.health) ?? Pm.text, w: FontWeight.w200, family: Pm.thin)
                                        .copyWith(height: 1),
                                  ),
                                ),
                              ),
                              Text(
                                  speedKey == 'speed'
                                      ? (imp ? 'MPH' : 'KM/H')
                                      : '${speedVm.label} · ${speedVm.unit}'.toUpperCase(),
                                  style: _t(18, color: Pm.dim, w: FontWeight.w300, spacing: 0.16)),
                            ],
                          ),
                          'premium.speed',
                          'BIG NUMBER',
                          speedKey,
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
              SizedBox(height: 24 * s),
              for (var i = 0; i < 3; i++) ...[
                Builder(builder: (context) {
                  final key = _metricIn(st, 'premium.bar$i', _barDefaults[i]);
                  final vm = buildTile(app, key, now);
                  final r = app.live.fresh(key, now);
                  // RPM on this bar turns red from the warning point, as in the design.
                  final rpmHot = key == 'rpm' && r != null && r > (defaultLimits['rpm']?.warnHigh ?? 6200);
                  final color = rpmHot ? Pm.danger : Pm.healthColor(vm.health) ?? (i == 0 ? Pm.accent : Pm.tickOn);
                  final text = r == null ? '--' : '${vm.text}${vm.unit == '%' ? '%' : ''}';
                  return _press(
                    context,
                    Row(children: [
                      SizedBox(width: 130 * s, child: Text(vm.label, style: _t(16, color: Pm.dim, spacing: 0.22))),
                      Expanded(child: _Bar(fraction: r == null ? 0 : vm.fraction, color: color, s: s)),
                      SizedBox(
                        width: 100 * s,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(text, style: _t(30, w: FontWeight.w300, family: Pm.thin)),
                        ),
                      ),
                    ]),
                    'premium.bar$i',
                    'BAR ${i + 1}',
                    key,
                  );
                }),
                SizedBox(height: 22 * s),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ HISTORY --

  Widget _history(BuildContext context) {
    final h = app.history;
    final imp = app.settings.imperial;
    final last = h.samples.isEmpty ? const <String, double?>{} : h.samples.last;
    const colors = [Pm.text, Pm.accent, Pm.warn];
    const ranges = {'rpm': (0.0, 7500.0), 'boost': (-100.0, 150.0), 'throttle': (0.0, 100.0)};
    final keys = premiumTraceKeys(app.settings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < keys.length; i++)
          Expanded(
            child: Builder(builder: (context) {
              final key = keys[i];
              final m = Metrics.byKey[key]!;
              final (lo, hi) = ranges[key] ?? (m.min, m.max);
              final color = colors[i];
              final label = huLabel(m);
              final unit = _unit(key, imp);
              String fmt(double? v) => v == null ? '--' : _fmt(key, v, imp);
              return _press(context, Container(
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
            ), 'premium.trace$i', 'TRACE ${i + 1}', key);
            }),
          ),
        Text('Last 30 s · 5 Hz · long-press a trace to change it', style: _t(15, color: Pm.dim, w: FontWeight.w300)),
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
