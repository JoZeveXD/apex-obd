/// "OBD Dash · GT3 race dash": shift lights, lap slots, big gear, delta.
/// Laid out on the design's 1280 × 720 grid and scaled by [s]. Long-press a
/// slot, a bottom panel or the RPM / speed numbers to choose what they show.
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

abstract final class Gt3 {
  static const green = Color(0xFF2BE36B);
  static const red = Color(0xFFFF2D2D);
  static const blue = Color(0xFF2D7BFF);
  static const amber = Color(0xFFFFB000);
  static const purple = Color(0xFFB26BFF);
  static const line = Color(0xFF1E1E1E);
  static const dim = Color(0xFF8A8A8A);
  static const off = Color(0xFF121212);
  static const label = 'DashLabel';
  static const num = 'DashRace';
}

/// Everything a slot can show, in the design's order. `gps` marks options
/// that need lap timing (and so a GPS fix).
const gt3Options = <String, ({String label, String name, bool gps})>{
  'lapTime': (label: 'LAP TIME', name: 'Lap time', gps: true),
  'last': (label: 'LAST', name: 'Last lap', gps: true),
  'best': (label: 'BEST', name: 'Best lap', gps: true),
  'delta': (label: 'DELTA · BEST', name: 'Delta to best', gps: true),
  'lap': (label: 'LAP', name: 'Lap count', gps: true),
  'fuelLaps': (label: 'FUEL LAPS', name: 'Fuel laps left', gps: true),
  'trip': (label: 'TRIP TIME', name: 'Trip time', gps: false),
  'dist': (label: 'TRIP', name: 'Trip distance', gps: false),
  'range': (label: 'RANGE', name: 'Range', gps: false),
  'inst': (label: 'CONSUMPTION', name: 'Instant consumption', gps: false),
  'avg': (label: 'AVG CONS', name: 'Average consumption', gps: false),
  'avgSpd': (label: 'AVG SPEED', name: 'Average speed', gps: false),
  'throttle': (label: 'THROTTLE', name: 'Throttle', gps: false),
  'load': (label: 'LOAD', name: 'Engine load', gps: false),
  'ambient': (label: 'AMBIENT', name: 'Ambient air temp', gps: false),
  'clock': (label: 'TIME', name: 'Clock', gps: false),
};

/// The bottom panels' defaults, with the design's own thresholds.
const _panels = <(String, String, Limits)>[
  ('coolant', 'WATER', Limits(warnHigh: 105, dangerHigh: 112)),
  ('oil_temp', 'OIL T', Limits(warnHigh: 125, dangerHigh: 135)),
  ('boost', 'BOOST', Limits(warnHigh: 125, dangerHigh: 140)), // kPa above baro
  ('iat', 'INTAKE', Limits(warnHigh: 55, dangerHigh: 65)),
  ('voltage', 'BATT', Limits(warnLow: 12.8, dangerLow: 12)),
  ('fuel_level', 'FUEL', Limits(warnLow: 15, dangerLow: 8)),
];

/// A bottom panel: what it shows, its caption and thresholds. The design's
/// own panels keep their captions and limits; others use the defaults.
(String, String, Limits) _panelSpec(Settings st, int i) {
  final def = _panels[i];
  final key = st.gauge('gt3.panel$i', def.$1);
  if (key == def.$1 || Metrics.byKey[key] == null) return def;
  return (key, huLabel(Metrics.byKey[key]!), defaultLimits[key] ?? const Limits());
}

/// What the centre shows: a metric key or `gear`. [which] is `rpm` (the top
/// number), `middle` (the big box, the gear by default) or `speed` (the
/// bottom number). Once the speed moves into the box, the bottom number
/// shows the gear unless something else was picked for it.
String _centre(Settings st, String which) {
  final def = switch (which) {
    'middle' => 'gear',
    'speed' => _centre(st, 'middle') == 'speed' ? 'gear' : 'speed',
    _ => which,
  };
  final k = st.gauge('gt3.$which', def);
  return k == 'gear' || Metrics.byKey.containsKey(k) ? k : def;
}

/// Metrics the GT3 page polls, given its slots.
List<String> gt3Keys(Settings st) {
  final slots = st.gt3Slots;
  return [
    'rpm', 'speed', 'fuel_level', 'fuel_flow', 'gear',
    _centre(st, 'rpm'), _centre(st, 'middle'), _centre(st, 'speed'),
    for (var i = 0; i < _panels.length; i++) _panelSpec(st, i).$1,
    for (final k in slots)
      if (!gt3Options.containsKey(k) && Metrics.byKey.containsKey(k)) k,
    if (slots.contains('inst')) 'economy',
    if (slots.contains('throttle')) 'throttle',
    if (slots.contains('load')) 'load',
    if (slots.contains('ambient')) 'ambient',
  ];
}

