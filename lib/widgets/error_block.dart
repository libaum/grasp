import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Eine Fehlermeldung mit genau einem Ausweg. Kein Stacktrace, kein
/// Schuld-Framing – die Meldung sagt, was schiefging, der Knopf, was hilft.
class ErrorBlock extends StatelessWidget {
  const ErrorBlock({
    super.key,
    required this.message,
    required this.onRetry,
    this.retryLabel = 'Nochmal versuchen',
  });

  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: AppTheme.caption.copyWith(
            color: Theme.of(context).colorScheme.error,
          ),
        ),
        TextButton(
          onPressed: onRetry,
          child: Text(
            retryLabel,
            style: AppTheme.body.copyWith(color: AppTheme.thread),
          ),
        ),
      ],
    );
  }
}
