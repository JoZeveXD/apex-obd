import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../sim/demo_car.dart';
import 'geo.dart';

/// The current position, from the phone's GPS or from the demo car.
class GpsService extends ChangeNotifier {
  GpsFix? fix;
  String? error;
  bool running = false;
  bool demo = false;
  double hz = 0;

  final _fixes = StreamController<GpsFix>.broadcast();
  Stream<GpsFix> get fixes => _fixes.stream;

  StreamSubscription<Position>? _sub;
  Timer? _demoTimer;
  DateTime? _lastFixTime;

  bool get hasFreshFix =>
      fix != null && DateTime.now().difference(fix!.time) < const Duration(seconds: 3);

  void _emit(GpsFix f) {
    final last = _lastFixTime;
    if (last != null) {
      final dt = f.time.difference(last).inMicroseconds / 1e6;
      if (dt > 0) hz = hz == 0 ? 1 / dt : hz * 0.8 + (1 / dt) * 0.2;
    }
    _lastFixTime = f.time;
    fix = f;
    _fixes.add(f);
    notifyListeners();
  }

  /// Starts the phone's GPS. Returns false (with [error] set) if it cannot.
  Future<bool> startDevice() async {
    if (running && !demo) return true;
    await stop();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        error = 'Location is turned off. Turn it on in the phone settings.';
        notifyListeners();
        return false;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        error = perm == LocationPermission.deniedForever
            ? 'Location permission is blocked. Allow it in the app settings.'
            : 'Location permission is needed for the lap timer and track logging.';
        notifyListeners();
        return false;
      }
      final settings = defaultTargetPlatform == TargetPlatform.android
          ? AndroidSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: 0,
              intervalDuration: const Duration(milliseconds: 100),
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.bestForNavigation, distanceFilter: 0);
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) => _emit(GpsFix(
          time: p.timestamp,
          lat: p.latitude,
          lon: p.longitude,
          speedMps: p.speed >= 0 ? p.speed : null,
          headingDeg: p.heading >= 0 ? p.heading : null,
          accuracyM: p.accuracy,
          altitudeM: p.altitude,
        )),
        onError: (Object e) {
          error = 'GPS error: $e';
          notifyListeners();
        },
      );
      running = true;
      demo = false;
      error = null;
      notifyListeners();
      return true;
    } on MissingPluginException {
      error = 'GPS is not available on this device.';
      notifyListeners();
      return false;
    } catch (e) {
      error = 'Could not start GPS: $e';
      notifyListeners();
      return false;
    }
  }

  /// Simulated 5 Hz GPS following the demo car, with a little noise.
  Future<void> startDemo(DemoCar car) async {
    await stop();
    final rng = math.Random(3);
    running = true;
    demo = true;
    error = null;
    _demoTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      car.update();
      final (nx, ny) = (rng.nextDouble() - 0.5, rng.nextDouble() - 0.5);
      final (x, y) = car.frame.toXY(car.lat, car.lon);
      final (nLat, nLon) = car.frame.toLatLon(x + nx * 1.6, y + ny * 1.6);
      _emit(GpsFix(
        time: DateTime.now(),
        lat: nLat,
        lon: nLon,
        speedMps: car.speedKmh / 3.6,
        headingDeg: car.heading,
        accuracyM: 2.5,
        altitudeM: 112,
      ));
    });
    notifyListeners();
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _demoTimer?.cancel();
    _demoTimer = null;
    running = false;
    demo = false;
    hz = 0;
    _lastFixTime = null;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    _fixes.close();
    super.dispose();
  }
}
