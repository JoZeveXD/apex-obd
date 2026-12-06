/// "Street spec": three race-gauge designs from the design set (1c, 2a and
/// 2b), tuned for the road and kept in one theme. Swipe between them:
///
///  - BAR (1c): a rising bar-graph tach, four vertical bars, a boxed gear.
///  - RING (2a): a segmented ring tach with gear and speed inside it.
///  - ARC (2b): a round arc tach between four vertical bars.
///
/// What makes them street spec: the tach scale and its amber and red zones
/// follow the shift point set in Settings (instead of a fixed 9000 rpm race
/// scale), units follow Settings, and the gear reads N when stopped. Tap for
/// the menu; long-press a readout or the speed to choose what it shows. The
/// tach, shift flash and gear stay fixed.
///
/// Everything is laid out on the designs' 1280 × 720 canvas and scaled to fit.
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

abstract final class St {
  static const red = Color(0xFFFF2A2A);
  static const amber = Color(0xFFFFB000);
  static const cyan = Color(0xFF35E0FF);
  static const white = Color(0xFFF2F2F2);
  static const barWhite = Color(0xFFE8E8E8);
  static const label = Color(0xFF8A8A8A);
  static const unit = Color(0xFF7A7A7A);
  static const dim = Color(0xFF555555);
  static const track = Color(0xFF141414);
  static const rule = Color(0xFF1A1A1A);

  /// Numbers (Oxanium in the design) and labels (Barlow Condensed): the
  /// app's stand-ins until those fonts are bundled.
  static const numFont = 'DashRace';
  static const labelFont = 'DashLabel';
}

// --------------------------------------------------------------- slots --

enum StreetLayout { bar, ring, arc }

extension StreetLayoutInfo on StreetLayout {
  String get title => switch (this) {
        StreetLayout.bar => 'Bar tach',
        StreetLayout.ring => 'Ring',
        StreetLayout.arc => 'Arc',
      };
}

const _sideAndBottom = {
  'l0': 'oil_temp',
  'l1': 'coolant',
  'r0': 'boost',
  'r1': 'iat',
  'b0': 'fuel_level',
  'b1': 'throttle',
  'b2': 'voltage',
  'middle': 'gear',
  'speed': 'speed',
};

/// What each changeable readout shows by default, per display.
const streetDefaults = <StreetLayout, Map<String, String>>{
  StreetLayout.bar: _sideAndBottom,
  StreetLayout.ring: {
    'l0': 'oil_temp',
    'l1': 'coolant',
    'r0': 'boost',
    'r1': 'fuel_level',
    'middle': 'gear',
    'speed': 'speed',
  },
  StreetLayout.arc: _sideAndBottom,
};

const _slotNames = {
  'l0': 'left 1',
  'l1': 'left 2',
  'r0': 'right 1',
  'r1': 'right 2',
  'b0': 'bottom left',
  'b1': 'bottom middle',
  'b2': 'bottom right',
  'middle': 'middle',
  'speed': 'under the middle',
};

/// The display showing now.
StreetLayout streetLayout(Settings st) => StreetLayout.values[st.streetPage.clamp(0, StreetLayout.values.length - 1)];

String _slotSetting(StreetLayout l, String slot) => 'street.${l.name}.$slot';

/// The metric in [slot] of display [l], or `gear` for the big middle readout
/// and the one under it. Once the speed moves into the middle, the readout
/// under it shows the gear unless something else was picked for it.
String streetSlot(Settings st, StreetLayout l, String slot) {
  final d = slot == 'speed' && streetSlot(st, l, 'middle') == 'speed' ? 'gear' : streetDefaults[l]![slot]!;
  final k = st.gauge(_slotSetting(l, slot), d);
  final gearOk = slot == 'middle' || slot == 'speed';
  return Metrics.byKey.containsKey(k) || (gearOk && k == 'gear') ? k : d;
}

/// Metrics to poll: the display showing now, plus RPM and speed for the
/// tach and the gear.
List<String> streetKeys(Settings st) {
  final l = streetLayout(st);
  return {'rpm', 'speed', 'gear', for (final slot in streetDefaults[l]!.keys) streetSlot(st, l, slot)}.toList();
}

