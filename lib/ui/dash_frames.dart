/// Keeps a dash's gauges moving at up to 60 fps. While any gauge is gliding
/// to a new reading (see lib/obd/glide.dart) the dash is redrawn in step with
/// the screen, but never more than 60 times a second, so a 90 or 120 Hz phone
/// does no extra work. Once every gauge has arrived it stops asking for
/// frames until the next reading comes in.
library;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

class DashFrames {
  DashFrames({required TickerProvider vsync, required this.readings, required this.moving, required this.redraw}) {
    _ticker = vsync.createTicker(_tick);
    readings.addListener(_onReading);
  }

  /// Notifies when new readings arrive.
  final Listenable readings;

  /// Whether any gauge is still on its way to its newest reading.
  final bool Function() moving;

  /// Redraws the dash. Returns false when it is not on screen.
  final bool Function() redraw;

  late final Ticker _ticker;
  Duration _due = Duration.zero;

  /// One frame at 60 fps.
  static const frame = Duration(microseconds: 16667);

  /// Screens do not tick exactly on time: a frame this early still counts.
  static const _slack = Duration(milliseconds: 4);

  void _onReading() {
    if (_ticker.isActive || !moving()) return;
    _due = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    // Faster screens: skip frames to stay at 60 a second.
    if (elapsed < _due - _slack) return;
    // After a stall, start counting again rather than drawing a burst.
    _due = elapsed - _due > frame * 2 ? elapsed + frame : _due + frame;
    final more = moving();
    if (!redraw() || !more) _ticker.stop();
  }

  void dispose() {
    readings.removeListener(_onReading);
    _ticker.dispose();
  }
}
