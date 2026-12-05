/// Warning and danger thresholds, in metric units, keyed by metric key.
///
/// Defaults follow the head-unit mockup. They are generic petrol-engine
/// values, not your car's specification; adjust them per vehicle.
library;

enum Health { ok, warn, danger }

class Limits {
  const Limits({this.warnHigh, this.dangerHigh, this.warnLow, this.dangerLow});
  final double? warnHigh;
  final double? dangerHigh;
  final double? warnLow;
  final double? dangerLow;

  Health of(double v) {
    if ((dangerHigh != null && v >= dangerHigh!) || (dangerLow != null && v <= dangerLow!)) {
      return Health.danger;
    }
    if ((warnHigh != null && v >= warnHigh!) || (warnLow != null && v <= warnLow!)) {
      return Health.warn;
    }
    return Health.ok;
  }

  /// Whether [v] is outside a low limit (for "LOW" rather than "HIGH" text).
  bool isLow(double v) =>
      (warnLow != null && v <= warnLow!) || (dangerLow != null && v <= dangerLow!);
}

const Map<String, Limits> defaultLimits = {
  'rpm': Limits(warnHigh: 6200, dangerHigh: 6800),
  'coolant': Limits(warnHigh: 105, dangerHigh: 112),
  'oil_temp': Limits(warnHigh: 130, dangerHigh: 145),
  'iat': Limits(warnHigh: 60, dangerHigh: 75),
  'voltage': Limits(warnLow: 12, dangerLow: 11, warnHigh: 15, dangerHigh: 15.8),
  'fuel_level': Limits(warnLow: 15, dangerLow: 7),
  'cat_temp': Limits(warnHigh: 850, dangerHigh: 950),
};

Health healthOf(String key, double value) =>
    defaultLimits[key]?.of(value) ?? Health.ok;