// ---------------------------------------------------------------- tach --

/// The tach for a road car: scaled to the shift point instead of a fixed
/// race scale. With the default 6800 rpm shift point it reads to 8000, turns
/// amber at 5200, red at 6400 and flashes at 6800.
class StreetTach {
  StreetTach(int shiftRpm)
      : shift = shiftRpm.toDouble(),
        top = ((shiftRpm + 800) / 1000).ceil().clamp(5, 12) * 1000.0;

  /// The tach flashes from here.
  final double shift;

  /// End of the scale.
  final double top;

  /// Where the red zone starts.
  double get red => shift - 400;

  /// Where lit segments turn amber.
  double get amber => shift - 1600;

  int get thousands => top ~/ 1000;

  /// Colour of a lit segment centred on [rpm], before the shift point.
  Color lit(double rpm) => rpm <= amber ? St.white : rpm <= red ? St.amber : St.red;

  /// Colour of the scale number for [k] thousand rpm.
  Color number(int k, Color normal) => k * 1000 >= red ? St.red : normal;
}

// ------------------------------------------------------------- values --

/// Scale ends (metric units) for the bars, from the designs. Other metrics
/// use their own range.
const _ranges = <String, (double, double)>{
  'oil_temp': (40, 160),
  'coolant': (40, 140),
  'boost': (-100, 200),
  'iat': (0, 80),
  'fuel_level': (0, 100),
  'voltage': (10, 16),
  'throttle': (0, 100),
};

const _limits = <String, Limits>{
  'oil_temp': Limits(warnHigh: 125, dangerHigh: 135),
  'boost': Limits(warnHigh: 120, dangerHigh: 135),
  'iat': Limits(warnHigh: 55, dangerHigh: 65),
  'voltage': Limits(warnLow: 12.8, dangerLow: 12),
};

/// Warning thresholds: the designs' where they set one, else the app's.
Limits? streetLimits(String key) => _limits[key] ?? defaultLimits[key];

String streetLabel(Metric m) => switch (m.key) {
      'oil_temp' => 'OIL',
      'coolant' => 'WATER',
      'iat' => 'INTAKE',
      'fuel_level' => 'FUEL',
      'voltage' => 'BATT',
      'throttle' => 'THROTTLE',
      'boost' => 'BOOST',
      _ => m.short.toUpperCase(),
    };

/// One readout as the displays draw it.
class StreetRead {
  const StreetRead({
    required this.metric,
    required this.label,
    required this.text,
    required this.unit,
    required this.fraction,
    required this.warnFraction,
    required this.health,
    required this.live,
  });

  final Metric metric;
  final String label;
  final String text;
  final String unit;

  /// Bar fill, 0–1.
  final double fraction;

  /// Where the amber warning mark sits on a bar (null: none).
  final double? warnFraction;
  final Health health;

  /// False while waiting, unsupported or stale: drawn dim.
  final bool live;

  Color colour([Color normal = St.white]) => !live
      ? St.dim
      : switch (health) {
          Health.danger => St.red,
          Health.warn => St.amber,
          Health.ok => normal,
        };

  /// Colour of a bar's fill, or null for the readout's normal colour.
  Color? get tone => !live || health == Health.ok ? null : colour();
}

StreetRead streetRead(AppController app, String key, DateTime now) {
  final m = Metrics.byKey[key]!;
  final imp = app.settings.imperial;
  final bar = key == 'boost' && !imp; // the designs show boost in bar
  final unit = bar ? 'bar' : m.displayUnit(imp);
  final (lo, hi) = _ranges[key] ?? (m.min, m.max);
  double frac(double v) => hi == lo ? 0 : ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
  final lim = streetLimits(key);
  final warnAt = lim?.warnHigh;
  StreetRead blank(String text) => StreetRead(
        metric: m,
        label: streetLabel(m),
        text: text,
        unit: unit,
        fraction: 0,
        warnFraction: warnAt == null ? null : frac(warnAt),
        health: Health.ok,
        live: false,
      );
  final session = app.session;
  if (session != null && !metricAvailable(m, session, app.live)) return blank('N/A');
  final r = app.live[key];
  if (r == null) return blank('--');
  final stale = !app.connected || now.difference(r.time) > LiveData.staleAfter;
  return StreetRead(
    metric: m,
    label: streetLabel(m),
    text: bar ? (r.value / 100).toStringAsFixed(2) : m.format(r.value, imp),
    unit: unit,
    fraction: frac(app.live.shownReading(key, now)!.value), // glides between readings
    warnFraction: warnAt == null ? null : frac(warnAt),
    health: stale ? Health.ok : (lim?.of(r.value) ?? Health.ok),
    live: !stale,
  );
}

