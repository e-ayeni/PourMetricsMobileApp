import 'package:flutter/material.dart';
import '../ui/ui.dart';

/// Opens a clean bottom sheet with contextual help on demand so routine
/// technical explanations do not occupy working screens.
Future<void> showHelpSheet(
  BuildContext context, {
  required String title,
  required List<String> points,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(sheetContext).textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final point in points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Icon(
                          Icons.circle,
                          size: 6,
                          color: context.pm.ink,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(point)),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Got it'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class HelpIconButton extends StatelessWidget {
  const HelpIconButton({
    super.key,
    required this.title,
    required this.points,
    this.tooltip,
  });

  final String title;
  final List<String> points;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.help_outline),
      tooltip: tooltip ?? title,
      onPressed: () => showHelpSheet(context, title: title, points: points),
    );
  }
}

/// Specific, visible error banner placed close to the affected action.
class InlineErrorBanner extends StatelessWidget {
  const InlineErrorBanner({
    super.key,
    required this.message,
    this.textKey,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final Key? textKey;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => PmBanner(
        tone: PmTone.danger,
        message: message,
        messageKey: textKey,
        actionLabel: actionLabel,
        onAction: onAction,
      );
}

/// Visible notice for important approval requirements and compliance warnings.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.message,
    this.icon = Icons.priority_high,
  });

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      PmBanner(tone: PmTone.attention, message: message, icon: icon);
}

/// Shows technical identifiers and references on demand in a clean dialog.
Future<void> showDetailsDialog(
  BuildContext context, {
  required String title,
  required List<(String, String)> details,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in details)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$1,
                      style: PmText.label.copyWith(color: context.pm.inkMuted),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(item.$2),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
