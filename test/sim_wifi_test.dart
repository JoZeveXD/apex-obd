// Talks to tool/elm327_sim.py over a real TCP socket using the app's Wi-Fi
// transport. Skipped unless SIM_PORT is set:
//
//   python3 tool/elm327_sim.py --host 127.0.0.1 --port 35099 &
//   SIM_PORT=35099 flutter test test/sim_wifi_test.dart
import 'dart:io';

import 'package:apex_obd/obd/elm327.dart';
import 'package:apex_obd/obd/frames.dart';
import 'package:apex_obd/obd/obd_session.dart';
import 'package:apex_obd/obd/pids.dart';
import 'package:apex_obd/obd/transport/wifi_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final port = int.tryParse(Platform.environment['SIM_PORT'] ?? '');

  test('full session over Wi-Fi against the Python simulator', () async {
    final transport = WifiTransport('127.0.0.1', port!);
    await transport.open();
    final elm = Elm327(transport)..attach();
    final session = ObdSession(elm);
    final steps = <String>[];
    await session.initialize(steps.add);
    expect(session.bus, Bus.can11);
    expect(session.vin, 'SIMULATOR00000042');
    expect(session.supported, containsAll([0x0C, 0x0D, 0xA6]));

    for (var i = 0; i < 20; i++) {
      final v = await session.poll([Pids.rpm, Pids.speed, Pids.throttle, Pids.maf, Pids.coolant]);
      expect(v.keys, containsAll([0x0C, 0x0D]));
    }
    final report = await session.readDtcs();
    expect(report.codes.map((d) => d.code), containsAll(['P0301', 'P0420', 'P0171']));
    final clear = await session.clearDtcs();
    expect(clear.success, isTrue);
    await session.close();
  }, skip: port == null ? 'set SIM_PORT to run against tool/elm327_sim.py' : false);
}
