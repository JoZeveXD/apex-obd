/// The look of the original head-unit mockup, shared by every screen:
/// colours, type, buttons, cards, the page frame and dialogs. Sizes are
/// given on the mockup's 1280 × 720 grid and multiplied by a scale `s`.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../obd/limits.dart';

/// Marks a dash drawn on the Android Auto screen, where nothing on it can be
/// tapped (the car's own buttons change theme and display), so dashes leave
/// out their on-screen buttons.
class CarScreen extends InheritedWidget {
  const CarScreen({super.key, required super.child});

  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<CarScreen>() != null;

  @override
  bool updateShouldNotify(CarScreen old) => false;
}

abstract final class Hu {
  static const bg = Color(0xFF0B0E12);
  static const card = Color(0xFF141A21);
  static const line = Color(0xFF232C36);
  static const text = Color(0xFFE9EEF3);
  static const dim = Color(0xFF8A96A3);
  static const accent = Color(0xFF4FC3D9);
  static const warn = Color(0xFFFFB020);
  static const danger = Color(0xFFFF4D4D);
  static const ok = Color(0xFF35D07F);
  static const warnBg = Color(0xFF2A2210);
  static const dangerBg = Color(0xFF2A1316);

  static const label = 'DashLabel';
  static const mono = 'DashMono';

  static Color valueColor(Health h) => switch (h) {
        Health.ok => text,
        Health.warn => warn,
        Health.danger => danger,
      };
  static Color cardColor(Health h) => switch (h) {
        Health.ok => card,
        Health.warn => warnBg,
        Health.danger => dangerBg,
      };
  static Color borderColor(Health h) => switch (h) {
        Health.ok => line,
        Health.warn => warn,
        Health.danger => danger,
      };
  static Color barColor(Health h) => h == Health.ok ? accent : valueColor(h);
}

/// Scale for full-screen pages: the mockup's grid fitted to the screen, but
/// never so small that text gets hard to read on a phone.
double pageScale(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return math.min(size.width / 1280, size.height / 720).clamp(0.72, 2.0).toDouble();
}

TextStyle huText(
  double s,
  double size, {
  Color color = Hu.text,
  FontWeight weight = FontWeight.w400,
  String family = Hu.label,
  double spacing = 0,
  double? height,
}) =>
    TextStyle(
      fontFamily: family,
      fontSize: size * s,
      color: color,
      fontWeight: weight,
      letterSpacing: spacing * size * s,
      height: height,
    );

/// The mockup's outlined button. [selected] fills it with the accent colour.
class HuButton extends StatelessWidget {
  const HuButton(
    this.label, {
    super.key,
    required this.s,
    this.onTap,
    this.selected = false,
    this.color,
    this.size = 18,
    this.icon,
  });

  final String label;
  final double s;
  final VoidCallback? onTap;
  final bool selected;
  final Color? color;
  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Hu.accent;
    final fg = selected ? Colors.black : (color ?? Hu.text);
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Material(
        color: selected ? tint : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8 * s),
          side: BorderSide(color: selected ? tint : (color?.withValues(alpha: 0.7) ?? Hu.line)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8 * s),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 18 * s, vertical: 10 * s),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: size * 1.15 * s, color: fg),
                  SizedBox(width: 6 * s),
                ],
                Text(label, style: huText(s, size, color: fg, weight: FontWeight.w500)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A card in the mockup's style: dark fill, thin border, rounded corners.
class HuCard extends StatelessWidget {
  const HuCard({
    super.key,
    required this.s,
    required this.child,
    this.padding,
    this.color = Hu.card,
    this.border = Hu.line,
    this.onTap,
    this.onLongPress,
  });

  final double s;
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color color;
  final Color border;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final inner = Padding(padding: padding ?? EdgeInsets.all(16 * s), child: child);
    return Material(
      color: color,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12 * s),
        side: BorderSide(color: border, width: border == Hu.line ? 1 : math.max(1, 2 * s)),
      ),
      child: onTap == null && onLongPress == null
          ? inner
          : InkWell(onTap: onTap, onLongPress: onLongPress, child: inner),
    );
  }
}

/// A small dim caption above a group ("CONNECTION", "LAPS").
class HuLabel extends StatelessWidget {
  const HuLabel(this.text, {super.key, required this.s, this.color = Hu.dim});
  final String text;
  final double s;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: huText(s, 15, color: color, weight: FontWeight.w500, spacing: 0.09));
}

