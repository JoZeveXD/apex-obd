/// High-level OBD operations over an [Elm327]: connect, discover PIDs, poll,
/// read and clear fault codes.
library;

import 'dart:async';

import 'dtc.dart';
import 'elm327.dart';
import 'frames.dart';
import 'pids.dart';

class MonitorStatus {
  MonitorStatus(this.bytes);

  /// Bytes A-D of a Mode 01 PID 01 reply.
  final List<int> bytes;

  bool get mil => bytes[0] & 0x80 != 0;
  int get storedCount => bytes[0] & 0x7F;
  bool get diesel => bytes[1] & 0x08 != 0;

  /// Supported readiness monitors and whether each has completed.
  Map<String, bool> get monitors {
    final out = <String, bool>{};
    const continuous = ['Misfire', 'Fuel system', 'Components'];
    for (var i = 0; i < 3; i++) {
      if (bytes[1] & (1 << i) != 0) out[continuous[i]] = bytes[1] & (1 << (i + 4)) == 0;
    }
    final names = diesel
        ? ['NMHC catalyst', 'NOx/SCR', '', 'Boost pressure', '', 'Exhaust gas sensor', 'PM filter', 'EGR/VVT']
        : ['Catalyst', 'Heated catalyst', 'EVAP system', 'Secondary air', 'A/C refrigerant', 'O2 sensor', 'O2 sensor heater', 'EGR/VVT'];
    for (var i = 0; i < 8; i++) {
      if (names[i].isEmpty) continue;
      if (bytes[2] & (1 << i) != 0) out[names[i]] = bytes[3] & (1 << i) == 0;
    }
    return out;
  }

  int get incompleteCount => monitors.values.where((done) => !done).length;
}

class FreezeFrameData {
  FreezeFrameData(this.dtc, this.values);
  final String dtc;
  final Map<PidDef, double> values;
}

class DtcReport {
  DtcReport({
    required this.time,
    required this.status,
    required this.codes,
    required this.freezeFrame,
    required this.notes,
  });
  final DateTime time;
  final Map<String, MonitorStatus> status;
  final List<Dtc> codes;
  final FreezeFrameData? freezeFrame;
  final List<String> notes;

  bool get milOn => status.values.any((s) => s.mil);
}

class ClearResult {
  ClearResult(this.acknowledged, this.refusedReason);
  final List<String> acknowledged;
  final String? refusedReason;
  bool get success => acknowledged.isNotEmpty && refusedReason == null;
}

/// Serialises multi-command operations so polling cannot slip a request in
/// between, e.g., a header change and the command that needs it.
class _Mutex {
  Future<void> _tail = Future.value();
  Future<T> run<T>(Future<T> Function() fn) {
    final result = _tail.then((_) => fn());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }
}

String _hex2(int v) => v.toRadixString(16).toUpperCase().padLeft(2, '0');

class ObdSession {
  ObdSession(this.elm);

  final Elm327 elm;

  String adapterVersion = '';
  String? adapterVoltage;
  int protocol = 0;
  String protocolName = '';
  Bus bus = Bus.unknown;
  String? vin;

  /// The engine control module's address (`7E8` on most CAN cars).
  String? engineEcu;
  final Set<String> ecus = {};

  /// Mode 01 PIDs the engine ECU says it supports.
  final Set<int> supported = {};

  /// The module that reports the car's own gear (PID A4): [engineEcu], another
  /// module (usually the transmission, `7E9`), or null when none does.
  String? gearEcu;

  bool batching = true;
  int maxBatch = 4;

  /// Smoothed round trip of one polling request, in milliseconds.
  double avgRequestMs = 0;

  /// PIDs per request right now (drops to 1 if batching was turned off).
  int get batchSize => isCan && batching ? maxBatch : 1;
  bool _countSuffix = true;
  bool _physical = false;
  String _header = '';
  int _batchFailures = 0;
  final Map<int, int> _misses = {};
  final Map<int, DateTime> _restUntil = {};
  final _mutex = _Mutex();

