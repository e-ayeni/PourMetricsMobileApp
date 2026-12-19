import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';

class InfoSection extends StatelessWidget {
  const InfoSection({super.key, required this.title, required this.rows});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: PmText.bodySm.copyWith(color: context.pm.inkMuted).copyWith(
              letterSpacing: 0.8, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: context.pm.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.pm.border),
          ),
          child: Column(
            children: [
              for (int i = 0; i < rows.length; i++) ...[
                rows[i],
                if (i < rows.length - 1)
                  const Divider(height: 1, indent: 16, endIndent: 16),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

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
  final bool mono;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 130,
              child: Text(label, style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
            ),
            Expanded(
              child: Text(
                value,
                style: (mono ? PmText.metricSm : PmText.body)
                    .copyWith(color: valueColor),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      );
}

class EditRow extends StatelessWidget {
  const EditRow({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
            const SizedBox(height: 6),
            child,
          ],
        ),
      );
}
