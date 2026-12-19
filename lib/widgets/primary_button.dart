import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Der eine große Knopf am unteren Rand: „Los", „Gelesen – frag mich".
/// Ausgegraut, wenn er nicht drankommt – statt zu verschwinden, damit der
/// Weg sichtbar bleibt.
///
/// Die Beschriftung bricht nie um: lieber kleiner gesetzt als zweizeilig.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: AppTheme.buttonHeight,
      child: FilledButton(
        onPressed: onPressed,
        child: _OneLine(label: label, icon: icon),
      ),
    );
  }
}

/// Die zweite Aktion neben oder unter dem Hauptknopf: getönt statt gefüllt,
/// gleich hoch, gleich rund.
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = true,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Volle Breite (Standard) oder nur so breit wie die Beschriftung.
  final bool expand;

  /// Niedriger (48 statt 56) – für Aktionen innerhalb des Inhalts.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final button = FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppTheme.threadSoft,
        foregroundColor: AppTheme.thread,
        minimumSize: Size(64, compact ? 48 : AppTheme.buttonHeight),
        textStyle: AppTheme.button.copyWith(fontSize: compact ? 15 : 16),
        padding: const EdgeInsets.symmetric(horizontal: 20),
      ),
      child: _OneLine(label: label, icon: icon),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Eine leise Aktion: Text mit optionalem Icon, nie umbrechend.
class QuietButton extends StatelessWidget {
  const QuietButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: color == null
          ? null
          : TextButton.styleFrom(foregroundColor: color),
      child: _OneLine(label: label, icon: icon, iconSize: 18),
    );
  }
}

class _OneLine extends StatelessWidget {
  const _OneLine({required this.label, this.icon, this.iconSize = 20});

  final String label;
  final IconData? icon;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: iconSize),
                const SizedBox(width: 8),
                text,
              ],
            ),
    );
  }
}

/// Die feste Leiste am unteren Rand für die Hauptaktion eines Screens. Eine
/// Haarlinie trennt sie vom Inhalt, der darunter wegscrollt.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.bg,
        border: Border(top: BorderSide(color: AppTheme.line)),
      ),
      padding: const EdgeInsets.fromLTRB(
          AppTheme.gutter, 12, AppTheme.gutter, 16),
      child: child,
    );
  }
}
