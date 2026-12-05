import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../obd/transport/ble_transport.dart';
import '../obd/transport/transport.dart';
import 'app_scope.dart';
import 'theme.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _scanner = BleScanner();
  StreamSubscription<List<BleFound>>? _scanSub;
  List<BleFound> _found = [];
  bool _scanning = false;
  String? _scanError;
  late final TextEditingController _host;
  late final TextEditingController _port;
  bool _initialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    final s = AppScope.of(context).settings;
    _host = TextEditingController(text: s.wifiHost);
    _port = TextEditingController(text: '${s.wifiPort}');
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanner.dispose();
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _scanError = null;
      _found = [];
    });
    try {
      _scanSub ??= _scanner.updates.listen((list) => setState(() => _found = list));
      await _scanner.start();
      await Future<void>.delayed(const Duration(seconds: 12));
      await _scanner.stop();
    } catch (e) {
      _scanError = e is StateError ? e.message : 'Bluetooth scan failed: $e';
    }
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _connect(TransportSpec spec) async {
    await _scanner.stop();
    if (!mounted) return;
    final app = AppScope.of(context);
    final nav = Navigator.of(context);
    final ok = await app.connect(spec);
    if (ok && mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Connect')),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final busy = app.state == LinkState.connecting || app.state == LinkState.reconnecting;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (app.connected) _connectedCard(app),
              if (busy) _progressCard(app),
              if (app.state == LinkState.failed && app.message != null)
                _messageCard(app.message!, AppColors.bad),
              if (!busy && !app.connected) ...[
                if (app.settings.lastAdapter != null &&
                    app.settings.lastAdapter!.kind != TransportKind.demo) ...[
                  FilledButton.icon(
                    onPressed: () => _connect(app.settings.lastAdapter!),
                    icon: const Icon(Icons.refresh),
                    label: Text('Reconnect to ${app.settings.lastAdapter!.label}'),
                  ),
                  const SizedBox(height: 16),
                ],
                _section(
                  icon: Icons.directions_car_filled,
                  title: 'Demo car',
                  body: 'A simulated petrol car lapping a test circuit. Gauges, fault codes, '
                      'lap timer and logging all work without an adapter.',
                  child: FilledButton(
                    onPressed: () => _connect(const TransportSpec.demo()),
                    child: const Text('Start demo'),
                  ),
                ),
                const SizedBox(height: 12),
                _section(
                  icon: Icons.bluetooth,
                  title: 'Bluetooth LE adapter',
                  body: 'Plug the adapter in, turn the ignition on, then scan. '
                      'BLE adapters do not need pairing in the phone settings.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _scanning ? null : _scan,
                        icon: _scanning
                            ? const SizedBox(
                                width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.bluetooth_searching),
                        label: Text(_scanning ? 'Scanning…' : 'Scan for adapters'),
                      ),
                      if (_scanError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_scanError!, style: const TextStyle(color: AppColors.bad)),
                        ),
                      for (final d in _found.take(15))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.memory,
                              color: d.looksLikeObd ? AppColors.accent : AppColors.textDim),
                          title: Text(d.name.isEmpty ? 'Unnamed device' : d.name),
                          subtitle: Text(
                              '${d.id}${d.rssi == null ? '' : ' · ${d.rssi} dBm'}',
                              style: const TextStyle(fontSize: 12)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _connect(TransportSpec.ble(d.id, d.name)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _section(
                  icon: Icons.wifi,
                  title: 'Wi-Fi adapter or simulator',
                  body: 'Join the adapter\'s Wi-Fi network first. For the laptop simulator, '
                      'enter your computer\'s IP address and port 35000.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _host,
                              decoration: const InputDecoration(labelText: 'Address', isDense: true),
                              keyboardType: TextInputType.url,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _port,
                              decoration: const InputDecoration(labelText: 'Port', isDense: true),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () {
                          final port = int.tryParse(_port.text.trim()) ?? 35000;
                          final host = _host.text.trim();
                          app.settings.setWifi(host, port);
                          _connect(TransportSpec.wifi(host, port));
                        },
                        child: const Text('Connect over Wi-Fi'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'No adapter yet? The Track tab works with just your phone\'s GPS: '
                  'lap timing and track logging, without engine data.',
                  style: TextStyle(color: AppColors.textDim, height: 1.4),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _section({
    required IconData icon,
    required String title,
    required String body,
    required Widget child,
  }) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(icon, color: AppColors.accent),
                const SizedBox(width: 10),
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 8),
              Text(body, style: const TextStyle(color: AppColors.textDim, height: 1.4)),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );

  Widget _progressCard(AppController app) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    app.state == LinkState.reconnecting
                        ? (app.message ?? 'Reconnecting…')
                        : 'Connecting to ${app.spec?.label ?? 'adapter'}…',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              for (final step in app.progress)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('• $step', style: const TextStyle(color: AppColors.textDim)),
                ),
              const SizedBox(height: 8),
              TextButton(onPressed: app.disconnect, child: const Text('Cancel')),
            ],
          ),
        ),
      );

  Widget _messageCard(String text, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Card(
          color: color.withValues(alpha: 0.12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, color: color),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
              ],
            ),
          ),
        ),
      );

  Widget _connectedCard(AppController app) {
    final s = app.session;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.check_circle, color: AppColors.good),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Connected to ${app.spec?.label}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ]),
            const SizedBox(height: 12),
            if (s != null) ...[
              _kv('Adapter', s.adapterVersion),
              _kv('Protocol', s.protocolName),
              _kv('VIN', s.vin ?? 'not reported'),
              _kv('Modules', s.ecus.join(', ')),
              _kv('Supported PIDs', '${s.supported.length}'),
              if (s.adapterVoltage != null) _kv('Battery (adapter)', s.adapterVoltage!),
            ],
            const SizedBox(height: 12),
            OutlinedButton(onPressed: app.disconnect, child: const Text('Disconnect')),
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 130, child: Text(k, style: const TextStyle(color: AppColors.textDim))),
            Expanded(child: SelectableText(v)),
          ],
        ),
      );
}
