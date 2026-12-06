/// Owns the connection, the poll loop, GPS, the lap timer and the recorder.
/// Screens read from it and call its methods; nothing else talks to the car.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../gps/geo.dart';
import '../gps/gps_service.dart';
import '../logging/recorder.dart';
import '../logging/trip_stats.dart';
import '../obd/gear_estimator.dart';
import '../obd/gforce.dart';
import '../obd/elm327.dart';
import '../obd/live_data.dart';
import '../obd/metrics.dart';
import '../obd/obd_session.dart';
import '../obd/pids.dart';
import '../obd/transport/ble_transport.dart';
import '../obd/transport/demo_transport.dart';
import '../obd/transport/transport.dart';
import '../obd/transport/wifi_transport.dart';
import '../sim/demo_car.dart';
import '../track/lap_timer.dart';
import 'settings.dart';

enum LinkState { idle, connecting, connected, reconnecting, failed }

class AppController extends ChangeNotifier {
  AppController(this.settings) {
    live.displacementL = settings.displacementL;
    lapTimer.minLap = Duration(seconds: settings.minLapSeconds);
    lapTimer.line = settings.activeLine;
    settings.addListener(_onSettings);
    _fixSub = gps.fixes.listen(_onFix);
  }

  final Settings settings;
  final live = LiveData();
  final gps = GpsService();
  final recorder = Recorder();
  final lapTimer = LapTimer();

  /// Bumped on every GPS fix and lap, so the track screen can rebuild.
  final lapTick = ValueNotifier<int>(0);

  LinkState state = LinkState.idle;
  String? message;
  final List<String> progress = [];
  TransportSpec? spec;
  ObdSession? session;
  DemoCar? demoCar;

  DtcReport? dtcReport;
  String? dtcError;
  bool dtcBusy = false;

  int _generation = 0;
  int _reconnectAttempts = 0;
  int get reconnectAttempt => _reconnectAttempts;

  /// Metrics the dash shows, set by the dash (or by a page that previews
  /// dashes). Only these are polled (plus what recording needs), so fewer
  /// gauges means a faster refresh. Null: the default dashboard set.
  List<String>? screenKeys;

  /// Whether the dash is being drawn on the Android Auto screen (and the
  /// phone screen is closed); set by [CarBridge].
  final carMode = ValueNotifier<bool>(false);

  /// The installed version ("0.4.0"), shown on the menu; null if unknown.
  String? version;

  /// Gear learned from the RPM/speed ratio (see [GearEstimator]).
  final gears = GearEstimator();

  /// Running totals since connecting: trip time, distance, consumption.
  TripStats liveTrip = TripStats();

  /// Fuel used in the lap in progress, and in recent completed laps.
  double lapFuelL = 0;
  final List<double> lapFuels = [];
  DateTime? _lastFuelAt;

  /// Average fuel per lap over the last three laps, if known.
  double? get fuelPerLapL {
    if (lapFuels.isEmpty) return null;
    final recent = lapFuels.length > 3 ? lapFuels.sublist(lapFuels.length - 3) : lapFuels;
    return recent.reduce((a, b) => a + b) / recent.length;
  }

  /// Litres in the tank, from the level sensor and the tank size setting.
  double? get fuelLeftL {
    final level = live.fresh('fuel_level');
    final tank = settings.tankL;
    return level == null || tank == null ? null : level / 100 * tank;
  }

  /// The gear the car reports itself (PID A4), 0 being neutral. Null when it
  /// doesn't, or sends a value this app can't read (reverse isn't defined).
  int? get reportedGear {
    final g = live.fresh('gear');
    return g == null || g < 0 || g > 10 ? null : g.round();
  }

  /// The gear: the car's own reading when it gives one, otherwise the one
  /// learned from RPM and speed. Null when unknown.
  int? get currentGear {
    final reported = reportedGear;
    if (reported != null) return reported;
    final rpm = live.fresh('rpm'), speed = live.fresh('speed');
    if (rpm == null || speed == null) return null;
    return gears.gearFor(rpm: rpm, speedKmh: speed);
  }