/// The car's own gear when it reports one; otherwise N when stopped, the
/// learned gear when moving, and a dash until it is known.
String streetGear(AppController app, DateTime now) {
  final reported = app.reportedGear;
  if (reported != null) return reported == 0 ? 'N' : '$reported';
  final speed = app.live.fresh('speed', now);
  if (speed != null && speed < 3) return 'N';
  final g = app.currentGear;
  return g == null ? '-' : '$g';
}

// --------------------------------------------------------------- dash --

class StreetDash extends StatefulWidget {
  const StreetDash({super.key, required this.app, required this.s, this.onMenu});
  final AppController app;
  final double s;

  /// Null in theme previews: shows the current display and ignores touch.
  final VoidCallback? onMenu;

  @override
  State<StreetDash> createState() => _StreetDashState();
}

class _StreetDashState extends State<StreetDash> {
  PageController? _pages;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _pick(BuildContext context, StreetLayout l, String slot) {
    final st = widget.app.settings;
    final key = streetSlot(st, l, slot);
    pickGauge(
      context,
      widget.app,
      title: '${l.title} · ${_slotNames[slot]} · ${key == 'gear' ? 'GEAR' : streetLabel(Metrics.byKey[key]!)}',
      current: key,
      onPick: (k) => st.setGauge(_slotSetting(l, slot), k),
      onReset: () => st.setGauge(_slotSetting(l, slot), null),
      extras: slot == 'middle' || slot == 'speed' ? gearChoice : const {},
      extrasNote: gearNote,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final st = app.settings;
    final s = widget.s;
    final now = DateTime.now();
    final interactive = widget.onMenu != null;
    final current = streetLayout(st);

    Widget page(StreetLayout l) => _StreetPage(
          app: app,
          layout: l,
          now: now,
          onMenu: widget.onMenu,
          onPick: interactive ? (slot) => _pick(context, l, slot) : null,
        );

    final Widget body;
    if (interactive) {
      final pages = _pages ??= PageController(initialPage: current.index);
      // Follow a display change made elsewhere (the car's Display button),
      // but never fight a swipe in progress.
      if (pages.hasClients && !pages.position.isScrollingNotifier.value && pages.page?.round() != current.index) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final want = streetLayout(st).index;
          if (mounted && pages.hasClients && !pages.position.isScrollingNotifier.value && pages.page?.round() != want) {
            pages.jumpToPage(want);
          }
        });
      }
      body = PageView(
        controller: pages,
        onPageChanged: st.setStreetPage,
        children: [for (final l in StreetLayout.values) page(l)],
      );
    } else {
      body = page(current);
    }

    final status = switch (app.state) {
      _ when app.recorder.recording => ('REC', St.red),
      LinkState.connected => null,
      LinkState.connecting || LinkState.reconnecting => ('CONNECTING', St.amber),
      _ => (interactive ? 'NO LINK · TAP FOR MENU' : 'NO LINK', St.label),
    };

    return Stack(
      fit: StackFit.expand,
      children: [
        body,
        // Which display is showing: swipe for the others.
        Positioned(
          left: 0,
          right: 0,
          bottom: 8 * s,
          child: IgnorePointer(
            child: SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final l in StreetLayout.values)
                    Container(
                      width: (l == current ? 20 : 7) * s,
                      height: 7 * s,
                      margin: EdgeInsets.symmetric(horizontal: 4 * s),
                      decoration: BoxDecoration(
                        color: l == current ? const Color(0xFFBDBDBD) : const Color(0xFF333333),
                        borderRadius: BorderRadius.circular(4 * s),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (status != null)
          Positioned(
            left: 12 * s,
            top: 8 * s,
            child: IgnorePointer(
              child: SafeArea(
                bottom: false,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 10 * s, vertical: 3 * s),
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(6 * s),
                    border: Border.all(color: status.$2.withValues(alpha: 0.6)),
                  ),
                  child: DotLabel(
                    status.$1,
                    dotColor: status.$2,
                    style: TextStyle(
                      fontFamily: St.labelFont,
                      fontSize: 14 * s,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1 * 14 * s,
                      color: status.$2,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One display on its 1280 × 720 canvas.
class _StreetPage extends StatelessWidget {
  const _StreetPage({
    required this.app,
    required this.layout,
    required this.now,
    required this.onMenu,
    required this.onPick,
  });
  final AppController app;
  final StreetLayout layout;
  final DateTime now;
  final VoidCallback? onMenu;
  final ValueChanged<String>? onPick;

  @override
  Widget build(BuildContext context) {
    final st = app.settings;
    final tach = StreetTach(st.shiftRpm);
    final rpm = app.live.fresh('rpm', now);
    final shift = rpm != null && rpm >= tach.shift;
    // The tach glides between readings; the number and shift flash use the reading.
    final needle = app.live.shown('rpm', now);
    // Flashes about four times a second past the shift point.
    final blink = shift && (now.millisecondsSinceEpoch ~/ 120).isEven;
    StreetRead read(String slot) => streetRead(app, streetSlot(st, layout, slot), now);

    // A readout: tap for the menu, long-press to change it.
    Widget slot(String name, Widget child) => onPick == null
        ? child
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onMenu,
            onLongPress: () => onPick!(name),
            child: child,
          );

    final v = _Vals(
      tach: tach,
      rpm: rpm,
      needle: needle,
      shift: shift,
      blink: blink,
      gear: streetGear(app, now),
      key: (name) => streetSlot(st, layout, name),
      read: read,
      slot: slot,
    );
    final canvas = switch (layout) {
      StreetLayout.bar => _BarLayout(v),
      StreetLayout.ring => _RingLayout(v),
      StreetLayout.arc => _ArcLayout(v),
    };
    final bg = layout == StreetLayout.ring ? const Color(0xFF0A0A0A) : Colors.black;
    Widget page = ColoredBox(
      color: bg,
      child: SafeArea(
        child: Center(
          child: FittedBox(
            child: SizedBox(width: 1280, height: 720, child: canvas),
          ),
        ),
      ),
    );
    if (onMenu != null) {
      page = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onMenu, child: page);
    }
    return page;
  }
}

/// What every display needs to draw itself.
class _Vals {
  const _Vals({
    required this.tach,
    required this.rpm,
    required this.needle,
    required this.shift,
    required this.blink,
    required this.gear,
    required this.key,
    required this.read,
    required this.slot,
  });
  final StreetTach tach;
  final double? rpm;

  /// The RPM the tach draws, gliding between readings.
  final double? needle;
  final bool shift;
  final bool blink;
  final String gear;

  /// What [slot] shows: a metric key, or `gear`.
  final String Function(String slot) key;

  /// [slot]'s metric reading (not for a slot showing the gear).
  final StreetRead Function(String slot) read;
  final Widget Function(String slot, Widget child) slot;

  String get rpmText => rpm == null ? '--' : '${(rpm! / 10).round() * 10}';
}

// ------------------------------------------------------- text helpers --

TextStyle _num(double size, Color color, {FontWeight w = FontWeight.w700, double height = 1}) =>
    TextStyle(fontFamily: St.numFont, fontSize: size, fontWeight: w, color: color, height: height);

TextStyle _lab(double size, {Color color = St.label, double spacing = 0.16, FontWeight w = FontWeight.w700}) =>
    TextStyle(fontFamily: St.labelFont, fontSize: size, fontWeight: w, color: color, letterSpacing: size * spacing);

/// A number with its unit after it, on one baseline.
Widget _valueUnit(
  String value,
  double size,
  Color color,
  String unit,
  double unitSize, {
  double gap = 6,
  Color unitColor = St.unit,
  double unitSpacing = 0,
  FontWeight w = FontWeight.w700,
  FontWeight unitW = FontWeight.w500,
}) =>
    Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(value, style: _num(size, color, w: w)),
        if (unit.isNotEmpty) ...[
          SizedBox(width: gap),
          Text(unit, style: _lab(unitSize, color: unitColor, spacing: unitSpacing, w: unitW)),
        ],
      ],
    );

/// RPM, gear and speed down the middle of the BAR and ARC displays.
Widget _rpmLine(_Vals v, double size, Color color) =>
    _valueUnit(v.rpmText, size, color, 'RPM', 17, gap: 8, unitSpacing: 0.14, w: FontWeight.w600, unitW: FontWeight.w600);

Widget _speedLine(_Vals v, double size, double unitSize, {double gap = 8, Color unitColor = St.unit}) {
  if (v.key('speed') == 'gear') {
    // The speed moved into the middle: the gear sits here instead.
    return v.slot(
      'speed',
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text('GEAR', style: _lab(unitSize, color: unitColor, spacing: 0.14, w: FontWeight.w600)),
          SizedBox(width: gap + 4),
          Text(v.gear, style: _num(size, Colors.white)),
        ],
      ),
    );
  }
  final r = v.read('speed');
  return v.slot(
    'speed',
    _valueUnit(r.text, size, r.colour(Colors.white), r.unit.toUpperCase(), unitSize,
        gap: gap, unitColor: unitColor, unitSpacing: 0.14, unitW: FontWeight.w600),
  );
}

/// The big middle readout: the gear by default, or what was picked instead
/// (such as the speed, for cars with no usable gear reading), fitted into
/// [width] × [height]. [color] is the gear's colour, flash included.
Widget _middle(_Vals v, {required double size, required Color color, required double width, required double height, double lineHeight = 0.85}) {
  final key = v.key('middle');
  if (key == 'gear') {
    return v.slot('middle', Text(v.gear, textAlign: TextAlign.center, style: _num(size, color, w: FontWeight.w800, height: lineHeight)));
  }
  final r = v.read('middle');
  return v.slot(
    'middle',
    SizedBox(
      width: width,
      height: height,
      // The number with its unit centred underneath.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(r.text, style: _num(size * 0.8, v.blink ? color : r.colour(color), w: FontWeight.w800, height: 0.85)),
            if (r.unit.isNotEmpty) ...[
              SizedBox(height: size * 0.05),
              Text(r.unit.toUpperCase(),
                  style: _lab(size * 0.12, color: v.blink ? color : St.unit, spacing: 0.2, w: FontWeight.w600)),
            ],
          ],
        ),
      ),
    ),
  );
}

