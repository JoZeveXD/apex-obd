/// A text-level ELM327 emulator in front of [DemoCar].
///
/// It speaks the same ASCII the real chip does (echo, headers, spaces,
/// ISO-TP multi-frame layout, `SEARCHING...`), so Demo mode runs the app's
/// real parser rather than a shortcut.
library;

import '../obd/pids.dart';
import 'demo_car.dart';

class EmulatorReply {
  EmulatorReply(this.text, {this.delayMs = 25});
  final String text;
  final int delayMs;
}

class _Ecu {
  _Ecu(this.rxId, this.txId, this.supported, this.engine);
  final String rxId; // physical request id, e.g. 7E0
  final String txId; // response id, e.g. 7E8
  final Set<int> supported;
  final bool engine;
}

class ElmEmulator {
  ElmEmulator(this.car) {
    _reset();
  }

  final DemoCar car;

  static const engineSupported = {
    0x01, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11,
    0x14, 0x15, 0x1F, 0x21, 0x2F, 0x31, 0x33, 0x34, 0x3C, 0x42, 0x43, 0x44, 0x45,
    0x46, 0x49, 0x4C, 0x5C, 0x61, 0x62, 0x63, 0xA6,
  };

  late final List<_Ecu> _ecus = [
    _Ecu('7E0', '7E8', {...engineSupported, if (car.gearReport == GearReport.engine) 0xA4}, true),
    _Ecu('7E1', '7E9', {0x01, if (car.gearReport == GearReport.transmission) 0xA4}, false),
  ];

  bool echo = true, linefeeds = false, spaces = true, headers = false;
  String header = '7DF';
  bool protocolAuto = true;
  bool protocolFound = false;

  void _reset() {
    echo = true;
    linefeeds = false;
    spaces = true;
    headers = false;
    header = '7DF';
    protocolAuto = true;
    protocolFound = false;
  }

  String get _eol => linefeeds ? '\r\n' : '\r';

