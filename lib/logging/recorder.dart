/// Writes a recording (trip + track log) to disk as it happens.
///
/// Each recording is two files in the app's documents folder:
///  - `<id>.csv`: one row every 200 ms with GPS and OBD values (stale values
///    are left blank rather than repeated);
///  - `<id>.json`: the summary, laps and a down-sampled path for the map.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../gps/geo.dart';
import '../track/lap_timer.dart';
import 'trip_stats.dart';

class SessionSummary {
  SessionSummary({
    required this.id,
    required this.started,
    required this.source,
    required this.stats,
    required this.laps,
    required this.path,
    this.vin,
    this.track,
    this.csvPath,
  });

  final String id;
  final DateTime started;
  final String source;
  final Map<String, dynamic> stats;
  final List<Lap> laps;
  final List<(double, double)> path;
  final String? vin;
  final StartLine? track;
  String? csvPath;

  double get distanceKm => (stats['distanceKm'] as num?)?.toDouble() ?? 0;
  Duration get duration =>
      Duration(milliseconds: (((stats['elapsedS'] as num?) ?? 0) * 1000).round());
  Lap? get bestLap =>
      laps.isEmpty ? null : laps.reduce((a, b) => a.time <= b.time ? a : b);

  Map<String, Object?> toJson() => {
        'id': id,
        'started': started.toIso8601String(),
        'source': source,
        'vin': vin,
        'stats': stats,
        'laps': [for (final l in laps) l.toJson()],
        'track': track?.toJson(),
        'path': [for (final p in path) [p.$1, p.$2]],
      };

  factory SessionSummary.fromJson(Map<String, dynamic> j) => SessionSummary(
        id: j['id'] as String,
        started: DateTime.parse(j['started'] as String),
        source: j['source'] as String? ?? '',
        vin: j['vin'] as String?,
        stats: Map<String, dynamic>.from(j['stats'] as Map),
        laps: [for (final l in (j['laps'] as List? ?? [])) Lap.fromJson(Map<String, dynamic>.from(l as Map))],
        track: j['track'] == null ? null : StartLine.fromJson(Map<String, dynamic>.from(j['track'] as Map)),
        path: [
          for (final p in (j['path'] as List? ?? []))
            (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()),
        ],
      );
}

Future<Directory> sessionsDir() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/sessions');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

class Recorder extends ChangeNotifier {
  IOSink? _csv;
  String? _id;
  DateTime? _started;
  String _source = '';
  String? _vin;
  StartLine? _track;
  List<String> _columns = [];
  TripStats stats = TripStats();
  final List<Lap> laps = [];
  final List<(double, double)> _path = [];
  GpsFix? _lastPathFix;
  String? _csvPath;

  bool get recording => _csv != null;
  List<String> get columnsInUse => _columns;
  DateTime? get started => _started;
  int rows = 0;

  Future<void> start({
    required List<String> obdColumns,
    required String source,
    String? vin,
    StartLine? track,
  }) async {
    if (recording) return;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    _id = '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';
    _started = now;
    _source = source;
    _vin = vin;
    _track = track;
    _columns = obdColumns;
    laps.clear();
    _path.clear();
    _lastPathFix = null;
    rows = 0;
    stats = TripStats();
    final dir = await sessionsDir();
    _csvPath = '${dir.path}/$_id.csv';
    final sink = File(_csvPath!).openWrite();
    sink.writeln([
      'time_s', 'utc', 'lat', 'lon', 'gps_speed_kmh', 'heading_deg',
      'gps_accuracy_m', 'altitude_m', 'lap', ..._columns,
    ].join(','));
    _csv = sink;
    notifyListeners();
  }

  /// [obd] holds fresh values only; missing keys are written as blanks.
  void sample({
    required DateTime now,
    GpsFix? fix,
    required Map<String, double> obd,
    required int lap,
    double? fuelLph,
  }) {
    final sink = _csv;
    if (sink == null) return;
    final t = now.difference(_started!).inMilliseconds / 1000;
    String n(double? v, [int d = 6]) => v == null ? '' : v.toStringAsFixed(d);
    sink.writeln([
      t.toStringAsFixed(2),
      now.toUtc().toIso8601String(),
      n(fix?.lat, 7),
      n(fix?.lon, 7),
      n(fix?.speedKmh, 1),
      n(fix?.headingDeg, 0),
      n(fix?.accuracyM, 1),
      n(fix?.altitudeM, 1),
      lap,
      for (final c in _columns) n(obd[c], 3),
    ].join(','));
    rows++;

    stats.add(now,
        speedKmh: obd['speed'] ?? fix?.speedKmh,
        rpm: obd['rpm'],
        fuelLph: fuelLph,
        coolantC: obd['coolant']);

    if (fix != null) {
      final last = _lastPathFix;
      if (last == null ||
          distanceM(last.lat, last.lon, fix.lat, fix.lon) > 4 ||
          fix.time.difference(last.time) > const Duration(seconds: 2)) {
        if (_path.length < 6000) _path.add((fix.lat, fix.lon));
        _lastPathFix = fix;
      }
    }
    if (rows % 25 == 0) notifyListeners();
  }

  void addLap(Lap lap) {
    if (!recording) return;
    laps.add(lap);
    notifyListeners();
  }

  Future<SessionSummary?> stop() async {
    final sink = _csv;
    if (sink == null) return null;
    _csv = null;
    await sink.flush();
    await sink.close();
    final summary = SessionSummary(
      id: _id!,
      started: _started!,
      source: _source,
      vin: _vin,
      stats: stats.toJson(),
      laps: List.of(laps),
      path: List.of(_path),
      track: _track,
      csvPath: _csvPath,
    );
    final dir = await sessionsDir();
    await File('${dir.path}/$_id.json')
        .writeAsString(const JsonEncoder.withIndent(' ').convert(summary.toJson()));
    notifyListeners();
    return summary;
  }
}

class SessionStore {
  static Future<List<SessionSummary>> list() async {
    final dir = await sessionsDir();
    final out = <SessionSummary>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final s = SessionSummary.fromJson(j);
        final csv = File(f.path.replaceFirst(RegExp(r'\.json$'), '.csv'));
        if (await csv.exists()) s.csvPath = csv.path;
        out.add(s);
      } catch (_) {
        // Skip unreadable files rather than hiding every other session.
      }
    }
    out.sort((a, b) => b.started.compareTo(a.started));
    return out;
  }

  static Future<void> delete(SessionSummary s) async {
    final dir = await sessionsDir();
    for (final ext in ['json', 'csv']) {
      final f = File('${dir.path}/${s.id}.$ext');
      if (await f.exists()) await f.delete();
    }
  }
}