bool gt3NeedsGps(List<String> slots) => slots.any((k) => gt3Options[k]?.gps ?? false);

String gt3Mode(List<String> slots) {
  bool same(List<String> a) => List.generate(6, (i) => slots[i] == a[i]).every((x) => x);
  if (same(Settings.gt3Track)) return 'TRACK';
  if (same(Settings.gt3Street)) return 'STREET';
  return 'CUSTOM';
}

String _lap3(Duration? d) {
  if (d == null) return '-:--.---';
  final ms = d.inMilliseconds.abs();
  return '${ms ~/ 60000}:${((ms % 60000) ~/ 1000).toString().padLeft(2, '0')}.${(ms % 1000).toString().padLeft(3, '0')}';
}

String _hms(Duration d) =>
    '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Delta shown on the dash: for 5 s after crossing the line, the finished
/// lap's gap to the previous best; otherwise the live gap at this point.
Duration? _deltaNow(AppController app, DateTime now) {
  final t = app.lapTimer;
  final done = t.justFinished(now);
  return done != null ? t.gapToPreviousBest(done) : t.delta();
}

class _Slot {
  const _Slot(this.label, this.text, {this.unit = '', this.color = Colors.white});
  final String label;
  final String text;
  final String unit;
  final Color color;
}

_Slot _slot(AppController app, String key, DateTime now) {
  if (!gt3Options.containsKey(key) && Metrics.byKey.containsKey(key)) {
    // Any engine metric, chosen by long-pressing the slot.
    final vm = buildTile(app, key, now);
    final color = switch (vm.health) { Health.danger => Gt3.red, Health.warn => Gt3.amber, Health.ok => Colors.white };
    return _Slot(vm.label, vm.text, unit: vm.showValue ? vm.unit : '', color: vm.dim ? Gt3.dim : color);
  }
  final o = gt3Options[key] ?? gt3Options['lapTime']!;
  final imp = app.settings.imperial;
  final t = app.lapTimer;
  final trip = app.liveTrip;
  String dist(double km) => (imp ? km * 0.621371 : km).toStringAsFixed(1);
  String cons(double l100) => imp ? (235.215 / l100).toStringAsFixed(1) : l100.toStringAsFixed(1);
  final consUnit = imp ? 'MPG' : 'L/100';
  final distUnit = imp ? 'MI' : 'KM';
  String pct(String k) => app.live.fresh(k, now)?.round().toString() ?? '--';
  switch (key) {
    case 'lapTime':
      // Hold the finished lap for a moment after the line: purple if a new best.
      final done = t.justFinished(now);
      if (done != null) {
        return _Slot('LAP ${done.number}', _lap3(done.time), color: t.isBest(done) ? Gt3.purple : Colors.white);
      }
      return _Slot(o.label, _lap3(t.elapsed(now)));
    case 'last':
      return _Slot(o.label, _lap3(t.lastLap?.time));
    case 'best':
      return _Slot(o.label, _lap3(t.bestLap?.time), color: Gt3.purple);
    case 'delta':
      final d = _deltaNow(app, now);
      if (d == null) return _Slot(o.label, '--.--');
      final sec = d.inMilliseconds / 1000;
      return _Slot(o.label, '${sec < 0 ? '−' : '+'}${sec.abs().toStringAsFixed(2)}');
    case 'lap':
      return _Slot(o.label, t.currentLapNumber == 0 ? '-' : '${t.currentLapNumber}');
    case 'fuelLaps':
      final left = app.fuelLeftL, perLap = app.fuelPerLapL;
      return _Slot(o.label, left == null || perLap == null || perLap <= 0 ? '--' : (left / perLap).toStringAsFixed(1));
    case 'trip':
      return _Slot(o.label, _hms(trip.elapsed));
    case 'dist':
      return _Slot(o.label, dist(trip.distanceKm), unit: distUnit);
    case 'range':
      final left = app.fuelLeftL, avg = trip.economyL100;
      return _Slot(o.label, left == null || avg == null || avg <= 0 ? '--' : dist(left / avg * 100).split('.').first,
          unit: distUnit);
    case 'inst':
      final e = app.live.fresh('economy', now);
      return _Slot(o.label, e == null ? '--' : cons(e), unit: consUnit);
    case 'avg':
      final e = trip.economyL100;
      return _Slot(o.label, e == null ? '--' : cons(e), unit: consUnit);
    case 'avgSpd':
      final v = trip.avgSpeedKmh;
      return _Slot(o.label, v == 0 ? '--' : (imp ? v * 0.621371 : v).round().toString(), unit: imp ? 'MPH' : 'KM/H');
    case 'throttle':
      return _Slot(o.label, pct('throttle'), unit: '%');
    case 'load':
      return _Slot(o.label, pct('load'), unit: '%');
    case 'ambient':
      final a = app.live.fresh('ambient', now);
      return _Slot(o.label, a == null ? '--' : (imp ? a * 9 / 5 + 32 : a).round().toString(), unit: imp ? '°F' : '°C');
    case 'clock':
      return _Slot(o.label,
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}');
  }
  return _Slot(o.label, '--');
}

