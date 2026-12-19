import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/corpus_section.dart';
import '../models/source_ref.dart';
import '../providers/library_provider.dart';
import '../services/question_prefetcher.dart';
import '../services/discovery_service.dart';
import '../theme/app_theme.dart';
import '../widgets/error_block.dart';
import '../widgets/primary_button.dart';
import '../widgets/source_list.dart';
import 'session_screen.dart';

/// Ein angenommenes Zoom-Angebot: das Stück wird geschrieben und an den
/// Corpus desselben Threads gehängt.
///
/// Bewusst kein neues Thema. Ein Thema ist ein Zoom-Level, keine Kategorie –
/// wer weiterwill, macht seinen Thread tiefer, nicht seine Bibliothek breiter.
class SectionScreen extends StatefulWidget {
  const SectionScreen({
    super.key,
    required this.threadId,
    required this.offer,
    required this.direction,
  });

  final String threadId;
  final String offer;
  final ZoomDirection direction;

  @override
  State<SectionScreen> createState() => _SectionScreenState();
}

class _SectionScreenState extends State<SectionScreen> {
  StreamSubscription<BriefingUpdate>? _sub;
  String _text = '';
  List<SourceRef> _sources = [];
  bool _writing = true;
  bool _saved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _write();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _write() {
    final thread = context.read<LibraryProvider>().threadById(widget.threadId);
    if (thread == null) return;

    setState(() {
      _writing = true;
      _error = null;
      _text = '';
    });

    _sub = context
        .read<DiscoveryService>()
        .writeSection(
          threadTitle: thread.title,
          corpus: thread.corpus,
          offer: widget.offer,
          direction: widget.direction,
        )
        .listen(
      (update) {
        if (!mounted) return;
        setState(() {
          _text = update.text;
          _sources = update.sources;
        });
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _error = e.toString();
          _writing = false;
        });
      },
      onDone: () async {
        if (!mounted) return;
        setState(() => _writing = false);
        await _save();
      },
    );
  }

  /// Erst wenn das Stück ganz da ist, kommt es an den Corpus – ein
  /// abgerissener Text hört mitten im Satz auf, daraus wird nicht gefragt.
  Future<void> _save() async {
    if (_saved || _text.isEmpty || !mounted) return;
    _saved = true;
    await context.read<LibraryProvider>().appendSection(
          widget.threadId,
          CorpusSection(
            id: const Uuid().v4(),
            title: widget.offer,
            text: _text,
            addedAt: DateTime.now(),
            sources: _sources,
            direction: widget.direction,
          ),
        );
    // Mit dem neuen Stück gilt eine alte vorausgeladene Frage nicht mehr –
    // die nächste wird geholt, während das Stück gelesen wird.
    if (!mounted) return;
    unawaited(context.read<QuestionPrefetcher?>()?.prefetch(widget.threadId));
  }

  void _backToSession() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => SessionScreen(threadId: widget.threadId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.direction == ZoomDirection.outward
              ? 'Der größere Zusammenhang'
              : 'Eine Stufe tiefer',
          style: AppTheme.title.copyWith(fontSize: 17),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.offer, style: AppTheme.question),
                    const SizedBox(height: 24),
                    if (_text.isEmpty && _error == null)
                      Row(
                        children: [
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: AppTheme.thread,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Ich schreib dir das dazu …',
                            style: AppTheme.bodyMuted,
                          ),
                        ],
                      ),
                    Text(_text, style: AppTheme.body),
                    if (!_writing && _sources.isNotEmpty) ...[
                      const SizedBox(height: 30),
                      SourceList(sources: _sources),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 20),
                      ErrorBlock(message: _error!, onRetry: _write),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: PrimaryButton(
                label: 'Gelesen – frag mich',
                onPressed: !_writing && _error == null ? _backToSession : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
