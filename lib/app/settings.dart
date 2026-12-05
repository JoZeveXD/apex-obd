import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../obd/metrics.dart';
import '../obd/transport/transport.dart';
import '../obd/transport/wifi_transport.dart';
import '../track/lap_timer.dart';

/// The gauge theme on the main screen.
enum DashTheme { classic, gt3, premium, pods, street }

/// User preferences, persisted with shared_preferences.
class Settings extends ChangeNotifier {
  Settings._(this._prefs) {
    imperial = _prefs.getBool('imperial') ?? false;
    displacementL = _prefs.getDouble('displacementL');
    dashboard = _prefs.getStringList('dashboard') ??
        List.of(Metrics.defaultDashboard);
    dashboard.removeWhere((k) => !Metrics.byKey.containsKey(k));
    minLapSeconds = _prefs.getInt('minLapSeconds') ?? 20;
    wifiHost = _prefs.getString('wifiHost') ?? WifiTransport.defaultHost;
    wifiPort = _prefs.getInt('wifiPort') ?? WifiTransport.defaultPort;
    final last = _prefs.getString('lastAdapter');
    if (last != null) {
      try {
        lastAdapter = TransportSpec.fromJson(jsonDecode(last) as Map<String, dynamic>);
      } catch (_) {}
    }
    for (final s in _prefs.getStringList('tracks') ?? const <String>[]) {
      try {
        tracks.add(StartLine.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } catch (_) {}
    }
    activeTrack = _prefs.getInt('activeTrack');
    if (activeTrack != null && activeTrack! >= tracks.length) activeTrack = null;
    headUnitTiles = _prefs.getStringList('headUnitTiles') ?? List.of(defaultHeadUnitTiles);
    headUnitTiles.removeWhere((k) => !Metrics.byKey.containsKey(k));
    tankL = _prefs.getDouble('tankL');
    shiftRpm = _prefs.getInt('shiftRpm') ?? 6800;
    final slots = _prefs.getStringList('gt3Slots');
    gt3Slots = slots != null && slots.length == 6 ? slots : List.of(gt3Track);
    // Stored under its old name so an update keeps the dash you had.
    final page = _prefs.getInt('dashPage') ?? 0;
    theme = DashTheme.values[page.clamp(0, DashTheme.values.length - 1)];
    streetPage = (_prefs.getInt('streetPage') ?? 0).clamp(0, 2);
    try {
      final raw = jsonDecode(_prefs.getString('gauges') ?? '{}') as Map<String, dynamic>;
      for (final e in raw.entries) {
        if (e.value is String) gauges[e.key] = e.value as String;
      }
    } catch (_) {}
  }

  /// Fuel tank capacity, for fuel laps and range. Null = unknown.
  double? tankL;

  /// Where the shift lights are fully lit and flash.
  late int shiftRpm;

  /// GT3 dash: left top/middle/bottom, right large, right small 1/2.
  late List<String> gt3Slots;
  static const gt3Track = ['lapTime', 'last', 'best', 'delta', 'lap', 'fuelLaps'];
  static const gt3Street = ['range', 'trip', 'clock', 'inst', 'avg', 'ambient'];

  late DashTheme theme;

  /// Street spec theme: which of its three displays is showing.
  late int streetPage;

  /// What each changeable gauge shows, keyed "theme.slot" (see the dashes).
  /// A slot that is not here shows its theme's default.
  final Map<String, String> gauges = {};

  String gauge(String slot, String fallback) => gauges[slot] ?? fallback;

  /// Points [slot] at metric [key]; null puts it back to the default.
  void setGauge(String slot, String? key) {
    key == null ? gauges.remove(slot) : gauges[slot] = key;
    _prefs.setString('gauges', jsonEncode(gauges));
    notifyListeners();
  }

  /// Puts every gauge of [theme] (or of all themes) back to its default.
  void resetGauges([DashTheme? theme]) {
    switch (theme) {
      case null:
        gauges.clear();
        headUnitTiles = List.of(defaultHeadUnitTiles);
        gt3Slots = List.of(gt3Track);
      case DashTheme.classic:
        gauges.removeWhere((k, _) => k.startsWith('classic.'));
        headUnitTiles = List.of(defaultHeadUnitTiles);
      case DashTheme.gt3:
        gauges.removeWhere((k, _) => k.startsWith('gt3.'));
        gt3Slots = List.of(gt3Track);
      case DashTheme.premium:
        gauges.removeWhere((k, _) => k.startsWith('premium.'));
      case DashTheme.pods:
        gauges.removeWhere((k, _) => k.startsWith('pods.'));
      case DashTheme.street:
        gauges.removeWhere((k, _) => k.startsWith('street.'));
    }
    _prefs.setString('gauges', jsonEncode(gauges));
    _prefs.setStringList('headUnitTiles', headUnitTiles);
    _prefs.setStringList('gt3Slots', gt3Slots);
    notifyListeners();
  }

  void setTank(double? litres) {
    tankL = litres;
    litres == null ? _prefs.remove('tankL') : _prefs.setDouble('tankL', litres);
    notifyListeners();
  }

  void setShiftRpm(int rpm) {
    shiftRpm = rpm;
    _prefs.setInt('shiftRpm', rpm);
    notifyListeners();
  }

  void setGt3Slots(List<String> slots) {
    gt3Slots = slots;
    _prefs.setStringList('gt3Slots', slots);
    notifyListeners();
  }

  void setStreetPage(int page) {
    streetPage = page;
    _prefs.setInt('streetPage', page);
    notifyListeners();
  }

  void setTheme(DashTheme t) {
    theme = t;
    _prefs.setInt('dashPage', t.index);
    notifyListeners();
  }

  /// Learned gear ratios per car, keyed by VIN (or adapter when no VIN).
  List<dynamic>? gearProfile(String car) {
    final raw = _prefs.getString('gears:$car');
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as List<dynamic>;
    } catch (_) {
      return null;
    }
  }

