import 'dart:async';
import 'dart:io';

import 'transport.dart';

/// Wi-Fi ELM327 adapters are a plain TCP socket, usually 192.168.0.10:35000.
/// The same transport reaches `tool/elm327_sim.py` on a laptop.
class WifiTransport implements ObdTransport {
  WifiTransport(this.host, this.port);

  static const defaultHost = '192.168.0.10';
  static const defaultPort = 35000;

  final String host;
  final int port;
  Socket? _socket;
  final _input = StreamController<List<int>>.broadcast();

  @override
  TransportKind get kind => TransportKind.wifi;

  @override
  String get description => 'Wi-Fi $host:$port';

  @override
  Stream<List<int>> get input => _input.stream;

  @override
  Future<void> open() async {
    final socket =
        await Socket.connect(host, port, timeout: const Duration(seconds: 6));
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    socket.listen(
      _input.add,
      onError: (Object e) {
        if (!_input.isClosed) _input.addError(e);
        _input.close();
      },
      onDone: () => _input.close(),
      cancelOnError: true,
    );
  }

  @override
  Future<void> write(List<int> bytes) async {
    final socket = _socket;
    if (socket == null) throw const SocketException('Not connected');
    socket.add(bytes);
    await socket.flush();
  }

  @override
  Future<void> close() async {
    final socket = _socket;
    _socket = null;
    try {
      await socket?.close();
    } catch (_) {}
    socket?.destroy();
    if (!_input.isClosed) await _input.close();
  }
}
