/// Works out the current gear from engine RPM and vehicle speed.
///
/// Standard OBD has no gear PID on most cars, but every gear has its own
/// RPM-per-km/h ratio. Steady samples are clustered by ratio; each cluster
/// that has been seen often enough is a gear. Numbering is only trusted when:
///  - the shortest-ratio cluster has been used pulling away from a stop
///    (so it really is 1st, not 2nd with 1st never seen), and
///  - no two neighbouring gears are so far apart that one must be missing.
/// Otherwise [gearFor] returns null and the dash shows "–" instead of a
/// number that might be wrong. CVTs and slipping automatics produce too many
/// clusters and are also left as unknown.
library;

class _Cluster {
  _Cluster(this.ratio, this.at);
  double ratio;
  int count = 1;
  bool launch = false;
  DateTime at;
}

class GearEstimator {
  final List<_Cluster> _clusters = [];
  double? _lastRatio;
  DateTime? _lastStop;

  static const _tolerance = 0.06;
  static const _confirmAfter = 8;

  void reset() {
    _clusters.clear();
    _lastRatio = null;
    _lastStop = null;
  }

  /// Learned gears, to save per car and [restore] on the next drive.
  List<Map<String, Object>> toJson() => [
        for (final c in _clusters.where((c) => c.count >= _confirmAfter))
          {'r': c.ratio, 'n': c.count, 'l': c.launch},
      ];

  void restore(List<dynamic>? saved) {
    reset();
    if (saved == null) return;
    for (final e in saved) {
      if (e is! Map) continue;
      final r = (e['r'] as num?)?.toDouble();
      if (r == null || r <= 0) continue;
      final c = _Cluster(r, DateTime.now())
        ..count = (e['n'] as num?)?.toInt() ?? _confirmAfter
        ..launch = e['l'] == true;
      _clusters.add(c);
    }
    _merge();
  }

  void add(DateTime t, {required double rpm, required double speedKmh}) {
    if (speedKmh < 3) _lastStop = t;
    // Too slow for integer km/h to give a usable ratio, or near idle (clutch
    // in, coasting in neutral).
    if (speedKmh < 12 || rpm < 1100) {
      _lastRatio = null;
      return;
    }
    final r = rpm / speedKmh;
    final last = _lastRatio;
    _lastRatio = r;
    // Only steady samples: mid-shift, clutch slip and wheelspin move the
    // ratio between consecutive readings.
    if (last == null || (r - last).abs() / last > 0.03) return;

    _Cluster? hit;
    for (final c in _clusters) {
      if ((r - c.ratio).abs() / c.ratio <= _tolerance) {
        hit = c;
        break;
      }
    }
    if (hit == null) {
      hit = _Cluster(r, t);
      _clusters.add(hit);
    } else {
      hit.ratio = hit.ratio * 0.95 + r * 0.05;
      hit.count++;
      hit.at = t;
    }
    final stop = _lastStop;
    if (stop != null && t.difference(stop) < const Duration(seconds: 8)) hit.launch = true;
    _merge();
  }

  void _merge() {
    _clusters.sort((a, b) => b.ratio.compareTo(a.ratio));
    for (var i = 0; i + 1 < _clusters.length; i++) {
      final a = _clusters[i], b = _clusters[i + 1];
      if ((a.ratio - b.ratio).abs() / b.ratio <= _tolerance) {
        a.ratio = (a.ratio * a.count + b.ratio * b.count) / (a.count + b.count);
        a.count += b.count;
        a.launch = a.launch || b.launch;
        _clusters.removeAt(i + 1);
        i--;
      }
    }
  }

  List<_Cluster> get _gears =>
      _clusters.where((c) => c.count >= _confirmAfter).toList()
        ..sort((a, b) => b.ratio.compareTo(a.ratio));

  /// Number of gears learned so far (only meaningful once [trusted]).
  int get learnedGears => _gears.length;

  /// Whether the numbering can be relied on.
  bool get trusted {
    final g = _gears;
    if (g.isEmpty || g.length > 9) return false;
    if (!g.first.launch) return false;
    for (var i = 0; i + 1 < g.length; i++) {
      if (g[i].ratio / g[i + 1].ratio > 1.9) return false;
    }
    return true;
  }

  /// 1-based gear, or null when unknown.
  int? gearFor({required double rpm, required double speedKmh}) {
    if (speedKmh < 8 || rpm < 900 || !trusted) return null;
    final r = rpm / speedKmh;
    final g = _gears;
    for (var i = 0; i < g.length; i++) {
      if ((r - g[i].ratio).abs() / g[i].ratio <= _tolerance + 0.01) return i + 1;
    }
    return null;
  }
}
