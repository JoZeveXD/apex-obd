import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../logging/recorder.dart';
import 'app_scope.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets/track_map.dart';

class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key, required this.visible});
  final bool visible;
  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  Future<List<SessionSummary>>? _sessions;
  bool _wasRecording = false;

  @override
  void didUpdateWidget(LogsScreen old) {
    super.didUpdateWidget(old);
    // build() follows didUpdateWidget, so no setState is needed here.
    if (widget.visible && !old.visible) _sessions = SessionStore.list();
  }

  void _reload() {
    setState(() {
      _sessions = SessionStore.list();
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    _sessions ??= SessionStore.list();
    return ListenableBuilder(
      listenable: Listenable.merge([app.recorder, app.settings]),
      builder: (context, _) {
        final rec = app.recorder;
        if (_wasRecording && !rec.recording) {
          _sessions = SessionStore.list();
        }
        _wasRecording = rec.recording;
        final imperial = app.settings.imperial;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: FutureBuilder<List<SessionSummary>>(
            future: _sessions,
            builder: (context, snap) {
              final list = snap.data ?? const <SessionSummary>[];
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  if (rec.recording)
                    Card(
                      color: AppColors.bad.withValues(alpha: 0.1),
                      child: ListTile(
                        leading: const Icon(Icons.fiber_manual_record, color: AppColors.bad),
                        title: const Text('Recording'),
                        subtitle: Text(
                          '${formatDuration(rec.stats.elapsed)} · ${_dist(rec.stats.distanceKm, imperial)}'
                          ' · ${rec.laps.length} laps',
                          style: const TextStyle(fontFeatures: tabular),
                        ),
                        trailing: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: AppColors.bad, foregroundColor: Colors.white),
                          onPressed: app.stopRecording,
                          child: const Text('Stop'),
                        ),
                      ),
                    ),
                  if (snap.hasError)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Could not read saved recordings: ${snap.error}',
                          style: const TextStyle(color: AppColors.bad)),
                    ),
                  if (snap.connectionState == ConnectionState.waiting && list.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (snap.connectionState == ConnectionState.done &&
                      !snap.hasError &&
                      list.isEmpty &&
                      !rec.recording)
                    const Padding(
                      padding: EdgeInsets.only(top: 60),
                      child: EmptyState(
                        icon: Icons.route_outlined,
                        title: 'No recordings yet',
                        message: 'Tap the record button to log a trip or a track session: GPS path, '
                            'engine data, laps, distance and fuel used.',
                      ),
                    ),
                  for (final s in list) ...[
                    const SizedBox(height: 10),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () async {
                          final deleted = await Navigator.of(context).push<bool>(MaterialPageRoute(
                              builder: (_) => SessionDetailScreen(session: s)));
                          if (deleted == true) _reload();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: s.path.length > 1
                                  ? TrackMap(path: s.path)
                                  : const Icon(Icons.route, color: AppColors.textDim),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(formatDateTime(s.started),
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    formatDuration(s.duration),
                                    _dist(s.distanceKm, imperial),
                                    if (s.laps.isNotEmpty) '${s.laps.length} laps · best ${formatLap(s.bestLap!.time)}',
                                  ].join(' · '),
                                  style: const TextStyle(color: AppColors.textDim, fontSize: 13, fontFeatures: tabular),
                                ),
                                Text(s.source, style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
                              ]),
                            ),
                            const Icon(Icons.chevron_right, color: AppColors.textDim),
                          ]),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }
}

String _dist(double km, bool imperial) =>
    imperial ? '${(km * 0.621371).toStringAsFixed(1)} mi' : '${km.toStringAsFixed(1)} km';

class SessionDetailScreen extends StatelessWidget {
  const SessionDetailScreen({super.key, required this.session});
  final SessionSummary session;

  @override
  Widget build(BuildContext context) {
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
      ('Fuel used', fuel == null ? '--' : imperial ? '${(fuel * 0.264172).toStringAsFixed(2)} gal' : '${fuel.toStringAsFixed(2)} L'),
      ('Economy', econ == null ? '--' : imperial ? '${(235.215 / econ).toStringAsFixed(1)} mpg' : '${econ.toStringAsFixed(1)} L/100km'),
      ('Max RPM', (n('maxRpm') ?? 0) == 0 ? '--' : n('maxRpm')!.toStringAsFixed(0)),
      ('Max coolant', coolant == null ? '--' : imperial ? '${(coolant * 9 / 5 + 32).toStringAsFixed(0)} °F' : '${coolant.toStringAsFixed(0)} °C'),
      ('Idle time', formatDuration(Duration(milliseconds: ((n('idleS') ?? 0) * 1000).round()))),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(formatDateTime(session.started)),
        actions: [
          if (session.csvPath != null)
            IconButton(
              tooltip: 'Share CSV',
              icon: const Icon(Icons.ios_share),
              onPressed: () => SharePlus.instance.share(ShareParams(
                files: [XFile(session.csvPath!)],
                subject: 'Apex OBD session ${session.id}',
              )),
            ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final nav = Navigator.of(context);
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Delete this recording?'),
                  content: const Text('The CSV log and summary will be removed from this phone.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                  ],
                ),
              );
              if (ok == true) {
                await SessionStore.delete(session);
                nav.pop(true);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (session.path.length > 1)
            SizedBox(
              height: 260,
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: TrackMap(path: session.path, line: session.track),
              ),
            ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 12,
                runSpacing: 16,
                children: [
                  for (final (k, v) in items)
                    SizedBox(
                      width: 100,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Eyebrow(k),
                        const SizedBox(height: 2),
                        Text(v, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, fontFeatures: tabular)),
                      ]),
                    ),
                ],
              ),
            ),
          ),
          if (fuel != null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Fuel figures are estimates unless the car reports its own fuel rate.',
                  style: TextStyle(color: AppColors.textDim, fontSize: 12)),
            ),
          if (session.laps.isNotEmpty) ...[
            const SizedBox(height: 20),
            Eyebrow('Laps${session.track == null ? '' : ' · ${session.track!.name}'}'),
            const SizedBox(height: 8),
            Card(
              child: Column(children: [
                for (final lap in session.laps)
                  ListTile(
                    dense: true,
                    leading: Text('${lap.number}', style: const TextStyle(color: AppColors.textDim)),
                    title: Text(formatLap(lap.time),
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: tabular,
                            color: identical(lap, best) ? AppColors.good : null)),
                    trailing: Text(
                        identical(lap, best) ? 'BEST' : formatDelta(lap.time - best!.time),
                        style: const TextStyle(fontFeatures: tabular, color: AppColors.textDim)),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            [
              'Source: ${session.source}',
              if (session.vin != null) 'VIN: ${session.vin}',
              if (session.csvPath != null) 'Log: ${session.id}.csv',
            ].join('\n'),
            style: const TextStyle(color: AppColors.textDim, fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }
}
