import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/thread.dart';
import '../providers/library_provider.dart';
import '../services/api_keys.dart';
import '../theme/app_theme.dart';
import '../widgets/backup_menu.dart';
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
    final due = library.threads.where((t) => t.isReady && t.isDue()).length;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: AppTheme.gutter,
        // Langer Druck: die Messwerte der letzten Züge, für die Fehlersuche.
        title: GestureDetector(
          onLongPress: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const TimingScreen())),
          child: Text(
            'loom',
            style: AppTheme.title.copyWith(fontSize: 22, letterSpacing: -0.5),
          ),
        ),
        actions: [
          if (!keys.isBakedIn)
            IconButton(
              icon: const Icon(Icons.key_rounded, size: 22),
              tooltip: 'Schlüssel',
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const KeysScreen())),
            ),
          const BackupMenu(),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            AppTheme.gutter, 8, AppTheme.gutter, 40),
        children: [
          if (!keys.isComplete) ...[
            const _MissingKeysCard(),
            const SizedBox(height: 16),
          ],
          const _EntryCard(),
          const SizedBox(height: 36),
          if (library.isEmpty)
            const _EmptyState()
          else ...[
            Row(
              children: [
                Text('DEINE THREADS', style: AppTheme.label),
                const Spacer(),
                if (due > 0) Text('$due dran', style: AppTheme.caption),
              ],
            ),
            const SizedBox(height: 14),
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
      color: AppTheme.pastel(4),
      borderRadius: AppTheme.rounded,
      child: InkWell(
        borderRadius: AppTheme.rounded,
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const KeysScreen())),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          child: Row(
            children: [
              const Icon(Icons.key_rounded, size: 20, color: AppTheme.text),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Erst noch die Schlüssel eintragen',
                  style: AppTheme.medium.copyWith(
                    fontSize: 15,
                    color: AppTheme.text,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: AppTheme.muted,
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
    void open({bool focus = false}) => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => EntryScreen(focusInput: focus)),
        );
    return Material(
      color: AppTheme.threadSoft,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Was willst du durchdringen?', style: AppTheme.display),
              const SizedBox(height: 10),
              Text(
                'Eine Absicht, eine Frage, ein Buch – oder dein eigener Text.',
                style: AppTheme.bodyMuted.copyWith(fontSize: 15, height: 1.5),
              ),
              const SizedBox(height: 22),
              // Sieht aus wie ein Feld, weil es sich so anfühlen soll: hier
              // tippt man rein. Das echte Feld wartet auf dem nächsten Screen –
              // nur ein Tipp hierauf öffnet gleich die Tastatur.
              GestureDetector(
                onTap: () => open(focus: true),
                child: Container(
                height: 52,
                padding: const EdgeInsets.only(left: 18, right: 6),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: AppTheme.roundedSmall,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Worum geht’s?',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body.copyWith(color: AppTheme.faint),
                      ),
                    ),
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppTheme.thread,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.arrow_forward_rounded,
                        color: AppTheme.onAccent,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                ),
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
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: AppTheme.pastel(3),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.spa_outlined,
              color: AppTheme.confirm,
              size: 28,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Noch nichts gelernt.',
            style: AppTheme.title,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Wirf oben rein, was du im Kopf hast – eine große Absicht, eine '
            'konkrete Frage oder einen Text, den du wirklich durchdringen '
            'willst.',
            style: AppTheme.bodyMuted.copyWith(fontSize: 15, height: 1.5),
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

  (IconData, Color) get _badge => switch (thread.source) {
        ThreadSource.book => (Icons.menu_book_rounded, AppTheme.pastel(1)),
        ThreadSource.pasted => (Icons.notes_rounded, AppTheme.pastel(4)),
        ThreadSource.generated => (Icons.auto_awesome_outlined, AppTheme.pastel(2)),
      };

  @override
  Widget build(BuildContext context) {
    // Nicht bespielbar: der Startkorpus fehlt noch oder ist mitten im Satz
    // abgerissen. Dann geht es zurück ins Briefing statt in die Übersicht.
    final open = !thread.isReady;
    final due = !open && thread.isDue();
    final (icon, tint) = _badge;

    return DecoratedBox(
      decoration: AppTheme.card(),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: AppTheme.rounded,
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
                  child: Icon(icon, size: 22, color: AppTheme.text),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        thread.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.title.copyWith(fontSize: 16),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        threadSubline(thread),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: due
                            ? AppTheme.caption.copyWith(
                                color: AppTheme.thread,
                                fontWeight: FontWeight.w600,
                              )
                            : AppTheme.caption,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