// ----------------------------------------------------- shared widgets --

/// A tall bar with the value above and the label below (BAR and ARC).
class _VBar extends StatelessWidget {
  const _VBar(this.r);
  final StreetRead r;

  @override
  Widget build(BuildContext context) {
    final c = r.colour(St.barWhite);
    return SizedBox(
      width: 110,
      child: Column(
        children: [
          FittedBox(fit: BoxFit.scaleDown, child: _valueUnit(r.text, 34, c, r.unit, 15, gap: 4)),
          const SizedBox(height: 10),
          Expanded(
            child: SizedBox(
              width: 44,
              child: LayoutBuilder(builder: (context, box) {
                final warn = r.warnFraction;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Positioned.fill(child: ColoredBox(color: St.track)),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: box.maxHeight * r.fraction,
                      child: ColoredBox(color: r.live ? c : St.dim),
                    ),
                    if (warn != null)
                      Positioned(
                        left: -8,
                        right: -8,
                        bottom: box.maxHeight * warn - 1,
                        height: 2,
                        child: const ColoredBox(color: St.amber),
                      ),
                  ],
                );
              }),
            ),
          ),
          const SizedBox(height: 10),
          Text(r.label, maxLines: 1, overflow: TextOverflow.clip, style: _lab(18)),
        ],
      ),
    );
  }
}