class Gt3Dash extends StatelessWidget {
  const Gt3Dash({super.key, required this.app, required this.s, this.onSet, this.onMenu});
  final AppController app;
  final double s;
  final VoidCallback? onSet;
  final VoidCallback? onMenu;

  static const _slotNames = ['LEFT · TOP', 'LEFT · MIDDLE', 'LEFT · BOTTOM', 'RIGHT · LARGE', 'RIGHT · SMALL 1', 'RIGHT · SMALL 2'];

  void _pickSlot(BuildContext context, int i) {
    final st = app.settings;
    pickGauge(
      context,
      app,
      title: 'SLOT · ${_slotNames[i]}',
      current: st.gt3Slots[i],
      extras: {for (final e in gt3Options.entries) e.key: e.value.name},
      onPick: (k) {
        st.setGt3Slots(List.of(st.gt3Slots)..[i] = k);
        if (gt3Options[k]?.gps ?? false) app.ensureGps();
      },
      onReset: () => st.setGt3Slots(List.of(st.gt3Slots)..[i] = Settings.gt3Track[i]),
    );
  }

  void _pickGauge(BuildContext context, String slot, String title, String current, {bool gear = false}) => pickGauge(
        context,
        app,
        title: title,
        current: current,
        onPick: (k) => app.settings.setGauge(slot, k),
        onReset: () => app.settings.setGauge(slot, null),
        extras: gear ? gearChoice : const {},
        extrasNote: gearNote,
      );

