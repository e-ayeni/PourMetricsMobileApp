import 'package:flutter/material.dart';
import '../ui/ui.dart';

/// A failed load. Says what happened and offers to try again.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => PmEmptyState(
        title: 'Could not load this',
        message: message,
        icon: Icons.cloud_off_outlined,
        tone: PmTone.danger,
        actionLabel: onRetry == null ? null : 'Try again',
        onAction: onRetry,
      );
}
