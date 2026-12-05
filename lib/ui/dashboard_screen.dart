import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../obd/metrics.dart';
import 'app_scope.dart';
import 'home_shell.dart';
import 'theme.dart';
import 'widgets/gauges.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app, app.settings]),
      builder: (context, _) {
        if (!app.connected) return _Disconnected(app: app);
        return ListenableBuilder(
          listenable: app.live,
          builder: (context, _) => _Live(app: app),
        );
      },
    );
  }
}

class _Disconnected extends StatelessWidget {
  const _Disconnected({required this.app});
  final AppController app;

  @override
  Widget build(BuildContext context) {
    final reconnecting = app.state == LinkState.reconnecting;
    return EmptyState(
      icon: reconnecting ? Icons.sync : Icons.power_off_outlined,
      title: reconnecting ? 'Reconnecting…' : 'Not connected',
      message: app.message ??
          'Connect to an OBD2 adapter to see live engine data, or try the demo car.',
      actions: [
        FilledButton.icon(
          onPressed: () => openConnect(context),
          icon: const Icon(Icons.link),
          label: const Text('Connect'),
        ),
      ],
    );
  }
}

class _Live extends StatelessWidget {
  const _Live({required this.app});
  final AppController app;

  ValueState _state(Metric m) {
    final s = app.session;
    if (s != null) {
      final pid = m.pid;
      final unsupported = pid != null
          ? !s.supported.contains(pid.pid)
          : m.requires.every((p) => !s.supported.contains(p.pid));
      if (unsupported) return ValueState.unsupported;
    }
    return app.live.fresh(m.key) == null ? ValueState.stale : ValueState.live;
  }

  @override
  Widget build(BuildContext context) {
    final imperial = app.settings.imperial;
    final keys = app.settings.dashboard;
    final big = [for (final k in ['rpm', 'speed']) if (keys.contains(k)) Metrics.byKey[k]!];
    final tiles = [
      for (final k in keys)
        if (k != 'rpm' && k != 'speed' && Metrics.byKey[k] != null) Metrics.byKey[k]!,
    ];
    final s = app.session;
    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth > 900 ? 4 : box.maxWidth > 560 ? 3 : 2;
      return CustomScrollView(
        slivers: [
          if (big.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        for (final m in big)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 260),
                                child: RadialGauge(
                                  metric: m,
                                  value: app.live[m.key]?.value,
                                  state: _state(m),
                                  imperial: imperial,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid.count(
              crossAxisCount: columns,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.45,
              children: [
                for (final m in tiles)
                  ValueTile(
                    metric: m,
                    value: app.live[m.key]?.value,
                    state: _state(m),
                    imperial: imperial,
                  ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        '${app.live.pollHz.toStringAsFixed(1)} updates/s',
                        if (s != null) s.protocolName,
                      ].join(' · '),
                      style: const TextStyle(color: AppColors.textDim, fontSize: 12),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _editGauges(context),
                    icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
                    label: const Text('Edit gauges'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  void _editGauges(BuildContext context) {
    final s = app.session;
    final available = Metrics.all.where((m) {
      if (s == null) return true;
      if (m.pid != null) return s.supported.contains(m.pid!.pid);
      return m.requires.any((p) => s.supported.contains(p.pid));
    }).toList();
    final selected = List.of(app.settings.dashboard);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          builder: (context, scroll) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(children: [
                  const Expanded(
                    child: Text('Gauges', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  Text('${available.length} available on this car',
                      style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
                  TextButton(
                    onPressed: () {
                      app.settings.setDashboard(selected);
                      Navigator.pop(context);
                    },
                    child: const Text('Done'),
                  ),
                ]),
              ),
              Expanded(
                child: ListView(
                  controller: scroll,
                  children: [
                    for (final m in available)
                      CheckboxListTile(
                        value: selected.contains(m.key),
                        title: Text(m.name),
                        subtitle: Text(
                          [
                            m.displayUnit(app.settings.imperial),
                            if (m.estimate) 'calculated',
                            if (m.pid != null) 'PID 01${m.pid!.hex}',
                          ].join(' · '),
                          style: const TextStyle(color: AppColors.textDim, fontSize: 12),
                        ),
                        onChanged: (on) => setSheet(() {
                          on == true ? selected.add(m.key) : selected.remove(m.key);
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