  /// What the big box shows instead of the gear (such as the speed): the
  /// number with its unit centred underneath.
  Widget _middleValue(String key, DateTime now) {
    final vm = buildTile(app, key, now);
    final color = vm.dim ? Gt3.dim : Colors.white;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(vm.text,
              style: TextStyle(fontFamily: Gt3.num, fontWeight: FontWeight.w700, fontSize: 190 * s, height: 1, color: color)),
          if (vm.showValue && vm.unit.isNotEmpty) ...[
            SizedBox(height: 6 * s),
            Text(vm.unit.toUpperCase(),
                style: TextStyle(
                    fontFamily: Gt3.label,
                    fontWeight: FontWeight.w700,
                    fontSize: 30 * s,
                    letterSpacing: 0.12 * 30 * s,
                    color: Gt3.dim)),
          ],
        ],
      ),
    );
  }

  /// The gear as the centre's top or bottom number.
  Widget _gearValue(double size) {
    final g = app.gearText;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text('GEAR',
              style: TextStyle(fontFamily: Gt3.label, fontSize: 22 * s, fontWeight: FontWeight.w700, color: Gt3.dim)),
          SizedBox(width: 10 * s),
          Text(g ?? '–',
              style: TextStyle(
                  fontFamily: Gt3.num,
                  fontWeight: FontWeight.w700,
                  fontSize: size * s,
                  height: 1.05,
                  color: g == null ? Gt3.dim : Colors.white)),
        ],
      ),
    );
  }

  /// The centre RPM or speed number when it shows some other metric.
  Widget _centreValue(String key, DateTime now, double size) {
    final vm = buildTile(app, key, now);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: _ValueUnit(vm.text, vm.showValue ? vm.unit : '',
          s: s, size: size, color: vm.dim ? Gt3.dim : Colors.white, unitSize: 22),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final st = app.settings;
    final slots = st.gt3Slots;
    final imp = st.imperial;
    final rpmKey = _centre(st, 'rpm'), middleKey = _centre(st, 'middle'), speedKey = _centre(st, 'speed');
    final live = onMenu != null; // previews are not interactive
    Widget press(Widget child, VoidCallback onLongPress) =>
        live ? GestureDetector(onLongPress: onLongPress, child: child) : child;
    final rpm = app.live.fresh('rpm', now);
    final speed = app.live.fresh('speed', now);
    final shiftAt = app.settings.shiftRpm.toDouble();
    final shift = rpm != null && rpm >= shiftAt;
    final blinkOn = now.millisecondsSinceEpoch ~/ 100 % 2 == 0;
    // The lights fill smoothly between readings; the flash uses the reading.
    final needle = app.live.shown('rpm', now);
    final lit = needle == null ? 0 : (((needle - (shiftAt - 2400)) / 2400).clamp(0.0, 1.0) * 15).round();
    final gear = app.gearText;
    final gap = 14 * s;

    final modeText = switch (app.state) {
      LinkState.connected => '${gt3Mode(slots)} · SET',
      LinkState.connecting || LinkState.reconnecting => 'CONNECTING · SET',
      _ => 'NO LINK · SET',
    };
    final modeColor = app.connected ? Gt3.dim : app.state == LinkState.failed ? Gt3.red : Gt3.amber;

    final big = _slot(app, slots[3], now);
    final isDelta = slots[3] == 'delta';
    final delta = isDelta ? _deltaNow(app, now) : null;
    final ahead = delta != null && delta.isNegative;
    final deltaColor = delta == null ? null : (ahead ? Gt3.green : Gt3.red);

    return Padding(
      padding: EdgeInsets.fromLTRB(18 * s, 14 * s, 18 * s, 18 * s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Shift lights.
          SizedBox(
            height: 30 * s,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < 15; i++) ...[
                  if (i > 0) SizedBox(width: 6 * s),
                  Expanded(child: _Led(color: _ledColor(i, lit, shift, blinkOn), s: s)),
                ],
                SizedBox(width: 8 * s),
                if (app.recorder.recording) ...[
                  Container(
                    alignment: Alignment.center,
                    padding: EdgeInsets.symmetric(horizontal: 12 * s),
                    decoration: BoxDecoration(
                      border: Border.all(color: Gt3.red, width: 2 * s),
                      borderRadius: BorderRadius.circular(6 * s),
                    ),
                    child: DotLabel('REC',
                        dotColor: Gt3.red,
                        style: TextStyle(
                            fontFamily: Gt3.label,
                            fontSize: 17 * s,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.12 * 17 * s,
                            color: Gt3.red)),
                  ),
                  SizedBox(width: 8 * s),
                ],
                _TopChip(text: modeText, color: modeColor, s: s, onTap: onSet),
                if (!CarScreen.of(context)) ...[
                  SizedBox(width: 8 * s),
                  _TopChip(text: 'MENU', color: Gt3.dim, s: s, onTap: onMenu),
                ],
              ],
            ),
          ),
          SizedBox(height: gap),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left: three slots.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) SizedBox(height: gap),
                        Expanded(
                          child: press(_SlotCard(slot: _slot(app, slots[i], now), s: s, valueSize: 62),
                              () => _pickSlot(context, i)),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: gap),
                // Centre: RPM, gear, speed.
                SizedBox(
                  width: 380 * s,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      press(
                        rpmKey == 'gear'
                            ? _gearValue(52)
                            : rpmKey != 'rpm'
                            ? _centreValue(rpmKey, now, 52)
                            : Text(
                                rpm == null ? '----' : '${(rpm / 10).round() * 10}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: Gt3.num,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 52 * s,
                                  height: 1,
                                  color: shift ? Gt3.blue : rpm != null && rpm > shiftAt - 600 ? Gt3.red : Colors.white,
                                ),
                              ),
                        () => _pickGauge(context, 'gt3.rpm', 'CENTRE · TOP NUMBER', rpmKey, gear: true),
                      ),
                      SizedBox(height: gap),
                      Expanded(
                        child: press(
                          Container(
                            decoration: BoxDecoration(
                              color: shift ? Gt3.blue : Colors.black,
                              borderRadius: BorderRadius.circular(10 * s),
                              border: Border.all(color: shift ? Gt3.blue : Gt3.line, width: 3 * s),
                            ),
                            alignment: Alignment.center,
                            // The gear by default; long-press for the speed (for
                            // cars with no usable gear reading) or anything else.
                            child: middleKey == 'gear'
                                ? FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      gear ?? '–',
                                      style: TextStyle(
                                        fontFamily: Gt3.num,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 300 * s,
                                        height: 1,
                                        color: gear == null ? Gt3.dim : Colors.white,
                                      ),
                                    ),
                                  )
                                : Padding(
                                    padding: EdgeInsets.all(14 * s),
                                    child: _middleValue(middleKey, now),
                                  ),
                          ),
                          () => _pickGauge(context, 'gt3.middle', 'CENTRE · BIG NUMBER', middleKey, gear: true),
                        ),
                      ),
                      SizedBox(height: gap),
                      press(
                        speedKey == 'gear'
                            ? _gearValue(56)
                            : speedKey != 'speed'
                            ? _centreValue(speedKey, now, 56)
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    speed == null ? '--' : (imp ? speed * 0.621371 : speed).round().toString(),
                                    style: TextStyle(
                                        fontFamily: Gt3.num,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 56 * s,
                                        height: 1,
                                        color: Colors.white),
                                  ),
                                  SizedBox(width: 10 * s),
                                  Text(imp ? 'MPH' : 'KM/H',
                                      style: TextStyle(
                                          fontFamily: Gt3.label,
                                          fontSize: 22 * s,
                                          fontWeight: FontWeight.w700,
                                          color: Gt3.dim)),
                                ],
                              ),
                        () => _pickGauge(context, 'gt3.speed', 'CENTRE · BOTTOM NUMBER', speedKey, gear: true),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: gap),
                // Right: big slot (delta) and two small ones.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 14,
                        child: press(_BigSlot(slot: big, s: s, deltaColor: deltaColor, delta: delta, showBar: isDelta),
                            () => _pickSlot(context, 3)),
                      ),
                      SizedBox(height: gap),
                      Expanded(
                        flex: 10,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final i in [4, 5]) ...[
                              if (i == 5) SizedBox(width: gap),
                              Expanded(
                                child: press(_SlotCard(slot: _slot(app, slots[i], now), s: s, valueSize: 54),
                                    () => _pickSlot(context, i)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: gap),
          // Bottom panels.
          SizedBox(
            height: 112 * s,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _panels.length; i++) ...[
                  if (i > 0) SizedBox(width: 10 * s),
                  Expanded(
                    child: press(
                      _Panel(app: app, spec: _panelSpec(st, i), s: s, now: now),
                      () => _pickGauge(context, 'gt3.panel$i', 'BOTTOM PANEL ${i + 1}', _panelSpec(st, i).$1),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Color? _ledColor(int i, int lit, bool shift, bool blinkOn) {
    if (shift) return blinkOn ? Gt3.blue : null;
    if (i >= lit) return null;
    return i < 5 ? Gt3.green : i < 10 ? Gt3.red : Gt3.blue;
  }
}

class _TopChip extends StatelessWidget {
  const _TopChip({required this.text, required this.color, required this.s, required this.onTap});
  final String text;
  final Color color;
  final double s;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: 14 * s),
          decoration: BoxDecoration(
            border: Border.all(color: Gt3.line, width: 2 * s),
            borderRadius: BorderRadius.circular(6 * s),
          ),
          child: Text(text,
              style: TextStyle(
                  fontFamily: Gt3.label,
                  fontSize: 17 * s,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.12 * 17 * s,
                  color: color)),
        ),
      );
}

class _Led extends StatelessWidget {
  const _Led({required this.color, required this.s});
  final Color? color;
  final double s;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: color ?? Gt3.off,
          borderRadius: BorderRadius.circular(4 * s),
          boxShadow: color == null ? null : [BoxShadow(color: color!, blurRadius: 10 * s)],
        ),
      );
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({required this.slot, required this.s, required this.valueSize});
  final _Slot slot;
  final double s;
  final double valueSize;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 18 * s, vertical: 10 * s),
        decoration: BoxDecoration(
          border: Border.all(color: Gt3.line, width: 2 * s),
          borderRadius: BorderRadius.circular(8 * s),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(slot.label,
                style: TextStyle(
                    fontFamily: Gt3.label,
                    fontSize: 20 * s,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.12 * 20 * s,
                    color: Gt3.dim)),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _ValueUnit(slot.text, slot.unit, s: s, size: valueSize, color: slot.color, unitSize: 20),
              ),
            ),
          ],
        ),
      );
}