/// Two tall bars, spread across a 300-wide column.
Widget _barPair(_Vals v, String a, String b) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [v.slot(a, _VBar(v.read(a))), v.slot(b, _VBar(v.read(b)))],
    );

/// FUEL · THROTTLE · BATT along the bottom (BAR and ARC).
Widget _bottomRow(_Vals v) {
  final left = v.read('b0'), mid = v.read('b1'), right = v.read('b2');
  Widget figure(StreetRead r, {bool end = false}) => Row(
        mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(r.label, style: _lab(18)),
          const SizedBox(width: 12),
          Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: _valueUnit(r.text, 32, r.colour(Colors.white), r.unit, 15, gap: 12))),
        ],
      );
  return Container(
    padding: const EdgeInsets.only(top: 16),
    decoration: const BoxDecoration(border: Border(top: BorderSide(color: St.rule))),
    child: SizedBox(
      height: 34,
      child: Row(
        children: [
          SizedBox(width: 260, child: v.slot('b0', figure(left))),
          const SizedBox(width: 40),
          Expanded(
            child: v.slot(
              'b1',
              Row(
                children: [
                  Text(mid.label, style: _lab(18)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Container(
                      height: 6,
                      color: St.track,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: mid.fraction,
                        heightFactor: 1,
                        child: ColoredBox(color: mid.live ? (mid.tone ?? St.cyan) : St.dim),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 96,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _valueUnit(mid.text, 28, mid.colour(Colors.white), mid.unit, 15, gap: 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 40),
          SizedBox(width: 260, child: v.slot('b2', figure(right, end: true))),
        ],
      ),
    ),
  );
}

/// A number centred on a point of the canvas.
Widget _at(double x, double y, Widget child) => Positioned(
      left: x - 40,
      top: y - 20,
      width: 80,
      height: 40,
      child: Center(child: child),
    );

Offset _polar(double cx, double cy, double r, double deg) {
  final a = deg * math.pi / 180;
  return Offset(cx + r * math.cos(a), cy + r * math.sin(a));
}

// ---------------------------------------------------------- 1c: BAR ---

class _BarLayout extends StatelessWidget {
  const _BarLayout(this.v);
  final _Vals v;

  @override
  Widget build(BuildContext context) {
    final t = v.tach;
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 26, 36, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 84,
                  child: CustomPaint(painter: _BarTachPainter(t, v.needle ?? 0, v.shift, v.blink)),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 24,
                  child: LayoutBuilder(builder: (context, box) {
                    // 1 … N, each right-aligned under its thousand.
                    return Stack(children: [
                      for (var k = 1; k <= t.thousands; k++)
                        Positioned(
                          right: box.maxWidth * (1 - k / t.thousands),
                          top: 0,
                          child: Text('$k', style: _num(20, t.number(k, St.unit), w: FontWeight.w600)),
                        ),
                    ]);
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 300, child: _barPair(v, 'l0', 'l1')),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _rpmLine(v, 40, v.rpm != null && v.rpm! > t.red ? St.red : const Color(0xFFCFCFCF)),
                      const SizedBox(height: 8),
                      Container(
                        width: 300,
                        height: 280,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: v.blink ? St.cyan : Colors.black,
                          border: Border.all(color: v.shift ? St.cyan : const Color(0xFF1E1E1E), width: 3),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: _middle(v,
                            size: 250, color: v.blink ? Colors.black : Colors.white, width: 270, height: 250, lineHeight: 0.8),
                      ),
                      const SizedBox(height: 8),
                      _speedLine(v, 58, 18),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                SizedBox(width: 300, child: _barPair(v, 'r0', 'r1')),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _bottomRow(v),
        ],
      ),
    );
  }
}

/// 48 slanted segments that grow taller towards the redline.
class _BarTachPainter extends CustomPainter {
  _BarTachPainter(this.t, this.rpm, this.shift, this.blink);
  final StreetTach t;
  final double rpm;
  final bool shift;
  final bool blink;

  static const n = 48;
  static const gap = 5.0;
  static final _slant = math.tan(14 * math.pi / 180);

  @override
  void paint(Canvas canvas, Size size) {
    final w = (size.width - (n - 1) * gap) / n;
    final glow = Paint()
      ..color = St.cyan
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    for (var i = 0; i < n; i++) {
      final mid = (i + 0.5) / n * t.top;
      final h = size.height * (0.28 + 0.72 * math.pow(i / (n - 1), 1.4));
      final x0 = i * (w + gap), x1 = x0 + w, d = _slant * h / 2;
      final top = size.height - h, bottom = size.height;
      final path = Path()
        ..moveTo(x0 - d, bottom)
        ..lineTo(x1 - d, bottom)
        ..lineTo(x1 + d, top)
        ..lineTo(x0 + d, top)
        ..close();
      final lit = mid <= rpm;
      final Color c;
      if (lit) {
        c = shift ? (blink ? St.cyan : const Color(0xFF0E3A44)) : t.lit(mid);
        if (blink) canvas.drawPath(path, glow);
      } else {
        c = mid > t.red ? const Color(0xFF2A0E0E) : const Color(0xFF161616);
      }
      canvas.drawPath(path, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_BarTachPainter old) =>
      old.rpm != rpm || old.shift != shift || old.blink != blink || old.t.top != t.top || old.t.shift != t.shift;
}

// --------------------------------------------------------- 2a: RING ---

class _RingLayout extends StatelessWidget {
  const _RingLayout(this.v);
  final _Vals v;

  Widget _cell(String slot) {
    final r = v.read(slot);
    return v.slot(
      slot,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(r.label, style: _lab(18, w: FontWeight.w600)),
              const Spacer(),
              _valueUnit(r.text, 50, r.colour(), r.unit, 17, unitColor: St.label),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 3,
            color: const Color(0xFF262626),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: r.fraction,
              heightFactor: 1,
              child: ColoredBox(color: r.live ? (r.tone ?? const Color(0xFFBDBDBD)) : St.dim),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = v.tach;
    Widget column(String a, String b) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [_cell(a), const SizedBox(height: 72), _cell(b)],
        );
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          radius: 0.85,
          colors: [Color(0x0DFFFFFF), Color(0x00FFFFFF)],
          stops: [0, 0.7],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _RingTachPainter(t, v.needle ?? 0, v.shift, v.blink))),
          for (var k = 0; k <= t.thousands; k++)
            () {
              final p = _polar(640, 360, 222, 135 + k / t.thousands * 270);
              return _at(p.dx, p.dy, Text('$k', style: _num(26, t.number(k, const Color(0xFF9A9A9A)), w: FontWeight.w600)));
            }(),
          Positioned(
            left: 0,
            right: 0,
            top: 200,
            child: Center(
              child: _valueUnit(v.rpmText, 34, const Color(0xFFCFCFCF), 'RPM', 18,
                  gap: 10, unitColor: St.label, unitSpacing: 0.16, w: FontWeight.w600, unitW: FontWeight.w600),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 267,
            child: Center(child: _middle(v, size: 220, color: v.blink ? St.red : Colors.white, width: 380, height: 196)),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 470,
            child: Center(child: _speedLine(v, 54, 20, gap: 10, unitColor: St.label)),
          ),
          Positioned(left: 56, top: 0, bottom: 0, width: 270, child: column('l0', 'l1')),
          Positioned(right: 56, top: 0, bottom: 0, width: 270, child: column('r0', 'r1')),
        ],
      ),
    );
  }
}

/// 60 radial segments round a 270° ring, with a dark centre disc.
class _RingTachPainter extends CustomPainter {
  _RingTachPainter(this.t, this.rpm, this.shift, this.blink);
  final StreetTach t;
  final double rpm;
  final bool shift;
  final bool blink;

  static const n = 60;

  @override
  void paint(Canvas canvas, Size size) {
    const c = Offset(640, 360);
    canvas.drawCircle(c, 200, Paint()..color = const Color(0x59000000));
    canvas.drawCircle(
      c,
      200,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF2A2A2A),
    );
    final seg = Paint()
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.butt;
    for (var i = 0; i < n; i++) {
      final mid = (i + 0.5) / n * t.top;
      final d = 135 + (i + 0.5) / n * 270;
      final lit = mid <= rpm;
      seg.color = lit
          ? (shift ? (blink ? St.red : const Color(0xFF3A1212)) : t.lit(mid))
          : (mid > t.red ? const Color(0xFF341010) : const Color(0xFF1F1F1F));
      canvas.drawLine(_polar(c.dx, c.dy, 252, d), _polar(c.dx, c.dy, 292, d), seg);
    }
  }

  @override
  bool shouldRepaint(_RingTachPainter old) =>
      old.rpm != rpm || old.shift != shift || old.blink != blink || old.t.top != t.top || old.t.shift != t.shift;
}

