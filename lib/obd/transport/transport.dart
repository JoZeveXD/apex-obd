import 'dart:async';

enum TransportKind { demo, wifi, ble }

/// A byte pipe to an ELM327 adapter. Framing and commands live in `Elm327`.
abstract class ObdTransport {
  TransportKind get kind;
  String get description;

  /// Bytes from the adapter. Closes (or errors) when the link drops.
  Stream<List<int>> get input;

  Future<void> open();
  Future<void> write(List<int> bytes);
  Future<void> close();
}

/// What the user picked on the connect screen; enough to reconnect later.
class TransportSpec {
  const TransportSpec.demo()
      : kind = TransportKind.demo,
        address = '',
        name = 'Demo car',
        port = 0;
  const TransportSpec.wifi(this.address, this.port)
      : kind = TransportKind.wifi,
        name = 'Wi-Fi adapter';
  const TransportSpec.ble(this.address, this.name)
      : kind = TransportKind.ble,
        port = 0;

  final TransportKind kind;
  final String address;
  final String name;
  final int port;

  String get label => switch (kind) {
        TransportKind.demo => 'Demo car',
        TransportKind.wifi => '$address:$port',
        TransportKind.ble => name.isEmpty ? address : name,
      };

  Map<String, Object> toJson() =>
      {'kind': kind.name, 'address': address, 'name': name, 'port': port};

  static TransportSpec? fromJson(Map<String, dynamic> j) {
    switch (j['kind']) {
      case 'wifi':
        return TransportSpec.wifi(j['address'] as String, j['port'] as int);
      case 'ble':
        return TransportSpec.ble(j['address'] as String, j['name'] as String);
      case 'demo':
        return const TransportSpec.demo();
    }
    return null;
  }
}
