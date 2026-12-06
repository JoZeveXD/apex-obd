/// Standard SAE J1979 Mode 01 PIDs this app knows how to decode.
///
/// Every formula here is the published J1979 scaling. `bytes` must be exact:
/// batched replies (`010C0D11`) carry several PIDs back to back with no
/// separators, so the parser relies on these lengths to split them.
library;

enum Quantity { none, speed, temperature, pressure, distance, fuelRate, torque }

class PidDef {
  const PidDef({
    required this.pid,
    required this.key,
    required this.name,
    required this.short,
    required this.unit,
    required this.bytes,
    required this.decode,
    required this.min,
    required this.max,
    this.decimals = 0,
    this.fast = false,
    this.quantity = Quantity.none,
    this.warnAbove,
  });

  /// PID number within Mode 01, e.g. 0x0C for RPM.
  final int pid;

  /// Stable identifier used in settings, CSV columns and the dashboard.
  final String key;
  final String name;
  final String short;

  /// Metric unit. Imperial conversion is applied at display time.
  final String unit;

  /// Number of data bytes after the PID byte in the ECU reply.
  final int bytes;
  final double Function(List<int> b) decode;
  final double min;
  final double max;
  final int decimals;

  /// Fast PIDs are polled every cycle; slow ones are rotated in one at a time.
  final bool fast;
  final Quantity quantity;
  final double? warnAbove;

  String get hex => pid.toRadixString(16).toUpperCase().padLeft(2, '0');
}

int _w(List<int> b) => (b[0] << 8) | b[1];

double _pct(List<int> b) => b[0] * 100 / 255;
double _temp(List<int> b) => b[0] - 40.0;
double _trim(List<int> b) => b[0] / 1.28 - 100;
double _lambda(List<int> b) => _w(b) * 2 / 65536;

