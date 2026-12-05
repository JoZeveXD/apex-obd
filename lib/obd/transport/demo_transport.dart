import 'dart:async';
import 'dart:convert';

import '../../sim/demo_car.dart';
import '../../sim/elm_emulator.dart';
import 'transport.dart';

/// An in-memory link to [ElmEmulator]. Replies arrive after a realistic delay
/// and in small chunks, the way a Bluetooth adapter delivers them.
class DemoTransport implements ObdTransport {
  DemoTransport(this.car, {this.fast = false}) : emulator = ElmEmulator(car);

  final DemoCar car;
  final ElmEmulator emulator;

  /// Skips the artificial delays; used by tests.
  final bool fast;

  final _input = StreamController<List<int>>.broadcast();
  final _line = StringBuffer();
  Future<void> _outbox = Future.value();
  bool _open = false;

  @override
  TransportKind get kind => TransportKind.demo;

  @override
  String get description => 'Demo car (simulated ELM327)';

  @override
  Stream<List<int>> get input => _input.stream;

  @override
  Future<void> open() async {
    _open = true;
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (!_open) throw StateError('Demo link closed');
    for (final ch in ascii.decode(bytes, allowInvalid: true).split('')) {
      if (ch == '\r') {
        final reply = emulator.handle(_line.toString());
        _line.clear();
        _deliver(reply);
      } else {
        _line.write(ch);
      }
    }
  }

  void _deliver(EmulatorReply reply) {
    _outbox = _outbox.then((_) async {
      if (!fast) await Future<void>.delayed(Duration(milliseconds: reply.delayMs));
      final bytes = ascii.encode(reply.text);
      for (var i = 0; i < bytes.length; i += 20) {
        if (!_open) return;
        _input.add(bytes.sublist(i, (i + 20).clamp(0, bytes.length)));
      }
    });
  }

  @override
  Future<void> close() async {
    _open = false;
    if (!_input.isClosed) await _input.close();
  }
}
