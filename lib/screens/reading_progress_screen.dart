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
      appBar: AppBar(title: Text('Lesestand', style: AppTheme.title)),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'Tipp auf das letzte Kapitel, das du gelesen hast. Gefragt '
                'wird nur bis dahin – den Rest stellst du später nach.',
                style: AppTheme.bodyMuted,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => _upTo = 0),
                    child: Text('Noch nichts', style: AppTheme.caption),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() => _upTo = sections.length),
                    child: Text(
                      'Alles gelesen',
                      style: AppTheme.caption.copyWith(color: AppTheme.thread),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                itemCount: sections.length,
                itemBuilder: (_, i) {
                  final read = i < upTo;
                  final minutes = (sections[i].text.length / 1500).ceil();
                  return ListTile(
                    dense: true,
                    onTap: () => setState(() => _upTo = i + 1),
                    leading: Icon(
                      read
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: read ? AppTheme.thread : AppTheme.faint,
                    ),
                    title: Text(
                      sections[i].title,
                      style: read ? AppTheme.body : AppTheme.bodyMuted,
                    ),
                    trailing: Text('~$minutes min', style: AppTheme.caption),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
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
