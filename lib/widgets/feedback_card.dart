import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Die Rückmeldung: erst was saß, dann der eine ergänzte Faden.
/// Keine Note, kein Prozentwert – die App ergänzt, sie bewertet nicht.
class FeedbackCard extends StatelessWidget {
  const FeedbackCard({
    super.key,
    required this.confirmed,
    required this.gap,
    this.confirmedLabel = 'DAS SASS',
    this.gapLabel = 'EIN FADEN FEHLTE NOCH',
  });

  final String confirmed;
  final String gap;
  final String confirmedLabel;
  final String gapLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (confirmed.isNotEmpty)
          _Panel(
            label: confirmedLabel,
            icon: Icons.check_rounded,
            ink: AppTheme.confirm,
            tint: AppTheme.confirmSoft,
            text: confirmed,
          ),
        if (confirmed.isNotEmpty && gap.isNotEmpty) const SizedBox(height: 12),
        if (gap.isNotEmpty)
          _Panel(
            label: gapLabel,
            icon: Icons.add_rounded,
            ink: AppTheme.gap,
            tint: AppTheme.gapSoft,
            text: gap,
          ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.label,
    required this.icon,
    required this.ink,
    required this.tint,
    required this.text,
  });

  final String label;
  final IconData icon;
  final Color ink;
  final Color tint;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(color: tint, borderRadius: AppTheme.rounded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: ink),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label, style: AppTheme.label.copyWith(color: ink)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(text, style: AppTheme.body),
        ],
      ),
    );
  }
}
