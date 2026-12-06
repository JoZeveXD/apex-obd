/// Long-press a gauge on any dash to choose what it shows.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../obd/metrics.dart';
import 'headunit/hu_model.dart' show metricAvailable;
import 'kit.dart';

/// The most useful data first; everything else follows in PID order.
const _priority = [
  'rpm', 'speed', 'coolant', 'oil_temp', 'throttle', 'load', 'iat', 'map',
  'boost', 'maf', 'timing', 'voltage', 'fuel_level', 'economy', 'fuel_flow',
  'fuel_rate', 'stft1', 'ltft1', 'cmd_lambda', 'lambda_b1s1', 'pedal',
  'abs_load', 'baro', 'ambient', 'cat_temp',
];

/// Every metric a gauge can show; with a car connected, the ones it
/// supports come first.
List<Metric> gaugeCatalog(AppController app) {
  final seen = <String>{};
  final out = <Metric>[
    for (final k in [..._priority, ...Metrics.all.map((m) => m.key)])
      if (k != 'torque_ref' && Metrics.byKey[k] != null && seen.add(k)) Metrics.byKey[k]!,
  ];
  final s = app.session;
  if (s == null) return out;
  return [
    ...out.where((m) => metricAvailable(m, s, app.live)),
    ...out.where((m) => !metricAvailable(m, s, app.live)),
  ];
}

/// The gear as a choice for a dash's middle readouts: the car's own reading
/// where it reports one, otherwise learned from RPM and speed.
const gearChoice = {'gear': 'Gear'};
const gearNote = 'reported by the car, or learned from RPM and speed';

/// Opens the chooser for one gauge. [extras] are choices that only this
/// dash offers (lap times on the GT3 dash), as key → name, described by
/// [extrasNote].
Future<void> pickGauge(
  BuildContext context,
  AppController app, {
  required String title,
  required String current,
  required ValueChanged<String> onPick,
  VoidCallback? onReset,
  VoidCallback? onRemove,
  String removeLabel = 'REMOVE TILE',
  Map<String, String> extras = const {},
  String extrasNote = 'from laps, trip and clock',
}) {
  HapticFeedback.mediumImpact();
  return showHuDialog<void>(
    context,
    width: 1180,
    height: 660,
    builder: (c) => _Picker(
      app: app,
      title: title,
      current: current,
      onPick: onPick,
      onReset: onReset,
      onRemove: onRemove,
      removeLabel: removeLabel,
      extras: extras,
      extrasNote: extrasNote,
    ),
  );
}

class _Picker extends StatelessWidget {
  const _Picker({
    required this.app,
    required this.title,
    required this.current,
    required this.onPick,
    required this.onReset,
    required this.onRemove,
    required this.removeLabel,
    required this.extras,
    required this.extrasNote,
  });

  final AppController app;
  final String title;
  final String current;
  final ValueChanged<String> onPick;
  final VoidCallback? onReset;
  final VoidCallback? onRemove;
  final String removeLabel;
  final Map<String, String> extras;
  final String extrasNote;

  @override
  Widget build(BuildContext context) {
    final s = pageScale(context);
    final session = app.session;
    void close(VoidCallback f) {
      Navigator.pop(context);
      f();
    }

    Widget grid(List<Widget> items) => LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth - 2 * 10 * s) / 3;
          return Wrap(
            spacing: 10 * s,
            runSpacing: 10 * s,
            children: [for (final i in items) SizedBox(width: w, child: i)],
          );
        });

    Widget item(String key, String name, String sub, {String tag = '', bool available = true}) {
      final on = key == current;
      return Opacity(
        opacity: available ? 1 : 0.45,
        child: InkWell(
          borderRadius: BorderRadius.circular(10 * s),
          onTap: () => close(() => onPick(key)),
          child: Container(
            height: 62 * s,
            padding: EdgeInsets.symmetric(horizontal: 14 * s),
            decoration: BoxDecoration(
              color: on ? Hu.accent.withValues(alpha: 0.15) : Colors.transparent,
              borderRadius: BorderRadius.circular(10 * s),
              border: Border.all(color: on ? Hu.accent : Hu.line, width: on ? 2 : 1),
            ),
            child: Row(children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: huText(s, 19)),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: huText(s, 14, color: Hu.dim)),
                  ],
                ),
              ),
              if (on || tag.isNotEmpty) ...[
                SizedBox(width: 8 * s),
                Text(on ? 'SHOWING' : tag,
                    style: huText(s, 14, color: on ? Hu.accent : (available ? Hu.dim : Hu.warn), weight: FontWeight.w500)),
              ],
            ]),
          ),
        ),
      );
    }

    final metrics = gaugeCatalog(app);
    return Padding(
      padding: EdgeInsets.all(24 * s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                HuLabel('Choose data', s: s),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: huText(s, 24, weight: FontWeight.w700)),
              ]),
            ),
            if (onReset != null) ...[
              HuButton('DEFAULT', s: s, onTap: () => close(onReset!)),
              SizedBox(width: 12 * s),
            ],
            if (onRemove != null) ...[
              HuButton(removeLabel, s: s, color: Hu.danger, onTap: () => close(onRemove!)),
              SizedBox(width: 12 * s),
            ],
            HuButton('CANCEL', s: s, onTap: () => Navigator.pop(context)),
          ]),
          SizedBox(height: 16 * s),
          Expanded(
            child: ListView(
              children: [
                if (extras.isNotEmpty) ...[
                  HuLabel('Dash data', s: s),
                  SizedBox(height: 8 * s),
                  grid([
                    for (final e in extras.entries) item(e.key, e.value, extrasNote),
                  ]),
                  SizedBox(height: 18 * s),
                  HuLabel('Engine data', s: s),
                  SizedBox(height: 8 * s),
                ],
                grid([
                  for (final m in metrics)
                    Builder(builder: (context) {
                      final available = session == null || metricAvailable(m, session, app.live);
                      return item(
                        m.key,
                        m.name,
                        '${m.short} · ${m.displayUnit(app.settings.imperial)}',
                        tag: !available ? 'N/A' : m.estimate ? 'CALC' : '',
                        available: available,
                      );
                    }),
                ]),
                SizedBox(height: 12 * s),
                Text(
                  'Only data on screen is polled, so every extra gauge slows the refresh slightly. '
                  'N/A: this car does not report it. CALC: worked out from other readings.',
                  style: huText(s, 15, color: Hu.dim),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