// ---------------------------------------------------------- 2b: ARC ---

class _ArcLayout extends StatelessWidget {
  const _ArcLayout(this.v);
  final _Vals v;

  @override
  Widget build(BuildContext context) {
    final t = v.tach;
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 24, 36, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 300,
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: _barPair(v, 'l0', 'l1')),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Center(
                    child: SizedBox(
                      width: 560,
                      height: 560,
                      child: Stack(
                        children: [
                          Positioned.fill(child: CustomPaint(painter: _ArcTachPainter(t, v.needle ?? 0, v.shift, v.blink))),
                          for (var k = 0; k <= t.thousands; k++)
                            () {
                              final p = _polar(280, 280, 196, 135 + k / t.thousands * 270);
                              return _at(p.dx, p.dy, Text('$k', style: _num(26, t.number(k, St.unit), w: FontWeight.w600)));
                            }(),
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 132,
                            child: Center(
                              child: _rpmLine(v, 36, v.rpm != null && v.rpm! > t.red ? St.red : const Color(0xFFCFCFCF)),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 188,
                            child: Center(
                                child: _middle(v, size: 220, color: v.blink ? St.cyan : Colors.white, width: 380, height: 220)),
                          ),
                          Positioned(left: 0, right: 0, top: 432, child: Center(child: _speedLine(v, 56, 18))),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                SizedBox(
                  width: 300,
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: _barPair(v, 'r0', 'r1')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _bottomRow(v),
        ],
      ),
    );
  }
}

/// A thick 270° arc that fills with RPM, over a dark track with a red zone.
class _ArcTachPainter extends CustomPainter {
  _ArcTachPainter(this.t, this.rpm, this.shift, this.blink);
  final StreetTach t;
  final double rpm;
  final bool shift;
  final bool blink;