class _ValueUnit extends StatelessWidget {
  const _ValueUnit(this.text, this.unit,
      {required this.s, required this.size, required this.color, required this.unitSize, this.unitColor = Gt3.dim});
  final String text;
  final String unit;
  final double s;
  final double size;
  final Color color;
  final double unitSize;
  final Color unitColor;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(text,
              style: TextStyle(fontFamily: Gt3.num, fontWeight: FontWeight.w700, fontSize: size * s, height: 1.05, color: color)),
          if (unit.isNotEmpty) ...[
            SizedBox(width: 8 * s),
            Text(unit,
                style: TextStyle(fontFamily: Gt3.label, fontWeight: FontWeight.w700, fontSize: unitSize * s, color: unitColor)),
          ],
        ],
      );
}

class _BigSlot extends StatelessWidget {
  const _BigSlot({required this.slot, required this.s, required this.deltaColor, required this.delta, required this.showBar});
  final _Slot slot;
  final double s;
  final Color? deltaColor;
  final Duration? delta;
  final bool showBar;

  @override
  Widget build(BuildContext context) {
    final filled = deltaColor != null;
    final fg = filled ? Colors.black : slot.color;
    final lab = filled ? Colors.black.withValues(alpha: 0.65) : Gt3.dim;
    final pct = delta == null ? 0.0 : math.min(1.0, delta!.inMilliseconds.abs() / 1000) * 0.5;
    final ahead = delta != null && delta!.isNegative;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 18 * s, vertical: 12 * s),
      decoration: BoxDecoration(
        color: filled ? deltaColor : Colors.black,
        border: Border.all(color: filled ? deltaColor! : Gt3.line, width: 2 * s),
        borderRadius: BorderRadius.circular(8 * s),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(slot.label,
              style: TextStyle(
                  fontFamily: Gt3.label,
                  fontSize: 20 * s,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.12 * 20 * s,
                  color: lab)),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _ValueUnit(slot.text, slot.unit, s: s, size: 84, color: fg, unitSize: 22, unitColor: lab),
            ),
          ),
          if (showBar)
            SizedBox(
              height: 12 * s,
              child: LayoutBuilder(builder: (context, box) {
                final w = box.maxWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: filled ? 0.35 : 0.0),
                          border: filled ? null : Border.all(color: Gt3.line),
                          borderRadius: BorderRadius.circular(3 * s),
                        ),
                      ),
                    ),
                    Positioned(
                      left: ahead ? w * (0.5 - pct) : w * 0.5,
                      width: w * pct,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(3 * s)),
                      ),
                    ),
                    Positioned(
                      left: w * 0.5 - 1 * s,
                      width: 2 * s,
                      top: -4 * s,
                      bottom: -4 * s,
                      child: Container(color: filled ? fg : Gt3.dim),
                    ),
                  ],
                );
              }),
            ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.app, required this.spec, required this.s, required this.now});
  final AppController app;
  final (String, String, Limits) spec;
  final double s;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (key, label, limits) = spec;
    final m = Metrics.byKey[key]!;
    final imp = app.settings.imperial;
    final reading = app.live[key];
    final session = app.session;
    final unsupported = session != null && !metricAvailable(m, session, app.live);
    final stale = reading == null || now.difference(reading.time) > LiveData.staleAfter || !app.connected;
    final v = reading?.value;
    final health = v != null && !stale ? limits.of(v) : Health.ok;
    final bg = switch (health) { Health.danger => Gt3.red, Health.warn => Gt3.amber, Health.ok => Colors.black };
    final fg = health == Health.ok ? Colors.white : Colors.black;
    final lab = health == Health.ok ? Gt3.dim : Colors.black;

    String text;
    String unit;
    if (key == 'boost') {
      // The design shows boost in bar.
      unit = imp ? 'psi' : 'bar';
      text = v == null ? '--' : imp ? (v * 0.145038).toStringAsFixed(1) : (v / 100).toStringAsFixed(2);
    } else {
      unit = m.displayUnit(imp);
      text = v == null ? '--' : m.format(v, imp);
      if (key == 'coolant' || key == 'oil_temp' || key == 'iat' || key == 'fuel_level' || key == 'rpm' || key == 'speed') {
        text = v == null ? '--' : m.convert(v, imp).round().toString();
      }
    }
    if (unsupported) text = 'N/A';

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14 * s, vertical: 8 * s),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: health == Health.ok ? Gt3.line : bg, width: 2 * s),
        borderRadius: BorderRadius.circular(8 * s),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontFamily: Gt3.label,
                  fontSize: 18 * s,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.12 * 18 * s,
                  color: lab)),
          Flexible(
            child: Opacity(
              opacity: stale && v != null && !unsupported ? 0.4 : 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _ValueUnit(text, unsupported ? '' : unit,
                    s: s, size: unsupported ? 32 : 46, color: unsupported ? Gt3.dim : fg, unitSize: 18, unitColor: lab),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The GT3 DISPLAY panel: presets, slot picker, shift point and tank size.
Future<void> showGt3Display(BuildContext context, AppController app, double s) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.75),
      builder: (_) => _Gt3Display(app: app, s: s),
    );

