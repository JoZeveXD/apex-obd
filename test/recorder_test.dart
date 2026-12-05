import 'dart:io';

import 'package:apex_obd/gps/geo.dart';
import 'package:apex_obd/logging/recorder.dart';
import 'package:apex_obd/sim/demo_car.dart';
import 'package:apex_obd/track/lap_timer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('apex_rec');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('records a demo session to CSV + summary, lists and deletes it', () async {
    var clock = Duration.zero;
    final car = DemoCar(elapsed: () => clock);
    final line = StartLine(
        name: 'Demo', lat: car.startLineLat, lon: car.startLineLon, bearing: car.startLineHeading);
    final timer = LapTimer()..line = line;
    final rec = Recorder();
    await rec.start(obdColumns: ['rpm', 'speed', 'fuel_flow'], source: 'Demo car', vin: 'X', track: line);

    final t0 = DateTime(2026, 12, 2, 12);
    for (var i = 0; i < 5 * 150; i++) {
      // 150 s at 5 Hz
      clock += const Duration(milliseconds: 200);
      car.update();
      final now = t0.add(clock);
      final fix = GpsFix(time: now, lat: car.lat, lon: car.lon, speedMps: car.speedKmh / 3.6);
      final lap = timer.addFix(fix);
      if (lap != null) rec.addLap(lap);
      final fuel = car.mafGs / (14.7 * car.lambda) / 745 * 3600;
      rec.sample(
        now: now,
        fix: fix,
        obd: {'rpm': car.rpm, 'speed': car.speedKmh, 'fuel_flow': fuel},
        lap: timer.currentLapNumber,
        fuelLph: fuel,
      );
    }
    final summary = (await rec.stop())!;
    expect(rec.recording, isFalse);
    expect(summary.laps.length, 2);
    expect(summary.distanceKm, closeTo(4.6, 0.6));
    expect(summary.duration.inSeconds, closeTo(150, 1));
    expect((summary.stats['fuelL'] as num), greaterThan(0));

    final csv = File(summary.csvPath!).readAsLinesSync();
    expect(csv.first, startsWith('time_s,utc,lat,lon'));
    expect(csv.first, endsWith('rpm,speed,fuel_flow'));
    expect(csv.length, 5 * 150 + 1);

    final listed = await SessionStore.list();
    expect(listed.single.id, summary.id);
    expect(listed.single.laps.map((l) => l.time.inMilliseconds),
        summary.laps.map((l) => l.time.inMilliseconds));
    expect(listed.single.path.length, greaterThan(100));
    expect(listed.single.track?.name, 'Demo');

    await SessionStore.delete(listed.single);
    expect(await SessionStore.list(), isEmpty);
  });
}