abstract final class Pids {
  static const load = PidDef(
      pid: 0x04, key: 'load', name: 'Calculated engine load', short: 'Load',
      unit: '%', bytes: 1, decode: _pct, min: 0, max: 100, fast: true);
  static const coolant = PidDef(
      pid: 0x05, key: 'coolant', name: 'Coolant temperature', short: 'Coolant',
      unit: '°C', bytes: 1, decode: _temp, min: -40, max: 130,
      quantity: Quantity.temperature, warnAbove: 110);
  static const stftB1 = PidDef(
      pid: 0x06, key: 'stft1', name: 'Short term fuel trim B1', short: 'STFT B1',
      unit: '%', bytes: 1, decode: _trim, min: -25, max: 25, decimals: 1);
  static const ltftB1 = PidDef(
      pid: 0x07, key: 'ltft1', name: 'Long term fuel trim B1', short: 'LTFT B1',
      unit: '%', bytes: 1, decode: _trim, min: -25, max: 25, decimals: 1);
  static const stftB2 = PidDef(
      pid: 0x08, key: 'stft2', name: 'Short term fuel trim B2', short: 'STFT B2',
      unit: '%', bytes: 1, decode: _trim, min: -25, max: 25, decimals: 1);
  static const ltftB2 = PidDef(
      pid: 0x09, key: 'ltft2', name: 'Long term fuel trim B2', short: 'LTFT B2',
      unit: '%', bytes: 1, decode: _trim, min: -25, max: 25, decimals: 1);
  static const fuelPressure = PidDef(
      pid: 0x0A, key: 'fuel_pressure', name: 'Fuel pressure (gauge)',
      short: 'Fuel press', unit: 'kPa', bytes: 1, decode: _fuelPressure,
      min: 0, max: 765, quantity: Quantity.pressure);
  static const map = PidDef(
      pid: 0x0B, key: 'map', name: 'Intake manifold pressure', short: 'MAP',
      unit: 'kPa', bytes: 1, decode: _byte, min: 0, max: 255, fast: true,
      quantity: Quantity.pressure);
  static const rpm = PidDef(
      pid: 0x0C, key: 'rpm', name: 'Engine RPM', short: 'RPM', unit: 'rpm',
      bytes: 2, decode: _rpm, min: 0, max: 8000, fast: true, warnAbove: 6800);
  static const speed = PidDef(
      pid: 0x0D, key: 'speed', name: 'Vehicle speed', short: 'Speed',
      unit: 'km/h', bytes: 1, decode: _byte, min: 0, max: 260, fast: true,
      quantity: Quantity.speed);
  static const timing = PidDef(
      pid: 0x0E, key: 'timing', name: 'Timing advance', short: 'Timing',
      unit: '°', bytes: 1, decode: _timing, min: -64, max: 64, decimals: 1,
      fast: true);
  static const iat = PidDef(
      pid: 0x0F, key: 'iat', name: 'Intake air temperature', short: 'IAT',
      unit: '°C', bytes: 1, decode: _temp, min: -40, max: 100,
      quantity: Quantity.temperature);
  static const maf = PidDef(
      pid: 0x10, key: 'maf', name: 'Mass air flow', short: 'MAF', unit: 'g/s',
      bytes: 2, decode: _maf, min: 0, max: 300, decimals: 1, fast: true);
  static const throttle = PidDef(
      pid: 0x11, key: 'throttle', name: 'Throttle position', short: 'Throttle',
      unit: '%', bytes: 1, decode: _pct, min: 0, max: 100, fast: true);
  static const o2B1S1 = PidDef(
      pid: 0x14, key: 'o2_b1s1', name: 'O2 sensor B1S1 voltage', short: 'O2 B1S1',
      unit: 'V', bytes: 2, decode: _o2Volts, min: 0, max: 1.275, decimals: 2);
  static const o2B1S2 = PidDef(
      pid: 0x15, key: 'o2_b1s2', name: 'O2 sensor B1S2 voltage', short: 'O2 B1S2',
      unit: 'V', bytes: 2, decode: _o2Volts, min: 0, max: 1.275, decimals: 2);
  static const runTime = PidDef(
      pid: 0x1F, key: 'run_time', name: 'Run time since start', short: 'Run time',
      unit: 's', bytes: 2, decode: _word, min: 0, max: 65535);
  static const distanceMil = PidDef(
      pid: 0x21, key: 'dist_mil', name: 'Distance with MIL on', short: 'MIL dist',
      unit: 'km', bytes: 2, decode: _word, min: 0, max: 65535,
      quantity: Quantity.distance);
  static const fuelRail = PidDef(
      pid: 0x23, key: 'fuel_rail', name: 'Fuel rail pressure (gauge)',
      short: 'Rail press', unit: 'kPa', bytes: 2, decode: _rail, min: 0,
      max: 655350, quantity: Quantity.pressure);
  static const lambdaWide = PidDef(
      pid: 0x24, key: 'lambda_b1s1', name: 'Wideband lambda B1S1',
      short: 'λ B1S1', unit: 'λ', bytes: 4, decode: _lambda, min: 0.5, max: 1.5,
      decimals: 3);
  static const egr = PidDef(
      pid: 0x2C, key: 'egr', name: 'Commanded EGR', short: 'EGR', unit: '%',
      bytes: 1, decode: _pct, min: 0, max: 100);
  static const fuelLevel = PidDef(
      pid: 0x2F, key: 'fuel_level', name: 'Fuel tank level', short: 'Fuel',
      unit: '%', bytes: 1, decode: _pct, min: 0, max: 100);
  static const distanceSinceClear = PidDef(
      pid: 0x31, key: 'dist_clear', name: 'Distance since codes cleared',
      short: 'Since clear', unit: 'km', bytes: 2, decode: _word, min: 0,
      max: 65535, quantity: Quantity.distance);
  static const baro = PidDef(
      pid: 0x33, key: 'baro', name: 'Barometric pressure', short: 'Baro',
      unit: 'kPa', bytes: 1, decode: _byte, min: 0, max: 255,
      quantity: Quantity.pressure);
  static const lambdaWideCurrent = PidDef(
      pid: 0x34, key: 'lambda_b1s1_i', name: 'Wideband lambda B1S1 (current)',
      short: 'λ B1S1', unit: 'λ', bytes: 4, decode: _lambda, min: 0.5, max: 1.5,
      decimals: 3);
  static const catTemp = PidDef(
      pid: 0x3C, key: 'cat_temp', name: 'Catalyst temperature B1S1',
      short: 'Cat temp', unit: '°C', bytes: 2, decode: _catTemp, min: -40,
      max: 1000, quantity: Quantity.temperature, warnAbove: 900);
  static const voltage = PidDef(
      pid: 0x42, key: 'voltage', name: 'Control module voltage', short: 'Battery',
      unit: 'V', bytes: 2, decode: _volts, min: 8, max: 16, decimals: 1);
  static const absLoad = PidDef(
      pid: 0x43, key: 'abs_load', name: 'Absolute load', short: 'Abs load',
      unit: '%', bytes: 2, decode: _absLoad, min: 0, max: 200, fast: true);
  static const commandedLambda = PidDef(
      pid: 0x44, key: 'cmd_lambda', name: 'Commanded equivalence ratio',
      short: 'Cmd λ', unit: 'λ', bytes: 2, decode: _lambdaShort, min: 0.5,
      max: 1.5, decimals: 3, fast: true);
  static const relThrottle = PidDef(
      pid: 0x45, key: 'rel_throttle', name: 'Relative throttle position',
      short: 'Rel throttle', unit: '%', bytes: 1, decode: _pct, min: 0, max: 100);
  static const ambient = PidDef(
      pid: 0x46, key: 'ambient', name: 'Ambient air temperature',
      short: 'Ambient', unit: '°C', bytes: 1, decode: _temp, min: -40, max: 60,
      quantity: Quantity.temperature);
  static const pedalD = PidDef(
      pid: 0x49, key: 'pedal', name: 'Accelerator pedal position D',
      short: 'Pedal', unit: '%', bytes: 1, decode: _pct, min: 0, max: 100,
      fast: true);
  static const commandedThrottle = PidDef(
      pid: 0x4C, key: 'cmd_throttle', name: 'Commanded throttle actuator',
      short: 'Cmd throttle', unit: '%', bytes: 1, decode: _pct, min: 0, max: 100);
  static const ethanol = PidDef(
      pid: 0x52, key: 'ethanol', name: 'Ethanol fuel %', short: 'Ethanol',
      unit: '%', bytes: 1, decode: _pct, min: 0, max: 100);
  static const oilTemp = PidDef(
      pid: 0x5C, key: 'oil_temp', name: 'Engine oil temperature', short: 'Oil',
      unit: '°C', bytes: 1, decode: _temp, min: -40, max: 160,
      quantity: Quantity.temperature, warnAbove: 135);
  static const fuelRate = PidDef(
      pid: 0x5E, key: 'fuel_rate', name: 'Engine fuel rate (ECU)',
      short: 'Fuel rate', unit: 'L/h', bytes: 2, decode: _fuelRate, min: 0,
      max: 60, decimals: 1, fast: true, quantity: Quantity.fuelRate);
  static const demandTorque = PidDef(
      pid: 0x61, key: 'torque_demand', name: 'Driver demand torque',
      short: 'Demand tq', unit: '%', bytes: 1, decode: _torquePct, min: -125,
      max: 130, fast: true);
  static const actualTorque = PidDef(
      pid: 0x62, key: 'torque_actual', name: 'Actual engine torque',
      short: 'Torque', unit: '%', bytes: 1, decode: _torquePct, min: -125,
      max: 130, fast: true);
  static const referenceTorque = PidDef(
      pid: 0x63, key: 'torque_ref', name: 'Engine reference torque',
      short: 'Ref torque', unit: 'Nm', bytes: 2, decode: _word, min: 0,
      max: 65535, quantity: Quantity.torque);
  static const odometer = PidDef(
      pid: 0xA6, key: 'odometer', name: 'Odometer', short: 'Odometer',
      unit: 'km', bytes: 4, decode: _odometer, min: 0, max: 429496729,
      decimals: 1, quantity: Quantity.distance);

