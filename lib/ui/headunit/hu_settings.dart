/// The head-unit SETTINGS panel: Adapter, Layout, Units & log.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/settings.dart';
import '../../obd/metrics.dart';
import '../../obd/transport/ble_transport.dart';
import '../../obd/transport/transport.dart';
import '../app_scope.dart';
import 'hu_model.dart';

Future<void> showHeadUnitSettings(BuildContext context, double s) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => _HuSettings(s: s),
    );

/// Tiles that can go in the bottom row (the hero row is fixed).
const huCatalog = [
  'throttle', 'fuel_level', 'economy', 'iat', 'voltage', 'load', 'maf', 'map',
  'timing', 'stft1', 'ltft1', 'fuel_flow', 'boost', 'pedal', 'cmd_lambda',
  'cat_temp', 'abs_load', 'baro', 'ambient', 'fuel_rate',
];

class _HuSettings extends StatefulWidget {
  const _HuSettings({required this.s});
  final double s;
  @override
  State<_HuSettings> createState() => _HuSettingsState();
}

class _HuSettingsState extends State<_HuSettings> {
  String _tab = 'adapter';
  final _scanner = BleScanner();
  StreamSubscription<List<BleFound>>? _scanSub;
  List<BleFound> _found = [];
  bool _scanning = false;
  String? _scanError;

