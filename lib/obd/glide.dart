/// Smooth gauge movement. An OBD adapter delivers a reading about ten times a
/// second; a needle that jumps to each one moves at 10 fps. A [Glide] slides
/// from where the gauge is drawn to the newest reading over the time the
/// readings are arriving apart, so the gauge moves on every frame and gets to
/// each reading about when the next one comes in.
library;

class Glide {
  Glide(this.value);

  /// The newest reading: where the gauge is heading.
  double value;

  double _from = 0;
  DateTime? _start;
  Duration _span = Duration.zero;
  DateTime? _last;

  /// The fastest and slowest a gauge goes to a new reading. Readings that
  /// arrive seconds apart (slow sensors) still take only [maxSpan].
  static const minSpan = Duration(milliseconds: 30);
  static const maxSpan = Duration(milliseconds: 250);

  /// After a gap this long (the reading went stale) the gauge jumps instead.
  static const jumpAfter = Duration(seconds: 4);

  /// A new reading [v] that arrived at [now].
  void set(double v, DateTime now) {
    final last = _last;
    _last = now;
    if (last == null || now.difference(last) > jumpAfter || now.isBefore(last)) {
      _start = null;
    } else {
      final from = at(now);
      if (from == v) {
        _start = null;
      } else {
        final gap = now.difference(last);
        _from = from;
        _start = now;
        _span = gap < minSpan ? minSpan : (gap > maxSpan ? maxSpan : gap);
      }
    }
    value = v;
  }

  /// Where the gauge is drawn at [now].
  double at(DateTime now) {
    final start = _start;
    if (start == null) return value;
    final t = now.difference(start).inMicroseconds / _span.inMicroseconds;
    if (t >= 1) return value;
    if (t <= 0) return _from;
    return _from + (value - _from) * t;
  }

  /// Whether the gauge is still on its way to [value] at [now].
  bool moving(DateTime now) {
    final start = _start;
    return start != null && now.difference(start) < _span;
  }
}