  static const List<PidDef> all = [
    rpm, speed, throttle, load, coolant, iat, map, maf, timing, voltage,
    fuelLevel, oilTemp, fuelRate, stftB1, ltftB1, stftB2, ltftB2, o2B1S1,
    o2B1S2, lambdaWide, lambdaWideCurrent, commandedLambda, catTemp, baro,
    ambient, absLoad, relThrottle, pedalD, commandedThrottle, egr,
    fuelPressure, fuelRail, ethanol, demandTorque, actualTorque,
    referenceTorque, runTime, distanceMil, distanceSinceClear, odometer,
  ];

  /// Transmission actual gear (J1979 PID A4). Bit 0 of byte A says the gear
  /// is reported; the top half of byte B is the gear, 0 meaning neutral.
  /// Bytes C-D carry the gear ratio, which the dashes don't need. Decodes to
  /// -1 when the gear isn't reported. Few cars support it, usually from the
  /// transmission module rather than the engine. Not in [all]: it is shown as
  /// the dash's gear, not as a gauge of its own.
  static const gear = PidDef(
      pid: 0xA4, key: 'gear', name: 'Transmission gear', short: 'Gear',
      unit: '', bytes: 4, decode: _gear, min: 0, max: 15, fast: true);

  static final Map<int, PidDef> byPid = {for (final p in [...all, gear]) p.pid: p};
  static final Map<String, PidDef> byKey = {for (final p in all) p.key: p};

  /// Support-mask requests: each reply is a 32-bit mask for the next 32 PIDs,
  /// and its lowest bit says whether the next mask exists.
  static const List<int> supportBlocks = [0x00, 0x20, 0x40, 0x60, 0x80, 0xA0, 0xC0];

  /// Decodes a support mask reply into PID numbers.
  static Set<int> decodeMask(int base, List<int> mask) {
    final out = <int>{};
    if (mask.length < 4) return out;
    for (var i = 0; i < 32; i++) {
      final byte = mask[i ~/ 8];
      if (byte & (0x80 >> (i % 8)) != 0) out.add(base + i + 1);
    }
    return out;
  }
}

double _byte(List<int> b) => b[0].toDouble();
double _word(List<int> b) => _w(b).toDouble();
double _rpm(List<int> b) => _w(b) / 4;
double _maf(List<int> b) => _w(b) / 100;
double _timing(List<int> b) => b[0] / 2 - 64;
double _fuelPressure(List<int> b) => b[0] * 3.0;
double _o2Volts(List<int> b) => b[0] / 200;
double _rail(List<int> b) => _w(b) * 10.0;
double _catTemp(List<int> b) => _w(b) / 10 - 40;
double _volts(List<int> b) => _w(b) / 1000;
double _absLoad(List<int> b) => _w(b) * 100 / 255;
double _lambdaShort(List<int> b) => _w(b) * 2 / 65536;
double _fuelRate(List<int> b) => _w(b) / 20;
double _torquePct(List<int> b) => b[0] - 125.0;
double _gear(List<int> b) => b[0] & 0x01 == 0 ? -1 : (b[1] >> 4).toDouble();
double _odometer(List<int> b) =>
    ((b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3]) / 10;
