/// FAULT CODES: read and clear codes, freeze frame and emissions readiness.
library;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../obd/dtc.dart';
import '../../obd/obd_session.dart';
import '../app_scope.dart';
import '../format.dart';
import '../kit.dart';
import 'adapter_page.dart';

class CodesPage extends StatelessWidget {
  const CodesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = pageScale(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final report = app.dtcReport;
        return HuPage(
          title: 'FAULT CODES',
          actions: [
            if (app.connected) ...[
              HuButton(report == null ? 'SCAN FOR CODES' : 'SCAN AGAIN',
                  s: s, selected: true, onTap: app.dtcBusy ? null : app.readCodes),
              HuButton('CLEAR CODES',
                  s: s,
                  color: Hu.danger,
                  onTap: app.dtcBusy || report == null ? null : () => _confirmClear(context, app)),
            ],
          ],
          body: !app.connected
              ? HuEmpty(
                  s: s,
                  title: 'Not connected',
                  message: 'Connect to the car to read check-engine codes, freeze frame data and emissions readiness.',
                  actions: [
                    HuButton('OPEN ADAPTER',
                        s: s,
                        selected: true,
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const AdapterPage()))),
                  ],
                )
              : _body(app, report, s),
        );
      },
    );
  }

  Widget _body(AppController app, DtcReport? report, double s) {
    if (report == null) {
      return HuEmpty(
        s: s,
        title: app.dtcBusy ? 'Scanning…' : 'Ready to scan',
        message: app.dtcError ??
            'Scan with the ignition on. It takes a few seconds and reads every module that answers.',
      );
    }
    final engine =
        report.status.entries.where((e) => e.key == '7E8' || e.key == '10').firstOrNull ?? report.status.entries.firstOrNull;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 400 * s,
          child: ListView(children: [
            HuCard(
              s: s,
              color: report.milOn ? Hu.dangerBg : Hu.card,
              border: report.milOn ? Hu.danger : Hu.line,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(report.milOn ? 'Check-engine light ON' : 'Check-engine light off',
                    style: huText(s, 24, weight: FontWeight.w700, color: report.milOn ? Hu.danger : Hu.ok)),
                SizedBox(height: 6 * s),
                Text(
                  '${report.codes.length} code${report.codes.length == 1 ? '' : 's'} from '
                  '${report.status.length} module${report.status.length == 1 ? '' : 's'} · '
                  'scanned ${formatDateTime(report.time)}',
                  style: huText(s, 16, color: Hu.dim),
                ),
              ]),
            ),
            if (app.dtcBusy) ...[
              SizedBox(height: 10 * s),
              const LinearProgressIndicator(color: Hu.accent, backgroundColor: Hu.line),
            ],
            if (app.dtcError != null) ...[
              SizedBox(height: 10 * s),
              Text(app.dtcError!, style: huText(s, 16, color: Hu.danger)),
            ],
            if (engine != null) ...[
              SizedBox(height: 16 * s),
              HuLabel('Emissions readiness', s: s),
              SizedBox(height: 4 * s),
              Text(
                engine.value.incompleteCount == 0
                    ? 'All monitors complete: ready for an emissions inspection.'
                    : '${engine.value.incompleteCount} not complete yet. Normal for a while after clearing codes '
                        'or disconnecting the battery.',
                style: huText(s, 15, color: Hu.dim, height: 1.3),
              ),
              SizedBox(height: 8 * s),
              HuCard(
                s: s,
                padding: EdgeInsets.symmetric(horizontal: 14 * s, vertical: 6 * s),
                child: Column(children: [
                  for (final m in engine.value.monitors.entries)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 5 * s),
                      child: Row(children: [
                        Expanded(child: Text(m.key, style: huText(s, 17))),
                        Text(m.value ? 'Complete' : 'Incomplete',
                            style: huText(s, 16, color: m.value ? Hu.ok : Hu.warn)),
                      ]),
                    ),
                ]),
              ),
            ],
            for (final n in report.notes) ...[
              SizedBox(height: 10 * s),
              Text(n, style: huText(s, 15, color: Hu.dim)),
            ],
          ]),
        ),
        SizedBox(width: 16 * s),
        Expanded(
          child: ListView(children: [
            if (report.codes.isEmpty) Text('No fault codes stored.', style: huText(s, 20, color: Hu.dim)),
            for (final kind in DtcKind.values)
              if (report.codes.any((c) => c.kind == kind)) ...[
                HuLabel('${kind.label} (${report.codes.where((c) => c.kind == kind).length})', s: s),
                Text(kind.explanation, style: huText(s, 15, color: Hu.dim)),
                SizedBox(height: 8 * s),
                for (final d in report.codes.where((c) => c.kind == kind)) _DtcRow(dtc: d, s: s),
                SizedBox(height: 10 * s),
              ],
            if (report.freezeFrame != null) ...[
              HuLabel('Freeze frame · ${report.freezeFrame!.dtc}', s: s),
              Text('Engine conditions when that code was set.', style: huText(s, 15, color: Hu.dim)),
              SizedBox(height: 8 * s),
              HuCard(
                s: s,
                child: Wrap(spacing: 28 * s, runSpacing: 12 * s, children: [
                  for (final e in report.freezeFrame!.values.entries)
                    Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      HuLabel(e.key.short, s: s),
                      Text('${e.value.toStringAsFixed(e.key.decimals)} ${e.key.unit}',
                          style: huText(s, 20, family: Hu.mono, weight: FontWeight.w700)),
                    ]),
                ]),
              ),
            ],
          ]),
        ),
      ],
    );
  }

  Future<void> _confirmClear(BuildContext context, AppController app) async {
    final ok = await showHuConfirm(
      context,
      title: 'Clear fault codes?',
      body: 'This erases stored and pending codes, freeze frame data and emissions readiness on every module '
          'that accepts it.\n\n'
          '• Do it with the engine off and the ignition on.\n'
          '• Note the codes first: the information is gone afterwards.\n'
          '• The car needs some driving before it can pass an emissions inspection again.\n'
          '• If the fault is still there, the code and light will come back.',
      confirm: 'CLEAR CODES',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    final result = await app.clearCodes();
    if (result == null || !context.mounted) return;
    showHuToast(
      context,
      result.success
          ? 'Cleared on ${result.acknowledged.map(ecuName).join(', ')}.'
          : result.refusedReason ?? 'Clear failed.',
    );
  }
}

class _DtcRow extends StatelessWidget {
  const _DtcRow({required this.dtc, required this.s});
  final Dtc dtc;
  final double s;

  @override
  Widget build(BuildContext context) {
    final color = switch (dtc.kind) {
      DtcKind.stored => Hu.danger,
      DtcKind.pending => Hu.warn,
      DtcKind.permanent => Hu.accent,
    };
    return Padding(
      padding: EdgeInsets.only(bottom: 8 * s),
      child: HuCard(
        s: s,
        padding: EdgeInsets.all(14 * s),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12 * s, vertical: 6 * s),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8 * s)),
            child: Text(dtc.code, style: huText(s, 20, color: color, family: Hu.mono, weight: FontWeight.w700)),
          ),
          SizedBox(width: 14 * s),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(dtc.description, style: huText(s, 19, height: 1.3)),
              SizedBox(height: 2 * s),
              Text(ecuName(dtc.ecu), style: huText(s, 15, color: Hu.dim)),
            ]),
          ),
        ]),
      ),
    );
  }
}