  EmulatorReply handle(String input) {
    final cmd = input.trim().toUpperCase().replaceAll(' ', '');
    final prefix = echo ? '$input$_eol' : '';
    if (cmd.isEmpty) return EmulatorReply('$prefix>');
    if (cmd.startsWith('AT')) {
      final (body, delay) = _at(cmd.substring(2));
      return EmulatorReply('$prefix$body$_eol$_eol>', delayMs: delay);
    }
    if (!RegExp(r'^[0-9A-F]+$').hasMatch(cmd) || cmd.length < 2) {
      return EmulatorReply('$prefix?$_eol$_eol>');
    }
    car.update();
    var hex = cmd;
    if (hex.length.isOdd) hex = hex.substring(0, hex.length - 1); // count digit
    final req = [
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
    var searching = '';
    var delay = 30 + req.length * 4;
    if (protocolAuto && !protocolFound) {
      protocolFound = true;
      searching = 'SEARCHING...$_eol';
      delay = 1200;
    }
    final lines = <String>[];
    for (final ecu in _targets()) {
      final data = _answer(ecu, req);
      if (data == null) continue;
      lines.addAll(_format(ecu.txId, data));
    }
    final body = lines.isEmpty ? 'NO DATA' : lines.join(_eol);
    return EmulatorReply('$prefix$searching$body$_eol$_eol>', delayMs: delay);
  }

  Iterable<_Ecu> _targets() {
    if (header == '7DF') return _ecus;
    return _ecus.where((e) => e.rxId == header);
  }

  (String, int) _at(String c) {
    if (c == 'Z') {
      _reset();
      return ('${_eol}ELM327 v1.5', 400);
    }
    if (c == 'I') return ('ELM327 v1.5', 20);
    if (c == '@1') return ('OBDII to RS232 Interpreter', 20);
    if (c == 'RV') {
      car.update();
      return ('${car.voltage.toStringAsFixed(1)}V', 20);
    }
    if (c == 'DPN') return (protocolAuto ? 'A6' : '6', 20);
    if (c == 'DP') {
      return (protocolAuto ? 'AUTO, ISO 15765-4 (CAN 11/500)' : 'ISO 15765-4 (CAN 11/500)', 20);
    }
    final on = c.endsWith('1');
    switch (c) {
      case 'E0' || 'E1':
        echo = on;
      case 'L0' || 'L1':
        linefeeds = on;
      case 'S0' || 'S1':
        spaces = on;
      case 'H0' || 'H1':
        headers = on;
      case 'D':
        _reset();
      default:
        if (c.startsWith('SP') || c.startsWith('TP')) {
          protocolAuto = c.length == 3 && c[2] == '0' || c.startsWith('SPA');
          protocolFound = !protocolAuto;
        } else if (c.startsWith('SH') && c.length == 5) {
          header = c.substring(2);
        } else if (!RegExp(r'^(M[01]|AT[012]|ST[0-9A-F]{2}|CAF[01]|CFC[01]|D[01]|PC|WS|AL|NL|R[01])$')
            .hasMatch(c)) {
          return ('?', 15);
        }
    }
    return ('OK', 15);
  }

  List<String> _format(String id, List<int> data) {
    String hx(int b) => b.toRadixString(16).toUpperCase().padLeft(2, '0');
    String join(List<int> b) => b.map(hx).join(spaces ? ' ' : '');
    final sep = spaces ? ' ' : '';

    if (data.length <= 7) {
      final frame = [data.length, ...data];
      return [headers ? '$id$sep${join(frame)}' : join(data)];
    }
    final frames = <List<int>>[
      [0x10 | (data.length >> 8), data.length & 0xFF, ...data.sublist(0, 6)],
    ];
    var seq = 1;
    for (var i = 6; i < data.length; i += 7) {
      final chunk = data.sublist(i, (i + 7).clamp(0, data.length));
      frames.add([0x20 | (seq & 0x0F), ...chunk, ...List.filled(7 - chunk.length, 0)]);
      seq++;
    }
    if (headers) return [for (final f in frames) '$id$sep${join(f)}'];
    final out = [data.length.toRadixString(16).toUpperCase().padLeft(3, '0')];
    out.add('0:$sep${join(data.sublist(0, 6))}');
    var n = 1;
    for (var i = 6; i < data.length; i += 7) {
      final end = (i + 7).clamp(0, data.length);
      out.add('${(n & 0xF).toRadixString(16).toUpperCase()}:$sep${join(data.sublist(i, end))}');
      n++;
    }
    return out;
  }

  List<int>? _answer(_Ecu ecu, List<int> req) {
    final mode = req[0];
    switch (mode) {
      case 0x01:
        final out = <int>[0x41];
        for (final pid in req.skip(1).take(6)) {
          final value = _mode01(ecu, pid);
          if (value != null) out..add(pid)..addAll(value);
        }
        return out.length > 1 ? out : null;
      case 0x02:
        if (!ecu.engine || req.length < 3) return null;
        final ff = car.freezeFrame;
        final pid = req[1];
        final value = switch (pid) {
          0x00 => ff == null ? null : _mask({0x02, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0F}, 0x00),
          0x02 => ff == null ? [0, 0] : _dtcBytes(ff.dtc),
          0x04 => ff == null ? null : [_b(ff.load * 2.55)],
          0x05 => ff == null ? null : [_b(ff.coolant + 40)],
          0x06 => ff == null ? null : [_b((ff.stft + 100) * 1.28)],
          0x07 => ff == null ? null : [_b((ff.ltft + 100) * 1.28)],
          0x0B => ff == null ? null : [_b(ff.map)],
          0x0C => ff == null ? null : _w(ff.rpm * 4),
          0x0D => ff == null ? null : [_b(ff.speed)],
          0x0F => ff == null ? null : [_b(ff.iat + 40)],
          _ => null,
        };
        return value == null ? null : [0x42, pid, req[2], ...value];
      case 0x03:
        return _dtcList(0x43, ecu.engine ? car.stored : const []);
      case 0x07:
        return _dtcList(0x47, ecu.engine ? car.pending : const []);
      case 0x0A:
        return _dtcList(0x4A, ecu.engine ? car.permanent : const []);
      case 0x04:
        if (ecu.engine) car.clearCodes();
        return [0x44];
      case 0x09:
        if (!ecu.engine || req.length < 2) return null;
        if (req[1] == 0x00) return [0x49, 0x00, ..._mask({0x02}, 0x00)];
        if (req[1] == 0x02) return [0x49, 0x02, 0x01, ...'APEXDEMO000000001'.codeUnits];
        return null;
      default:
        return [0x7F, mode, 0x11];
    }
  }

  List<int> _dtcList(int service, List<String> codes) =>
      [service, codes.length, for (final c in codes) ..._dtcBytes(c)];

  List<int> _dtcBytes(String code) {
    final letter = 'PCBU'.indexOf(code[0]);
    final d = [for (final ch in code.substring(1).split('')) int.parse(ch, radix: 16)];
    return [(letter << 6) | (d[0] << 4) | d[1], (d[2] << 4) | d[3]];
  }

  List<int> _mask(Set<int> supported, int base) {
    final out = [0, 0, 0, 0];
    for (var i = 1; i <= 32; i++) {
      if (supported.contains(base + i)) {
        out[(i - 1) ~/ 8] |= 0x80 >> ((i - 1) % 8);
      }
    }
    return out;
  }

  static int _b(num v) => v.round().clamp(0, 255);
  static List<int> _w(num v) {
    final x = v.round().clamp(0, 65535);
    return [x >> 8, x & 0xFF];
  }

  List<int>? _mode01(_Ecu ecu, int pid) {
    if (Pids.supportBlocks.contains(pid)) {
      // A mask for block `pid`. Its last bit says the next block exists.
      final higher = ecu.supported.any((p) => p > pid + 0x20);
      final s = {...ecu.supported, if (higher) pid + 0x20};
      final inBlock = s.any((p) => p > pid && p <= pid + 0x20);
      if (!inBlock && pid != 0) return null;
      return _mask(s, pid);
    }
    if (!ecu.supported.contains(pid)) return null;
    if (pid == 0xA4) {
      // Gear and ratio reported; neutral (0) while stopped.
      final g = car.speedKmh < 2 ? 0 : car.gear;
      return [0x03, g << 4, ..._w(g == 0 ? 0 : car.gearRatio * 1000)];
    }
    if (!ecu.engine) {
      return pid == 0x01 ? [0x00, 0x00, 0x00, 0x00] : null;
    }
    final c = car;
    return switch (pid) {
      0x01 => [
          (c.mil ? 0x80 : 0) | c.stored.length,
          c.monitorsReset ? 0x77 : 0x07, // misfire/fuel/components supported
          0x65, // catalyst, evap, O2 sensor, O2 heater supported
          c.monitorsReset ? 0x65 : 0x04, // incomplete monitors
        ],
      0x04 => [_b(c.load * 2.55)],
      0x05 => [_b(c.coolant + 40)],
      0x06 => [_b((c.stft + 100) * 1.28)],
      0x07 => [_b((c.ltft + 100) * 1.28)],
      0x0B => [_b(c.mapKpa)],
      0x0C => _w(c.rpm * 4),
      0x0D => [_b(c.speedKmh)],
      0x0E => [_b((c.timing + 64) * 2)],
      0x0F => [_b(c.iat + 40)],
      0x10 => _w(c.mafGs * 100),
      0x11 => [_b(c.throttle * 2.55)],
      0x14 => [_b(c.o2Volts * 200), _b((c.stft + 100) * 1.28)],
      0x15 => [_b(0.68 * 200), 0xFF],
      0x1F => _w(c.runTime),
      0x21 => _w(c.distWithMil),
      0x2F => [_b(c.fuelLevel * 2.55)],
      0x31 => _w(c.distSinceClear),
      0x33 => [_b(c.baro)],
      0x34 => [..._w(c.lambdaMeasured * 32768), 0x80, 0x00],
      0x3C => _w((c.catTemp + 40) * 10),
      0x42 => _w(c.voltage * 1000),
      0x43 => _w(c.load * 2.55 * 1.05),
      0x44 => _w(c.lambda * 32768),
      0x45 => [_b(c.throttle * 2.55 * 0.95)],
      0x46 => [_b(c.ambient + 40)],
      0x49 => [_b(c.pedal * 2.55 * 0.8 + 37)],
      0x4C => [_b(c.throttle * 2.55)],
      0x5C => [_b(c.oil + 40)],
      0x61 => [_b(c.pedal + 125)],
      0x62 => [_b(c.torquePct + 125)],
      0x63 => _w(200),
      0xA6 => () {
          final v = (c.odometer * 10).round();
          return [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];
        }(),
      _ => null,
    };
  }
}