  bool get isCan => bus == Bus.can11 || bus == Bus.can29;

  Future<(ElmReply, List<EcuMessage>)> _request(String cmd,
      {Duration timeout = const Duration(seconds: 4)}) async {
    final reply = await elm.send(cmd, timeout: timeout);
    return (reply, parseMessages(reply.lines, bus));
  }

  Future<void> _setHeader(String header) async {
    if (bus != Bus.can11 || _header == header) return;
    final r = await elm.send('ATSH$header');
    if (r.ok) _header = header;
  }

  Future<void> _functional() => _setHeader('7DF');
  Future<void> _restorePolling() async {
    if (_physical) await _setHeader('7E0');
  }

  static String explainError(String? error) => switch (error) {
        'UNABLE TO CONNECT' || 'NO DATA' || null =>
          'The adapter is working but the car did not answer. Is the ignition on?',
        'BUS INIT ERROR' => 'The adapter could not start talking to the car (bus init error). Turn the ignition off and on, then retry.',
        'CAN ERROR' || 'BUS ERROR' => 'The adapter reported a bus error ($error). Check the adapter is fully plugged in.',
        'LV RESET' => 'The adapter reset because the voltage dropped. Try again with the engine running.',
        _ => 'The car did not answer properly ($error).',
      };

  /// Runs the adapter setup and learns about the car.
  Future<void> initialize(void Function(String step) progress) =>
      _mutex.run(() async {
        progress('Resetting adapter');
        final z = await elm.send('ATZ', timeout: const Duration(seconds: 5));
        adapterVersion = z.lines.lastWhere(
            (l) => l.contains('ELM') || l.contains('STN') || l.contains('V'),
            orElse: () => z.lines.isEmpty ? 'unknown adapter' : z.lines.last);

        for (final cmd in ['ATE0', 'ATL0', 'ATS0', 'ATH1', 'ATAT1', 'ATSP0']) {
          progress('Configuring adapter ($cmd)');
          final r = await elm.send(cmd);
          final ok = r.lines.any((l) => l.contains('OK'));
          if (!ok && (cmd == 'ATE0' || cmd == 'ATSP0')) {
            throw ElmException(
                'The adapter refused $cmd. It may not be an ELM327-compatible adapter.');
          }
        }
        try {
          final rv = await elm.send('ATRV');
          adapterVoltage = rv.lines.isEmpty ? null : rv.lines.first;
        } on ElmTimeout {
          adapterVoltage = null;
        }

        progress('Talking to the car (can take up to 20 s the first time)');
        final first =
            await elm.send('0100', timeout: const Duration(seconds: 25));
        if (first.lines.isEmpty) throw ElmException(explainError(first.error));

        final dpn = await elm.send('ATDPN');
        final p = dpn.lines.isEmpty ? '' : dpn.lines.first.replaceFirst('A', '');
        protocol = int.tryParse(p, radix: 16) ?? 0;
        bus = busForProtocol(protocol);
        final dp = await elm.send('ATDP');
        protocolName =
            dp.lines.isEmpty ? 'protocol $protocol' : dp.lines.first.replaceFirst('AUTO, ', '');

        final masks = <String, Set<int>>{};
        for (final m in parseMessages(first.lines, bus)) {
          if (m.data.length >= 6 && m.data[0] == 0x41 && m.data[1] == 0x00) {
            masks[m.source] = Pids.decodeMask(0, m.data.sublist(2, 6));
          }
        }
        if (masks.isEmpty) {
          throw ElmException('The car answered, but the reply could not be read.');
        }
        ecus.addAll(masks.keys);
        engineEcu = _pickEngine(masks);
        supported.addAll(masks[engineEcu]!);

        // On 11-bit CAN, address the engine directly so only it answers. That
        // also lets us tell the adapter how many frames to expect, which saves
        // it waiting out its timeout on every request.
        if (bus == Bus.can11 && engineEcu == '7E8') {
          await _setHeader('7E0');
          _physical = _header == '7E0';
        }

        progress('Finding supported sensors');
        var base = 0x00;
        while (supported.contains(base + 0x20) && base + 0x20 <= 0xC0) {
          base += 0x20;
          final (_, msgs) = await _request('01${_hex2(base)}');
          final m = msgs.where(_fromEngine).where((m) =>
              m.data.length >= 6 && m.data[0] == 0x41 && m.data[1] == base);
          if (m.isEmpty) break;
          supported.addAll(Pids.decodeMask(base, m.first.data.sublist(2, 6)));
        }
        supported.removeAll(Pids.supportBlocks);

        progress('Checking for a gear reading');
        await _findGear();

        progress('Reading VIN');
        try {
          vin = await _readVin();
        } on ElmTimeout {
          vin = null;
        }
      });

