/// TRACK: GPS lap timer, live map and lap list.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../track/lap_timer.dart';
import '../app_scope.dart';
import '../format.dart';
import '../kit.dart';
import '../widgets/track_map.dart';

class TrackPage extends StatefulWidget {
  const TrackPage({super.key});
  @override
  State<TrackPage> createState() => _TrackPageState();
}

class _TrackPageState extends State<TrackPage> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AppScope.of(context).ensureGps();
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _markLine(AppController app) async {
    final name = await showHuTextInput(
      context,
      title: 'Name this start/finish line',
      initial: 'Track ${app.settings.tracks.length + 1}',
    );
    if (name == null || !mounted) return;
    final error = app.markStartLine(name.isEmpty ? 'Track ${app.settings.tracks.length + 1}' : name);
    showHuToast(context, error ?? 'Saved. Timing starts the next time you cross it.');
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = pageScale(context);
    return HuPage(
      title: 'TRACK',
      actions: [
        ListenableBuilder(
          listenable: app.recorder,
          builder: (context, _) => app.recorder.recording
              ? HuButton('STOP REC', s: s, color: Hu.danger, selected: true, onTap: app.stopRecording)
              : HuButton('REC', s: s, color: Hu.danger, onTap: app.startRecording),
        ),
      ],
      body: ListenableBuilder(
        listenable: Listenable.merge([app, app.lapTick, app.gps, app.recorder, app.settings]),
        builder: (context, _) {
          final t = app.lapTimer;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: _left(app, t, s)),
              SizedBox(width: 14 * s),
              Expanded(
                flex: 4,
                child: HuCard(
                  s: s,
                  padding: EdgeInsets.all(8 * s),
                  child: TrackMap(
                    path: app.recorder.recording ? app.trail.sublist(_trailStart(app)) : app.trail,
                    outline: app.demoCar?.outline() ?? const [],
                    line: t.line,
                    position: app.gps.fix == null ? null : (app.gps.fix!.lat, app.gps.fix!.lon),
                  ),
                ),
              ),
              SizedBox(width: 14 * s),
              Expanded(flex: 3, child: _laps(app, t, s)),
            ],
          );
        },
      ),
    );
  }

  Widget _left(AppController app, LapTimer t, double s) {
    final now = DateTime.now();
    final delta = t.delta();
    final imperial = app.settings.imperial;
    final speedKmh = app.live.fresh('speed') ?? app.gps.fix?.speedKmh;
    final speed = speedKmh == null ? '--' : (imperial ? speedKmh * 0.621371 : speedKmh).toStringAsFixed(0);
    Widget stat(String label, String value, {Color color = Hu.text}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            HuLabel(label, s: s),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: huText(s, 28, color: color, family: Hu.mono, weight: FontWeight.w700)),
            ),
          ]),
        );
    return ListView(
      children: [
        HuCard(
          s: s,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              HuLabel(t.currentLapNumber == 0 ? 'Waiting for the line' : 'Lap ${t.currentLapNumber}', s: s),
              const Spacer(),
              if (delta != null)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12 * s, vertical: 4 * s),
                  decoration: BoxDecoration(
                    color: (delta.isNegative ? Hu.ok : Hu.danger).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8 * s),
                  ),
                  child: Text(formatDelta(delta),
                      style: huText(s, 20,
                          family: Hu.mono, weight: FontWeight.w700, color: delta.isNegative ? Hu.ok : Hu.danger)),
                ),
            ]),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(formatLapLive(t.elapsed(now)),
                  style: huText(s, 96, family: Hu.mono, weight: FontWeight.w700, height: 1.1)),
            ),
            SizedBox(height: 8 * s),
            Row(children: [
              stat('Last', formatLap(t.lastLap?.time)),
              stat('Best', formatLap(t.bestLap?.time), color: t.bestLap == null ? Hu.text : Hu.ok),
              stat('Speed', '$speed ${imperial ? 'mph' : 'km/h'}'),
            ]),
          ]),
        ),
        SizedBox(height: 12 * s),
        Wrap(spacing: 10 * s, runSpacing: 10 * s, children: [
          HuButton('MARK LINE HERE', s: s, onTap: () => _markLine(app)),
          HuButton('LINE: ${t.line?.name.toUpperCase() ?? 'NONE'}', s: s, onTap: () => _pickLine(app)),
          HuButton('RESET LAPS', s: s, onTap: t.laps.isEmpty ? null : app.resetLaps),
        ]),
        SizedBox(height: 12 * s),
        _gpsStatus(app, s),
        SizedBox(height: 10 * s),
        Text(
          t.line == null
              ? 'No start/finish line yet. Drive across your start/finish point and tap MARK LINE HERE, '
                  'or pick a saved one.'
              : 'Lap timing is for closed tracks. Mount the screen and start before you drive.',
          style: huText(s, 16, color: Hu.dim, height: 1.3),
        ),
      ],
    );
  }

  Widget _laps(AppController app, LapTimer t, double s) {
    final best = t.bestLap;
    final imperial = app.settings.imperial;
    return HuCard(
      s: s,
      padding: EdgeInsets.all(14 * s),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        HuLabel('Laps', s: s),
        SizedBox(height: 8 * s),
        Expanded(
          child: t.laps.isEmpty
              ? Center(child: Text('No laps yet', style: huText(s, 18, color: Hu.dim)))
              : ListView(
                  children: [
                    for (final lap in t.laps.reversed)
                      Container(
                        padding: EdgeInsets.symmetric(vertical: 8 * s),
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Hu.line))),
                        child: Row(children: [
                          SizedBox(
                            width: 34 * s,
                            child: Text('${lap.number}', style: huText(s, 18, color: Hu.dim, family: Hu.mono)),
                          ),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(formatLap(lap.time),
                                  style: huText(s, 22,
                                      family: Hu.mono,
                                      weight: FontWeight.w700,
                                      color: identical(lap, best) ? Hu.ok : Hu.text)),
                              Text(
                                  'max ${(imperial ? lap.maxSpeedKmh * 0.621371 : lap.maxSpeedKmh).toStringAsFixed(0)} '
                                  '${imperial ? 'mph' : 'km/h'}',
                                  style: huText(s, 14, color: Hu.dim)),
                            ]),
                          ),
                          Text(identical(lap, best) ? 'BEST' : formatDelta(lap.time - best!.time),
                              style: huText(s, 16,
                                  family: Hu.mono, color: identical(lap, best) ? Hu.ok : Hu.dim)),
                        ]),
                      ),
                  ],
                ),
        ),
      ]),
    );
  }

  int _trailStart(AppController app) {
    // When recording, show only this session's path.
    final started = app.recorder.started;
    if (started == null) return 0;
    final keep = (DateTime.now().difference(started).inMilliseconds / 200).ceil() + 5;
    return (app.trail.length - keep).clamp(0, app.trail.length);
  }

  Widget _gpsStatus(AppController app, double s) {
    final g = app.gps;
    final String text;
    var color = Hu.dim;
    if (g.error != null) {
      text = g.error!;
      color = Hu.danger;
    } else if (!g.running) {
      text = 'GPS off';
    } else if (!g.hasFreshFix) {
      text = 'Waiting for GPS fix…';
      color = Hu.warn;
    } else {
      final acc = g.fix!.accuracyM;
      text = '${g.demo ? 'Demo GPS' : 'GPS'} ${g.hz.toStringAsFixed(1)} Hz'
          '${acc == null ? '' : ' · ±${acc.toStringAsFixed(1)} m'}';
      if (acc != null && acc > 10) color = Hu.warn;
    }
    return Row(children: [
      Icon(Icons.gps_fixed, size: 18 * s, color: color),
      SizedBox(width: 8 * s),
      Expanded(child: Text(text, style: huText(s, 17, color: color))),
      if (g.error != null) HuButton('RETRY', s: s, onTap: () => app.gps.startDevice()),
    ]);
  }

  Future<void> _pickLine(AppController app) => showHuDialog<void>(
        context,
        width: 640,
        builder: (c) {
          final s = pageScale(c);
          final st = app.settings;
          Widget row(String name, bool on, VoidCallback onTap) => InkWell(
                borderRadius: BorderRadius.circular(10 * s),
                onTap: () {
                  Navigator.pop(c);
                  onTap();
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 16 * s, vertical: 14 * s),
                  margin: EdgeInsets.only(bottom: 8 * s),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10 * s),
                    border: Border.all(color: on ? Hu.accent : Hu.line),
                  ),
                  child: Row(children: [
                    Expanded(child: Text(name, style: huText(s, 20))),
                    if (on) Text('IN USE', style: huText(s, 15, color: Hu.accent)),
                  ]),
                ),
              );
          return Padding(
            padding: EdgeInsets.all(24 * s),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Start/finish line', style: huText(s, 22, weight: FontWeight.w700)),
              SizedBox(height: 14 * s),
              if (app.isDemo) Text('The demo car uses the demo circuit line.', style: huText(s, 16, color: Hu.dim)),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (var i = 0; i < st.tracks.length; i++)
                    row(st.tracks[i].name, st.activeTrack == i, () => app.selectTrack(i)),
                  row('No line (stop timing)', st.activeTrack == null && !app.isDemo, () => app.selectTrack(null)),
                ]),
              ),
              SizedBox(height: 8 * s),
              Align(alignment: Alignment.centerRight, child: HuButton('CLOSE', s: s, onTap: () => Navigator.pop(c))),
            ]),
          );
        },
      );
}
