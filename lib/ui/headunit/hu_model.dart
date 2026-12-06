/// Turns live data into what each head-unit tile shows: text, colour,
/// bar fill and state, following the mockup's rules.
library;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../obd/limits.dart';
import '../../obd/live_data.dart';
import '../../obd/metrics.dart';
import '../../obd/obd_session.dart';
import '../kit.dart';

export '../kit.dart' show Hu, DotLabel;

/// Tile captions as the mockup writes them.
const _labels = {
  'rpm': 'RPM',
  'speed': 'SPEED',
  'coolant': 'COOLANT',
  'oil_temp': 'OIL',
  'fuel_level': 'FUEL',
  'economy': 'CONSUMPTION',
  'iat': 'INTAKE',
  'voltage': 'VOLTAGE',
  'stft1': 'STFT',
  'ltft1': 'LTFT',
  'fuel_flow': 'FUEL RATE',
  'fuel_rate': 'FUEL RATE (ECU)',
  'cmd_lambda': 'CMD λ',
  'cat_temp': 'CAT TEMP',
  'pedal': 'PEDAL',
};

String huLabel(Metric m) => _labels[m.key] ?? m.short.toUpperCase();

enum TileState { value, noData, notSupported, waiting }

class TileVm {
  TileVm({
    required this.metric,
    required this.label,
    required this.state,
    required this.text,
    required this.unit,
    required this.fraction,
    required this.health,
    required this.dim,
    this.raw,
  });

  final Metric metric;
  final String label;
  final TileState state;
  final String text;
  final String unit;
  final double fraction;
  final Health health;
  final bool dim;
  final double? raw;

  bool get showValue => state == TileState.value || state == TileState.waiting;
  bool get isLow => raw != null && (defaultLimits[metric.key]?.isLow(raw!) ?? false);
}

/// Whether the connected car can produce [m] at all.
bool metricAvailable(Metric m, ObdSession s, LiveData live) {
  final sup = s.supported;
  if (m.pid != null) return sup.contains(m.pid!.pid);
  switch (m.key) {
    case 'fuel_flow' || 'economy':
      return sup.contains(0x5E) ||
          sup.contains(0x10) ||
          (sup.contains(0x0B) && sup.contains(0x0F) && live.displacementL != null);
    case 'boost':
      return sup.contains(0x0B);
  }
  return m.requires.any((p) => sup.contains(p.pid));
}

TileVm buildTile(AppController app, String key, DateTime now) {
  final m = Metrics.byKey[key]!;
  final imperial = app.settings.imperial;
  final s = app.session;
  final reading = app.live[key];
  final linkUp = app.connected;
  final stale = reading == null || now.difference(reading.time) > LiveData.staleAfter;

  var state = TileState.value;
  if (s != null && !metricAvailable(m, s, app.live)) {
    state = TileState.notSupported;
  } else if (s != null && m.pid != null && s.isResting(m.pid!.pid) && stale) {
    state = TileState.noData;
  } else if (reading == null || (key == 'economy' && linkUp && stale)) {
    // Nothing yet, or consumption while standing still (it is undefined).
    state = TileState.waiting;
  }

  final value = state == TileState.value ? reading!.value : null;
  final dim = state == TileState.value && (!linkUp || stale);
  final health = value != null && !dim ? healthOf(key, value) : Health.ok;
  final (lo, hi) = m.displayRange(imperial);
  final shown = value == null ? null : m.convert(value, imperial);
  final decimals = key == 'rpm' || key == 'speed' ? 0 : m.displayDecimals(imperial);
  // Bars and arcs glide between readings; the number is the reading itself.
  final drawn = value == null ? null : m.convert(app.live.shownReading(key, now)!.value, imperial);
  return TileVm(
    metric: m,
    label: huLabel(m),
    state: state,
    text: switch (state) {
      TileState.value => shown!.toStringAsFixed(decimals),
      TileState.noData => 'NO DATA',
      TileState.notSupported => 'N/A',
      TileState.waiting => '--',
    },
    unit: m.displayUnit(imperial),
    fraction: drawn == null ? 0 : ((drawn - lo) / (hi - lo)).clamp(0.0, 1.0),
    health: health,
    dim: dim || state == TileState.waiting,
    raw: value,
  );
}

class BannerVm {
  const BannerVm(this.text, this.background, this.foreground);
  final String text;
  final Color background;
  final Color foreground;
}

BannerVm? buildBanner(AppController app, List<TileVm> shown) {
  final hasValues = shown.any((t) => t.raw != null);
  if (!app.connected && hasValues) {
    final why = app.state == LinkState.reconnecting
        ? 'Link lost · reconnecting (#${app.reconnectAttempt}) · showing last values'
        : 'Link lost · showing last values';
    return BannerVm(why, Hu.danger, Colors.white);
  }
  final alerts = shown.where((t) => t.health != Health.ok).toList()
    ..sort((a, b) => (b.health == Health.danger ? 1 : 0) - (a.health == Health.danger ? 1 : 0));
  if (alerts.isNotEmpty) {
    final a = alerts.first;
    final word = a.health == Health.danger ? 'DANGER' : a.isLow ? 'LOW' : 'HIGH';
    final more = alerts.length > 1 ? '   |   +${alerts.length - 1} more' : '';
    return BannerVm('${a.label} ${a.text}${a.unit}  ·  $word$more',
        a.health == Health.danger ? Hu.danger : Hu.warn,
        a.health == Health.danger ? Colors.white : Colors.black);
  }
  final missing = shown.where((t) => t.state == TileState.noData).map((t) => t.label).toList();
  if (missing.isNotEmpty) {
    return BannerVm('${missing.join(', ')}: NO DATA ×3, parked (auto-retry in 30 s)', Hu.warn, Colors.black);
  }
  return null;
}
