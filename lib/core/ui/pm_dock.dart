import 'package:flutter/material.dart';
import '../design/pm_colors.dart';
import '../design/pm_text.dart';
import '../design/pm_tokens.dart';

/// Re-themes its subtree for the dark dock (`surfaceInverse`): text and
/// icons in `onInverse`, amber primary with no edge, outlined buttons with a
/// light edge, text buttons in `onInverse`.
class PmOnInverse extends StatelessWidget {
  const PmOnInverse({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final theme = Theme.of(context);
    final mdShape = RoundedRectangleBorder(borderRadius: PmRadius.mdAll);
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: theme.filledButtonTheme.style?.copyWith(
            shape: WidgetStatePropertyAll(mdShape),
            side: const WidgetStatePropertyAll(BorderSide.none),
            backgroundColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.disabled)
                    ? Colors.transparent
                    : c.action),
            foregroundColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.disabled)
                    ? c.onInverseMuted
                    : c.onAction),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: theme.elevatedButtonTheme.style?.copyWith(
            shape: WidgetStatePropertyAll(mdShape),
            side: const WidgetStatePropertyAll(BorderSide.none),
            backgroundColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.disabled)
                    ? Colors.transparent
                    : c.action),
            foregroundColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.disabled)
                    ? c.onInverseMuted
                    : c.onAction),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: c.onInverse,
            disabledForegroundColor: c.onInverseMuted,
            minimumSize: const Size(64, PmSize.control),
            padding: const EdgeInsets.symmetric(horizontal: PmSpace.s2),
            side: BorderSide(color: c.onInverseMuted),
            shape: mdShape,
            textStyle: PmText.button,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: c.onInverse,
            minimumSize: const Size(PmSize.touch, PmSize.touch),
            textStyle: PmText.label,
          ),
        ),
        switchTheme: theme.switchTheme.copyWith(
          trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? c.action : c.onInverseMuted),
          trackColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? c.action : Colors.transparent),
          thumbColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? c.onAction : c.onInverseMuted),
        ),
        progressIndicatorTheme: theme.progressIndicatorTheme.copyWith(
          linearTrackColor: c.onInverse.withValues(alpha: 0.15),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: c.onInverse),
        child: IconTheme.merge(
          data: IconThemeData(color: c.onInverse),
          child: child,
        ),
      ),
    );
  }
}

/// A disabled primary on the dark dock: dashed edge so it reads as
/// "waiting", not "broken".
class PmWaitingButton extends StatelessWidget {
  const PmWaitingButton({super.key, required this.label, this.height});
  final String label;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return CustomPaint(
      painter: _DashedRRect(c.onInverseMuted),
      child: SizedBox(
        height: height ?? PmSize.controlLg,
        child: Center(
          child: Text(label,
              style: PmText.button
                  .copyWith(fontSize: 18, color: c.onInverseMuted)),
        ),
      ),
    );
  }
}

class _DashedRRect extends CustomPainter {
  _DashedRRect(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(PmRadius.md)));
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRect old) => old.color != color;
}

/// The dark card that says what to do now (Shifts home, review summary).
class PmHero extends StatelessWidget {
  const PmHero({
    super.key,
    this.overline,
    this.title,
    this.subtitle,
    this.stats = const [],
    this.action,
    this.footer,
  });

  final String? overline;
  final String? title;
  final String? subtitle;
  final List<PmHeroStat> stats;
  final Widget? action;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceInverse,
        borderRadius: PmRadius.lgAll,
      ),
      padding: const EdgeInsets.fromLTRB(
          PmSpace.s4, PmSpace.s5, PmSpace.s4, PmSpace.s4),
      child: PmOnInverse(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (overline != null)
              Text(overline!.toUpperCase(),
                  style: PmText.overline.copyWith(color: c.onInverseMuted)),
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(top: PmSpace.s1),
                child: Text(title!,
                    style: PmText.headline.copyWith(color: c.onInverse)),
              ),
            if (subtitle != null)
              Text(subtitle!,
                  style: PmText.metricSm.copyWith(color: c.onInverseMuted)),
            if (stats.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: PmSpace.s4),
                child: Wrap(
                  spacing: PmSpace.s6,
                  runSpacing: PmSpace.s3,
                  children: stats,
                ),
              )
            else if (action != null)
              const SizedBox(height: PmSpace.s4),
            if (action != null) action!,
            if (footer != null)
              Padding(
                padding: const EdgeInsets.only(top: PmSpace.s3),
                child: DefaultTextStyle.merge(
                  style: PmText.bodySm.copyWith(color: c.onInverseMuted),
                  child: footer!,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PmHeroStat extends StatelessWidget {
  const PmHeroStat(this.value, this.label, {super.key, this.highlight = false});
  final String value;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value,
            style: PmText.metricLg
                .copyWith(color: highlight ? c.action : c.onInverse)),
        Text(label, style: PmText.bodySm.copyWith(color: c.onInverseMuted)),
      ],
    );
  }
}

