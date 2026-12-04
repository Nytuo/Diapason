import 'dart:async';
import 'dart:math';

import 'package:diapason/screens/desktop/desktop_theme.dart';

import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

bool _still(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Fades and lifts its child in, [order] places after the first: a page assembles itself piece by piece.
class Appear extends StatelessWidget {
  const Appear({super.key, required this.child, this.order = 0, this.still = false});

  final Widget child;
  final int order;

  /// Fades only, without lifting.
  final bool still;

  @override
  Widget build(BuildContext context) {
    if (_still(context)) return child;
    const run = 420;
    final wait = min(order, 10) * 70;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: run + wait),
      curve: Interval(wait / (run + wait), 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, still ? 0 : 18 * (1 - t)), child: child),
      ),
    );
  }
}

/// The tile heading a step, in the app's own style: a quiet accent square.
class StepBadge extends StatelessWidget {
  const StepBadge({super.key, required this.icon, this.size = 60});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: p.accentMuted,
          borderRadius: BorderRadius.circular(DesktopMetrics.radiusPlayer),
          border: Border.all(color: p.panelBorder),
        ),
        child: Icon(icon, size: size * 0.5, color: p.accent),
      ),
    );
  }
}

/// The logo and name of the app: large on the welcome page, then at the head of the sidebar.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28, this.showName = true});

  /// Side of the logo; the name follows it.
  final double size;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(size / 4),
          child: Image.asset(
            "assets/icon/icon_combined.png",
            width: size,
            height: size,
            filterQuality: FilterQuality.medium,
          ),
        ),
        if (showName) ...[
          SizedBox(width: size * 0.35),
          Text(
            "Diapason",
            style: p.title.copyWith(
              fontSize: size * 0.6,
              fontWeight: FontWeight.w800,
              letterSpacing: -size / 70,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ],
    );
  }
}

/// Where named pieces of the assistant currently are on screen, for the things that fly to or burst from them.
class Anchors {
  final _slots = <String, List<BuildContext>>{};

  /// The place of the newest piece called [name], in the coordinates of [ancestor].
  Rect? rectOf(String name, RenderObject? ancestor) {
    final context = _slots[name]?.lastOrNull;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || ancestor == null) return null;
    return MatrixUtils.transformRect(box.getTransformTo(ancestor), Offset.zero & box.size);
  }
}

class AnchorSlot extends StatefulWidget {
  const AnchorSlot({super.key, required this.anchors, required this.name, required this.child});

  final Anchors anchors;
  final String name;
  final Widget child;

  @override
  State<AnchorSlot> createState() => _AnchorSlotState();
}

class _AnchorSlotState extends State<AnchorSlot> {
  @override
  void initState() {
    super.initState();
    (widget.anchors._slots[widget.name] ??= []).add(context);
  }

  @override
  void dispose() {
    widget.anchors._slots[widget.name]?.remove(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A burst of confetti out of the piece called [anchor], once it has come to rest.
class Confetti extends StatefulWidget {
  const Confetti({super.key, required this.anchors, required this.anchor});

  final Anchors anchors;
  final String anchor;

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti> with SingleTickerProviderStateMixin {
  late final AnimationController _burst;
  Timer? _wait;
  Offset? _origin;

  @override
  void initState() {
    super.initState();
    _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000));
    // The page slides in first: the burst starts where the piece ends up.
    _wait = Timer(const Duration(milliseconds: 520), () {
      if (!mounted || _still(context)) return;
      // Measured once the frame of this moment is laid out, so the page has stopped moving.
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => _fire())
        ..scheduleFrame();
    });
  }

  void _fire() {
    if (!mounted) return;
    final origin = widget.anchors.rectOf(widget.anchor, context.findRenderObject())?.center;
    if (origin == null) return;
    setState(() => _origin = origin);
    _burst.forward();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final origin = _origin;
    return IgnorePointer(
      child: origin == null
          ? const SizedBox.expand()
          : CustomPaint(
              key: const ValueKey("onboarding-confetti"),
              size: Size.infinite,
              painter: ConfettiPainter(_burst, origin, [
                scheme.primary,
                scheme.tertiary,
                scheme.secondary,
                scheme.error,
              ]),
            ),
    );
  }
}

class ConfettiPainter extends CustomPainter {
  ConfettiPainter(this.burst, this.origin, this.colors) : super(repaint: burst);

  final Animation<double> burst;
  final Offset origin;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final t = burst.value;
    if (t >= 1) return;
    final random = Random(7);
    // Quick out of the badge, slowed by the air, then falling.
    final spread = 1 - pow(1 - t, 3).toDouble();
    for (var i = 0; i < 130; i++) {
      final direction = -pi / 2 + (random.nextDouble() - 0.5) * 3.4;
      final speed = 90 + random.nextDouble() * 260;
      final x = origin.dx + cos(direction) * speed * spread * 1.4;
      final y = origin.dy + sin(direction) * speed * spread + t * t * size.height * 0.85;
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(t * 14 * (random.nextDouble() - 0.5))
        ..drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -2.5, 8, 5), const Radius.circular(1)),
          Paint()..color = colors[i % colors.length].withValues(alpha: (1 - t * t).clamp(0, 1)),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(ConfettiPainter old) => old.origin != origin;
}

/// A rounded group of choices, like the cards of the desktop pages.
class OnbCard extends StatelessWidget {
  const OnbCard({super.key, required this.child, this.padding = const EdgeInsets.all(8)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesktopMetrics.radiusPanel),
        side: BorderSide(color: p.panelBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A big tappable choice, tinted and outlined when selected.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    final radius = BorderRadius.circular(DesktopMetrics.radiusCard);
    return Semantics(
      selected: selected,
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: selected ? p.accentMuted : p.surface,
          borderRadius: radius,
          border: Border.all(color: selected ? p.accent : p.panelBorder),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            hoverColor: p.surfaceHover,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 24, color: selected ? p.accent : p.textSecondary),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: p.body.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (subtitle != null) Text(subtitle!, textAlign: TextAlign.center, style: p.caption),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Equal tiles side by side, wrapping onto more rows when narrow.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({super.key, required this.children, this.minWidth = 140});

  final List<Widget> children;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final columns = ((constraints.maxWidth + gap) / (minWidth + gap)).floor().clamp(1, children.length);
        return Column(
          children: [
            for (var start = 0; start < children.length; start += columns)
              Padding(
                padding: EdgeInsets.only(top: start == 0 ? 0 : gap),
                // Tiles of a row are as tall as the tallest, whatever their text.
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: gap,
                    children: [
                      for (var i = start; i < start + columns; i++)
                        Expanded(child: i < children.length ? children[i] : const SizedBox()),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The line under a "test" button: a tick or a cross popping in with the explanation.
class OutcomeLine extends StatelessWidget {
  const OutcomeLine({super.key, required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = ok ? scheme.primary : scheme.error;
    return Appear(
      key: ValueKey(text),
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          children: [
            Icon(ok ? TablerIcons.circle_check_filled : TablerIcons.alert_circle, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: TextStyle(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}
