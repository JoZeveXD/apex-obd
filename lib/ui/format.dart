/// Lap time as m:ss.cc (hundredths).
String formatLap(Duration? d) {
  if (d == null) return '--:--.--';
  final ms = d.inMilliseconds.abs();
  final m = ms ~/ 60000;
  final s = (ms % 60000) ~/ 1000;
  final cs = (ms % 1000) ~/ 10;
  return '$m:${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
}

/// Running lap clock as m:ss.d (tenths), easier to read at a glance.
String formatLapLive(Duration? d) {
  if (d == null) return '-:--.-';
  final ms = d.inMilliseconds;
  final m = ms ~/ 60000;
  final s = (ms % 60000) ~/ 1000;
  final ds = (ms % 1000) ~/ 100;
  return '$m:${s.toString().padLeft(2, '0')}.$ds';
}

String formatDelta(Duration d) {
  final s = d.inMilliseconds / 1000;
  return '${s >= 0 ? '+' : '−'}${s.abs().toStringAsFixed(2)}';
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m';
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatDateTime(DateTime t) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.day} ${months[t.month - 1]} ${t.year}, ${two(t.hour)}:${two(t.minute)}';
}

String ecuName(String source) => switch (source) {
      '7E8' || '10' => 'Engine',
      '7E9' || '18' => 'Transmission',
      '7EA' => 'Module 7EA (often ABS)',
      '?' => 'Module',
      _ => 'Module $source',
    };
