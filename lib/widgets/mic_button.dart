import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Mikrofon-Knopf mit Pegelring. Tippen startet, Tippen beendet – nicht halten:
/// man redet hier ein bis drei Minuten.
class MicButton extends StatelessWidget {
  const MicButton({
    super.key,
    required this.isRecording,
    required this.level,
    required this.onTap,
    this.enabled = true,
  });

  final bool isRecording;
  final double level;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final double grow = isRecording ? 28 * min(1.0, level) : 0.0;
    return Semantics(
      button: true,
      label: isRecording ? 'Erklärung beenden' : 'Erklären',
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 124,
          height: 124,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Ruhiger Hof um den Knopf; beim Sprechen atmet er mit dem Pegel.
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 96 + grow,
                height: 96 + grow,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.threadSoft,
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: enabled ? AppTheme.thread : AppTheme.faint,
                  boxShadow: enabled ? AppTheme.softShadow : null,
                ),
                child: Icon(
                  isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                  size: 32,
                  color: AppTheme.onAccent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