  @override
  void paint(Canvas canvas, Size size) {
    const c = Offset(280, 280);
    final rect = Rect.fromCircle(center: c, radius: 240);
    double rad(double deg) => deg * math.pi / 180;
    double ang(double v) => 135 + (v / t.top).clamp(0.0, 1.0) * 270;
    Paint arc(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 28
      ..strokeCap = StrokeCap.butt
      ..color = color;

    canvas.drawArc(rect, rad(135), rad(270), false, arc(St.track));
    canvas.drawArc(rect, rad(ang(t.red)), rad(405 - ang(t.red)), false, arc(const Color(0xFF2A0E0E)));
    if (rpm > 0) {
      final sweep = rad(ang(rpm) - 135);
      final color = shift
          ? (blink ? St.cyan : const Color(0xFF0E3A44))
          : rpm > t.red
              ? St.red
              : rpm > t.amber
                  ? St.amber
                  : St.white;
      if (blink) {
        canvas.drawArc(rect, rad(135), sweep, false, arc(St.cyan)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
      }
      canvas.drawArc(rect, rad(135), sweep, false, arc(color));
    }
    // A tick every 500 rpm, long ones on the thousands.
    final steps = (t.top / 500).round();
    for (var i = 0; i <= steps; i++) {
      final d = 135 + i / steps * 270;
      final major = i.isEven;
      final atRpm = i * 500.0;
      canvas.drawLine(
        _polar(c.dx, c.dy, major ? 260 : 264, d),
        _polar(c.dx, c.dy, 276, d),
        Paint()
          ..strokeWidth = major ? 3 : 1.5
          ..color = atRpm >= t.red
              ? St.red
              : major
                  ? const Color(0xFFBDBDBD)
                  : St.dim,
      );
    }
  }

  @override
  bool shouldRepaint(_ArcTachPainter old) =>
      old.rpm != rpm || old.shift != shift || old.blink != blink || old.t.top != t.top || old.t.shift != t.shift;
}
