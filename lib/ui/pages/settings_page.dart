/// SETTINGS, in tabs like the mockup's settings panel: units and logging,
/// the classic dash's tiles, vehicle and lap timer, adapter log, about.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../app_scope.dart';
import '../gauge_picker.dart';
import '../headunit/hu_model.dart' show metricAvailable;
import '../kit.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _tab = 'units';

  static const _tabs = [
    ('units', 'Units & log'),
    ('layout', 'Layout'),
    ('vehicle', 'Vehicle & laps'),
    ('log', 'Adapter log'),
    ('about', 'About'),
  ];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = pageScale(context);
    return HuPage(
      title: 'SETTINGS',
      body: ListenableBuilder(
        listenable: Listenable.merge([app, app.settings, app.recorder]),
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (id, label) in _tabs) ...[
                  HuButton(label, s: s, size: 20, selected: _tab == id, onTap: () => setState(() => _tab = id)),
                  SizedBox(width: 12 * s),
                ],
              ]),
            ),
            SizedBox(height: 16 * s),
            Expanded(
              child: switch (_tab) {
                'layout' => _layout(app, s),
                'vehicle' => _vehicle(app, s),
                'log' => _log(app, s),
                'about' => _about(s),
                _ => _units(app, s),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(double s, String label, List<Widget> children, {String? note}) => Padding(
        padding: EdgeInsets.only(bottom: 20 * s),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(
            width: 300 * s,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: huText(s, 22)),
              if (note != null) Text(note, style: huText(s, 15, color: Hu.dim)),
            ]),
          ),
          ...children,
        ]),
      );

  // --------------------------------------------------------------- units --

  Widget _units(AppController app, double s) {
    final st = app.settings;
    final rec = app.recorder.recording;
    return ListView(children: [
      _row(s, 'Units', [
        HuButton('Metric (°C, km/h, kPa)', s: s, selected: !st.imperial, onTap: () => st.setImperial(false)),
        SizedBox(width: 12 * s),
        HuButton('Imperial (°F, mph, psi)', s: s, selected: st.imperial, onTap: () => st.setImperial(true)),
      ]),
      _row(s, 'Record session', [
        HuToggle(s: s, on: rec, onTap: () => rec ? app.stopRecording() : app.startRecording()),
        SizedBox(width: 16 * s),
        Expanded(
          child: Text('CSV log + trip summary, 5 rows/s. MENU → LOGS to view or share.',
              style: huText(s, 16, color: Hu.dim)),
        ),
      ]),
    ]);
  }

  // -------------------------------------------------------------- layout --

  Widget _layout(AppController app, double s) {
    final st = app.settings;
    final selected = st.headUnitTiles;
    final session = app.session;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(
            'Classic dash bottom tiles: tap to add or remove (up to 12). Long-press any gauge on any dash to '
            'change what it shows. Only data on screen is polled, so fewer gauges means a faster refresh.',
            style: huText(s, 16, color: Hu.dim),
          ),
        ),
        SizedBox(width: 16 * s),
        HuButton('RESET ALL DASHES', s: s, onTap: () async {
          final ok = await showHuConfirm(
            context,
            title: 'Reset every dash?',
            body: 'Every gauge on every theme goes back to what it showed at first, and the classic dash '
                'gets its six default tiles back.',
            confirm: 'RESET',
          );
          if (ok) st.resetGauges();
        }),
      ]),
      SizedBox(height: 12 * s),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth - 2 * 8 * s) / 3;
          return SingleChildScrollView(
            child: Wrap(spacing: 8 * s, runSpacing: 8 * s, children: [
              for (final m in gaugeCatalog(app))
                Builder(builder: (context) {
                  final on = selected.contains(m.key);
                  final available = session == null || metricAvailable(m, session, app.live);
                  return SizedBox(
                    width: w,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10 * s),
                      onTap: () {
                        final next = List.of(selected);
                        if (on) {
                          next.remove(m.key);
                        } else if (next.length < 12) {
                          next.add(m.key);
                        }
                        st.setHeadUnitTiles(next);
                      },
                      child: Container(
                        height: 52 * s,
                        padding: EdgeInsets.symmetric(horizontal: 14 * s),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10 * s),
                          border: Border.all(color: Hu.line),
                        ),
                        child: Row(children: [
                          Container(
                            width: 24 * s,
                            height: 24 * s,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: on ? Hu.accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(5 * s),
                              border: Border.all(color: on ? Hu.accent : Hu.dim, width: math.max(1, 2 * s)),
                            ),
                            child: on ? Icon(Icons.check, size: 16 * s, color: Hu.bg) : null,
                          ),
                          SizedBox(width: 12 * s),
                          Expanded(
                            child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: huText(s, 18)),
                          ),
                          Text(!available ? 'N/A' : m.estimate ? 'CALC' : '',
                              style: huText(s, 14, color: available ? Hu.accent : Hu.warn)),
                        ]),
                      ),
                    ),
                  );
                }),
            ]),
          );
        }),
      ),
    ]);
  }

  // ------------------------------------------------------------- vehicle --

  Widget _vehicle(AppController app, double s) {
    final st = app.settings;
    final disp = st.displacementL;
    return ListView(children: [
      _row(
        s,
        'Engine size',
        [
          HuStepper(
            s: s,
            value: disp == null ? 'NOT SET' : '${disp.toStringAsFixed(1)} L',
            onMinus: () => st.setDisplacement(disp == null ? 2.0 : math.max(0.6, ((disp - 0.1) * 10).round() / 10)),
            onPlus: () => st.setDisplacement(disp == null ? 2.0 : math.min(8.0, ((disp + 0.1) * 10).round() / 10)),
          ),
          SizedBox(width: 12 * s),
          HuButton('CLEAR', s: s, onTap: disp == null ? null : () => st.setDisplacement(null)),
        ],
        note: 'Only for fuel estimates on cars without a MAF sensor',
      ),
      _row(
        s,
        'Fuel tank',
        [
          HuStepper(
            s: s,
            value: st.tankL == null ? 'NOT SET' : '${st.tankL!.round()} L',
            onMinus: () => st.setTank(st.tankL == null ? 50 : math.max(20, st.tankL! - 1)),
            onPlus: () => st.setTank(st.tankL == null ? 50 : math.min(150, st.tankL! + 1)),
          ),
        ],
        note: 'For fuel laps and range',
      ),
      _row(
        s,
        'Shift lights at',
        [
          HuStepper(
            s: s,
            value: '${st.shiftRpm}',
            onMinus: () => st.setShiftRpm(math.max(3000, st.shiftRpm - 100)),
            onPlus: () => st.setShiftRpm(math.min(9900, st.shiftRpm + 100)),
          ),
        ],
        note: 'RPM where the GT3 lights are full and flash',
      ),
      _row(
        s,
        'Minimum lap time',
        [
          HuStepper(
            s: s,
            value: '${st.minLapSeconds} s',
            onMinus: () => st.setMinLapSeconds(math.max(10, st.minLapSeconds - 5)),
            onPlus: () => st.setMinLapSeconds(math.min(180, st.minLapSeconds + 5)),
          ),
        ],
        note: 'Line crossings sooner than this are ignored',
      ),
      HuLabel('Saved start/finish lines', s: s),
      SizedBox(height: 8 * s),
      if (st.tracks.isEmpty) Text('None yet. Mark one in MENU → TRACK.', style: huText(s, 17, color: Hu.dim)),
      for (var i = 0; i < st.tracks.length; i++)
        Padding(
          padding: EdgeInsets.only(bottom: 8 * s),
          child: HuCard(
            s: s,
            border: i == st.activeTrack ? Hu.accent : Hu.line,
            padding: EdgeInsets.symmetric(horizontal: 16 * s, vertical: 10 * s),
            onTap: () => app.selectTrack(i),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(st.tracks[i].name, style: huText(s, 20)),
                  Text(
                    '${st.tracks[i].lat.toStringAsFixed(5)}, ${st.tracks[i].lon.toStringAsFixed(5)} · '
                    'heading ${st.tracks[i].bearing.toStringAsFixed(0)}°',
                    style: huText(s, 15, color: Hu.dim, family: Hu.mono),
                  ),
                ]),
              ),
              if (i == st.activeTrack) ...[
                Text('IN USE', style: huText(s, 15, color: Hu.accent)),
                SizedBox(width: 12 * s),
              ],
              HuButton('DELETE', s: s, size: 15, color: Hu.danger, onTap: () {
                st.deleteTrack(i);
                app.selectTrack(st.activeTrack);
              }),
            ]),
          ),
        ),
    ]);
  }

  // ----------------------------------------------------------------- log --

  Widget _log(AppController app, double s) {
    final lines = app.session?.elm.log ?? const <String>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text('Every command and reply this session. Useful when an adapter misbehaves.',
              style: huText(s, 16, color: Hu.dim)),
        ),
        HuButton('COPY', s: s, onTap: lines.isEmpty
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: lines.join('\n')));
                showHuToast(context, 'Copied to clipboard');
              }),
      ]),
      SizedBox(height: 10 * s),
      Expanded(
        child: HuCard(
          s: s,
          padding: EdgeInsets.all(12 * s),
          child: lines.isEmpty
              ? Center(child: Text('Nothing logged. Connect to an adapter first.', style: huText(s, 18, color: Hu.dim)))
              : ListView.builder(
                  itemCount: lines.length,
                  itemBuilder: (context, i) =>
                      Text(lines[lines.length - 1 - i], style: huText(s, 14, color: Hu.dim, family: Hu.mono)),
                ),
        ),
      ),
    ]);
  }

  // --------------------------------------------------------------- about --

  Widget _about(double s) => ListView(children: [
        Text('Apex OBD', style: huText(s, 26, weight: FontWeight.w700)),
        SizedBox(height: 8 * s),
        Text(
          'Reads standard OBD2 (SAE J1979) data through an ELM327 adapter. It only reads data, except '
          '"Clear codes", which you confirm first. Fuel figures are estimates. Do not use the app while '
          'driving on public roads.',
          style: huText(s, 18, color: Hu.dim, height: 1.35),
        ),
        SizedBox(height: 16 * s),
        HuLabel('Which adapter to buy', s: s),
        SizedBox(height: 6 * s),
        Text(
          'Any ELM327-compatible Bluetooth LE or Wi-Fi adapter works. Well-made ones such as OBDLink CX or '
          'Vgate iCar Pro BLE answer faster and more reliably than cheap "v1.5" clones, which matters for '
          'lap logging. Classic Bluetooth adapters (the kind that pair with PIN 1234) are not supported yet.',
          style: huText(s, 18, color: Hu.dim, height: 1.35),
        ),
      ]);
}
