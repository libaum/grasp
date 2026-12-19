import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/timing.dart';
import '../theme/app_theme.dart';

/// Die letzten Messwerte aus [Timing] – erreichbar per langem Druck auf den
/// Titel im Home-Screen. Für die Fehlersuche am Gerät ohne `adb logcat`.
class TimingScreen extends StatelessWidget {
  const TimingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lines = Timing.recent.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: Text('Messwerte', style: AppTheme.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_outlined, size: 20),
            tooltip: 'Kopieren',
            onPressed: () => Clipboard.setData(
              ClipboardData(text: Timing.recent.join('\n')),
            ),
          ),
        ],
      ),
      body: lines.isEmpty
          ? Center(
              child: Text(
                'Noch nichts gemessen. Erst eine Runde lernen.',
                style: AppTheme.bodyMuted,
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: lines.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(lines[i], style: AppTheme.caption),
              ),
            ),
    );
  }
}
