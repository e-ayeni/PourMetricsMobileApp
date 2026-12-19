import 'package:flutter/material.dart';
import '../design/pm_colors.dart';
import '../design/pm_text.dart';
import '../design/pm_tokens.dart';

/// A pill stating one fact: status, location or role. Always an icon and a
/// word, never colour alone. Not tappable.
class PmStatusChip extends StatelessWidget {
  const PmStatusChip({
    super.key,
    required this.label,
    this.tone = PmTone.neutral,
    this.icon,
  });

  final String label;
  final PmTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.pm.tone(tone);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        height: 28,
        padding: EdgeInsets.only(
            left: icon == null ? PmSpace.s3 : PmSpace.s2, right: PmSpace.s3),
        decoration:
            BoxDecoration(color: t.tint, borderRadius: PmRadius.fullAll),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: t.strong),
              const SizedBox(width: PmSpace.s1),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PmText.label.copyWith(color: t.strong),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A message that stays next to the thing it is about until the situation
/// changes. Title says what happened, message says what to do, at most one
/// action that fixes it.
class PmBanner extends StatelessWidget {
  const PmBanner({
    super.key,
    this.tone = PmTone.info,
    this.title,
    this.message,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.messageKey,
  });

  final PmTone tone;
  final String? title;
  final String? message;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? messageKey;

  IconData get _icon =>
      icon ??
      switch (tone) {
        PmTone.danger => Icons.error_outline,
        PmTone.attention => Icons.priority_high,
        PmTone.success => Icons.check_circle_outline,
        _ => Icons.info_outline,
      };

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final t = c.tone(tone);
    final body = Container(
      margin: const EdgeInsets.symmetric(vertical: PmSpace.s2),
      padding: const EdgeInsets.fromLTRB(
          PmSpace.s4, PmSpace.s3, PmSpace.s4, PmSpace.s3),
      decoration: BoxDecoration(
        color: tone == PmTone.neutral ? c.surfaceSunken : t.tint,
        borderRadius: PmRadius.mdAll,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(_icon, size: PmSize.iconSm, color: t.strong),
          ),
          const SizedBox(width: PmSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(title!, style: PmText.subtitle.copyWith(color: c.ink)),
                if (message != null)
                  Padding(
                    padding: EdgeInsets.only(top: title == null ? 0 : 2),
                    child: Text(
                      message!,
                      key: messageKey,
                      style: (title == null ? PmText.body : PmText.bodySm)
                          .copyWith(color: c.ink),
                    ),
                  ),
                if (actionLabel != null && onAction != null)
                  Padding(
                    padding: const EdgeInsets.only(top: PmSpace.s1),
                    child: TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        foregroundColor: c.ink,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 40),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        textStyle: PmText.label.copyWith(
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      child: Text(actionLabel!),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return tone == PmTone.danger
        ? Semantics(liveRegion: true, child: body)
        : body;
  }
}

/// Confirms what just happened. If the user has to do something, use a
/// [PmBanner] instead.
void showPmSnack(BuildContext context, String message,
    {PmTone tone = PmTone.neutral}) {
  final c = context.pm;
  final icon = switch (tone) {
    PmTone.success => Icons.check_circle_outline,
    PmTone.danger => Icons.error_outline,
    PmTone.attention => Icons.priority_high,
    PmTone.info => Icons.info_outline,
    PmTone.neutral => null,
  };
  final iconColor = switch (tone) {
    PmTone.success => PmColors.dark.success,
    PmTone.danger => PmColors.dark.danger,
    PmTone.info => PmColors.dark.info,
    _ => c.action,
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(children: [
        if (icon != null) ...[
          Icon(icon, color: iconColor, size: PmSize.iconSm),
          const SizedBox(width: PmSpace.s3),
        ],
        Expanded(child: Text(message)),
      ]),
    ));
}
