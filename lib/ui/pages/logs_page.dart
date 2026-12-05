/// LOGS: saved trips and track sessions, and one recording in detail.
library;

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../logging/recorder.dart';
import '../app_scope.dart';
import '../format.dart';
import '../kit.dart';
import '../widgets/track_map.dart';

String _dist(double km, bool imperial) =>
    imperial ? '${(km * 0.621371).toStringAsFixed(1)} mi' : '${km.toStringAsFixed(1)} km';

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});
  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  Future<List<SessionSummary>>? _sessions;
  bool _wasRecording = false;

  void _reload() => setState(() {
        _sessions = SessionStore.list();
      });

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = pageScale(context);
    _sessions ??= SessionStore.list();
    return ListenableBuilder(
      listenable: Listenable.merge([app.recorder, app.settings]),
      builder: (context, _) {
        final rec = app.recorder;
        // A recording just finished: it is now on the list.
        if (_wasRecording && !rec.recording) _sessions = SessionStore.list();
        _wasRecording = rec.recording;
        final imperial = app.settings.imperial;
        return HuPage(
          title: 'LOGS',
          actions: [
            rec.recording
                ? HuButton('STOP REC', s: s, color: Hu.danger, selected: true, onTap: app.stopRecording)
                : HuButton('START REC', s: s, color: Hu.danger, onTap: app.startRecording),
          ],
          body: FutureBuilder<List<SessionSummary>>(
            future: _sessions,
            builder: (context, snap) {
              final list = snap.data ?? const <SessionSummary>[];
              if (snap.hasError) {
                return HuEmpty(s: s, title: 'Could not read recordings', message: '${snap.error}');
              }
              if (snap.connectionState == ConnectionState.done && list.isEmpty && !rec.recording) {
                return HuEmpty(
                  s: s,
                  title: 'No recordings yet',
                  message: 'START REC logs a trip or track session: GPS path, engine data, laps, distance and '
                      'fuel used.',
                );
              }
              return ListView(children: [
                if (rec.recording)
                  Padding(
                    padding: EdgeInsets.only(bottom: 10 * s),
                    child: HuCard(
                      s: s,
                      color: Hu.dangerBg,
                      border: Hu.danger,
                      child: Row(children: [
                        DotLabel('RECORDING',
                            dotColor: Hu.danger, style: huText(s, 20, color: Hu.danger, weight: FontWeight.w700)),
                        SizedBox(width: 20 * s),
                        Expanded(
                          child: Text(
                            '${formatDuration(rec.stats.elapsed)} · ${_dist(rec.stats.distanceKm, imperial)} · '
                            '${rec.laps.length} laps',
                            style: huText(s, 18, family: Hu.mono),
                          ),
                        ),
                      ]),
                    ),
                  ),
                for (final session in list)
                  Padding(
                    padding: EdgeInsets.only(bottom: 10 * s),
                    child: HuCard(
                      s: s,
                      padding: EdgeInsets.all(12 * s),
                      onTap: () async {
                        final deleted = await Navigator.of(context)
                            .push<bool>(MaterialPageRoute(builder: (_) => SessionPage(session: session)));
                        if (deleted == true) _reload();
                      },
                      child: Row(children: [
                        SizedBox(
                          width: 90 * s,
                          height: 64 * s,
                          child: session.path.length > 1
                              ? TrackMap(path: session.path)
                              : Icon(Icons.route, color: Hu.dim, size: 32 * s),
                        ),
                        SizedBox(width: 16 * s),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(formatDateTime(session.started), style: huText(s, 20, weight: FontWeight.w700)),
                            Text(
                              [
                                formatDuration(session.duration),
                                _dist(session.distanceKm, imperial),
                                if (session.laps.isNotEmpty)
                                  '${session.laps.length} laps · best ${formatLap(session.bestLap!.time)}',
                              ].join(' · '),
                              style: huText(s, 17, color: Hu.dim, family: Hu.mono),
                            ),
                            Text(session.source, style: huText(s, 15, color: Hu.dim)),
                          ]),
                        ),
                        Icon(Icons.chevron_right, color: Hu.dim, size: 28 * s),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
        );
      },
    );
  }
}

class SessionPage extends StatelessWidget {
  const SessionPage({super.key, required this.session});
  final SessionSummary session;

  @override
  Widget build(BuildContext context) {
    final s = pageScale(context);
    final imperial = AppScope.of(context).settings.imperial;
    final st = session.stats;
    double? n(String k) => (st[k] as num?)?.toDouble();
    String speed(double? kmh) => kmh == null
        ? '--'
        : imperial
            ? '${(kmh * 0.621371).toStringAsFixed(0)} mph'
            : '${kmh.toStringAsFixed(0)} km/h';
    final fuel = n('fuelL');
    final econ = n('economyL100');
    final coolant = n('maxCoolantC');
    final best = session.bestLap;
    final items = <(String, String)>[
      ('Distance', _dist(session.distanceKm, imperial)),
      ('Duration', formatDuration(session.duration)),
      ('Moving avg', speed(n('avgSpeedKmh'))),
      ('Top speed', speed(n('maxSpeedKmh'))),
      ('Fuel used',
          fuel == null ? '--' : imperial ? '${(fuel * 0.264172).toStringAsFixed(2)} gal' : '${fuel.toStringAsFixed(2)} L'),
      ('Economy',
          econ == null ? '--' : imperial ? '${(235.215 / econ).toStringAsFixed(1)} mpg' : '${econ.toStringAsFixed(1)} L/100km'),
      ('Max RPM', (n('maxRpm') ?? 0) == 0 ? '--' : n('maxRpm')!.toStringAsFixed(0)),
      ('Max coolant',
          coolant == null ? '--' : imperial ? '${(coolant * 9 / 5 + 32).toStringAsFixed(0)} °F' : '${coolant.toStringAsFixed(0)} °C'),
      ('Idle time', formatDuration(Duration(milliseconds: ((n('idleS') ?? 0) * 1000).round()))),
    ];
    return HuPage(
      title: formatDateTime(session.started).toUpperCase(),
      backLabel: 'LOGS',
      actions: [
        if (session.csvPath != null)
          HuButton('SHARE CSV',
              s: s,
              onTap: () => SharePlus.instance.share(ShareParams(
                    files: [XFile(session.csvPath!)],
                    subject: 'Apex OBD session ${session.id}',
                  ))),
        HuButton('DELETE', s: s, color: Hu.danger, onTap: () => _delete(context)),
      ],
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (session.path.length > 1) ...[
          Expanded(
            flex: 5,
            child: HuCard(s: s, padding: EdgeInsets.all(8 * s), child: TrackMap(path: session.path, line: session.track)),
          ),
          SizedBox(width: 16 * s),
        ],
        Expanded(
          flex: 6,
          child: ListView(children: [
            HuCard(
              s: s,
              child: Wrap(spacing: 18 * s, runSpacing: 16 * s, children: [
                for (final (k, v) in items)
                  SizedBox(
                    width: 150 * s,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      HuLabel(k, s: s),
                      Text(v, style: huText(s, 22, family: Hu.mono, weight: FontWeight.w700)),
                    ]),
                  ),
              ]),
            ),
            if (fuel != null) ...[
              SizedBox(height: 8 * s),
              Text('Fuel figures are estimates unless the car reports its own fuel rate.',
                  style: huText(s, 15, color: Hu.dim)),
            ],
            if (session.laps.isNotEmpty) ...[
              SizedBox(height: 16 * s),
              HuLabel('Laps${session.track == null ? '' : ' · ${session.track!.name}'}', s: s),
              SizedBox(height: 8 * s),
              HuCard(
                s: s,
                padding: EdgeInsets.symmetric(horizontal: 14 * s, vertical: 6 * s),
                child: Column(children: [
                  for (final lap in session.laps)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 6 * s),
                      child: Row(children: [
                        SizedBox(width: 36 * s, child: Text('${lap.number}', style: huText(s, 18, color: Hu.dim))),
                        Expanded(
                          child: Text(formatLap(lap.time),
                              style: huText(s, 20,
                                  family: Hu.mono, weight: FontWeight.w700, color: identical(lap, best) ? Hu.ok : Hu.text)),
                        ),
                        Text(identical(lap, best) ? 'BEST' : formatDelta(lap.time - best!.time),
                            style: huText(s, 16, family: Hu.mono, color: Hu.dim)),
                      ]),
                    ),
                ]),
              ),
            ],
            SizedBox(height: 14 * s),
            Text(
              [
                'Source: ${session.source}',
                if (session.vin != null) 'VIN: ${session.vin}',
                if (session.csvPath != null) 'Log: ${session.id}.csv',
              ].join('\n'),
              style: huText(s, 15, color: Hu.dim, height: 1.5),
            ),
          ]),
        ),
      ]),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final nav = Navigator.of(context);
    final ok = await showHuConfirm(
      context,
      title: 'Delete this recording?',
      body: 'The CSV log and summary will be removed from this device.',
      confirm: 'DELETE',
      danger: true,
    );
    if (ok) {
      await SessionStore.delete(session);
      nav.pop(true);
    }
  }
}