  /// Finds the module that reports the gear (PID A4), if any. Other modules
  /// are asked all at once with one `01A0`, which only modules that support
  /// PIDs A1–C0 answer.
  Future<void> _findGear() async {
    if (supported.contains(Pids.gear.pid)) {
      gearEcu = engineEcu;
      return;
    }
    if (ecus.length < 2) return;
    try {
      await _functional();
      final (_, msgs) = await _request('01A0', timeout: const Duration(seconds: 2));
      for (final m in msgs) {
        if (_fromEngine(m) || m.data.length < 6 || m.data[0] != 0x41 || m.data[1] != 0xA0) continue;
        if (Pids.decodeMask(0xA0, m.data.sublist(2, 6)).contains(Pids.gear.pid)) {
          gearEcu = m.source;
          break;
        }
      }
    } on ElmTimeout {
      // No other module answered: no gear reading.
    } finally {
      await _restorePolling();
    }
  }

  /// The 11-bit CAN request id for a module's reply id: `7E9` → `7E1`.
  static String? _requestId(String ecu) {
    final v = int.tryParse(ecu, radix: 16);
    if (ecu.length != 3 || v == null || v < 0x7E8 || v > 0x7EF) return null;
    return (v - 8).toRadixString(16).toUpperCase();
  }

  /// The gear [gearEcu] reports when that isn't the engine (the engine's
  /// comes with [poll]): PID A4's value (-1: not reported), or null when the
  /// module didn't answer.
  Future<double?> readGear() => _mutex.run(() async {
        final ecu = gearEcu;
        if (ecu == null || ecu == engineEcu || isResting(Pids.gear.pid)) return null;
        // With the engine addressed directly, address this module directly
        // too; otherwise ask everyone and take its reply.
        final direct = _physical ? _requestId(ecu) : null;
        try {
          direct != null ? await _setHeader(direct) : await _functional();
          final suffixed = direct != null && _header == direct && _countSuffix;
          var (reply, msgs) = await _request(suffixed ? '01A41' : '01A4', timeout: const Duration(seconds: 2));
          if (suffixed && reply.error == '?') {
            _countSuffix = false;
            (reply, msgs) = await _request('01A4', timeout: const Duration(seconds: 2));
          }
          for (final m in msgs) {
            if (m.source == ecu && m.data.length >= 6 && m.data[0] == 0x41 && m.data[1] == Pids.gear.pid) {
              _misses.remove(Pids.gear.pid);
              return Pids.gear.decode(m.data.sublist(2, 6));
            }
          }
          _miss(Pids.gear.pid);
          return null;
        } on ElmTimeout {
          _miss(Pids.gear.pid);
          return null;
        } finally {
          await _restorePolling();
        }
      });

  bool _fromEngine(EcuMessage m) =>
      m.source == engineEcu || (m.source == '?' && engineEcu == '?');

  String _pickEngine(Map<String, Set<int>> masks) {
    for (final preferred in ['7E8', '10']) {
      if (masks.containsKey(preferred)) return preferred;
    }
    return masks.entries
        .reduce((a, b) => a.value.length >= b.value.length ? a : b)
        .key;
  }

