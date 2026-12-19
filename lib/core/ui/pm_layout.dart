import 'package:flutter/material.dart';
import '../design/pm_colors.dart';
import '../design/pm_text.dart';
import '../design/pm_tokens.dart';

/// A surface card with a hairline border. Use [PmListGroup] for rows.
class PmCard extends StatelessWidget {
  const PmCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PmSpace.s4),
    this.onTap,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Material(
      color: color ?? c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: PmRadius.mdAll,
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Rows grouped in one card with hairline dividers between them.
class PmListGroup extends StatelessWidget {
  const PmListGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return PmCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One thing in a list: leading mark, title, one supporting line, and a
/// trailing value or chip.
class PmListRow extends StatelessWidget {
  const PmListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.showChevron,
    this.background,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Defaults to true when [onTap] is set.
  final bool? showChevron;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Material(
      color: background ?? Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: PmSpace.s4, vertical: PmSpace.s3),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: PmSpace.s3),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PmText.subtitle.copyWith(color: c.ink)),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PmText.bodySm.copyWith(color: c.inkMuted)),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: PmSpace.s2),
                  trailing!,
                ],
                if (showChevron ?? onTap != null) ...[
                  const SizedBox(width: PmSpace.s1),
                  Icon(Icons.chevron_right, color: c.inkMuted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A trailing number for a [PmListRow], in the numeric face.
class PmRowValue extends StatelessWidget {
  const PmRowValue(this.value, {super.key});
  final String value;
  @override
  Widget build(BuildContext context) => Text(value,
      style: PmText.metricSm.copyWith(color: context.pm.ink));
}

/// Uppercase group label above a list, with an optional text action.
class PmSectionHeader extends StatelessWidget {
  const PmSectionHeader(this.title,
      {super.key, this.actionLabel, this.onAction});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Padding(
      padding: const EdgeInsets.only(top: PmSpace.s2, bottom: PmSpace.s1),
      child: Row(
        children: [
          Expanded(
            child: Text(title.toUpperCase(),
                style: PmText.overline.copyWith(color: c.inkMuted)),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// One number with its name and, optionally, how it compares.
class PmMetricTile extends StatelessWidget {
  const PmMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.delta,
    this.deltaTone = PmTone.neutral,
    this.deltaIcon,
  });

  final String label;
  final String value;
  final String? delta;
  final PmTone deltaTone;
  final IconData? deltaIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final deltaColor =
        deltaTone == PmTone.neutral ? c.inkMuted : c.tone(deltaTone).strong;
    return PmCard(
      padding: const EdgeInsets.symmetric(
          horizontal: PmSpace.s4, vertical: PmSpace.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(),
              style: PmText.overline.copyWith(color: c.inkMuted)),
          const SizedBox(height: PmSpace.s1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: PmText.metricLg.copyWith(color: c.ink)),
          ),
          if (delta != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(children: [
                if (deltaIcon != null)
                  Icon(deltaIcon, size: 14, color: deltaColor),
                Flexible(
                  child: Text(delta!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PmText.caption.copyWith(color: deltaColor)),
                ),
              ]),
            ),
        ],
      ),
    );
  }
}

/// What a screen shows when there is nothing to list, or a load failed.
class PmEmptyState extends StatelessWidget {
  const PmEmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.liquor_outlined,
    this.actionLabel,
    this.onAction,
    this.tone = PmTone.neutral,
  });

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final PmTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final t = c.tone(tone);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(PmSpace.s6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: tone == PmTone.neutral ? c.surfaceSunken : t.tint,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon,
                    size: 32, color: tone == PmTone.neutral ? c.ink : t.strong),
              ),
              const SizedBox(height: PmSpace.s4),
              Text(title,
                  textAlign: TextAlign.center,
                  style: PmText.displayMd.copyWith(color: c.ink)),
              if (message != null) ...[
                const SizedBox(height: PmSpace.s2),
                Text(message!,
                    textAlign: TextAlign.center,
                    style: PmText.body.copyWith(color: c.inkMuted)),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: PmSpace.s5),
                FilledButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
