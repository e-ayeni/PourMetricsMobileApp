import 'package:flutter/material.dart';
import '../../../../core/ui/ui.dart';
import '../../domain/count_models.dart';

/// One line of a count, with what the system expects and the most likely
/// answers as buttons, so the usual case is one tap.
class CountRow extends StatelessWidget {
  const CountRow({
    super.key,
    required this.entry,
    this.imageUrl,
    this.onConfirmSealed,
    this.onDifferent,
    this.onWeigh,
    this.onNoneLeft,
    this.onOpen,
  });

  final CountEntry entry;
  final String? imageUrl;

  /// "4 sealed": accept the expected sealed count.
  final VoidCallback? onConfirmSealed;

  /// Opens the stepper to enter a different sealed number.
  final VoidCallback? onDifferent;

  /// Tells the scale dock which product is coming.
  final VoidCallback? onWeigh;

  /// Marks the product finished (0 ml).
  final VoidCallback? onNoneLeft;

  /// Opens the row's actions and details.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final counted = entry.isCounted;
    final diff = entry.differenceLabel;
    final title =
        entry.tag != null && entry.kind == CountEntryKind.weighedBottle
            ? entry.productName
            : entry.productName;
    final subtitle = counted
        ? entry.result
        : [
            entry.expectation ??
                (entry.tag != null ? 'Scan its QR sticker' : 'Not counted yet'),
            if (onWeigh != null && (entry.expectedOpen ?? 0) > 0) 'weigh it',
          ].join(' · ');
    final actions = <Widget>[
      if (!counted &&
          onConfirmSealed != null &&
          (entry.expectedSealed ?? 0) > 0)
        _small(context, Icons.check, '${entry.expectedSealed} sealed',
            onConfirmSealed),
      if (!counted && onDifferent != null && (entry.expectedSealed ?? 0) > 0)
        _small(context, null, 'Different', onDifferent),
      if (!counted && onWeigh != null)
        _small(context, Icons.scale_outlined, 'Weigh', onWeigh),
      if (!counted && onNoneLeft != null)
        _small(context, null, 'None left', onNoneLeft),
    ];
    return Material(
      color: counted ? c.successTint : c.surface,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              PmSpace.s4, PmSpace.s3, PmSpace.s2, PmSpace.s3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                if (counted)
                  Container(
                    width: 28,
                    height: 28,
                    margin: const EdgeInsets.only(right: PmSpace.s3),
                    decoration:
                        BoxDecoration(color: c.success, shape: BoxShape.circle),
                    child: Icon(Icons.check, size: 18, color: c.onSuccess),
                  )
                else if (imageUrl != null) ...[
                  PmProductImage(
                      url: imageUrl, name: entry.productName, size: 40),
                  const SizedBox(width: PmSpace.s3),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PmText.subtitle.copyWith(color: c.ink)),
                      Text(subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PmText.bodySm
                              .copyWith(color: counted ? c.ink : c.inkMuted)),
                    ],
                  ),
                ),
                if (entry.isOnPhone)
                  const Padding(
                    padding: EdgeInsets.only(left: PmSpace.s2),
                    child: PmStatusChip(
                        label: 'On phone',
                        tone: PmTone.info,
                        icon: Icons.cloud_off_outlined),
                  )
                else if (diff != null)
                  Padding(
                    padding: const EdgeInsets.only(left: PmSpace.s2),
                    child: PmStatusChip(
                        label: diff,
                        tone: entry.differenceTone,
                        icon: Icons.error_outline),
                  ),
                if (onOpen != null)
                  Icon(Icons.more_vert, color: c.inkMuted, size: PmSize.iconSm),
              ]),
              if (actions.isNotEmpty)
                Padding(
                  padding:
                      const EdgeInsets.only(top: PmSpace.s2, right: PmSpace.s2),
                  child: Row(children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: PmSpace.s2),
                      Expanded(child: actions[i]),
                    ],
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _small(
      BuildContext context, IconData? icon, String label, VoidCallback? onTap) {
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: PmSpace.s2),
      textStyle: PmText.label,
    );
    return icon == null
        ? OutlinedButton(onPressed: onTap, style: style, child: Text(label))
        : OutlinedButton.icon(
            onPressed: onTap,
            style: style,
            icon: Icon(icon, size: 18),
            label: Text(label, overflow: TextOverflow.ellipsis),
          );
  }
}