  /// [currentGear] as the dashes show it: "N" for neutral. Null when unknown.
  String? get gearText {
    final g = currentGear;
    return g == null ? null : (g == 0 ? 'N' : '$g');
  }

  /// Whether the dash on screen shows the gear (its keys include `gear`).
  /// Whether any gauge is still gliding to its newest reading, so the dash
  /// should keep drawing frames (see lib/obd/glide.dart).
  bool gaugesMoving([DateTime? now]) {
    now ??= DateTime.now();
    return live.gliding(now) || gforce.moving(now);
  }

  bool get _gearOnScreen => screenKeys?.contains('gear') ?? false;

  /// G-force from speed changes and GPS heading rate.
  final gforce = GForce();

  /// Last 30 s of a few signals, for history traces.
  final history = TraceHistory();

  /// Which signals [history] keeps; set by the dash that draws the traces.
  List<String> historyKeys = const ['rpm', 'boost', 'throttle'];

  /// Highest value seen per metric since the last [resetPeaks], for the
  /// metrics in [peakKeys] and whatever the dash is showing.
  final Map<String, double> peaks = {};
  static const peakKeys = ['boost', 'oil_temp', 'coolant', 'iat', 'voltage', 'rpm', 'speed'];

  void resetPeaks() {
    peaks.clear();
    gforce.resetMax();
    notifyListeners();
  }

  /// Which tab of the Premium MFD is showing (ENGINE, DRIVING, HISTORY).
  int premiumTab = 0;

  Timer? _recordTimer;
  StreamSubscription<GpsFix>? _fixSub;
  final List<GpsFix> _recentFixes = [];

  bool get connected => state == LinkState.connected;
  bool get isDemo => spec?.kind == TransportKind.demo && state != LinkState.idle;

  static const recordColumns = [
    'rpm', 'speed', 'throttle', 'pedal', 'load', 'coolant', 'iat', 'map',
    'maf', 'timing', 'cmd_lambda', 'stft1', 'ltft1', 'voltage', 'oil_temp',
    'fuel_level', 'fuel_flow',
  ];

  void _onSettings() {
    live.displacementL = settings.displacementL;
    lapTimer.minLap = Duration(seconds: settings.minLapSeconds);
    notifyListeners();
  }

  // ------------------------------------------------------------ connection --

  ObdTransport _transportFor(TransportSpec spec) {
    switch (spec.kind) {
      case TransportKind.demo:
        final car = DemoCar();
        demoCar = car;
        return DemoTransport(car);
      case TransportKind.wifi:
        return WifiTransport(spec.address, spec.port);
      case TransportKind.ble:
        return BleTransport(spec.address, spec.name);
    }
  }

  void _progress(String step) {
    progress.add(step);
    notifyListeners();
  }

  Future<bool> connect(TransportSpec target, {bool isReconnect = false}) async {
    await _teardown(keepRecording: true, keepValues: isReconnect);
    final gen = ++_generation;
    spec = target;
    state = isReconnect ? LinkState.reconnecting : LinkState.connecting;
    message = null;
    progress.clear();
    notifyListeners();

    if (!isReconnect) {
      // A new connection may be a different car: start learning afresh.
      liveTrip = TripStats();
      gears.reset();
      gforce.reset();
      history.clear();
      peaks.clear();
      lapFuels.clear();
      lapFuelL = 0;
    }

    ObdTransport? transport;
    try {
      transport = _transportFor(target);
      _progress('Opening ${transport.description}');
      await transport.open().timeout(const Duration(seconds: 20));
      final elm = Elm327(transport)..attach();
      elm.onLinkLost = (_) => _onLinkLost(gen);
      final s = ObdSession(elm);
      await s.initialize(_progress);
      if (gen != _generation) {
        await s.close();
        return false;
      }
      session = s;
      state = LinkState.connected;
      _reconnectAttempts = 0;
      settings.setLastAdapter(target);
      // Gears learned on earlier drives of this car (by VIN).
      _gearCar = s.vin ?? 'adapter:${target.label}';
      if (!isReconnect) gears.restore(settings.gearProfile(_gearCar!));
      if (target.kind == TransportKind.demo) {
        final car = demoCar!;
        await gps.startDemo(car);
        lapTimer.line = StartLine(
            name: 'Demo circuit',
            lat: car.startLineLat,
            lon: car.startLineLon,
            bearing: car.startLineHeading);
      }
      _setWakelock();
      notifyListeners();
      unawaited(_pollLoop(gen));
      return true;
    } catch (e) {
      if (gen != _generation) return false;
      try {
        await transport?.close();
      } catch (_) {}
      demoCar = null;
      state = LinkState.failed;
      message = _friendly(e);
      notifyListeners();
      return false;
    }
  }

