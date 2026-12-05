/// Diagnostic trouble codes: decoding the two-byte form and describing it.
library;

import 'frames.dart';

enum DtcKind { stored, pending, permanent }

extension DtcKindLabel on DtcKind {
  String get label => switch (this) {
        DtcKind.stored => 'Stored',
        DtcKind.pending => 'Pending',
        DtcKind.permanent => 'Permanent',
      };
  String get explanation => switch (this) {
        DtcKind.stored =>
          'Confirmed fault. Usually what turned the check-engine light on.',
        DtcKind.pending =>
          'Seen once but not confirmed yet. May become a stored code.',
        DtcKind.permanent =>
          'Cannot be cleared with a scan tool. Goes away by itself once the car re-tests the system and it passes.',
      };
}

class Dtc {
  const Dtc(this.code, this.ecu, this.kind);
  final String code;
  final String ecu;
  final DtcKind kind;
  String get description => describeDtc(code);
}

String decodeDtc(int a, int b) {
  const letters = ['P', 'C', 'B', 'U'];
  final d1 = (a >> 4) & 0x3;
  final d2 = a & 0xF;
  final d3 = (b >> 4) & 0xF;
  final d4 = b & 0xF;
  String h(int x) => x.toRadixString(16).toUpperCase();
  return '${letters[a >> 6]}$d1${h(d2)}${h(d3)}${h(d4)}';
}

/// Parses a Mode 03/07/0A reply. [data] starts at the service byte (43/47/4A).
/// CAN replies carry a count byte first; older buses do not.
List<String> parseDtcPayload(List<int> data, Bus bus) {
  if (data.length < 2) return const [];
  var bytes = data.sublist(1);
  final isCan = bus == Bus.can11 || bus == Bus.can29 || bus == Bus.unknown;
  if (isCan) {
    final count = bytes[0];
    bytes = bytes.sublist(1);
    if (bytes.length > count * 2) bytes = bytes.sublist(0, count * 2);
  }
  final out = <String>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    if (bytes[i] == 0 && bytes[i + 1] == 0) continue; // padding
    out.add(decodeDtc(bytes[i], bytes[i + 1]));
  }
  return out;
}

String describeDtc(String code) {
  final known = _table[code] ?? _generated(code);
  if (known != null) return known;
  return _structural(code);
}

String? _generated(String code) {
  if (!code.startsWith('P0')) return null;
  final n = int.tryParse(code.substring(2));
  if (n == null) return null;
  // P0301-P0312: misfire per cylinder.
  if (n >= 301 && n <= 312) return 'Cylinder ${n - 300} misfire detected';
  // P0201-P0212: injector circuit per cylinder.
  if (n >= 201 && n <= 212) return 'Injector circuit malfunction, cylinder ${n - 200}';
  // P0351-P0362: ignition coil per cylinder.
  if (n >= 351 && n <= 362) {
    return 'Ignition coil ${String.fromCharCode(64 + n - 350)} primary/secondary circuit malfunction';
  }
  // P0130-P0167: oxygen sensors.
  const o2 = {130: 'Bank 1 Sensor 1', 136: 'Bank 1 Sensor 2', 142: 'Bank 1 Sensor 3',
      150: 'Bank 2 Sensor 1', 156: 'Bank 2 Sensor 2', 162: 'Bank 2 Sensor 3'};
  const o2Faults = ['circuit malfunction', 'circuit low voltage', 'circuit high voltage',
      'circuit slow response', 'circuit no activity detected', 'heater circuit malfunction'];
  for (final base in o2.keys) {
    if (n >= base && n < base + 6) return 'O2 sensor ${o2Faults[n - base]} (${o2[base]})';
  }
  return null;
}

String _structural(String code) {
  final system = switch (code[0]) {
    'P' => 'Powertrain',
    'C' => 'Chassis',
    'B' => 'Body',
    _ => 'Network',
  };
  final manufacturer = code[1] == '1' ||
      (code[0] == 'P' && code[1] == '3' && '0123'.contains(code[2])) ||
      (code[0] != 'P' && code[1] == '2');
  String area = '';
  if (code[0] == 'P') {
    area = switch (code[2]) {
      '0' => 'fuel/air metering and emissions',
      '1' || '2' => 'fuel and air metering',
      '3' => 'ignition system or misfire',
      '4' => 'auxiliary emission controls',
      '5' => 'vehicle speed, idle control or auxiliary inputs',
      '6' => 'computer and output circuits',
      '7' || '8' || '9' => 'transmission',
      'A' || 'B' || 'C' => 'hybrid propulsion',
      _ => '',
    };
  }
  final scope = manufacturer ? 'Manufacturer-specific' : 'Generic';
  final where = area.isEmpty ? system.toLowerCase() : area;
  return manufacturer
      ? '$scope $where code. The meaning depends on the make; look it up for your car.'
      : '$scope $where code (no description in this app yet).';
}

