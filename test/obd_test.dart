import 'package:apex_obd/obd/dtc.dart';
import 'package:apex_obd/obd/elm327.dart';
import 'package:apex_obd/obd/frames.dart';
import 'package:apex_obd/obd/obd_session.dart';
import 'package:apex_obd/obd/pids.dart';
import 'package:apex_obd/obd/transport/demo_transport.dart';
import 'package:apex_obd/sim/demo_car.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('frame parsing', () {
    test('11-bit CAN single frames from two ECUs', () {
      final msgs = parseMessages(
          ['7E8064100BE3FA813', '7E906410080000001'], Bus.can11);
      expect(msgs, hasLength(2));
      expect(msgs[0].source, '7E8');
      expect(msgs[0].data, [0x41, 0x00, 0xBE, 0x3F, 0xA8, 0x13]);
      expect(msgs[1].source, '7E9');
    });

    test('11-bit CAN multi-frame VIN reassembles and drops padding', () {
      final msgs = parseMessages([
        '7E81014490201315A56',
        '7E8214437393830313233',
        '7E82234353637383930',
      ], Bus.can11);
      expect(msgs, hasLength(1));
      final vinBytes = msgs.single.data.sublist(3);
      expect(String.fromCharCodes(vinBytes), '1ZVD7980123456789');
    });

    test('29-bit CAN uses the last header byte as source', () {
      final msgs = parseMessages(['18DAF11003410D32'], Bus.can29);
      expect(msgs.single.source, '10');
      expect(msgs.single.data, [0x41, 0x0D, 0x32]);
    });

    test('legacy bus strips header and checksum', () {
      final msgs = parseMessages(['486B10410C1AF8AA'], Bus.legacy);
      expect(msgs.single.source, '10');
      expect(msgs.single.data, [0x41, 0x0C, 0x1A, 0xF8]);
    });

    test('headerless multi-frame layout', () {
      final msgs = parseMessages(
          ['014', '0: 49 02 01 31 5A 56', '1: 44 37 39 38 30 31 32', '2: 33 34 35 36 37 38 39'],
          Bus.can11);
      expect(String.fromCharCodes(msgs.single.data.sublist(3)), '1ZVD7980123456789');
    });
  });

  group('reply cleaning', () {
    test('drops echo and SEARCHING, keeps data', () {
      final r = cleanReply('0100', '0100\rSEARCHING...\r7E8064100BE3FA813\r\r');
      expect(r.lines, ['7E8064100BE3FA813']);
      expect(r.ok, isTrue);
    });
    test('recognises NO DATA and ?', () {
      expect(cleanReply('015E', 'NO DATA\r\r').isNoData, isTrue);
      expect(cleanReply('ATXX', '?\r\r').error, '?');
    });
  });

  group('PIDs and DTCs', () {
    test('decoding', () {
      expect(Pids.rpm.decode([0x1A, 0xF8]), 1726);
      expect(Pids.coolant.decode([0x7B]), 83);
      expect(Pids.voltage.decode([0x37, 0x6E]), closeTo(14.19, 0.01));
      expect(Pids.odometer.decode([0x00, 0x07, 0x5C, 0x0A]), closeTo(48231.4, 0.01));
    });
    test('support mask', () {
      final s = Pids.decodeMask(0, [0xBE, 0x1F, 0xA8, 0x13]);
      expect(s, containsAll([0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0C, 0x0D, 0x20]));
      expect(s.contains(0x02), isFalse);
    });
    test('DTC decode and CAN payload', () {
      expect(decodeDtc(0x03, 0x01), 'P0301');
      expect(decodeDtc(0xC1, 0x00), 'U0100');
      expect(parseDtcPayload([0x43, 0x02, 0x03, 0x01, 0x04, 0x20], Bus.can11),
          ['P0301', 'P0420']);
      expect(parseDtcPayload([0x43, 0x03, 0x01, 0x00, 0x00, 0x00, 0x00], Bus.legacy),
          ['P0301']);
      expect(describeDtc('P0304'), 'Cylinder 4 misfire detected');
      expect(describeDtc('P1234'), contains('Manufacturer-specific'));
    });
  });

  group('end to end against the demo car', () {
    late DemoCar car;
    late Elm327 elm;
    late ObdSession session;
    var clock = Duration.zero;

    setUp(() async {
      clock = Duration.zero;
      car = DemoCar(elapsed: () => clock);
      final transport = DemoTransport(car, fast: true);
      await transport.open();
      elm = Elm327(transport)..attach();
      session = ObdSession(elm);
      await session.initialize((_) {});
    });

    tearDown(() => session.close());

    test('initialisation learns protocol, ECUs, PIDs and VIN', () {
      expect(session.protocol, 6);
      expect(session.bus, Bus.can11);
      expect(session.engineEcu, '7E8');
      expect(session.ecus, containsAll(['7E8', '7E9']));
      expect(session.supported, containsAll([0x0C, 0x0D, 0x05, 0x42, 0xA6]));
      expect(session.supported.contains(0x5E), isFalse);
      expect(session.vin, 'APEXDEMO000000001');
    });

    test('batched polling returns plausible values', () async {
      clock = const Duration(seconds: 20);
      final values = await session.poll(
          [Pids.rpm, Pids.speed, Pids.throttle, Pids.coolant, Pids.maf, Pids.voltage, Pids.odometer]);
      expect(values.keys, containsAll([0x0C, 0x0D, 0x11, 0x05, 0x10, 0x42, 0xA6]));
      expect(values[0x0C]!, inInclusiveRange(800, 7500));
      expect(values[0x42]!, closeTo(14.2, 0.2));
      expect(values[0xA6]!, greaterThan(48231));
    });

    test('unsupported PIDs are skipped', () async {
      final values = await session.poll([Pids.fuelRate]);
      expect(values, isEmpty);
    });

    test('reads, then clears, fault codes', () async {
      final report = await session.readDtcs();
      expect(report.milOn, isTrue);
      final codes = {for (final d in report.codes) '${d.kind.name}:${d.code}'};
      expect(codes, containsAll(['stored:P0301', 'stored:P0420', 'pending:P0171', 'permanent:P0420']));
      expect(report.freezeFrame?.dtc, 'P0301');
      expect(report.freezeFrame?.values[Pids.rpm], 2140);
      expect(report.status['7E8']!.monitors, isNotEmpty);

      final clear = await session.clearDtcs();
      expect(clear.success, isTrue);
      expect(clear.acknowledged, containsAll(['7E8', '7E9']));

      final after = await session.readDtcs();
      expect(after.milOn, isFalse);
      expect(after.codes.map((d) => d.code), ['P0420']); // permanent stays
      expect(after.codes.single.kind, DtcKind.permanent);

      // Polling still works after the header switches.
      final values = await session.poll([Pids.rpm]);
      expect(values.containsKey(0x0C), isTrue);
    });
  });
}
