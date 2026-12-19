import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/thread.dart';
import '../providers/library_provider.dart';
import '../services/api_keys.dart';
import '../theme/app_theme.dart';
import '../widgets/thread_status.dart';
import 'briefing_screen.dart';
import 'entry_screen.dart';
import 'keys_screen.dart';
import 'reading_progress_screen.dart';
import 'timing_screen.dart';
import 'thread_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final keys = context.watch<ApiKeys>();

    return Scaffold(
      appBar: AppBar(
        // Langer Druck: die Messwerte der letzten Züge, für die Fehlersuche.
        title: GestureDetector(
          onLongPress: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const TimingScreen())),
          child: Text('grasp', style: AppTheme.title),
        ),
        actions: [
          if (!keys.isBakedIn)
            IconButton(
              icon: const Icon(Icons.vpn_key_outlined, size: 20),
              tooltip: 'Schlüssel',
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const KeysScreen())),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: AppTheme.thread,
        foregroundColor: AppTheme.bg,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const EntryScreen())),
        child: const Icon(Icons.add_rounded),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
        children: [
          if (!keys.isComplete) ...[
            const _MissingKeysCard(),
            const SizedBox(height: 16),
          ],
          const _EntryCard(),
          const SizedBox(height: 24),
          if (library.isEmpty)
            const _EmptyState()
          else ...[
            Text('DEINE THREADS', style: AppTheme.label),
            const SizedBox(height: 12),
            for (final thread in library.threads) ...[
              _ThreadTile(thread: thread),
              const SizedBox(height: 12),
            ],
          ],
        ],
      ),
    );
  }
}

/// Ohne Schlüssel geht nichts – aber die App sagt das ruhig, statt erst beim
/// ersten Fehlschlag.
class _MissingKeysCard extends StatelessWidget {
  const _MissingKeysCard();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const KeysScreen())),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Row(
            children: [
              const Icon(
                Icons.vpn_key_outlined,
                size: 18,
                color: AppTheme.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Erst noch die Schlüssel eintragen',
                  style: AppTheme.body,
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppTheme.faint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Der eine Eingang. Absicht, Frage oder eigener Text – alles landet hier.
class _EntryCard extends StatelessWidget {
  const _EntryCard();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.thread.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const EntryScreen())),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.thread.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Was willst du durchdringen?',
                      style: AppTheme.title.copyWith(color: AppTheme.thread),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Eine Absicht, eine Frage – oder dein eigener Text.',
                      style: AppTheme.caption,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_rounded,
                color: AppTheme.thread,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 30, 4, 0),
      child: Column(
        children: [
          Text(
            'Noch nichts gelernt.',
            style: AppTheme.question.copyWith(fontSize: 20),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            'Fang oben an: wirf rein, was du im Kopf hast – eine große '
            'Absicht, eine konkrete Frage oder einen Text, den du wirklich '
            'durchdringen willst.',
            style: AppTheme.bodyMuted,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ThreadTile extends StatelessWidget {
  const _ThreadTile({required this.thread});

  final Thread thread;

  @override
  Widget build(BuildContext context) {
    // Nicht bespielbar: der Startkorpus fehlt noch oder ist mitten im Satz
    // abgerissen. Dann geht es zurück ins Briefing statt in die Übersicht.
    final open = !thread.isReady;
    final due = thread.isDue();

    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => !open
                ? ThreadScreen(threadId: thread.id)
                : thread.isBook
                    ? ReadingProgressScreen(threadId: thread.id)
                    : BriefingScreen.resume(thread),
          ),
        ),
        onLongPress: () => confirmDeleteThread(context, thread),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(thread.title, style: AppTheme.title),
                    const SizedBox(height: 6),
                    Text(threadSubline(thread), style: AppTheme.caption),
                  ],
                ),
              ),
              if (due || open)
                Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.thread,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
