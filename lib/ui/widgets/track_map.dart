import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../gps/geo.dart';
import '../../track/lap_timer.dart';
import '../theme.dart';

/// Draws a GPS path, fitted to the box, without map tiles (works offline).
class TrackMap extends StatelessWidget {
  const TrackMap({
    super.key,
    required this.path,
    this.outline = const [],
    this.line,
    this.position,
  });

  final List<(double, double)> path;

  /// A faint reference outline, e.g. the demo circuit.
  final List<(double, double)> outline;
  final StartLine? line;
  final (double, double)? position;

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty && outline.isEmpty) {
      return const Center(
        child: Text('No GPS path yet', style: TextStyle(color: AppColors.textDim)),
      );
    }
    return CustomPaint(
      painter: _MapPainter(path, outline, line, position),
      size: Size.infinite,
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter(this.path, this.outline, this.line, this.position);
  final List<(double, double)> path;
  final List<(double, double)> outline;
  final StartLine? line;
  final (double, double)? position;

  @override
  void paint(Canvas canvas, Size size) {
    final all = [...outline, ...path];
    final ref = all.first;
    final frame = LocalFrame(ref.$1, ref.$2);
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final p in all) {
      final (x, y) = frame.toXY(p.$1, p.$2);
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
    }
    const pad = 18.0;
    final w = math.max(maxX - minX, 20.0), h = math.max(maxY - minY, 20.0);
    final scale = math.min((size.width - pad * 2) / w, (size.height - pad * 2) / h);
    final ox = (size.width - w * scale) / 2, oy = (size.height - h * scale) / 2;
    Offset toPx(double lat, double lon) {
      final (x, y) = frame.toXY(lat, lon);
      return Offset(ox + (x - minX) * scale, size.height - (oy + (y - minY) * scale));
    }

    Path build(List<(double, double)> pts) {
      final p = Path();
      for (var i = 0; i < pts.length; i++) {
        final o = toPx(pts[i].$1, pts[i].$2);
        i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      }
      return p;
    }

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (outline.length > 1) {
      canvas.drawPath(
          build([...outline, outline.first]),
          stroke
            ..strokeWidth = 10
            ..color = AppColors.surfaceHigh);
    }
    if (path.length > 1) {
      canvas.drawPath(
          build(path),
          stroke
            ..strokeWidth = 2.5
            ..color = AppColors.accent.withValues(alpha: 0.85));
    }
    final l = line;
    if (l != null) {
      final (cx, cy) = frame.toXY(l.lat, l.lon);
      final b = l.bearing * math.pi / 180;
      final px = math.cos(b), py = -math.sin(b);
      final half = math.max(l.width / 2, 12 / scale);
      final (aLat, aLon) = frame.toLatLon(cx + px * half, cy + py * half);
      final (bLat, bLon) = frame.toLatLon(cx - px * half, cy - py * half);
      canvas.drawLine(
          toPx(aLat, aLon),
          toPx(bLat, bLon),
          Paint()
            ..color = Colors.white
            ..strokeWidth = 3);
    }
    final pos = position;
    if (pos != null) {
      final o = toPx(pos.$1, pos.$2);
      canvas.drawCircle(o, 10, Paint()..color = AppColors.accent.withValues(alpha: 0.25));
      canvas.drawCircle(o, 5, Paint()..color = AppColors.accent);
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
}