/// The states of the scale dock, each with its own strip colour.
enum PmDockState { neutral, clear, notClear, settling, stable, saved, lost }

/// The dark panel pinned to the bottom of a count. The strip across the top
/// is a solid block of colour readable from the corner of the eye: blue
/// wait, green go, red stop, amber clear the scale.
class PmScaleDock extends StatelessWidget {
  const PmScaleDock({
    super.key,
    required this.state,
    required this.stripLabel,
    this.stripTrailing,
    this.stripIcon,
    required this.child,
  });

  final PmDockState state;
  final String stripLabel;
  final String? stripTrailing;
  final IconData? stripIcon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final (Color bg, Color fg, Color fgMuted) = switch (state) {
      PmDockState.settling => (c.info, c.onInfo, c.onInfo),
      PmDockState.stable || PmDockState.saved => (
          c.success,
          c.onSuccess,
          c.onSuccess
        ),
      PmDockState.lost => (c.danger, c.onDanger, c.onDanger),
      PmDockState.notClear => (c.action, c.onAction, c.onAction),
      _ => (c.surfaceInverse, c.onInverse, c.onInverseMuted),
    };
    final icon = stripIcon ??
        switch (state) {
          PmDockState.settling => Icons.more_horiz,
          PmDockState.stable || PmDockState.saved => Icons.check_circle_outline,
          PmDockState.lost => Icons.bluetooth_disabled,
          PmDockState.notClear => Icons.back_hand_outlined,
          _ => Icons.scale_outlined,
        };
    return Material(
      color: c.surfaceInverse,
      elevation: 8,
      shadowColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: PmRadius.dockTop),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              label: stripLabel,
              excludeSemantics: true,
              child: AnimatedContainer(
                duration: PmMotion.of(context, PmMotion.base),
                color: bg,
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: PmSpace.s4),
                child: Row(children: [
                  Icon(icon, size: PmSize.iconSm, color: fg),
                  const SizedBox(width: PmSpace.s2),
                  Expanded(
                    child: Text(stripLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PmText.label.copyWith(color: fg)),
                  ),
                  if (stripTrailing != null)
                    Text(stripTrailing!,
                        style: PmText.metricSm.copyWith(color: fgMuted)),
                ]),
              ),
            ),
            PmOnInverse(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    PmSpace.s4, PmSpace.s3, PmSpace.s4, PmSpace.s4),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The instruction inside a dock: one step in large type, one hint.
class PmDockStep extends StatelessWidget {
  const PmDockStep(this.step, {super.key, this.hint});
  final String step;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(step, style: PmText.headline.copyWith(color: c.onInverse)),
        if (hint != null)
          Text(hint!, style: PmText.bodySm.copyWith(color: c.onInverseMuted)),
      ],
    );
  }
}

/// The pinned dark bar holding a screen's primary action.
class PmActionBar extends StatelessWidget {
  const PmActionBar({super.key, required this.children, this.note});
  final List<Widget> children;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Material(
      color: c.surfaceInverse,
      elevation: 8,
      shadowColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: PmRadius.dockTop),
      child: SafeArea(
        top: false,
        child: PmOnInverse(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                PmSpace.s4, PmSpace.s3, PmSpace.s4, PmSpace.s4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...children,
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: PmSpace.s2),
                    child: Text(note!,
                        textAlign: TextAlign.center,
                        style: PmText.bodySm.copyWith(color: c.onInverseMuted)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "12 of 42 counted" with a progress bar underneath.
class PmProgressHeader extends StatelessWidget {
  const PmProgressHeader({
    super.key,
    required this.done,
    required this.total,
    this.label = 'counted',
  });

  final int done;
  final int total;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final fraction = total == 0 ? 0.0 : done / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('$done of $total',
                style: PmText.metricLg.copyWith(color: c.ink)),
            const SizedBox(width: PmSpace.s2),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PmText.bodySm.copyWith(color: c.inkMuted)),
            ),
          ],
        ),
        const SizedBox(height: PmSpace.s2),
        ClipRRect(
          borderRadius: PmRadius.fullAll,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: fraction),
            duration: PmMotion.of(context, PmMotion.base),
            builder: (_, v, __) => LinearProgressIndicator(
              value: v,
              minHeight: 8,
              semanticsLabel: '$done of $total $label',
            ),
          ),
        ),
      ],
    );
  }
}