  String _friendly(Object e) {
    if (e is ElmException) return e.message;
    if (e is TimeoutException) return 'Timed out opening the connection.';
    final text = e.toString();
    if (text.contains('SocketException') || text.contains('Connection refused')) {
      return 'Could not reach the adapter. Check you are on its Wi-Fi network and the address is right.';
    }
    if (e is StateError) return e.message;
    return text;
  }

  void _onLinkLost(int gen) {
    if (gen != _generation || state != LinkState.connected) return;
    final lost = session;
    session = null;
    live.pause(); // keep the last readings on screen, dimmed
    lost?.close().catchError((_) {});
    final target = spec;
    if (target == null || target.kind == TransportKind.demo) {
      _fail('Connection to the adapter was lost.');
      return;
    }
    _reconnectAttempts = 0;
    _scheduleReconnect(target);
  }

  /// Up to three attempts, three seconds apart. Recording carries on in the
  /// meantime (GPS keeps logging; OBD columns are blank until it is back).
  void _scheduleReconnect(TransportSpec target) {
    if (_reconnectAttempts >= 3) {
      _fail('Connection lost, and 3 reconnect attempts failed. Check the adapter and connect again.');
      return;
    }
    _reconnectAttempts++;
    final gen = ++_generation;
    state = LinkState.reconnecting;
    message = 'Connection lost. Reconnecting (attempt $_reconnectAttempts of 3)…';
    notifyListeners();
    Future<void>.delayed(const Duration(seconds: 3), () async {
      if (gen != _generation) return; // the user disconnected or picked another adapter
      final ok = await connect(target, isReconnect: true);
      if (!ok && state == LinkState.failed && identical(spec, target)) {
        _scheduleReconnect(target);
      }
    });
  }

  void _fail(String why) {
    state = LinkState.failed;
    message = why;
    _setWakelock();
    notifyListeners();
  }

  Future<void> _teardown({required bool keepRecording, bool keepValues = false}) async {
    _generation++;
    _saveGears();
    final s = session;
    session = null;
    final wasDemo = demoCar != null;
    if (gps.demo) await gps.stop();
    demoCar = null;
    dtcReport = null;
    keepValues ? live.pause() : live.clear();
    // Only leaving demo mode swaps the line back; a real reconnect must not
    // wipe the laps of the session in progress.
    if (wasDemo) {
      lapTimer.line = settings.activeLine;
      trail.clear();
    }
    try {
      await s?.close();
    } catch (_) {}
    if (!keepRecording && recorder.recording) await stopRecording();
  }

  Future<void> disconnect() async {
    await _teardown(keepRecording: true);
    state = LinkState.idle;
    message = null;
    _setWakelock();
    notifyListeners();
  }

  void _setWakelock() {
    final on = connected || recorder.recording;
    try {
      WakelockPlus.toggle(enable: on).catchError((_) {});
    } catch (_) {}
  }

  // ------------------------------------------------------------- polling --

  List<PidDef> _wantedPids(ObdSession s) {
    final keys = <String>{
      'rpm', 'speed', 'throttle', 'coolant',
      ...?screenKeys,
      if (screenKeys == null) ...settings.dashboard,
      if (recorder.recording) ...recordColumns,
    };
    final out = <PidDef>{};
    for (final k in keys) {
      final m = Metrics.byKey[k];
      if (m == null) continue;
      if (m.pid != null) {
        out.add(m.pid!);
      } else {
        out.addAll(m.requires);
      }
    }
    // The car's own gear, when the engine reports it (another module's is
    // read separately in the poll loop).
    if (_gearOnScreen && s.gearEcu != null && s.gearEcu == s.engineEcu) out.add(Pids.gear);
    return out
        .where((p) => s.supported.contains(p.pid) && !s.isResting(p.pid))
        .toList();
  }

