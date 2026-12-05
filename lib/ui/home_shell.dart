import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import 'app_scope.dart';
import 'codes_screen.dart';
import 'connect_screen.dart';
import 'dashboard_screen.dart';
import 'headunit/head_unit_screen.dart';
import 'logs_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'track_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  static const _titles = ['Dashboard', 'Track', 'Fault codes', 'Logs'];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_tab], style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          const ConnectionChip(),
          IconButton(
            tooltip: 'Head unit dash',
            icon: const Icon(Icons.view_quilt_outlined),
            onPressed: () {
              final nav = Navigator.of(context);
              // Opened from the dash's APP button: go back to it.
              if (nav.canPop()) {
                nav.pop();
              } else {
                nav.push(MaterialPageRoute<void>(builder: (_) => const HeadUnitScreen()));
              }
            },
          ),
          ListenableBuilder(
            listenable: app.recorder,
            builder: (context, _) => app.recorder.recording
                ? IconButton(
                    tooltip: 'Stop recording',
                    icon: const Icon(Icons.stop_circle, color: AppColors.bad),
                    onPressed: () => app.stopRecording(),
                  )
                : IconButton(
                    tooltip: 'Start recording',
                    icon: const Icon(Icons.fiber_manual_record_outlined),
                    onPressed: () => app.startRecording(),
                  ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          const DashboardScreen(),
          TrackScreen(visible: _tab == 1),
          const CodesScreen(),
          LogsScreen(visible: _tab == 3),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.speed), label: 'Dashboard'),
          NavigationDestination(icon: Icon(Icons.flag_outlined), selectedIcon: Icon(Icons.flag), label: 'Track'),
          NavigationDestination(icon: Icon(Icons.build_outlined), selectedIcon: Icon(Icons.build), label: 'Codes'),
          NavigationDestination(icon: Icon(Icons.history), label: 'Logs'),
        ],
      ),
    );
  }
}

/// Connection status in the app bar; tap to connect or manage the link.
class ConnectionChip extends StatelessWidget {
  const ConnectionChip({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app, app.live]),
      builder: (context, _) {
        final (color, label) = switch (app.state) {
          LinkState.connected => (
              AppColors.good,
              app.isDemo ? 'Demo · ${app.live.pollHz.toStringAsFixed(0)} Hz' : '${app.live.pollHz.toStringAsFixed(0)} Hz'
            ),
          LinkState.connecting => (AppColors.warn, 'Connecting'),
          LinkState.reconnecting => (AppColors.warn, 'Reconnecting'),
          LinkState.failed => (AppColors.bad, 'Offline'),
          LinkState.idle => (AppColors.textDim, 'Connect'),
        };
        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: ActionChip(
            avatar: Icon(Icons.circle, size: 10, color: color),
            label: Text(label, style: const TextStyle(fontSize: 12, fontFeatures: tabular)),
            backgroundColor: AppColors.surface,
            side: const BorderSide(color: AppColors.outline),
            onPressed: () => openConnect(context),
          ),
        );
      },
    );
  }
}

void openConnect(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen()));
