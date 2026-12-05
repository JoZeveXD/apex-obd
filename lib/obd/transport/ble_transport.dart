import 'dart:async';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import 'transport.dart';

/// Bluetooth LE ELM327 adapters expose a serial-over-GATT "UART" service.
/// There is no single standard UUID, so known families are tried first and
/// then any service with a writable and a notifying characteristic.
class BleTransport implements ObdTransport {
  BleTransport(this.deviceId, this.name);

  final String deviceId;
  final String name;

  static const _preferred = [
    '0000fff0-0000-1000-8000-00805f9b34fb', // Vgate, many clones
    '0000ffe0-0000-1000-8000-00805f9b34fb', // HM-10 style clones
    '6e400001-b5a3-f393-e0a9-e50e24dcca9e', // Nordic UART
    '000018f0-0000-1000-8000-00805f9b34fb', // some "OBDII" clones
  ];

  static const _ignored = {
    '00001800-0000-1000-8000-00805f9b34fb', // GAP
    '00001801-0000-1000-8000-00805f9b34fb', // GATT
    '0000180a-0000-1000-8000-00805f9b34fb', // device information
    '0000180f-0000-1000-8000-00805f9b34fb', // battery
  };

  String? _service;
  String? _writeChar;
  String? _notifyChar;
  bool _writeWithResponse = true;
  int _chunk = 20;
  StreamSubscription<Uint8List>? _valueSub;
  StreamSubscription<bool>? _connSub;
  final _input = StreamController<List<int>>.broadcast();

  @override
  TransportKind get kind => TransportKind.ble;

  @override
  String get description => 'Bluetooth LE ${name.isEmpty ? deviceId : name}';

  @override
  Stream<List<int>> get input => _input.stream;

  @override
  Future<void> open() async {
    await UniversalBle.connect(deviceId, timeout: const Duration(seconds: 15));
    _connSub = UniversalBle.connectionStream(deviceId).listen((connected) {
      if (!connected && !_input.isClosed) _input.close();
    });

    final services = await UniversalBle.discoverServices(deviceId);
    _pickUart(services);
    if (_service == null) {
      await close();
      throw StateError(
          'This device has no serial (UART) service. Is it an OBD adapter?');
    }

    try {
      final mtu = await UniversalBle.requestMtu(deviceId, 185);
      _chunk = (mtu - 3).clamp(20, 180);
    } catch (_) {
      _chunk = 20;
    }

    _valueSub = UniversalBle.characteristicValueStream(deviceId, _notifyChar!,
            serviceId: _service)
        .listen(_input.add);
    await UniversalBle.subscribeNotifications(
        deviceId, _service!, _notifyChar!);
  }

  void _pickUart(List<BleService> services) {
    int rank(BleService s) {
      final i = _preferred.indexOf(s.uuid.toLowerCase());
      return i < 0 ? _preferred.length : i;
    }

    final ordered = services
        .where((s) => !_ignored.contains(s.uuid.toLowerCase()))
        .toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));

    for (final s in ordered) {
      BleCharacteristic? write;
      BleCharacteristic? notify;
      for (final c in s.characteristics) {
        final p = c.properties;
        if (notify == null &&
            (p.contains(CharacteristicProperty.notify) ||
                p.contains(CharacteristicProperty.indicate))) {
          notify = c;
        }
        if (write == null &&
            (p.contains(CharacteristicProperty.write) ||
                p.contains(CharacteristicProperty.writeWithoutResponse))) {
          write = c;
        }
      }
      if (write != null && notify != null) {
        _service = s.uuid;
        _writeChar = write.uuid;
        _notifyChar = notify.uuid;
        _writeWithResponse =
            write.properties.contains(CharacteristicProperty.write);
        return;
      }
    }
  }

  @override
  Future<void> write(List<int> bytes) async {
    for (var i = 0; i < bytes.length; i += _chunk) {
      final end = (i + _chunk).clamp(0, bytes.length);
      await UniversalBle.write(
        deviceId,
        _service!,
        _writeChar!,
        Uint8List.fromList(bytes.sublist(i, end)),
        withoutResponse: !_writeWithResponse,
      );
    }
  }

  @override
  Future<void> close() async {
    await _valueSub?.cancel();
    await _connSub?.cancel();
    _valueSub = null;
    _connSub = null;
    try {
      await UniversalBle.disconnect(deviceId);
    } catch (_) {}
    if (!_input.isClosed) await _input.close();
  }
}

/// A device seen while scanning.
class BleFound {
  BleFound(this.id, this.name, this.rssi);
  final String id;
  final String name;
  final int? rssi;

  /// Names OBD adapters commonly advertise. Used only to sort the list.
  bool get looksLikeObd => RegExp(
          r'OBD|ELM|VLINK|V-LINK|VGATE|ICAR|KONNWEI|VEEPEAK|CARISTA|LELINK|OBDLINK|ANDROID-VLINK|IOS-VLINK',
          caseSensitive: false)
      .hasMatch(name);
}

class BleScanner {
  final _found = <String, BleFound>{};
  final _updates = StreamController<List<BleFound>>.broadcast();
  StreamSubscription<BleDevice>? _sub;

  Stream<List<BleFound>> get updates => _updates.stream;

  /// Throws if permissions are refused or Bluetooth is off.
  Future<void> start() async {
    await UniversalBle.requestPermissions();
    final state = await UniversalBle.getBluetoothAvailabilityState();
    if (state != AvailabilityState.poweredOn) {
      throw StateError('Bluetooth is off. Turn it on and try again.');
    }
    _found.clear();
    _sub = UniversalBle.scanStream.listen((d) {
      // Unnamed devices are almost never OBD adapters; they sort last.
      final name = d.name ?? '';
      _found[d.deviceId] = BleFound(d.deviceId, name, d.rssi);
      final list = _found.values.toList()
        ..sort((a, b) {
          if (a.looksLikeObd != b.looksLikeObd) return a.looksLikeObd ? -1 : 1;
          if (a.name.isEmpty != b.name.isEmpty) return a.name.isEmpty ? 1 : -1;
          return (b.rssi ?? -200).compareTo(a.rssi ?? -200);
        });
      _updates.add(list);
    });
    await UniversalBle.startScan();
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    await _updates.close();
  }
}
