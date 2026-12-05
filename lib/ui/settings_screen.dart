import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const _Header('Units'),
            SwitchListTile(
              title: const Text('Imperial units'),
              subtitle: const Text('mph, °F, psi, miles, mpg (US)'),
              value: s.imperial,
              onChanged: s.setImperial,
            ),
            const _Header('Vehicle'),
            ListTile(
              title: const Text('Engine displacement'),
              subtitle: Text(
                s.displacementL == null
                    ? 'Not set. Only needed for fuel estimates on cars without a MAF sensor.'
                    : '${s.displacementL!.toStringAsFixed(1)} L. Used for fuel estimates when the car has no MAF sensor.',
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _editDisplacement(context),
            ),
            const _Header('Lap timer'),
            ListTile(
              title: const Text('Minimum lap time'),
              subtitle: Text('${s.minLapSeconds} s. Crossings sooner than this are ignored.'),
            ),
            Slider(
              min: 10,
              max: 180,
              divisions: 34,
              value: s.minLapSeconds.toDouble().clamp(10, 180),
              label: '${s.minLapSeconds} s',
              onChanged: (v) => s.setMinLapSeconds(v.round()),
            ),
            if (s.tracks.isNotEmpty) ...[
              const _Header('Saved start/finish lines'),
              for (var i = 0; i < s.tracks.length; i++)
                ListTile(
                  leading: Icon(i == s.activeTrack ? Icons.flag : Icons.outlined_flag,
                      color: i == s.activeTrack ? AppColors.accent : null),
                  title: Text(s.tracks[i].name),
                  subtitle: Text(
                      '${s.tracks[i].lat.toStringAsFixed(5)}, ${s.tracks[i].lon.toStringAsFixed(5)} · heading ${s.tracks[i].bearing.toStringAsFixed(0)}°'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      s.deleteTrack(i);
                      app.selectTrack(s.activeTrack);
                    },
                  ),
                ),
            ],
            const _Header('Adapter'),
            ListTile(
              title: const Text('Adapter traffic log'),
              subtitle: const Text('Every command and reply this session. Useful when an adapter misbehaves.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _AdapterLog())),
            ),
            const ListTile(
              title: Text('Which adapter to buy'),
              subtitle: Text(
                'Any ELM327-compatible Bluetooth LE adapter works with this app. Well-made ones such as '
                'OBDLink CX or Vgate iCar Pro BLE answer faster and more reliably than cheap "v1.5" clones, '
                'which matters for lap logging. Classic Bluetooth adapters (the kind that pair with PIN 1234) '
                'are not supported yet.',
              ),
            ),
            const _Header('About'),
            const ListTile(
              title: Text('Apex OBD'),
              subtitle: Text(
                'Reads standard OBD2 (SAE J1979) data through an ELM327 adapter. It only reads data, '
                'except "Clear codes", which you confirm first. Fuel figures are estimates. '
                'Do not use the app while driving on public roads.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editDisplacement(BuildContext context) async {
    final s = AppScope.of(context).settings;
    final c = TextEditingController(text: s.displacementL?.toString() ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Engine displacement (litres)'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: 'e.g. 2.0', suffixText: 'L'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Clear')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (result == null) return;
    final v = double.tryParse(result.replaceAll(',', '.'));
    s.setDisplacement(v != null && v > 0.3 && v < 10 ? v : null);
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
        child: Eyebrow(text, color: AppColors.accent),
      );
}

class _AdapterLog extends StatelessWidget {
  const _AdapterLog();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final lines = app.session?.elm.log ?? const <String>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Adapter log'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: lines.join('\n')));
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
            },
          ),
        ],
      ),
      body: lines.isEmpty
          ? const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Nothing logged',
              message: 'Connect to an adapter first.')
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: lines.length,
              itemBuilder: (context, i) => Text(
                lines[lines.length - 1 - i],
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppColors.textDim),
              ),
            ),
    );
  }
}