  Future<String?> _readVin() async {
    final (_, msgs) = await _request('0902', timeout: const Duration(seconds: 5));
    final parts = msgs
        .where((m) => m.data.length > 3 && m.data[0] == 0x49 && m.data[1] == 0x02)
        .toList();
    if (parts.isEmpty) return null;
    final engineParts = parts.where(_fromEngine).toList();
    final use = engineParts.isEmpty ? parts : engineParts;
    final bytes = <int>[];
    if (isCan) {
      bytes.addAll(use.first.data.sublist(3));
    } else {
      // Older buses send five messages: 49 02 <seq> + 4 bytes each.
      use.sort((a, b) => a.data[2].compareTo(b.data[2]));
      for (final m in use) {
        bytes.addAll(m.data.sublist(3));
      }
    }
    final text = String.fromCharCodes(
        bytes.where((b) => (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A)));
    if (text.length < 17) return text.isEmpty ? null : text;
    return text.substring(text.length - 17);
  }

  bool isResting(int pid) {
    final until = _restUntil[pid];
    return until != null && DateTime.now().isBefore(until);
  }

  void _miss(int pid) {
    final n = (_misses[pid] ?? 0) + 1;
    _misses[pid] = n;
    if (n >= 3) {
      _misses.remove(pid);
      _restUntil[pid] = DateTime.now().add(const Duration(seconds: 30));
    }
  }

  int _expectedFrames(List<PidDef> defs) {
    final total = 1 + defs.fold<int>(0, (sum, d) => sum + 1 + d.bytes);
    if (total <= 7) return 1;
    return 1 + ((total - 6) / 7).ceil();
  }

  /// Requests the given PIDs and returns decoded values by PID number. PIDs
  /// the car did not answer are simply absent.
  Future<Map<int, double>> poll(List<PidDef> defs) => _mutex.run(() async {
        final out = <int, double>{};
        final want = defs
            .where((d) => supported.isEmpty || supported.contains(d.pid))
            .where((d) => !isResting(d.pid))
            .toList();
        if (want.isEmpty) return out;

        final size = isCan && batching ? maxBatch : 1;
        for (var i = 0; i < want.length; i += size) {
          final chunk = want.sublist(i, (i + size).clamp(0, want.length));
          var cmd = '01${chunk.map((d) => d.hex).join()}';
          final frames = _expectedFrames(chunk);
          final suffixed = _physical && _countSuffix && frames <= 9;
          if (suffixed) cmd = '$cmd$frames';

          ElmReply reply;
          List<EcuMessage> msgs;
          final watch = Stopwatch()..start();
          try {
            (reply, msgs) = await _request(cmd);
            final ms = watch.elapsedMicroseconds / 1000;
            avgRequestMs = avgRequestMs == 0 ? ms : avgRequestMs * 0.8 + ms * 0.2;
            if (suffixed && reply.error == '?') {
              _countSuffix = false; // old clone without the response-count feature
              (reply, msgs) = await _request(cmd.substring(0, cmd.length - 1));
            }
          } on ElmTimeout {
            for (final d in chunk) {
              _miss(d.pid);
            }
            continue;
          }

          final engine = msgs.where((m) =>
              (_fromEngine(m) || _physical) && m.data.isNotEmpty && m.data[0] == 0x41);
          if (engine.isNotEmpty) {
            final ok = _decodeInto(engine.first.data, out);
            if (!ok && chunk.length > 1 && ++_batchFailures >= 3) batching = false;
          }
          for (final d in chunk) {
            if (out.containsKey(d.pid)) {
              _misses.remove(d.pid);
            } else {
              _miss(d.pid);
            }
          }
        }
        return out;
      });