/// The mockup's on/off switch.
class HuToggle extends StatelessWidget {
  const HuToggle({super.key, required this.s, required this.on, required this.onTap});
  final double s;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 56 * s,
          height: 32 * s,
          decoration: BoxDecoration(
            color: on ? Hu.accent : const Color(0xFF3A4450),
            borderRadius: BorderRadius.circular(16 * s),
          ),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          padding: EdgeInsets.all(4 * s),
          child: Container(
            width: 24 * s,
            height: 24 * s,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          ),
        ),
      );
}

/// A labelled value with − and + buttons.
class HuStepper extends StatelessWidget {
  const HuStepper({
    super.key,
    required this.s,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });
  final double s;
  final String value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    Widget step(String t, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(8 * s),
          onTap: onTap,
          child: Container(
            width: 48 * s,
            height: 44 * s,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: Hu.line),
              borderRadius: BorderRadius.circular(8 * s),
            ),
            child: Text(t, style: huText(s, 24, weight: FontWeight.w700)),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      step('−', onMinus),
      SizedBox(
        width: 110 * s,
        child: Text(value, textAlign: TextAlign.center, style: huText(s, 20, family: Hu.mono)),
      ),
      step('+', onPlus),
    ]);
  }
}

/// A filled dot and a word ("● REC"). The dot is drawn, not typed, so it
/// does not depend on the font having that character.
class DotLabel extends StatelessWidget {
  const DotLabel(this.text, {super.key, required this.style, required this.dotColor});
  final String text;
  final TextStyle style;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize ?? 16;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size * 0.55,
          height: size * 0.55,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        SizedBox(width: size * 0.35),
        Text(text, style: style),
      ],
    );
  }
}

/// The mockup's status line: link dot, adapter and protocol, PID rate, REC.
class LinkStatus extends StatelessWidget {
  const LinkStatus({super.key, required this.app, required this.s});
  final AppController app;
  final double s;

  @override
  Widget build(BuildContext context) {
    final session = app.session;
    final (Color dot, String label) = switch (app.state) {
      LinkState.connected => (Hu.accent, '${app.spec?.label ?? 'Adapter'} · ${session?.protocolName ?? ''}'),
      LinkState.connecting => (Hu.warn, 'Connecting to ${app.spec?.label ?? 'adapter'}…'),
      LinkState.reconnecting => (Hu.danger, 'Link lost · reconnecting (#${app.reconnectAttempt})'),
      LinkState.failed => (Hu.danger, app.message ?? 'Not connected'),
      LinkState.idle => (Hu.dim, 'Not connected · MENU → ADAPTER to pick one'),
    };
    final stats = app.connected && session != null
        ? '${app.live.pidsPerSecond.round()} PID/s · ${session.avgRequestMs.round()} ms · batch ${session.batchSize}'
        : null;
    return Row(
      children: [
        Container(
          width: 12 * s,
          height: 12 * s,
          decoration: BoxDecoration(color: dot, borderRadius: BorderRadius.circular(6 * s)),
        ),
        SizedBox(width: 16 * s),
        Expanded(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: huText(s, 20)),
        ),
        if (stats != null) ...[
          SizedBox(width: 16 * s),
          Text(stats, style: huText(s, 17, color: Hu.dim, family: Hu.mono)),
        ],
        if (app.recorder.recording) ...[
          SizedBox(width: 16 * s),
          DotLabel('REC', dotColor: Hu.danger, style: huText(s, 18, color: Hu.danger, weight: FontWeight.w700)),
        ],
      ],
    );
  }
}

/// A full-screen page: a back button, the title, optional actions and a
/// DASH button that goes straight back to the gauges.
class HuPage extends StatelessWidget {
  const HuPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.backLabel = 'MENU',
    this.showDash = true,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final String backLabel;
  final bool showDash;