  void saveGearProfile(String car, List<Map<String, Object>> gears) =>
      _prefs.setString('gears:$car', jsonEncode(gears));

  void forgetGearProfile(String car) => _prefs.remove('gears:$car');

  /// Bottom-row tiles of the classic dash.
  static const defaultHeadUnitTiles = [
    'throttle', 'fuel_level', 'economy', 'iat', 'voltage', 'load',
  ];
  late List<String> headUnitTiles;

  void setHeadUnitTiles(List<String> keys) {
    headUnitTiles = keys;
    _prefs.setStringList('headUnitTiles', keys);
    notifyListeners();
  }

  static Future<Settings> load() async =>
      Settings._(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;

  late bool imperial;
  double? displacementL;
  late List<String> dashboard;
  late int minLapSeconds;
  late String wifiHost;
  late int wifiPort;
  TransportSpec? lastAdapter;
  final List<StartLine> tracks = [];
  int? activeTrack;

  StartLine? get activeLine => activeTrack == null ? null : tracks[activeTrack!];

  void setImperial(bool v) {
    imperial = v;
    _prefs.setBool('imperial', v);
    notifyListeners();
  }

  void setDisplacement(double? litres) {
    displacementL = litres;
    if (litres == null) {
      _prefs.remove('displacementL');
    } else {
      _prefs.setDouble('displacementL', litres);
    }
    notifyListeners();
  }

  void setDashboard(List<String> keys) {
    dashboard = keys;
    _prefs.setStringList('dashboard', keys);
    notifyListeners();
  }

  void setMinLapSeconds(int s) {
    minLapSeconds = s;
    _prefs.setInt('minLapSeconds', s);
    notifyListeners();
  }

  void setWifi(String host, int port) {
    wifiHost = host;
    wifiPort = port;
    _prefs.setString('wifiHost', host);
    _prefs.setInt('wifiPort', port);
  }

  void setLastAdapter(TransportSpec spec) {
    lastAdapter = spec;
    _prefs.setString('lastAdapter', jsonEncode(spec.toJson()));
    notifyListeners();
  }

  void _saveTracks() {
    _prefs.setStringList('tracks', [for (final t in tracks) jsonEncode(t.toJson())]);
    if (activeTrack == null) {
      _prefs.remove('activeTrack');
    } else {
      _prefs.setInt('activeTrack', activeTrack!);
    }
  }

  void addTrack(StartLine line) {
    tracks.add(line);
    activeTrack = tracks.length - 1;
    _saveTracks();
    notifyListeners();
  }

  void selectTrack(int? index) {
    activeTrack = index;
    _saveTracks();
    notifyListeners();
  }

  void deleteTrack(int index) {
    tracks.removeAt(index);
    if (activeTrack == index) {
      activeTrack = null;
    } else if (activeTrack != null && activeTrack! > index) {
      activeTrack = activeTrack! - 1;
    }
    _saveTracks();
    notifyListeners();
  }
}
