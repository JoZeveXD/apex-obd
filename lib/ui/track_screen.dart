import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../track/lap_timer.dart';
import 'app_scope.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets/track_map.dart';

class TrackScreen extends StatefulWidget {
  const TrackScreen({super.key, required this.visible});
  final bool visible;
  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  Timer? _clock;

  @override
  void didUpdateWidget(TrackScreen old) {
    super.didUpdateWidget(old);
    _syncClock();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClock();
  }

  void _syncClock() {
    if (widget.visible && _clock == null) {
      AppScope.of(context).ensureGps();
      _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted) setState(() {});
      });
    } else if (!widget.visible) {
      _clock?.cancel();
      _clock = null;
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app, app.lapTick, app.gps, app.recorder, app.settings]),
      builder: (context, _) {
        final t = app.lapTimer;
        final now = DateTime.now();
        final best = t.bestLap;
        final delta = t.delta();
        final imperial = app.settings.imperial;
        final speedKmh = app.live.fresh('speed') ?? app.gps.fix?.speedKmh;
        final speedText = speedKmh == null
            ? '--'
            : (imperial ? speedKmh * 0.621371 : speedKmh).toStringAsFixed(0);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  children: [
                    Row(children: [
                      Eyebrow(t.currentLapNumber == 0 ? 'Waiting for line' : 'Lap ${t.currentLapNumber}'),
                      const Spacer(),
                      if (delta != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: (delta.isNegative ? AppColors.good : AppColors.bad).withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(formatDelta(delta),
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: tabular,
                                  color: delta.isNegative ? AppColors.good : AppColors.bad)),
                        ),
                    ]),
                    FittedBox(
                      child: Text(
                        formatLapLive(t.elapsed(now)),
                        style: const TextStyle(fontSize: 68, fontWeight: FontWeight.w800, fontFeatures: tabular, height: 1.1),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      _stat('Last', formatLap(t.lastLap?.time)),
                      _stat('Best', formatLap(best?.time), color: best == null ? null : AppColors.good),
                      _stat('Speed', '$speedText ${imperial ? 'mph' : 'km/h'}'),
                    ]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 240,
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: TrackMap(
                  path: app.recorder.recording ? app.trail.sublist(_trailStart(app)) : app.trail,
                  outline: app.demoCar?.outline() ?? const [],
                  line: t.line,
                  position: app.gps.fix == null ? null : (app.gps.fix!.lat, app.gps.fix!.lon),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _gpsStatus(app),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: app.recorder.recording
                    ? FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.bad, foregroundColor: Colors.white),
                        onPressed: () => app.stopRecording(),
                        icon: const Icon(Icons.stop),
                        label: const Text('Stop recording'),
                      )
                    : FilledButton.icon(
                        onPressed: () => app.startRecording(),
                        icon: const Icon(Icons.fiber_manual_record),
                        label: const Text('Record session'),
                      ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => _trackMenu(context, app),
                icon: const Icon(Icons.flag_outlined),
                label: Text(t.line?.name ?? 'Set line'),
              ),
            ]),
            if (t.line == null) ...[
              const SizedBox(height: 12),
              const Text(
                'No start/finish line yet. Drive across your start/finish point and tap '
                '“Set line” → “Mark line here”, or pick a saved track.',
                style: TextStyle(color: AppColors.textDim, height: 1.4),
              ),
            ],
            if (t.laps.isNotEmpty) ...[
              const SizedBox(height: 20),
              Row(children: [
                const Eyebrow('Laps'),
                const Spacer(),
                TextButton(onPressed: app.resetLaps, child: const Text('Reset')),
              ]),
              Card(
                child: Column(children: [
                  for (final lap in t.laps.reversed) _lapRow(lap, best!, imperial),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'Lap timing is for closed tracks. Keep your eyes on the road; the phone should be mounted '
              'and the session started before you drive.',
              style: TextStyle(color: AppColors.textDim, fontSize: 12, height: 1.4),
            ),
          ],
        );
      },
    );
  }

  int _trailStart(AppController app) {
    // When recording, show only this session's path.
    final started = app.recorder.started;
    if (started == null) return 0;
    final keep = (DateTime.now().difference(started).inMilliseconds / 200).ceil() + 5;
    return (app.trail.length - keep).clamp(0, app.trail.length);
  }

  Widget _stat(String label, String value, {Color? color}) => Expanded(
        child: Column(children: [
          Eyebrow(label),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: tabular, color: color)),
        ]),
      );

  Widget _lapRow(Lap lap, Lap best, bool imperial) {
    final isBest = identical(lap, best);
    final gap = lap.time - best.time;
    final maxSpeed = imperial ? lap.maxSpeedKmh * 0.621371 : lap.maxSpeedKmh;
    return ListTile(
      dense: true,
      leading: Text('${lap.number}',
          style: const TextStyle(color: AppColors.textDim, fontWeight: FontWeight.w700, fontFeatures: tabular)),
      title: Text(formatLap(lap.time),
          style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFeatures: tabular,
              color: isBest ? AppColors.good : null)),
      subtitle: Text('max ${maxSpeed.toStringAsFixed(0)} ${imperial ? 'mph' : 'km/h'}',
          style: const TextStyle(fontSize: 12, color: AppColors.textDim)),
      trailing: Text(isBest ? 'BEST' : formatDelta(gap),
          style: TextStyle(
              fontFeatures: tabular,
              fontWeight: FontWeight.w700,
              color: isBest ? AppColors.good : AppColors.textDim)),
    );
  }

  Widget _gpsStatus(AppController app) {
    final g = app.gps;
    final String text;
    Color color = AppColors.textDim;
    if (g.error != null) {
      text = g.error!;
      color = AppColors.bad;
    } else if (!g.running) {
      text = 'GPS off';
    } else if (!g.hasFreshFix) {
      text = 'Waiting for GPS fix…';
      color = AppColors.warn;
    } else {
      final acc = g.fix!.accuracyM;
      text = '${g.demo ? 'Demo GPS' : 'GPS'} ${g.hz.toStringAsFixed(1)} Hz'
          '${acc == null ? '' : ' · ±${acc.toStringAsFixed(1)} m'}';
      if (acc != null && acc > 10) color = AppColors.warn;
    }
    return Row(children: [
      Icon(Icons.gps_fixed, size: 14, color: color),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 12))),
      if (g.error != null)
        TextButton(onPressed: () => app.gps.startDevice(), child: const Text('Retry')),
    ]);
  }

  Future<void> _trackMenu(BuildContext context, AppController app) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (sheet) => SafeArea(
        child: ListenableBuilder(
          listenable: app.settings,
          builder: (sheet, _) => ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.add_location_alt_outlined, color: AppColors.accent),
                title: const Text('Mark line here'),
                subtitle: const Text('Uses your position and direction of travel right now'),
                onTap: () async {
                  Navigator.pop(sheet);
                  final name = await _askName(context, 'Track ${app.settings.tracks.length + 1}');
                  if (name == null) return;
                  final error = app.markStartLine(name);
                  if (error != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
                  }
                },
              ),
              if (app.isDemo)
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Demo mode uses the demo circuit line'),
                ),
              for (var i = 0; i < app.settings.tracks.length; i++)
                ListTile(
                  leading: Icon(app.settings.activeTrack == i ? Icons.radio_button_checked : Icons.radio_button_off),
                  title: Text(app.settings.tracks[i].name),
                  onTap: () {
                    app.selectTrack(i);
                    Navigator.pop(sheet);
                  },
                ),
              if (app.settings.activeTrack != null)
                ListTile(
                  leading: const Icon(Icons.close),
                  title: const Text('No line (stop timing)'),
                  onTap: () {
                    app.selectTrack(null);
                    Navigator.pop(sheet);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _askName(BuildContext context, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name this track'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, c.text.trim().isEmpty ? initial : c.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
  }
}