  @override
  Widget build(BuildContext context) {
    final s = pageScale(context);
    return Scaffold(
      backgroundColor: Hu.bg,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(16 * s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 48 * s,
                child: Row(children: [
                  HuButton(backLabel, s: s, icon: Icons.chevron_left, onTap: () => Navigator.maybePop(context)),
                  SizedBox(width: 18 * s),
                  Expanded(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: huText(s, 26, weight: FontWeight.w700, spacing: 0.04)),
                  ),
                  for (final a in actions) ...[SizedBox(width: 12 * s), a],
                  if (showDash) ...[
                    SizedBox(width: 12 * s),
                    HuButton('DASH', s: s, onTap: () => Navigator.popUntil(context, (r) => r.isFirst)),
                  ],
                ]),
              ),
              SizedBox(height: 16 * s),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// A dialog in the mockup's style, [width] × [height] on the 1280 grid.
Future<T?> showHuDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double width = 900,
  double? height,
}) =>
    showDialog<T>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (c) {
        final s = pageScale(c);
        final size = MediaQuery.sizeOf(c);
        return Dialog(
          backgroundColor: Hu.card,
          insetPadding: const EdgeInsets.all(8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16 * s),
            side: const BorderSide(color: Hu.line),
          ),
          child: SizedBox(
            width: math.min(width * s, size.width - 16),
            height: height == null ? null : math.min(height * s, size.height - 16),
            child: builder(c),
          ),
        );
      },
    );

/// Asks a yes/no question; true only when confirmed.
Future<bool> showHuConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  bool danger = false,
}) async {
  final ok = await showHuDialog<bool>(
    context,
    width: 700,
    builder: (c) {
      final s = pageScale(c);
      return Padding(
        padding: EdgeInsets.all(24 * s),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: huText(s, 24, weight: FontWeight.w700)),
            SizedBox(height: 12 * s),
            Flexible(
              child: SingleChildScrollView(
                child: Text(body, style: huText(s, 18, color: Hu.dim, height: 1.35)),
              ),
            ),
            SizedBox(height: 20 * s),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              HuButton('CANCEL', s: s, onTap: () => Navigator.pop(c, false)),
              SizedBox(width: 12 * s),
              HuButton(confirm,
                  s: s, selected: true, color: danger ? Hu.danger : Hu.accent, onTap: () => Navigator.pop(c, true)),
            ]),
          ],
        ),
      );
    },
  );
  return ok ?? false;
}

/// Asks for a line of text (a track name, an address).
Future<String?> showHuTextInput(
  BuildContext context, {
  required String title,
  required String initial,
  String confirm = 'SAVE',
  TextInputType? keyboard,
}) {
  final controller = TextEditingController(text: initial);
  return showHuDialog<String>(
    context,
    width: 640,
    builder: (c) {
      final s = pageScale(c);
      return Padding(
        padding: EdgeInsets.all(24 * s),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: huText(s, 22, weight: FontWeight.w700)),
            SizedBox(height: 14 * s),
            HuTextField(s: s, controller: controller, keyboard: keyboard, autofocus: true),
            SizedBox(height: 20 * s),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              HuButton('CANCEL', s: s, onTap: () => Navigator.pop(c)),
              SizedBox(width: 12 * s),
              HuButton(confirm, s: s, selected: true, onTap: () => Navigator.pop(c, controller.text.trim())),
            ]),
          ],
        ),
      );
    },
  );
}

class HuTextField extends StatelessWidget {
  const HuTextField({
    super.key,
    required this.s,
    required this.controller,
    this.label,
    this.keyboard,
    this.autofocus = false,
  });
  final double s;
  final TextEditingController controller;
  final String? label;
  final TextInputType? keyboard;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(8 * s),
          borderSide: BorderSide(color: c),
        );
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: keyboard,
      style: huText(s, 20, family: Hu.mono),
      cursorColor: Hu.accent,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: huText(s, 16, color: Hu.dim),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 14 * s, vertical: 14 * s),
        enabledBorder: border(Hu.line),
        focusedBorder: border(Hu.accent),
      ),
    );
  }
}

/// A short message at the bottom of the screen.
void showHuToast(BuildContext context, String text) {
  final s = pageScale(context);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
    content: Text(text, style: huText(s, 18)),
    backgroundColor: Hu.card,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8 * s),
      side: const BorderSide(color: Hu.line),
    ),
  ));
}

/// Centred message for empty and disconnected states.
class HuEmpty extends StatelessWidget {
  const HuEmpty({super.key, required this.s, required this.title, required this.message, this.actions = const []});
  final double s;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 720 * s),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, textAlign: TextAlign.center, style: huText(s, 28, weight: FontWeight.w700)),
                SizedBox(height: 10 * s),
                Text(message, textAlign: TextAlign.center, style: huText(s, 18, color: Hu.dim, height: 1.35)),
                if (actions.isNotEmpty) ...[
                  SizedBox(height: 20 * s),
                  Wrap(spacing: 12 * s, runSpacing: 12 * s, alignment: WrapAlignment.center, children: actions),
                ],
              ],
            ),
          ),
        ),
      );
}
