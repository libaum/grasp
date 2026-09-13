import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Der eine große Knopf am unteren Rand: „Los", „Gelesen – frag mich".
/// Ausgegraut, wenn er nicht drankommt – statt zu verschwinden, damit der
/// Weg sichtbar bleibt.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Material(
      color: enabled ? AppTheme.thread : AppTheme.surfaceHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onPressed,
        child: Container(
          height: 54,
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTheme.medium.copyWith(
              fontSize: 15,
              color: enabled ? AppTheme.bg : AppTheme.faint,
            ),
          ),
        ),
      ),
    );
  }
}
