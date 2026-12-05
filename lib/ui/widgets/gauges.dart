import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../obd/metrics.dart';
import '../theme.dart';

enum ValueState { live, stale, unsupported }

/// A 240° dial with the value in the middle. Stale values draw no arc and
/// show "--" rather than a number that might be wrong.
class RadialGauge extends StatelessWidget {
  const RadialGauge({
    super.key,
    required this.metric,
    required this.value,
    required this.state,
    required this.imperial,
  });

  final Metric metric;
  final double? value;
  final ValueState state;
  final bool imperial;

  @override
  Widget build(BuildContext context) {
    final (lo, hi) = metric.displayRange(imperial);
    final shown = value == null ? null : metric.convert(value!, imperial);
    final warnAt = metric.warnAbove == null ? null : metric.convert(metric.warnAbove!, imperial);
    final warning = shown != null && warnAt != null && shown >= warnAt;
    final text = switch (state) {
      ValueState.live when shown != null => shown.toStringAsFixed(metric.displayDecimals(imperial)),
      ValueState.unsupported => 'N/A',
      _ => '--',
    };
    return AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: _DialPainter(
          fraction: shown == null || state != ValueState.live
              ? null
              : ((shown - lo) / (hi - lo)).clamp(0.0, 1.0),
          redFrom: warnAt == null ? null : ((warnAt - lo) / (hi - lo)).clamp(0.0, 1.0),
          color: warning ? AppColors.bad : AppColors.accent,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              FittedBox(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabular,
                    color: state == ValueState.live
                        ? (warning ? AppColors.bad : AppColors.text)
                        : AppColors.textDim,
                  ),
                ),
              ),
              Text(metric.displayUnit(imperial),
                  style: const TextStyle(color: AppColors.textDim, fontSize: 13)),
              const SizedBox(height: 4),
              Eyebrow(metric.short),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.fraction, required this.redFrom, required this.color});
  final double? fraction;
  final double? redFrom;
  final Color color;

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.07;
    final rect = Rect.fromCircle(
        center: size.center(Offset.zero), radius: size.width / 2 - stroke);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = AppColors.surfaceHigh;
    canvas.drawArc(rect, _start, _sweep, false, track);
    if (redFrom != null) {
      canvas.drawArc(
          rect,
          _start + _sweep * redFrom!,
          _sweep * (1 - redFrom!),
          false,
          track..color = AppColors.bad.withValues(alpha: 0.25));
    }
    // Ticks.
    final tick = Paint()
      ..color = AppColors.outline
      ..strokeWidth = 2;
    final c = size.center(Offset.zero);
    final r = rect.width / 2;
    for (var i = 0; i <= 10; i++) {
      final a = _start + _sweep * i / 10;
      final inner = r - stroke * 1.2;
      final outer = r - stroke * 0.8;
      canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * inner,
          c + Offset(math.cos(a), math.sin(a)) * outer, tick);
    }
    final f = fraction;
    if (f != null && f > 0) {
      canvas.drawArc(
          rect,
          _start,
          _sweep * f,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round
            ..color = color);
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.fraction != fraction || old.color != color || old.redFrom != redFrom;
}

/// A compact card with a label, a number and a bar.
class ValueTile extends StatelessWidget {
  const ValueTile({
    super.key,
    required this.metric,
    required this.value,
    required this.state,
    required this.imperial,
  });

  final Metric metric;
  final double? value;
  final ValueState state;
  final bool imperial;

  @override
  Widget build(BuildContext context) {
    final (lo, hi) = metric.displayRange(imperial);
    final shown = value == null ? null : metric.convert(value!, imperial);
    final warnAt = metric.warnAbove == null ? null : metric.convert(metric.warnAbove!, imperial);
    final warning = shown != null && warnAt != null && shown >= warnAt && state == ValueState.live;
    final text = switch (state) {
      ValueState.live when shown != null => shown.toStringAsFixed(metric.displayDecimals(imperial)),
      ValueState.unsupported => 'N/A',
      _ => '--',
    };
    final fraction = shown == null || state != ValueState.live
        ? 0.0
        : ((shown - lo) / (hi - lo)).clamp(0.0, 1.0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Eyebrow(metric.short, color: warning ? AppColors.bad : null)),
                if (metric.estimate)
                  const Text('est.', style: TextStyle(fontSize: 11, color: AppColors.textDim)),
              ],
            ),
            const Spacer(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        fontFeatures: tabular,
                        color: state != ValueState.live
                            ? AppColors.textDim
                            : warning
                                ? AppColors.bad
                                : AppColors.text,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(metric.displayUnit(imperial),
                    style: const TextStyle(color: AppColors.textDim, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 4,
                backgroundColor: AppColors.surfaceHigh,
                color: warning ? AppColors.bad : AppColors.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
