/// Everything the dashboard can show: raw PIDs plus a few derived values,
/// with unit conversion for imperial display.
library;

import 'pids.dart';

enum MetricQuantity { none, speed, temperature, pressure, distance, fuelRate, torque, economy }

class Metric {
  const Metric({
    required this.key,
    required this.name,
    required this.short,
    required this.unit,
    required this.min,
    required this.max,
    this.decimals = 0,
    this.quantity = MetricQuantity.none,
    this.warnAbove,
    this.pid,
    this.requires = const [],
    this.estimate = false,
  });

  final String key;
  final String name;
  final String short;
  final String unit;
  final double min;
  final double max;
  final int decimals;
  final MetricQuantity quantity;
  final double? warnAbove;

  /// The PID this metric reads directly, if any.
  final PidDef? pid;

  /// For derived metrics: PIDs that feed the calculation (any subset may work).
  final List<PidDef> requires;

  /// Calculated rather than reported by the car.
  final bool estimate;

  factory Metric.fromPid(PidDef p) => Metric(
        key: p.key,
        name: p.name,
        short: p.short,
        unit: p.unit,
        min: p.min,
        max: p.max,
        decimals: p.decimals,
        quantity: MetricQuantity.values[p.quantity.index],
        warnAbove: p.warnAbove,
        pid: p,
      );

  double convert(double v, bool imperial) {
    if (!imperial) return v;
    return switch (quantity) {
      MetricQuantity.speed || MetricQuantity.distance => v * 0.621371,
      MetricQuantity.temperature => v * 9 / 5 + 32,
      MetricQuantity.pressure => v * 0.145038,
      MetricQuantity.fuelRate => v * 0.264172,
      MetricQuantity.torque => v * 0.737562,
      MetricQuantity.economy => v <= 0 ? 0 : 235.215 / v,
      MetricQuantity.none => v,
    };
  }

  String displayUnit(bool imperial) {
    if (!imperial) return unit;
    return switch (quantity) {
      MetricQuantity.speed => 'mph',
      MetricQuantity.distance => 'mi',
      MetricQuantity.temperature => '°F',
      MetricQuantity.pressure => 'psi',
      MetricQuantity.fuelRate => 'gal/h',
      MetricQuantity.torque => 'lb·ft',
      MetricQuantity.economy => 'mpg',
      MetricQuantity.none => unit,
    };
  }

  (double, double) displayRange(bool imperial) {
    if (quantity == MetricQuantity.economy && imperial) return (0, 60);
    return (convert(min, imperial), convert(max, imperial));
  }

  int displayDecimals(bool imperial) =>
      imperial && quantity == MetricQuantity.pressure ? 1 : decimals;

  String format(double v, bool imperial) =>
      convert(v, imperial).toStringAsFixed(displayDecimals(imperial));
}

abstract final class Metrics {
  static const fuelFlow = Metric(
    key: 'fuel_flow',
    name: 'Fuel flow',
    short: 'Fuel flow',
    unit: 'L/h',
    min: 0,
    max: 40,
    decimals: 1,
    quantity: MetricQuantity.fuelRate,
    requires: [Pids.fuelRate, Pids.maf, Pids.commandedLambda, Pids.map, Pids.iat, Pids.rpm],
    estimate: true,
  );
  static const economy = Metric(
    key: 'economy',
    name: 'Instant fuel economy',
    short: 'Economy',
    unit: 'L/100km',
    min: 0,
    max: 30,
    decimals: 1,
    quantity: MetricQuantity.economy,
    requires: [Pids.fuelRate, Pids.maf, Pids.commandedLambda, Pids.map, Pids.iat, Pids.rpm, Pids.speed],
    estimate: true,
  );
  static const boost = Metric(
    key: 'boost',
    name: 'Boost (MAP minus baro)',
    short: 'Boost',
    unit: 'kPa',
    min: -100,
    max: 150,
    quantity: MetricQuantity.pressure,
    requires: [Pids.map, Pids.baro],
  );

  static const afr = Metric(
    key: 'afr',
    name: 'Air-fuel ratio (petrol)',
    short: 'AFR',
    unit: ':1',
    min: 8,
    max: 20,
    decimals: 1,
    requires: [Pids.lambdaWideCurrent, Pids.lambdaWide, Pids.commandedLambda],
  );

  static const derived = [fuelFlow, economy, boost, afr];

  static final List<Metric> all = [
    ...Pids.all.map(Metric.fromPid),
    ...derived,
  ];

  static final Map<String, Metric> byKey = {for (final m in all) m.key: m};

  static const defaultDashboard = [
    'rpm', 'speed', 'coolant', 'throttle', 'load', 'iat', 'voltage', 'fuel_flow',
  ];
}