class _Gt3Display extends StatefulWidget {
  const _Gt3Display({required this.app, required this.s});
  final AppController app;
  final double s;
  @override
  State<_Gt3Display> createState() => _Gt3DisplayState();
}

class _Gt3DisplayState extends State<_Gt3Display> {
  int _sel = 0;
  String? _lapMsg;
  static const _slotNames = ['Left · top', 'Left · middle', 'Left · bottom', 'Right · large', 'Right · small 1', 'Right · small 2'];

  static String _slotLabel(String key) =>
      gt3Options[key]?.label ?? (Metrics.byKey[key] == null ? key : huLabel(Metrics.byKey[key]!));

  double get s => widget.s;
  TextStyle _t(double size, {Color color = Colors.white, FontWeight w = FontWeight.w700, double spacing = 0}) =>
      TextStyle(fontFamily: Gt3.label, fontSize: size * s, color: color, fontWeight: w, letterSpacing: spacing * size * s);

  Widget _chip(String label, bool on, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 20 * s, vertical: 10 * s),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            border: Border.all(color: on ? Colors.white : Gt3.line, width: 2 * s),
            borderRadius: BorderRadius.circular(6 * s),
          ),
          child: Text(label, style: _t(19, color: on ? Colors.black : Colors.white, spacing: 0.1)),
        ),
      );

  Widget _stepper(String name, String value, VoidCallback minus, VoidCallback plus) => Container(
        padding: EdgeInsets.symmetric(horizontal: 12 * s),
        decoration: BoxDecoration(
          border: Border.all(color: Gt3.line, width: 2 * s),
          borderRadius: BorderRadius.circular(8 * s),
        ),
        child: Row(children: [
          Expanded(child: Text(name, style: _t(16, color: Gt3.dim, w: FontWeight.w400))),
          GestureDetector(onTap: minus, child: Padding(padding: EdgeInsets.all(8 * s), child: Text('−', style: _t(24)))),
          SizedBox(width: 72 * s, child: Text(value, textAlign: TextAlign.center, style: _t(19))),
          GestureDetector(onTap: plus, child: Padding(padding: EdgeInsets.all(8 * s), child: Text('+', style: _t(24)))),
        ]),
      );

  Widget _recChip(AppController app) {
    final on = app.recorder.recording;
    return GestureDetector(
      onTap: () => on ? app.stopRecording() : app.startRecording(),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 20 * s, vertical: 10 * s),
        decoration: BoxDecoration(
          color: on ? Gt3.red : Colors.transparent,
          border: Border.all(color: on ? Gt3.red : Gt3.line, width: 2 * s),
          borderRadius: BorderRadius.circular(6 * s),
        ),
        child: DotLabel(on ? 'STOP REC' : 'REC',
            dotColor: on ? Colors.white : Gt3.red, style: _t(19, color: on ? Colors.white : Gt3.red, spacing: 0.1)),
      ),
    );
  }

  Future<void> _markLine(AppController app) async {
    await app.ensureGps();
    final n = app.settings.tracks.length + 1;
    final error = app.markStartLine('Track $n');
    if (mounted) {
      setState(() => _lapMsg = error ?? 'Saved as Track $n. Timing starts the next time you cross it.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final st = app.settings;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: const Color(0xFF0C0C0C),
      insetPadding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12 * s),
        side: BorderSide(color: Gt3.line, width: 2 * s),
      ),
      child: SizedBox(
        width: (1080 * s).clamp(0, size.width - 16),
        height: (620 * s).clamp(0, size.height - 16),
        child: ListenableBuilder(
          listenable: Listenable.merge([st, app, app.recorder]),
          builder: (context, _) {
            final slots = st.gt3Slots;
            final mode = gt3Mode(slots);
            final used = slots[_sel];
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: 24 * s, vertical: 22 * s),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Text('DISPLAY', style: _t(24, spacing: 0.12)),
                    SizedBox(width: 24 * s),
                    _chip('TRACK', mode == 'TRACK', () => st.setGt3Slots(List.of(Settings.gt3Track))),
                    SizedBox(width: 12 * s),
                    _chip('STREET', mode == 'STREET', () => st.setGt3Slots(List.of(Settings.gt3Street))),
                    const Spacer(),
                    _recChip(app),
                    SizedBox(width: 12 * s),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6 * s, vertical: 10 * s),
                        child: Text('DONE', style: _t(20, color: Gt3.green, spacing: 0.1)),
                      ),
                    ),
                  ]),
                  SizedBox(height: 18 * s),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 360 * s,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('1 · PICK A SLOT', style: _t(16, color: Gt3.dim, w: FontWeight.w600, spacing: 0.12)),
                              SizedBox(height: 8 * s),
                              for (var i = 0; i < 6; i++) ...[
                                if (i > 0) SizedBox(height: 8 * s),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() => _sel = i),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(horizontal: 16 * s),
                                      decoration: BoxDecoration(
                                        color: _sel == i ? const Color(0xFF0F2216) : Colors.transparent,
                                        border: Border.all(color: _sel == i ? Gt3.green : Gt3.line, width: 2 * s),
                                        borderRadius: BorderRadius.circular(8 * s),
                                      ),
                                      child: Row(children: [
                                        Expanded(child: Text(_slotNames[i], style: _t(18, color: Gt3.dim, w: FontWeight.w400))),
                                        Text(_slotLabel(slots[i]), style: _t(21, spacing: 0.06)),
                                      ]),
                                    ),
                                  ),
                                ),
                              ],
                              SizedBox(height: 14 * s),
                              SizedBox(
                                height: 48 * s,
                                child: _stepper('Shift lights at', '${st.shiftRpm}',
                                    () => st.setShiftRpm(math.max(3000, st.shiftRpm - 100)),
                                    () => st.setShiftRpm(math.min(9900, st.shiftRpm + 100))),
                              ),
                              SizedBox(height: 8 * s),
                              SizedBox(
                                height: 48 * s,
                                child: _stepper('Fuel tank (L)', st.tankL == null ? 'SET' : st.tankL!.round().toString(),
                                    () => st.setTank(st.tankL == null ? 50 : math.max(20, st.tankL! - 1)),
                                    () => st.setTank(st.tankL == null ? 50 : math.min(150, st.tankL! + 1))),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 20 * s),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('2 · CHOOSE WHAT IT SHOWS · GPS = needs head-unit GPS',
                                  style: _t(16, color: Gt3.dim, w: FontWeight.w600, spacing: 0.12)),
                              SizedBox(height: 8 * s),
                              Expanded(
                                child: LayoutBuilder(builder: (context, box) {
                                  const rows = 8;
                                  final h = (box.maxHeight - 8 * s * (rows - 1)) / rows;
                                  final w = (box.maxWidth - 8 * s) / 2;
                                  return GridView.count(
                                    physics: const NeverScrollableScrollPhysics(),
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 8 * s,
                                    crossAxisSpacing: 8 * s,
                                    childAspectRatio: w / h,
                                    children: [
                                      for (final e in gt3Options.entries)
                                        GestureDetector(
                                          onTap: () {
                                            final next = List.of(slots);
                                            next[_sel] = e.key;
                                            st.setGt3Slots(next);
                                          },
                                          child: Container(
                                            padding: EdgeInsets.symmetric(horizontal: 16 * s),
                                            decoration: BoxDecoration(
                                              color: e.key == used ? Gt3.green : Colors.transparent,
                                              border: Border.all(color: e.key == used ? Gt3.green : Gt3.line, width: 2 * s),
                                              borderRadius: BorderRadius.circular(8 * s),
                                            ),
                                            child: Row(children: [
                                              Expanded(
                                                child: Text(e.value.name,
                                                    style: _t(20, color: e.key == used ? Colors.black : Colors.white, w: FontWeight.w600)),
                                              ),
                                              if (e.value.gps)
                                                Text('GPS',
                                                    style: _t(15, color: e.key == used ? Colors.black : Gt3.dim, spacing: 0.1)),
                                            ]),
                                          ),
                                        ),
                                    ],
                                  );
                                }),
                              ),
                              SizedBox(height: 10 * s),
                              SizedBox(
                                height: 46 * s,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Row(children: [
                                    Text('LAPS', style: _t(16, color: Gt3.dim, w: FontWeight.w600, spacing: 0.12)),
                                    SizedBox(width: 12 * s),
                                    _chip('MARK LINE HERE', false, () => _markLine(app)),
                                    SizedBox(width: 8 * s),
                                    _chip('LINE: ${app.lapTimer.line?.name.toUpperCase() ?? 'NONE'}', false, () {
                                      app.cycleTrack();
                                      setState(() => _lapMsg = st.tracks.isEmpty
                                          ? 'No saved lines yet. Mark one while driving across the start/finish.'
                                          : null);
                                    }),
                                    SizedBox(width: 8 * s),
                                    _chip('RESET LAPS', false, () {
                                      app.resetLaps();
                                      setState(() => _lapMsg = 'Laps cleared.');
                                    }),
                                  ]),
                                ),
                              ),
                              SizedBox(height: 6 * s),
                              Text(
                                _lapMsg ??
                                    'Long-press any slot or panel on the dash for engine data too. Gear shows – until '
                                        'it is learned after pulling away. Other dashes: MENU → THEMES.',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: _t(14, color: Gt3.dim, w: FontWeight.w400),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
