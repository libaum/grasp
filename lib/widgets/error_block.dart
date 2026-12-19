import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'primary_button.dart';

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
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      decoration: BoxDecoration(
        color: AppTheme.errorSoft,
        borderRadius: AppTheme.rounded,
      ),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTheme.caption.copyWith(color: AppTheme.error),
          ),
          const SizedBox(height: 6),
          QuietButton(
            label: retryLabel,
            icon: Icons.refresh_rounded,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
