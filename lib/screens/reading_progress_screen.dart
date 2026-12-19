import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/library_provider.dart';
import '../services/question_prefetcher.dart';
import '../theme/app_theme.dart';
import '../widgets/primary_button.dart';
import 'session_screen.dart';

/// Wie weit der Nutzer ein Buch gelesen hat. Gefragt wird nur bis dahin –
/// Regel 2: nie abfragen, was man nicht gesehen hat.
///
/// Ein Tipp auf ein Kapitel heißt „bis hier gelesen“. Direkt nach dem Import
/// führt der Knopf in die Session, später nur zurück.
class ReadingProgressScreen extends StatefulWidget {
  const ReadingProgressScreen({
    super.key,
    required this.threadId,
    this.afterImport = false,
  });

  final String threadId;
  final bool afterImport;

  @override
  State<ReadingProgressScreen> createState() => _ReadingProgressScreenState();
}

class _ReadingProgressScreenState extends State<ReadingProgressScreen> {
  int? _upTo;

  @override
  void initState() {
    super.initState();
    final thread = context.read<LibraryProvider>().threadById(widget.threadId);
    _upTo = thread?.readUpTo ?? (widget.afterImport ? 0 : thread?.sections.length);
  }

  Future<void> _done() async {
    final library = context.read<LibraryProvider>();
    await library.setReadUpTo(widget.threadId, _upTo ?? 0);
    if (!mounted) return;
    // Mit dem neuen Lesestand die erste Frage schon holen; die Session
    // wartet auf diesen Abruf, statt einen zweiten zu starten.
    unawaited(context.read<QuestionPrefetcher?>()?.prefetch(widget.threadId));
    if (widget.afterImport) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => SessionScreen(threadId: widget.threadId),
        ),
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final thread =
        context.watch<LibraryProvider>().threadById(widget.threadId);
    if (thread == null) return const Scaffold(body: SizedBox.shrink());
    final sections = thread.sections;
    final upTo = _upTo ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Lesestand')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppTheme.gutter, 0, AppTheme.gutter, 12),
              child: Text(
                'Tipp auf das letzte Kapitel, das du gelesen hast. Gefragt '
                'wird nur bis dahin – den Rest stellst du später nach.',
                style: AppTheme.bodyMuted.copyWith(fontSize: 15, height: 1.5),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.gutter - 8),
              child: Row(
                children: [
                  QuietButton(
                    label: 'Noch nichts',
                    color: AppTheme.muted,
                    onPressed: () => setState(() => _upTo = 0),
                  ),
                  const Spacer(),
                  QuietButton(
                    label: 'Alles gelesen',
                    icon: Icons.done_all_rounded,
                    onPressed: () => setState(() => _upTo = sections.length),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(
                    AppTheme.gutter - 8, 4, AppTheme.gutter - 8, 16),
                itemCount: sections.length,
                itemBuilder: (_, i) => _ChapterRow(
                  title: sections[i].title,
                  minutes: (sections[i].text.length / 1500).ceil(),
                  read: i < upTo,
                  last: i == upTo - 1,
                  onTap: () => setState(() => _upTo = i + 1),
                ),
              ),
            ),
            BottomActionBar(
              child: PrimaryButton(
                label: upTo == 0
                    ? 'Erst lesen, dann wiederkommen'
                    : widget.afterImport
                        ? 'Loslegen ($upTo von ${sections.length})'
                        : 'Übernehmen ($upTo von ${sections.length})',
                onPressed: upTo == 0
                    ? () async {
                        await context
                            .read<LibraryProvider>()
                            .setReadUpTo(widget.threadId, 0);
                        if (context.mounted) Navigator.of(context).pop();
                      }
                    : _done,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Eine Zeile im Inhaltsverzeichnis. Der Teil vor dem letzten „›" ist der
/// Oberbegriff und steht klein darüber – so bricht der eigentliche Titel
/// nicht mitten in der Nummer um.
class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.title,
    required this.minutes,
    required this.read,
    required this.last,
    required this.onTap,
  });

  final String title;
  final int minutes;
  final bool read;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final parent = chapterParent(title);
    return Material(
      color: last ? AppTheme.threadSoft : Colors.transparent,
      borderRadius: AppTheme.roundedSmall,
      child: InkWell(
        borderRadius: AppTheme.roundedSmall,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 12, 12),
          child: Row(
            children: [
              Icon(
                read
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: read ? AppTheme.thread : AppTheme.faint,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (parent != null) ...[
                      Text(
                        parent,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.caption.copyWith(fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      chapterName(title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.medium.copyWith(
                        fontSize: 15,
                        height: 1.35,
                        color: read ? AppTheme.text : AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$minutes min',
                style: AppTheme.caption.copyWith(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// „Teil A › 1. Sachinhalt" → „1. Sachinhalt".
String chapterName(String title) {
  final i = title.lastIndexOf(' › ');
  return i < 0 ? title : title.substring(i + 3);
}

/// „Teil A › 1. Sachinhalt" → „Teil A"; ohne Oberbegriff null.
String? chapterParent(String title) {
  final i = title.lastIndexOf(' › ');
  return i < 0 ? null : title.substring(0, i);
}
