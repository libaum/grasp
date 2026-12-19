import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/attempt.dart';
import '../models/corpus_section.dart';
import '../models/rating.dart';
import '../models/thread.dart';
import '../providers/library_provider.dart';
import '../services/question_prefetcher.dart';
import '../theme/app_theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/source_list.dart';
import '../widgets/thread_status.dart';
import 'reading_progress_screen.dart';
import 'session_screen.dart';

/// Die Übersicht zu einem Thread: was der Stoff ist, was daran schon
/// erklärt wurde, wann er wieder dran ist – und der Knopf in den Loop.
/// Kein einziger Aufruf; alles hier liegt schon in der Bibliothek.
class ThreadScreen extends StatefulWidget {
  const ThreadScreen({super.key, required this.threadId});

  final String threadId;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  /// Der ganze Corpus statt der Vorschau.
  bool _expanded = false;

  /// So viel vom Stoff steht ohne Aufklappen da.
  static const int previewChars = 600;

  @override
  void initState() {
    super.initState();
    // Wer die Übersicht öffnet, will meist gleich weiterlernen. Die Frage
    // wird schon geholt, während er draufschaut.
    unawaited(context.read<QuestionPrefetcher?>()?.prefetch(widget.threadId));
  }

  @override
  Widget build(BuildContext context) {
    final thread = context.watch<LibraryProvider>().threadById(widget.threadId);
    if (thread == null) return const Scaffold(body: SizedBox.shrink());

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
            tooltip: 'Löschen',
            onPressed: () async {
              final gone = await confirmDeleteThread(context, thread);
              if (gone && context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
                children: [
                  Text(thread.title, style: AppTheme.question),
                  const SizedBox(height: 8),
                  Text(_meta(thread), style: AppTheme.caption),
                  const SizedBox(height: 30),
                  if (thread.isBook) ...[
                    Text('LESESTAND', style: AppTheme.label),
                    const SizedBox(height: 12),
                    _BookProgress(thread: thread),
                  ] else ...[
                  Text('DER STOFF', style: AppTheme.label),
                  const SizedBox(height: 12),
                  if (_expanded)
                    _FullCorpus(thread: thread)
                  else
                    _Preview(thread: thread),
                  if (thread.corpus.length > previewChars || _expanded)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 36),
                        ),
                        onPressed: () => setState(() => _expanded = !_expanded),
                        child: Text(
                          _expanded ? 'Zuklappen' : 'Ganzen Text lesen',
                          style: AppTheme.body.copyWith(color: AppTheme.thread),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 30),
                  Text('BISHER ERKLÄRT', style: AppTheme.label),
                  const SizedBox(height: 12),
                  if (thread.history.isEmpty)
                    Text('Noch nichts erklärt.', style: AppTheme.bodyMuted)
                  else
                    for (final attempt in thread.history.reversed) ...[
                      _AttemptTile(attempt: attempt),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: PrimaryButton(
                label: _buttonLabel(thread),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => thread.isReady
                        ? SessionScreen(threadId: thread.id)
                        : ReadingProgressScreen(threadId: thread.id),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _meta(Thread thread) {
    final status = threadSubline(thread);
    final sections = thread.sections.length;
    if (sections <= 1) return status;
    return '$status · $sections ${thread.isBook ? 'Kapitel' : 'Sektionen'}';
  }

  String _buttonLabel(Thread thread) {
    if (!thread.isReady) return 'Lesestand setzen';
    if (thread.pending != null) return 'Fortsetzen';
    if (thread.blind && thread.history.isEmpty) return 'Blind raten';
    return 'Weiterlernen';
  }
}

/// Der Anfang der Startsektion – im Blind-Modus vor dem ersten Durchgang
/// nicht, sonst wäre gelesen, was geraten werden soll.
class _Preview extends StatelessWidget {
  const _Preview({required this.thread});

  final Thread thread;

  @override
  Widget build(BuildContext context) {
    if (thread.blind && thread.history.isEmpty) {
      return Text(
        'Bleibt verdeckt, bis du einmal geraten hast.',
        style: AppTheme.bodyMuted,
      );
    }
    final text = thread.sections.isEmpty ? '' : thread.sections.first.text;
    final short = text.length > _ThreadScreenState.previewChars
        ? '${text.substring(0, _ThreadScreenState.previewChars).trimRight()} …'
        : text;
    return Text(short, style: AppTheme.body);
  }
}

class _FullCorpus extends StatelessWidget {
  const _FullCorpus({required this.thread});

  final Thread thread;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final section in thread.sections) ...[
          if (section.direction != null) ...[
            Row(
              children: [
                Icon(
                  section.direction == ZoomDirection.outward
                      ? Icons.open_in_full_rounded
                      : Icons.close_fullscreen_rounded,
                  size: 13,
                  color: AppTheme.thread,
                ),
                const SizedBox(width: 8),
                Text(
                  section.direction == ZoomDirection.outward
                      ? 'DRUMHERUM'
                      : 'TIEFER',
                  style: AppTheme.label.copyWith(color: AppTheme.thread),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(section.title, style: AppTheme.title),
            const SizedBox(height: 10),
          ],
          Text(section.text, style: AppTheme.body),
          const SizedBox(height: 24),
        ],
        if (thread.sources.isNotEmpty) ...[
          SourceList(sources: thread.sources),
          const SizedBox(height: 6),
        ],
      ],
    );
  }
}

class _AttemptTile extends StatelessWidget {
  const _AttemptTile({required this.attempt});

  final Attempt attempt;

  @override
  Widget build(BuildContext context) {
    final head = attempt.focus.isNotEmpty ? attempt.focus : attempt.question;
    final status =
        attempt.usedEscapeHatch ? 'zeigen lassen' : attempt.rating.label;
    final gap = attempt.gap.replaceAll(RegExp(r'\s+'), ' ').trim();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(head, style: AppTheme.body)),
              const SizedBox(width: 12),
              Text(
                status,
                style: AppTheme.caption.copyWith(
                  color:
                      attempt.rating == Rating.solid && !attempt.usedEscapeHatch
                          ? AppTheme.confirm
                          : AppTheme.thread,
                ),
              ),
            ],
          ),
          if (gap.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              gap,
              style: AppTheme.caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 6),
          Text(_date(attempt.at), style: AppTheme.caption),
        ],
      ),
    );
  }

  String _date(DateTime at) => '${at.day}.${at.month}.${at.year}';
}

/// Bei Büchern statt des Volltexts: wie weit gelesen ist und was zuletzt
/// gelesen wurde. Der Volltext eines Buchs gehört nicht in eine Vorschau.
class _BookProgress extends StatelessWidget {
  const _BookProgress({required this.thread});

  final Thread thread;

  @override
  Widget build(BuildContext context) {
    final read = thread.readableSections.length;
    final total = thread.sections.length;
    final last = read == 0 ? null : thread.readableSections.last.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$read von $total Kapiteln gelesen', style: AppTheme.body),
        if (last != null) ...[
          const SizedBox(height: 4),
          Text('Zuletzt: $last', style: AppTheme.caption),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 36),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ReadingProgressScreen(threadId: thread.id),
              ),
            ),
            child: Text(
              'Weitergelesen? Lesestand ändern',
              style: AppTheme.body.copyWith(color: AppTheme.thread),
            ),
          ),
        ),
      ],
    );
  }
}
