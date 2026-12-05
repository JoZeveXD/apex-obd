import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../obd/dtc.dart';
import '../obd/obd_session.dart';
import 'app_scope.dart';
import 'format.dart';
import 'home_shell.dart';
import 'theme.dart';

class CodesScreen extends StatelessWidget {
  const CodesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        if (!app.connected) {
          return EmptyState(
            icon: Icons.build_outlined,
            title: 'Not connected',
            message: 'Connect to the car to read check-engine codes, freeze frame data and emissions readiness.',
            actions: [
              FilledButton(onPressed: () => openConnect(context), child: const Text('Connect')),
            ],
          );
        }
        final report = app.dtcReport;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: app.dtcBusy ? null : app.readCodes,
                  icon: const Icon(Icons.search),
                  label: Text(report == null ? 'Scan for codes' : 'Scan again'),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.bad,
                  side: BorderSide(
                      color: AppColors.bad.withValues(alpha: app.dtcBusy || report == null ? 0.25 : 0.7)),
                ),
                onPressed: app.dtcBusy || report == null ? null : () => _confirmClear(context, app),
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Clear'),
              ),
            ]),
            if (app.dtcBusy)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (app.dtcError != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(app.dtcError!, style: const TextStyle(color: AppColors.bad)),
              ),
            if (report == null && !app.dtcBusy)
              const Padding(
                padding: EdgeInsets.only(top: 32),
                child: Text(
                  'Scan with the ignition on. It takes a few seconds and reads every module that answers.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textDim, height: 1.4),
                ),
              ),
            if (report != null) ..._report(report),
          ],
        );
      },
    );
  }

  List<Widget> _report(DtcReport r) {
    final byKind = {
      for (final k in DtcKind.values) k: r.codes.where((c) => c.kind == k).toList(),
    };
    final engine = r.status.entries.where((e) => e.key == '7E8' || e.key == '10').firstOrNull ??
        r.status.entries.firstOrNull;
    return [
      const SizedBox(height: 16),
      Card(
        color: r.milOn ? AppColors.bad.withValues(alpha: 0.12) : AppColors.good.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(r.milOn ? Icons.warning_rounded : Icons.check_circle,
                size: 36, color: r.milOn ? AppColors.bad : AppColors.good),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.milOn ? 'Check-engine light is ON' : 'Check-engine light is off',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  '${r.codes.length} code${r.codes.length == 1 ? '' : 's'} from '
                  '${r.status.length} module${r.status.length == 1 ? '' : 's'} · scanned ${formatDateTime(r.time)}',
                  style: const TextStyle(color: AppColors.textDim, fontSize: 12),
                ),
              ]),
            ),
          ]),
        ),
      ),
      for (final kind in DtcKind.values)
        if (byKind[kind]!.isNotEmpty) ...[
          const SizedBox(height: 20),
          Eyebrow('${kind.label} (${byKind[kind]!.length})'),
          const SizedBox(height: 4),
          Text(kind.explanation, style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
          const SizedBox(height: 8),
          for (final d in byKind[kind]!) _DtcCard(dtc: d),
        ],
      if (r.codes.isEmpty) ...[
        const SizedBox(height: 20),
        const Text('No fault codes stored.', style: TextStyle(color: AppColors.textDim)),
      ],
      if (r.freezeFrame != null) ...[
        const SizedBox(height: 20),
        Eyebrow('Freeze frame · ${r.freezeFrame!.dtc}'),
        const SizedBox(height: 4),
        const Text('Engine conditions when that code was set.',
            style: TextStyle(color: AppColors.textDim, fontSize: 12)),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 24,
              runSpacing: 12,
              children: [
                for (final e in r.freezeFrame!.values.entries)
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Eyebrow(e.key.short),
                    Text('${e.value.toStringAsFixed(e.key.decimals)} ${e.key.unit}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, fontFeatures: tabular)),
                  ]),
              ],
            ),
          ),
        ),
      ],
      if (engine != null) ...[
        const SizedBox(height: 20),
        const Eyebrow('Emissions readiness'),
        const SizedBox(height: 4),
        Text(
          engine.value.incompleteCount == 0
              ? 'All monitors have completed. The car is ready for an emissions inspection.'
              : '${engine.value.incompleteCount} monitor${engine.value.incompleteCount == 1 ? ' has' : 's have'} '
                  'not completed. Normal for a while after clearing codes or disconnecting the battery.',
          style: const TextStyle(color: AppColors.textDim, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (final m in engine.value.monitors.entries)
                ListTile(
                  dense: true,
                  title: Text(m.key),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(m.value ? 'Complete' : 'Incomplete',
                        style: TextStyle(color: m.value ? AppColors.good : AppColors.warn)),
                    const SizedBox(width: 8),
                    Icon(m.value ? Icons.check_circle : Icons.schedule,
                        size: 18, color: m.value ? AppColors.good : AppColors.warn),
                  ]),
                ),
            ],
          ),
        ),
      ],
      for (final n in r.notes)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(n, style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
        ),
    ];
  }

  Future<void> _confirmClear(BuildContext context, AppController app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear fault codes?'),
        content: const Text(
          'This erases stored and pending codes, freeze frame data and emissions readiness '
          'on every module that accepts it.\n\n'
          '• Do it with the engine off and the ignition on.\n'
          '• Note the codes first: the information is gone afterwards.\n'
          '• The car needs some driving before it can pass an emissions inspection again.\n'
          '• If the fault is still there, the code and light will come back.',
          style: TextStyle(height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.bad, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear codes'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final result = await app.clearCodes();
    if (result == null) return;
    messenger.showSnackBar(SnackBar(
      content: Text(result.success
          ? 'Cleared on ${result.acknowledged.map(ecuName).join(', ')}.'
          : result.refusedReason ?? 'Clear failed.'),
    ));
  }
}

class _DtcCard extends StatelessWidget {
  const _DtcCard({required this.dtc});
  final Dtc dtc;

  @override
  Widget build(BuildContext context) {
    final color = switch (dtc.kind) {
      DtcKind.stored => AppColors.bad,
      DtcKind.pending => AppColors.warn,
      DtcKind.permanent => AppColors.info,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(dtc.code,
                    style: TextStyle(
                        color: color, fontWeight: FontWeight.w800, fontSize: 16, fontFeatures: tabular)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(dtc.description, style: const TextStyle(height: 1.35)),
                  const SizedBox(height: 4),
                  Text(ecuName(dtc.ecu), style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