const _table = <String, String>{
  'P0010': 'Intake camshaft position actuator circuit (Bank 1)',
  'P0011': 'Intake camshaft timing over-advanced or system performance (Bank 1)',
  'P0012': 'Intake camshaft timing over-retarded (Bank 1)',
  'P0013': 'Exhaust camshaft position actuator circuit (Bank 1)',
  'P0014': 'Exhaust camshaft timing over-advanced or system performance (Bank 1)',
  'P0016': 'Crankshaft/camshaft position correlation (Bank 1 sensor A)',
  'P0017': 'Crankshaft/camshaft position correlation (Bank 1 sensor B)',
  'P0068': 'MAP/MAF to throttle position correlation',
  'P0087': 'Fuel rail/system pressure too low',
  'P0088': 'Fuel rail/system pressure too high',
  'P0100': 'Mass air flow (MAF) circuit malfunction',
  'P0101': 'Mass air flow (MAF) circuit range/performance',
  'P0102': 'Mass air flow (MAF) circuit low input',
  'P0103': 'Mass air flow (MAF) circuit high input',
  'P0105': 'Manifold absolute pressure/barometric pressure circuit malfunction',
  'P0106': 'Manifold absolute pressure/barometric pressure circuit range/performance',
  'P0107': 'Manifold absolute pressure/barometric pressure circuit low input',
  'P0108': 'Manifold absolute pressure/barometric pressure circuit high input',
  'P0110': 'Intake air temperature circuit malfunction',
  'P0112': 'Intake air temperature circuit low input',
  'P0113': 'Intake air temperature circuit high input',
  'P0115': 'Engine coolant temperature circuit malfunction',
  'P0116': 'Engine coolant temperature circuit range/performance',
  'P0117': 'Engine coolant temperature circuit low input',
  'P0118': 'Engine coolant temperature circuit high input',
  'P0120': 'Throttle/pedal position sensor A circuit malfunction',
  'P0121': 'Throttle/pedal position sensor A circuit range/performance',
  'P0122': 'Throttle/pedal position sensor A circuit low input',
  'P0123': 'Throttle/pedal position sensor A circuit high input',
  'P0125': 'Insufficient coolant temperature for closed loop fuel control',
  'P0128': 'Coolant temperature below thermostat regulating temperature',
  'P0171': 'System too lean (Bank 1)',
  'P0172': 'System too rich (Bank 1)',
  'P0174': 'System too lean (Bank 2)',
  'P0175': 'System too rich (Bank 2)',
  'P0191': 'Fuel rail pressure sensor circuit range/performance',
  'P0200': 'Injector circuit malfunction',
  'P0217': 'Engine overtemperature condition',
  'P0219': 'Engine overspeed condition',
  'P0220': 'Throttle/pedal position sensor B circuit malfunction',
  'P0221': 'Throttle/pedal position sensor B circuit range/performance',
  'P0222': 'Throttle/pedal position sensor B circuit low input',
  'P0223': 'Throttle/pedal position sensor B circuit high input',
  'P0230': 'Fuel pump primary circuit malfunction',
  'P0234': 'Turbocharger/supercharger overboost condition',
  'P0299': 'Turbocharger/supercharger underboost',
  'P0300': 'Random/multiple cylinder misfire detected',
  'P0313': 'Misfire detected with low fuel',
  'P0316': 'Misfire detected on startup (first 1000 revolutions)',
  'P0320': 'Ignition/distributor engine speed input circuit malfunction',
  'P0325': 'Knock sensor 1 circuit malfunction (Bank 1)',
  'P0326': 'Knock sensor 1 circuit range/performance (Bank 1)',
  'P0327': 'Knock sensor 1 circuit low input (Bank 1)',
  'P0328': 'Knock sensor 1 circuit high input (Bank 1)',
  'P0330': 'Knock sensor 2 circuit malfunction (Bank 2)',
  'P0335': 'Crankshaft position sensor A circuit malfunction',
  'P0336': 'Crankshaft position sensor A circuit range/performance',
  'P0340': 'Camshaft position sensor A circuit malfunction (Bank 1)',
  'P0341': 'Camshaft position sensor A circuit range/performance (Bank 1)',
  'P0345': 'Camshaft position sensor A circuit malfunction (Bank 2)',
  'P0400': 'Exhaust gas recirculation (EGR) flow malfunction',
  'P0401': 'Exhaust gas recirculation (EGR) flow insufficient',
  'P0402': 'Exhaust gas recirculation (EGR) flow excessive',
  'P0403': 'Exhaust gas recirculation (EGR) circuit malfunction',
  'P0404': 'Exhaust gas recirculation (EGR) circuit range/performance',
  'P0410': 'Secondary air injection system malfunction',
  'P0411': 'Secondary air injection system incorrect flow detected',
  'P0420': 'Catalyst system efficiency below threshold (Bank 1)',
  'P0421': 'Warm-up catalyst efficiency below threshold (Bank 1)',
  'P0430': 'Catalyst system efficiency below threshold (Bank 2)',
  'P0440': 'Evaporative emission (EVAP) system malfunction',
  'P0441': 'Evaporative emission (EVAP) system incorrect purge flow',
  'P0442': 'Evaporative emission (EVAP) system small leak detected',
  'P0443': 'Evaporative emission (EVAP) purge control valve circuit',
  'P0446': 'Evaporative emission (EVAP) vent control circuit',
  'P0449': 'Evaporative emission (EVAP) vent valve/solenoid circuit',
  'P0451': 'Evaporative emission (EVAP) pressure sensor range/performance',
  'P0455': 'Evaporative emission (EVAP) system large leak detected',
  'P0456': 'Evaporative emission (EVAP) system very small leak detected',
  'P0457': 'Evaporative emission (EVAP) leak detected (fuel cap loose/off)',
  'P0460': 'Fuel level sensor circuit malfunction',
  'P0480': 'Cooling fan 1 control circuit malfunction',
  'P0491': 'Secondary air injection system (Bank 1)',
  'P0496': 'Evaporative emission (EVAP) system high purge flow',
  'P0500': 'Vehicle speed sensor malfunction',
  'P0501': 'Vehicle speed sensor range/performance',
  'P0505': 'Idle control system malfunction',
  'P0506': 'Idle control system RPM lower than expected',
  'P0507': 'Idle control system RPM higher than expected',
  'P0520': 'Engine oil pressure sensor/switch circuit malfunction',
  'P0530': 'A/C refrigerant pressure sensor circuit malfunction',
  'P0550': 'Power steering pressure sensor circuit malfunction',
  'P0562': 'System voltage low',
  'P0563': 'System voltage high',
  'P0571': 'Brake switch A circuit malfunction',
  'P0600': 'Serial communication link malfunction',
  'P0601': 'Control module memory checksum error',
  'P0602': 'Control module programming error',
  'P0603': 'Control module keep-alive memory (KAM) error',
  'P0604': 'Control module random access memory (RAM) error',
  'P0605': 'Control module read-only memory (ROM) error',
  'P0606': 'Control module processor fault',
  'P0700': 'Transmission control system malfunction (read the transmission module)',
  'P0705': 'Transmission range sensor circuit malfunction',
  'P0715': 'Input/turbine speed sensor circuit malfunction',
  'P0720': 'Output speed sensor circuit malfunction',
  'P0730': 'Incorrect gear ratio',
  'P0740': 'Torque converter clutch circuit malfunction',
  'P0741': 'Torque converter clutch circuit performance or stuck off',
  'P0750': 'Shift solenoid A malfunction',
  'P0755': 'Shift solenoid B malfunction',
  'P2096': 'Post-catalyst fuel trim system too lean (Bank 1)',
  'P2097': 'Post-catalyst fuel trim system too rich (Bank 1)',
  'P2101': 'Throttle actuator control motor circuit range/performance',
  'P2135': 'Throttle/pedal position sensor A/B voltage correlation',
  'P2138': 'Throttle/pedal position sensor D/E voltage correlation',
  'P2187': 'System too lean at idle (Bank 1)',
  'P2188': 'System too rich at idle (Bank 1)',
  'P2195': 'O2 sensor signal stuck lean (Bank 1 Sensor 1)',
  'P2196': 'O2 sensor signal stuck rich (Bank 1 Sensor 1)',
  'P2270': 'O2 sensor signal stuck lean (Bank 1 Sensor 2)',
  'P2271': 'O2 sensor signal stuck rich (Bank 1 Sensor 2)',
  'U0073': 'Control module communication bus off',
  'U0100': 'Lost communication with engine control module',
  'U0101': 'Lost communication with transmission control module',
  'U0121': 'Lost communication with ABS control module',
  'U0140': 'Lost communication with body control module',
  'U0155': 'Lost communication with instrument cluster',
};
