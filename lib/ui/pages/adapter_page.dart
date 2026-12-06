/// ADAPTER: pick and connect an adapter (demo, Wi-Fi, Bluetooth LE), follow
/// the connect steps, and see what the car reported.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../obd/transport/ble_transport.dart';
import '../../obd/transport/transport.dart';
import '../app_scope.dart';
import '../kit.dart';

class AdapterPage extends StatefulWidget {
  const AdapterPage({super.key});
  @override
  State<AdapterPage> createState() => _AdapterPageState();
}

class _AdapterPageState extends State<AdapterPage> {
  final _scanner = BleScanner();
  StreamSubscription<List<BleFound>>? _scanSub;
  List<BleFound> _found = [];
  bool _scanning = false;
  String? _scanError;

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

  Future<void> _connect(AppController app, TransportSpec spec) async {
    if (_scanning) await _scanner.stop();
    await app.connect(spec);
  }

  Future<void> _editWifi(AppController app) async {
    final st = app.settings;
    final value = await showHuTextInput(
      context,
      title: 'Wi-Fi adapter address (IP:port)',
      initial: '${st.wifiHost}:${st.wifiPort}',
      confirm: 'CONNECT',
      keyboard: TextInputType.url,
    );
    if (value == null || value.isEmpty) return;
    final i = value.lastIndexOf(':');
    final host = i > 0 ? value.substring(0, i).trim() : value;
    final port = i > 0 ? int.tryParse(value.substring(i + 1).trim()) ?? 35000 : 35000;
    st.setWifi(host, port);
    await _connect(app, TransportSpec.wifi(host, port));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = pageScale(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app, app.settings]),
      builder: (context, _) {
        final connecting = app.state == LinkState.connecting || app.state == LinkState.reconnecting;
        return HuPage(
          title: 'ADAPTER',
          actions: [
            HuButton(_scanning ? 'SCANNING…' : 'SCAN FOR ADAPTERS', s: s, onTap: _scanning ? null : _scan),
            HuButton('DISCONNECT', s: s, onTap: app.state == LinkState.idle ? null : app.disconnect),
          ],
          body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _list(app, s, connecting)),
            SizedBox(width: 16 * s),
            SizedBox(width: 440 * s, child: _status(app, s, connecting)),
          ]),
        );
      },
    );
  }

  Widget _list(AppController app, double s, bool connecting) {
    final st = app.settings;
    final current = app.spec;
    bool isCurrent(TransportSpec t) =>
        current != null && app.state != LinkState.idle && current.kind == t.kind && current.address == t.address;
    final wifi = TransportSpec.wifi(st.wifiHost, st.wifiPort);
    Widget row(TransportSpec spec, String name, String addr, String tag, Color tagColor, {Widget? trailing}) =>
        Padding(
          padding: EdgeInsets.only(bottom: 8 * s),
          child: HuCard(
            s: s,
            border: isCurrent(spec) ? Hu.accent : Hu.line,
            padding: EdgeInsets.symmetric(horizontal: 16 * s, vertical: 12 * s),
            onTap: connecting ? null : () => _connect(app, spec),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: huText(s, 22)),
                  Text(addr, style: huText(s, 15, color: Hu.dim, family: Hu.mono)),
                ]),
              ),
              if (trailing != null) ...[trailing, SizedBox(width: 12 * s)],
              Text(tag, style: huText(s, 16, color: tagColor)),
            ]),
          ),
        );
    return ListView(children: [
      Padding(
        padding: EdgeInsets.only(bottom: 10 * s),
        child: Text(
          _scanError ?? 'Ignition on first. Bluetooth LE adapters appear after a scan and need no pairing.',
          style: huText(s, 16, color: _scanError == null ? Hu.dim : Hu.danger),
        ),
      ),
      if (st.lastAdapter != null && st.lastAdapter!.kind == TransportKind.ble)
        row(st.lastAdapter!, st.lastAdapter!.label, '${st.lastAdapter!.address} · last used', 'BLE', Hu.accent),
      row(const TransportSpec.demo(), 'Demo car', 'simulated · no adapter needed', 'DEMO', Hu.accent),
      row(wifi, 'Wi-Fi adapter', '${st.wifiHost}:${st.wifiPort}', 'WI-FI', Hu.accent,
          trailing: HuButton('EDIT', s: s, size: 15, onTap: connecting ? null : () => _editWifi(app))),
      for (final d in _found)
        row(
          TransportSpec.ble(d.id, d.name),
          d.name.isEmpty ? 'Unnamed device' : d.name,
          '${d.id}${d.rssi == null ? '' : ' · ${d.rssi} dBm'}',
          'BLE',
          d.looksLikeObd ? Hu.accent : Hu.dim,
        ),
    ]);
  }

  Widget _status(AppController app, double s, bool connecting) {
    final session = app.session;
    final note = switch (app.state) {
      LinkState.connected => 'Connected · polling ${app.spec?.label}',
      LinkState.failed => app.message ?? 'Connection failed',
      LinkState.reconnecting => app.message ?? 'Reconnecting…',
      LinkState.connecting => 'Connecting… if it fails the app retries 3 times',
      LinkState.idle => 'Not connected. Tap an adapter on the left.',
    };
    final steps = app.progress;
    Widget kv(String k, String v) => Padding(
          padding: EdgeInsets.only(bottom: 6 * s),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 150 * s, child: Text(k, style: huText(s, 16, color: Hu.dim))),
            Expanded(child: SelectableText(v, style: huText(s, 16, family: Hu.mono))),
          ]),
        );
    return HuCard(
      s: s,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        HuLabel('Connection', s: s),
        SizedBox(height: 10 * s),
        Expanded(
          child: ListView(children: [
            if (app.connected && session != null) ...[
              kv('Adapter', session.adapterVersion),
              kv('Protocol', session.protocolName),
              kv('VIN', session.vin ?? 'not reported'),
              kv('Modules', session.ecus.join(', ')),
              kv('Supported PIDs', '${session.supported.length}'),
              // Whether the dash's gear comes from the car or is learned.
              kv(
                  'Gear',
                  session.gearEcu == null
                      ? 'learned from RPM and speed'
                      : 'reported by the ${session.gearEcu == session.engineEcu ? 'engine' : 'transmission'} '
                          '(${session.gearEcu}, PID A4)'),
              if (session.adapterVoltage != null) kv('Battery', session.adapterVoltage!),
            ] else
              for (var i = 0; i < steps.length; i++)
                Builder(builder: (context) {
                  final current = connecting && i == steps.length - 1;
                  return Padding(
                    padding: EdgeInsets.only(bottom: 8 * s),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(
                        width: 24 * s,
                        child: Text(current ? '…' : '✓',
                            style: huText(s, 18, color: current ? Hu.accent : Hu.text, family: Hu.mono)),
                      ),
                      Expanded(child: Text(steps[i], style: huText(s, 18, color: current ? Hu.accent : Hu.text))),
                    ]),
                  );
                }),
          ]),
        ),
        Text(note, style: huText(s, 16, color: app.state == LinkState.failed ? Hu.danger : Hu.dim)),
      ]),
    );
  }
}