  bool _decodeInto(List<int> data, Map<int, double> out) {
    var i = 1;
    while (i < data.length) {
      final def = Pids.byPid[data[i]];
      if (def == null || i + 1 + def.bytes > data.length) return false;
      out[def.pid] = def.decode(data.sublist(i + 1, i + 1 + def.bytes));
      i += 1 + def.bytes;
    }
    return true;
  }

  Future<DtcReport> readDtcs() => _mutex.run(() async {
        final notes = <String>[];
        final status = <String, MonitorStatus>{};
        final codes = <Dtc>[];
        try {
          await _functional();
          final (_, st) = await _request('0101');
          for (final m in st) {
            if (m.data.length >= 6 && m.data[0] == 0x41 && m.data[1] == 0x01) {
              status[m.source] = MonitorStatus(m.data.sublist(2, 6));
            }
          }
          for (final (mode, kind) in [
            ('03', DtcKind.stored),
            ('07', DtcKind.pending),
            ('0A', DtcKind.permanent),
          ]) {
            final service = 0x40 + int.parse(mode, radix: 16);
            final (reply, msgs) = await _request(mode, timeout: const Duration(seconds: 6));
            if (reply.error == '?') {
              notes.add('${kind.label} codes: not supported by this adapter.');
              continue;
            }
            for (final m in msgs) {
              if (m.data.isEmpty || m.data[0] != service) continue;
              for (final code in parseDtcPayload(m.data, bus)) {
                codes.add(Dtc(code, m.source, kind));
              }
            }
          }
        } finally {
          await _restorePolling();
        }

        FreezeFrameData? ff;
        try {
          ff = await _readFreezeFrame();
        } on ElmTimeout {
          notes.add('Freeze frame could not be read.');
        }
        return DtcReport(
            time: DateTime.now(),
            status: status,
            codes: codes,
            freezeFrame: ff,
            notes: notes);
      });

  Future<FreezeFrameData?> _readFreezeFrame() async {
    final (_, head) = await _request('020200');
    final m = head.where((m) =>
        _fromEngine(m) || _physical).where((m) =>
        m.data.length >= 5 && m.data[0] == 0x42 && m.data[1] == 0x02);
    if (m.isEmpty) return null;
    final d = m.first.data;
    if (d[3] == 0 && d[4] == 0) return null;
    final values = <PidDef, double>{};
    for (final def in [Pids.rpm, Pids.speed, Pids.coolant, Pids.load, Pids.stftB1, Pids.ltftB1, Pids.map, Pids.iat]) {
      final (_, msgs) = await _request('02${def.hex}00');
      final r = msgs.where((m) =>
          m.data.length >= 3 + def.bytes && m.data[0] == 0x42 && m.data[1] == def.pid);
      if (r.isNotEmpty) {
        values[def] = def.decode(r.first.data.sublist(3, 3 + def.bytes));
      }
    }
    return FreezeFrameData(decodeDtc(d[3], d[4]), values);
  }

  /// Mode 04: clears codes, freeze frames and readiness monitors on every
  /// module that accepts it.
  Future<ClearResult> clearDtcs() => _mutex.run(() async {
        try {
          await _functional();
          final (reply, msgs) =
              await _request('04', timeout: const Duration(seconds: 8));
          final acks = [
            for (final m in msgs)
              if (m.data.isNotEmpty && m.data[0] == 0x44) m.source,
          ];
          String? refused;
          for (final m in msgs) {
            if (m.data.length >= 3 && m.data[0] == 0x7F && m.data[1] == 0x04) {
              refused = m.data[2] == 0x22
                  ? 'The car refused: conditions not correct. Turn the engine off, leave the ignition on, and try again.'
                  : 'The car refused the clear request (code ${_hex2(m.data[2])}).';
            }
          }
          if (acks.isEmpty && refused == null) {
            refused = reply.error == null
                ? 'No module confirmed the clear.'
                : ObdSession.explainError(reply.error);
          }
          return ClearResult(acks, refused);
        } finally {
          await _restorePolling();
        }
      });

  Future<void> close() => elm.close();
}