  Future<void> _pollLoop(int gen) async {
    var cycle = 0;
    while (gen == _generation && session != null) {
      final s = session!;
      final wanted = _wantedPids(s);
      final fast = wanted.where((p) => p.fast).toList();
      final slow = wanted.where((p) => !p.fast).toList();
      final batch = <PidDef>[...fast];
      if (slow.isNotEmpty) {
        batch.add(slow[cycle % slow.length]);
        if (fast.isEmpty && slow.length > 1) batch.add(slow[(cycle + 1) % slow.length]);
      }
      if (batch.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        continue;
      }
      try {
        final values = await s.poll(batch);
        // The transmission's gear reading costs a request of its own (and a
        // header change each way), so every other cycle.
        if (_gearOnScreen && s.gearEcu != null && s.gearEcu != s.engineEcu && cycle.isEven) {
          final g = await s.readGear();
          if (g != null) values[Pids.gear.pid] = g;
        }
        if (gen != _generation) break;
        final now = DateTime.now();
        live.update(values, now);
        _afterPoll(now);
      } on LinkLost {
        break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      cycle++;
      await Future<void>.delayed(Duration.zero);
    }
  }

  // ----------------------------------------------------------------- GPS --

  /// Starts the phone GPS unless the demo car is providing positions.
  Future<void> ensureGps() async {
    if (gps.running) return;
    if (isDemo && demoCar != null) {
      await gps.startDemo(demoCar!);
    } else {
      await gps.startDevice();
    }
  }

  /// Recent positions for the live map.
  final List<(double, double)> trail = [];

  void _onFix(GpsFix fix) {
    _recentFixes.add(fix);
    if (_recentFixes.length > 20) _recentFixes.removeAt(0);
    trail.add((fix.lat, fix.lon));
    gforce.addFix(fix);
    if (trail.length > 3000) trail.removeRange(0, trail.length - 3000);
    final lap = lapTimer.addFix(fix);
    if (lap != null) {
      recorder.addLap(lap);
      if (lapFuelL > 0) lapFuels.add(lapFuelL);
      lapFuelL = 0;
    }
    lapTick.value++;
  }

  /// Direction of travel from recent fixes, if the car has moved enough.
  double? currentBearing() {
    final f = gps.fix;
    if (f == null) return null;
    if ((f.speedMps ?? 0) > 3 && f.headingDeg != null) return f.headingDeg;
    for (final old in _recentFixes.reversed) {
      if (distanceM(old.lat, old.lon, f.lat, f.lon) > 8) {
        return bearingDeg(old.lat, old.lon, f.lat, f.lon);
      }
    }
    return null;
  }

  /// Saves a start/finish line at the current position, across the current
  /// direction of travel. Returns an error message, or null on success.
  String? markStartLine(String name) {
    final f = gps.fix;
    if (f == null || !gps.hasFreshFix) return 'Waiting for GPS.';
    final bearing = currentBearing();
    if (bearing == null) {
      return 'Drive a few metres first, so the direction of the line is known.';
    }
    final line = StartLine(name: name, lat: f.lat, lon: f.lon, bearing: bearing);
    settings.addTrack(line);
    lapTimer.line = line;
    notifyListeners();
    return null;
  }

  void selectTrack(int? index) {
    settings.selectTrack(index);
    lapTimer.line = settings.activeLine;
    lapTick.value++;
    notifyListeners();
  }

  void resetLaps() {
    lapTimer.reset();
    lapFuels.clear();
    lapFuelL = 0;
    lapTick.value++;
  }

  /// Bookkeeping that runs on every poll: gear learning, trip totals and
  /// fuel used in the current lap.
  void _afterPoll(DateTime now) {
    final rpm = live.fresh('rpm', now), speed = live.fresh('speed', now);
    if (rpm != null && speed != null) gears.add(now, rpm: rpm, speedKmh: speed);
    if (speed != null) gforce.addSpeed(now, speed);
    for (final k in {...peakKeys, ...?screenKeys}) {
      final v = live.fresh(k, now);
      if (v != null && v > (peaks[k] ?? double.negativeInfinity)) peaks[k] = v;
    }
    history.maybeAdd(now, {for (final k in historyKeys) k: live.fresh(k, now)});
    final fuel = live.fresh(Metrics.fuelFlow.key, now);
    liveTrip.add(now, speedKmh: speed, rpm: rpm, fuelLph: fuel, coolantC: live.fresh('coolant', now));
    final last = _lastFuelAt;
    if (fuel != null && last != null && lapTimer.lapStart != null) {
      final dt = now.difference(last).inMicroseconds / 1e6;
      if (dt > 0 && dt < 5) lapFuelL += fuel * dt / 3600;
    }
    _lastFuelAt = fuel == null ? null : now;

    final saved = _gearSavedAt;
    if (saved == null || now.difference(saved) > const Duration(seconds: 20)) {
      _saveGears();
      _gearSavedAt = now;
    }
  }

  String? _gearCar;
  DateTime? _gearSavedAt;

  void _saveGears() {
    final car = _gearCar;
    if (car != null && gears.learnedGears > 0) settings.saveGearProfile(car, gears.toJson());
  }

  /// Forgets this car's learned gears (e.g. after a gearbox swap).
  void relearnGears() {
    gears.reset();
    final car = _gearCar;
    if (car != null) settings.forgetGearProfile(car);
    notifyListeners();
  }

  /// Steps through the saved start/finish lines, then "no line".
  void cycleTrack() {
    final n = settings.tracks.length;
    if (n == 0) return;
    final cur = settings.activeTrack;
    selectTrack(cur == null ? 0 : (cur + 1 < n ? cur + 1 : null));
  }

  // ----------------------------------------------------------- recording --

  Future<void> startRecording() async {
    if (recorder.recording) return;
    await ensureGps();
    lapTimer.reset();
    final cols = <String>{...recordColumns, ...settings.dashboard}.toList();
    await recorder.start(
      obdColumns: cols,
      source: isDemo ? 'Demo car' : (connected ? spec!.label : 'GPS only'),
      vin: session?.vin,
      track: lapTimer.line,
    );
    _recordTimer = Timer.periodic(const Duration(milliseconds: 200), (_) => _sample());
    _setWakelock();
    notifyListeners();
  }

  void _sample() {
    final now = DateTime.now();
    final obd = <String, double>{};
    for (final k in recorder.columnsInUse) {
      final v = live.fresh(k, now);
      if (v != null) obd[k] = v;
    }
    recorder.sample(
      now: now,
      fix: gps.hasFreshFix ? gps.fix : null,
      obd: obd,
      lap: lapTimer.currentLapNumber,
      fuelLph: live.fresh(Metrics.fuelFlow.key, now),
    );
  }

  Future<SessionSummary?> stopRecording() async {
    _recordTimer?.cancel();
    _recordTimer = null;
    final summary = await recorder.stop();
    _setWakelock();
    notifyListeners();
    return summary;
  }

  // --------------------------------------------------------- fault codes --

  Future<void> readCodes() async {
    final s = session;
    if (s == null || dtcBusy) return;
    dtcBusy = true;
    dtcError = null;
    notifyListeners();
    try {
      dtcReport = await s.readDtcs();
    } catch (e) {
      dtcError = _friendly(e);
    } finally {
      dtcBusy = false;
      notifyListeners();
    }
  }

  Future<ClearResult?> clearCodes() async {
    final s = session;
    if (s == null || dtcBusy) return null;
    dtcBusy = true;
    notifyListeners();
    ClearResult? result;
    try {
      result = await s.clearDtcs();
    } catch (e) {
      dtcError = _friendly(e);
    } finally {
      dtcBusy = false;
      notifyListeners();
    }
    await readCodes();
    return result;
  }

  @override
  void dispose() {
    _fixSub?.cancel();
    _recordTimer?.cancel();
    _teardown(keepRecording: false);
    gps.dispose();
    carMode.dispose();
    super.dispose();
  }
}