  double get s => widget.s;

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _scanError = null;
    });
    try {
      _scanSub ??= _scanner.updates.listen((l) {
        if (mounted) setState(() => _found = l);
      });
      await _scanner.start();
      await Future<void>.delayed(const Duration(seconds: 10));
      await _scanner.stop();
    } catch (e) {
      _scanError = e is StateError ? e.message : 'Scan failed: $e';
    }
    if (mounted) setState(() => _scanning = false);
  }

  TextStyle _t(double size, {Color color = Hu.text, FontWeight weight = FontWeight.w400, String family = Hu.label}) =>
      TextStyle(fontFamily: family, fontSize: size * s, color: color, fontWeight: weight);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Hu.card,
      insetPadding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16 * s)),
      child: SizedBox(
        width: (1024 * s).clamp(0, size.width - 16),
        height: (612 * s).clamp(0, size.height - 16),
        child: Padding(
          padding: EdgeInsets.all(24 * s),
          child: ListenableBuilder(
            listenable: Listenable.merge([app, app.settings, app.recorder]),
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  for (final (id, label) in [('adapter', 'Adapter'), ('layout', 'Layout'), ('units', 'Units & log')]) ...[
                    _chip(label, _tab == id, () => setState(() => _tab = id), size: 20),
                    SizedBox(width: 12 * s),
                  ],
                  const Spacer(),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: Padding(
                      padding: EdgeInsets.all(12 * s),
                      child: Text('DONE', style: _t(20, color: Hu.accent, weight: FontWeight.w700)),
                    ),
                  ),
                ]),
                SizedBox(height: 16 * s),
                Expanded(
                  child: switch (_tab) {
                    'layout' => _layout(app),
                    'units' => _units(app),
                    _ => _adapter(app),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap, {double size = 18}) => Material(
        color: on ? Hu.accent : Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8 * s), side: const BorderSide(color: Hu.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(8 * s),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 18 * s, vertical: 11 * s),
            child: Text(label, style: _t(size, color: on ? Colors.black : Hu.text, weight: FontWeight.w500)),
          ),
        ),
      );

  // ------------------------------------------------------------- adapter --

  Widget _adapter(AppController app) {
    final settings = app.settings;
    final current = app.spec;
    bool isCurrent(TransportSpec t) =>
        current != null && app.state != LinkState.idle && current.kind == t.kind && current.address == t.address;
    final wifi = TransportSpec.wifi(settings.wifiHost, settings.wifiPort);
    final rows = <(TransportSpec, String, String, Color)>[
      (const TransportSpec.demo(), 'Demo car', 'simulated · no adapter needed', Hu.accent),
      (wifi, 'Wi-Fi adapter', '${settings.wifiHost}:${settings.wifiPort}', Hu.accent),
      for (final d in _found)
        (TransportSpec.ble(d.id, d.name), d.name.isEmpty ? 'Unnamed device' : d.name,
            '${d.id}${d.rssi == null ? '' : ' · ${d.rssi} dBm'}', d.looksLikeObd ? Hu.accent : Hu.dim),
    ];
    String tag(TransportSpec t) => switch (t.kind) {
          TransportKind.demo => 'DEMO',
          TransportKind.wifi => 'WI-FI',
          TransportKind.ble => 'BLE',
        };

    final steps = app.progress;
    final connecting = app.state == LinkState.connecting || app.state == LinkState.reconnecting;
    final note = switch (app.state) {
      LinkState.connected => 'Connected · polling ${app.spec?.label}',
      LinkState.failed => app.message ?? 'Connection failed',
      LinkState.reconnecting => app.message ?? 'Reconnecting…',
      LinkState.connecting => 'Connecting… on failure the app retries 3 times',
      LinkState.idle => 'Not connected. Tap an adapter on the left.',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          _chip(_scanning ? 'Scanning…' : 'Scan for adapters', false, _scanning ? () {} : _scan),
          SizedBox(width: 12 * s),
          _chip('Disconnect', false, app.disconnect),
          SizedBox(width: 12 * s),
          Expanded(
            child: Text(
              _scanError ?? 'Bluetooth LE adapters show up after a scan. Ignition on first.',
              style: _t(16, color: _scanError == null ? Hu.dim : Hu.danger),
            ),
          ),
        ]),
        SizedBox(height: 14 * s),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => SizedBox(height: 8 * s),
                  itemBuilder: (context, i) {
                    final (spec, name, addr, tagColor) = rows[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(10 * s),
                      onTap: connecting ? null : () => app.connect(spec),
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 16 * s, vertical: 12 * s),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10 * s),
                          border: Border.all(color: isCurrent(spec) ? Hu.accent : Hu.line),
                        ),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(name, style: _t(22)),
                              Text(addr, style: _t(15, color: Hu.dim, family: Hu.mono)),
                            ]),
                          ),
                          Text(tag(spec), style: _t(16, color: tagColor)),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              SizedBox(width: 16 * s),
              Container(
                width: 400 * s,
                padding: EdgeInsets.all(16 * s),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10 * s),
                  border: Border.all(color: Hu.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('CONNECTION', style: _t(16, color: Hu.dim).copyWith(letterSpacing: 1.3)),
                    SizedBox(height: 10 * s),
                    Expanded(
                      child: ListView(
                        children: [
                          for (var i = 0; i < steps.length; i++)
                            Builder(builder: (context) {
                              final current = connecting && i == steps.length - 1;
                              return Padding(
                                padding: EdgeInsets.only(bottom: 8 * s),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  SizedBox(
                                    width: 24 * s,
                                    child: Text(current ? '…' : '✓',
                                        style: _t(18, color: current ? Hu.accent : Hu.text, family: Hu.mono)),
                                  ),
                                  Expanded(child: Text(steps[i], style: _t(18, color: current ? Hu.accent : Hu.text))),
                                ]),
                              );
                            }),
                        ],
                      ),
                    ),
                    Text(note,
                        style: _t(15, color: app.state == LinkState.failed ? Hu.danger : Hu.dim)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------- layout --

  Widget _layout(AppController app) {
    final selected = app.settings.headUnitTiles;
    final session = app.session;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Bottom tiles: tap to toggle (up to 12). Only PIDs on screen are polled, so fewer tiles '
          'means faster refresh. RPM, speed, coolant and oil are fixed in the top row.',
          style: _t(16, color: Hu.dim),
        ),
        SizedBox(height: 12 * s),
        Expanded(
          child: GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 8 * s,
            crossAxisSpacing: 8 * s,
            childAspectRatio: 7.5,
            children: [
              for (final key in huCatalog)
                Builder(builder: (context) {
                  final m = Metrics.byKey[key]!;
                  final on = selected.contains(key);
                  final available = session == null || metricAvailable(m, session, app.live);
                  final tag = !available ? 'N/A on this car' : m.estimate ? 'calculated' : '';
                  return InkWell(
                    borderRadius: BorderRadius.circular(10 * s),
                    onTap: () {
                      final next = List.of(selected);
                      if (on) {
                        next.remove(key);
                      } else if (next.length < 12) {
                        next.add(key);
                      }
                      app.settings.setHeadUnitTiles(next);
                    },
                    child: Container(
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
                            border: Border.all(color: on ? Hu.accent : Hu.dim, width: 2 * s),
                          ),
                          child: on ? Icon(Icons.check, size: 16 * s, color: Hu.bg) : null,
                        ),
                        SizedBox(width: 14 * s),
                        Expanded(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(20))),
                        Text(tag, style: _t(15, color: available ? Hu.accent : Hu.warn)),
                      ]),
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- units --

  Widget _units(AppController app) {
    final st = app.settings;
    Widget row(String label, List<Widget> children) => Padding(
          padding: EdgeInsets.only(bottom: 22 * s),
          child: Row(children: [
            SizedBox(width: 240 * s, child: Text(label, style: _t(22))),
            ...children,
          ]),
        );
    final rec = app.recorder.recording;
    return ListView(
      children: [
        row('Units', [
          _chip('Metric (°C, km/h, kPa)', !st.imperial, () => st.setImperial(false)),
          SizedBox(width: 12 * s),
          _chip('Imperial (°F, mph, psi)', st.imperial, () => st.setImperial(true)),
        ]),
        row('Record session', [
          GestureDetector(
            onTap: () => rec ? app.stopRecording() : app.startRecording(),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 56 * s,
              height: 32 * s,
              decoration: BoxDecoration(
                color: rec ? Hu.accent : const Color(0xFF3A4450),
                borderRadius: BorderRadius.circular(16 * s),
              ),
              alignment: rec ? Alignment.centerRight : Alignment.centerLeft,
              padding: EdgeInsets.all(4 * s),
              child: Container(
                width: 24 * s,
                height: 24 * s,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              ),
            ),
          ),
          SizedBox(width: 12 * s),
          Expanded(
            child: Text('CSV log + trip summary, 5 rows/s. Open APP → Logs to view or share.',
                style: _t(16, color: Hu.dim)),
          ),
        ]),
        row('Open on start-up', [
          for (final (mode, label) in [
            (HeadUnitMode.auto, 'Auto'),
            (HeadUnitMode.always, 'Always this dash'),
            (HeadUnitMode.never, 'Phone layout'),
          ]) ...[
            _chip(label, st.headUnitMode == mode, () => st.setHeadUnitMode(mode)),
            SizedBox(width: 12 * s),
          ],
        ]),
        Text(
          'Auto opens this dash when the screen is landscape and at least tablet-sized, '
          'which covers most head units. Pick "Always" if yours opens the phone layout.',
          style: _t(16, color: Hu.dim),
        ),
      ],
    );
  }
}
