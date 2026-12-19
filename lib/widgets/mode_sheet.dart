import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Fragt vor dem Briefing, wie der Nutzer an das Thema will: erst lesen oder
/// direkt raten. Die Wahl fällt VOR dem Text – sonst hat man beim Blind-Modus
/// schon gelesen, was man erraten sollte.
///
/// Liefert `false` für lesen, `true` für blind, `null` bei Abbruch.
Future<bool?> askLearningMode(BuildContext context, String title) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppTheme.gutter, 0, AppTheme.gutter, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('WIE WILLST DU RAN?', style: AppTheme.label),
            const SizedBox(height: 8),
            Text(title, style: AppTheme.title.copyWith(fontSize: 20)),
            const SizedBox(height: 20),
            _ModeOption(
              icon: Icons.menu_book_rounded,
              tint: AppTheme.pastel(1),
              label: 'Erst lesen',
              hint: 'Ich schreib dir das Wichtigste auf, danach erklärst du '
                  'es mir.',
              onTap: () => Navigator.of(context).pop(false),
            ),
            const SizedBox(height: 12),
            _ModeOption(
              icon: Icons.lightbulb_outline_rounded,
              tint: AppTheme.pastel(0),
              label: 'Frag mich blind',
              hint: 'Du rätst erst selbst – ohne zu lesen. Danach löse ich auf.',
              onTap: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.icon,
    required this.tint,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final Color tint;
  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: AppTheme.card(),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: AppTheme.rounded,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: tint,
                    borderRadius: AppTheme.roundedSmall,
                  ),
                  child: Icon(icon, color: AppTheme.text, size: 22),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: AppTheme.title.copyWith(fontSize: 16)),
                      const SizedBox(height: 3),
                      Text(hint, style: AppTheme.caption),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right_rounded, color: AppTheme.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
