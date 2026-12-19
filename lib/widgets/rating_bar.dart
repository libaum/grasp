import 'package:flutter/material.dart';

import '../models/rating.dart';
import '../theme/app_theme.dart';

/// Selbsteinschätzung. Der Nutzer bewertet sich, nicht die App ihn.
class RatingBar extends StatelessWidget {
  const RatingBar({super.key, required this.onRate});

  final ValueChanged<Rating> onRate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('WIE SASS DAS?', style: AppTheme.label),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final rating in Rating.values) ...[
              Expanded(child: _RatingButton(rating: rating, onRate: onRate)),
              if (rating != Rating.values.last) const SizedBox(width: 10),
            ],
          ],
        ),
      ],
    );
  }
}

class _RatingButton extends StatelessWidget {
  const _RatingButton({required this.rating, required this.onRate});

  final Rating rating;
  final ValueChanged<Rating> onRate;

  (Color ink, Color tint) get _colors => switch (rating) {
        Rating.again => (AppTheme.muted, AppTheme.surfaceHigh),
        Rating.shaky => (AppTheme.gap, AppTheme.gapSoft),
        Rating.solid => (AppTheme.confirm, AppTheme.confirmSoft),
      };

  @override
  Widget build(BuildContext context) {
    final (ink, tint) = _colors;
    return Material(
      color: tint,
      borderRadius: AppTheme.roundedSmall,
      child: InkWell(
        borderRadius: AppTheme.roundedSmall,
        onTap: () => onRate(rating),
        child: Container(
          height: AppTheme.buttonHeight,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              rating.label,
              maxLines: 1,
              style: AppTheme.button.copyWith(fontSize: 15, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}
