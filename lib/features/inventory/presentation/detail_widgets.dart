import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';

/// A labelled group of facts on a detail screen.
class InfoSection extends StatelessWidget {
  const InfoSection({super.key, required this.title, required this.rows});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PmSectionHeader(title),
        PmCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0; i < rows.length; i++) ...[
                rows[i],
                if (i < rows.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One fact: label on the left, value on the right. Numbers use the
/// numeric face.
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.mono = false,
    this.valueColor,
  });
  final String label;
  final String value;

  /// The value is a number or an identifier: set it in the numeric face.
  final bool mono;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: PmSize.touch),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: PmSpace.s4, vertical: PmSpace.s3),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
              ),
              const SizedBox(width: PmSpace.s3),
              Flexible(
                flex: 2,
                child: Text(
                  value,
                  style: (mono ? PmText.metricSm : PmText.subtitle)
                      .copyWith(color: valueColor ?? context.pm.ink),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
      );
}

/// A field inside an [InfoSection] while editing.
class EditRow extends StatelessWidget {
  const EditRow({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            PmSpace.s4, PmSpace.s3, PmSpace.s4, PmSpace.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: PmText.label),
            const SizedBox(height: PmSpace.s1),
            child,
          ],
        ),
      );
}
