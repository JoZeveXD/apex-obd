/// The main menu, in the head-unit mockup's style: big tiles for every part
/// of the app, each with a live one-line status.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../app_scope.dart';
import '../dash_shell.dart';
import '../format.dart';
import '../kit.dart';
import 'adapter_page.dart';
import 'codes_page.dart';
import 'logs_page.dart';
import 'settings_page.dart';
import 'themes_page.dart';
import 'track_page.dart';

class MenuPage extends StatefulWidget {
  const MenuPage({super.key});
  @override
  State<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<MenuPage> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // The recording time and lap clock in the tiles move on their own.
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = pageScale(context);
    return Scaffold(
      backgroundColor: Hu.bg,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(16 * s),
          child: ListenableBuilder(
            listenable: Listenable.merge([app, app.settings, app.recorder, app.lapTick]),
            builder: (context, _) {
              final tiles = _tiles(app);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 48 * s,
                    child: Row(children: [
                      Text('MENU', style: huText(s, 26, weight: FontWeight.w700, spacing: 0.04)),
                      // Which build is installed, to tell updates apart.
                      if (app.version != null) ...[
                        SizedBox(width: 12 * s),
                        Text('v${app.version}', style: huText(s, 16, color: Hu.dim, spacing: 0.04)),
                      ],
                      SizedBox(width: 24 * s),
                      Expanded(child: LinkStatus(app: app, s: s)),
                      SizedBox(width: 16 * s),
                      HuButton('DASH', s: s, onTap: () => Navigator.pop(context)),
                    ]),
                  ),
                  SizedBox(height: 16 * s),
                  for (var r = 0; r < 2; r++) ...[
                    if (r > 0) SizedBox(height: 14 * s),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var c = 0; c < 4; c++) ...[
                            if (c > 0) SizedBox(width: 14 * s),
                            Expanded(child: tiles[r * 4 + c]),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _tiles(AppController app) {
    final s = pageScale(context);
    final t = app.lapTimer;
    final report = app.dtcReport;
    final rec = app.recorder;
    final theme = app.settings.theme;
    final track = t.line == null
        ? 'No start/finish line yet'
        : t.bestLap != null
            ? 'Lap ${t.currentLapNumber} · best ${formatLap(t.bestLap!.time)}'
            : 'Line: ${t.line!.name}';
    final codes = !app.connected
        ? 'Connect to read codes'
        : report == null
            ? 'Not scanned yet'
            : '${report.codes.length} code${report.codes.length == 1 ? '' : 's'} · '
                'check-engine light ${report.milOn ? 'ON' : 'off'}';
    final adapter = switch (app.state) {
      LinkState.connected => '${app.spec?.label} · connected',
      LinkState.connecting => 'Connecting…',
      LinkState.reconnecting => 'Reconnecting…',
      LinkState.failed => 'Connection failed',
      LinkState.idle => 'Not connected',
    };
    return [
      _MenuTile(
        s: s,
        icon: Icons.palette_outlined,
        title: 'THEMES',
        subtitle: '${theme.title} · long-press any gauge to change it',
        onTap: () => _open(const ThemesPage()),
      ),
      _MenuTile(s: s, icon: Icons.flag_outlined, title: 'TRACK', subtitle: track, onTap: () => _open(const TrackPage())),
      _MenuTile(
        s: s,
        icon: Icons.build_outlined,
        title: 'FAULT CODES',
        subtitle: codes,
        alert: report?.milOn ?? false,
        onTap: () => _open(const CodesPage()),
      ),
      _MenuTile(
        s: s,
        icon: Icons.history,
        title: 'LOGS',
        subtitle: rec.recording ? 'Recording · ${formatDuration(rec.stats.elapsed)}' : 'Saved trips and track sessions',
        onTap: () => _open(const LogsPage()),
      ),
      _MenuTile(
        s: s,
        icon: Icons.bluetooth,
        title: 'ADAPTER',
        subtitle: adapter,
        onTap: () => _open(const AdapterPage()),
      ),
      _MenuTile(
        s: s,
        icon: Icons.tune,
        title: 'SETTINGS',
        subtitle: 'Units, tiles, vehicle, lap timer',
        onTap: () => _open(const SettingsPage()),
      ),
      _MenuTile(
        s: s,
        icon: rec.recording ? Icons.stop_circle_outlined : Icons.fiber_manual_record_outlined,
        title: rec.recording ? 'STOP REC' : 'START REC',
        subtitle: rec.recording ? 'Recording · ${formatDuration(rec.stats.elapsed)}' : 'GPS + engine data to CSV, 5 rows/s',
        alert: rec.recording,
        onTap: () => rec.recording ? app.stopRecording() : app.startRecording(),
      ),
      _MenuTile(
        s: s,
        icon: Icons.speed,
        title: 'BACK TO DASH',
        subtitle: theme.title,
        onTap: () => Navigator.pop(context),
      ),
    ];
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.s,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.alert = false,
  });
  final double s;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool alert;

  @override
  Widget build(BuildContext context) => HuCard(
        s: s,
        onTap: onTap,
        color: alert ? Hu.dangerBg : Hu.card,
        border: alert ? Hu.danger : Hu.line,
        padding: EdgeInsets.all(18 * s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, size: 40 * s, color: alert ? Hu.danger : Hu.accent),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(title, style: huText(s, 26, weight: FontWeight.w700, spacing: 0.04)),
                ),
                SizedBox(height: 4 * s),
                // Always two lines tall, so the titles line up across tiles.
                SizedBox(
                  height: 16 * s * 1.25 * 2 + 2,
                  child: Text(subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: huText(s, 16, color: alert ? Hu.text : Hu.dim, height: 1.25)),
                ),
              ],
            ),
          ],
        ),
      );
}
