import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/corpus_section.dart';
import '../models/source_ref.dart';
import '../models/thread.dart';
import '../providers/library_provider.dart';
import '../services/question_prefetcher.dart';
import '../services/discovery_service.dart';
import '../services/gemini_client.dart' show GeminiException;
import '../theme/app_theme.dart';
import '../widgets/error_block.dart';
import '../widgets/primary_button.dart';
import '../widgets/source_list.dart';
import 'session_screen.dart';

/// Schreibt den Startkorpus zu dem, was der Nutzer eingeworfen hat. Im
/// Lese-Modus läuft der Text sichtbar ein; im Blind-Modus bleibt er verborgen,
/// sonst hätte man gelesen, was man erraten sollte.
///
/// Sobald das erste Wort da ist, liegt der Thread in der Bibliothek. Wer
/// zwischendrin rausgeht, findet ihn wieder und kommt mit
/// [BriefingScreen.resume] genau hierher zurück.
class BriefingScreen extends StatefulWidget {
  const BriefingScreen({super.key, required this.input, required this.blind})
      : threadId = null;

  /// Einen schon geschriebenen Startkorpus wieder aufnehmen: nichts neu
  /// generieren, nur zeigen (bzw. im Blind-Modus direkt weiter).
  BriefingScreen.resume(Thread thread, {super.key})
      // Die Startsektion trägt die ursprüngliche Eingabe – ein zweiter
      // Anlauf schneidet dann wieder so, wie der Nutzer gefragt hat, und
      // nicht neu um den Titel herum.
      : input = thread.sections.isEmpty
            ? thread.title
            : thread.sections.first.title,
        blind = thread.blind,
        threadId = thread.id;

  /// Was der Nutzer eingeworfen hat – eine Absicht oder eine Frage. Bis der
  /// Titel aus dem Text kommt, steht das hier oben.
  final String input;

  final bool blind;

  /// Gesetzt, wenn der Thread schon in der Bibliothek liegt.
  final String? threadId;

  @override
  State<BriefingScreen> createState() => _BriefingScreenState();
}

class _BriefingScreenState extends State<BriefingScreen>
    with WidgetsBindingObserver {
  final _scrollController = ScrollController();

  StreamSubscription<BriefingUpdate>? _sub;
  String _title = '';
  String _text = '';
  List<SourceRef> _sources = [];
  bool _writing = true;
  bool _starting = false;
  String? _error;

  /// Der Text steht ganz da. Ein abgerissenes Briefing hört mitten im Satz
  /// auf – daraus wird nicht gefragt.
  bool _complete = false;

  /// Der Fehler war nur eine gekappte Verbindung: beim Zurückkommen in die
  /// App lohnt sich ein zweiter Anlauf von allein.
  bool _retryable = false;

  /// Die id des gespeicherten Threads – erst nach dem ersten Wort gesetzt,
  /// bei [BriefingScreen.resume] von Anfang an.
  String? _threadId;

  /// Seit dem letzten Speichern ist Text dazugekommen. Ein wieder
  /// aufgenommener, fertiger Thread wird sonst beim Start nochmal
  /// geschrieben, ohne dass sich etwas geändert hätte.
  bool _dirty = false;

  String get _heading => _title.isEmpty ? widget.input : _title;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _threadId = widget.threadId;
    _title = widget.threadId == null ? '' : widget.input;
    if (_threadId == null) {
      _write();
    } else {
      _restore();
    }
  }

  /// Den gespeicherten Startkorpus zeigen, statt Kontingent für einen Text
  /// auszugeben, den wir schon haben.
  void _restore() {
    final thread = context.read<LibraryProvider>().threadById(_threadId!);
    if (thread == null) {
      // Der Thread ist zwischendurch gelöscht worden – dann eben neu.
      _threadId = null;
      _write();
      return;
    }
    _title = thread.title;
    _text = thread.corpus;
    _sources = thread.sources;
    _complete = thread.corpusComplete;
    _writing = false;

    // Ein abgerissenes Briefing wird nicht stillschweigend als Stoff
    // genommen – aber auch nicht ungefragt neu geschrieben, das kostet
    // Kontingent. Der Nutzer entscheidet.
    if (!_complete) {
      _error = 'Das Briefing ist beim letzten Mal abgerissen.';
      return;
    }
    unawaited(context.read<QuestionPrefetcher?>()?.prefetch(thread.id));
    // Blind heißt: nicht lesen. Also gleich weiter in die Session.
    if (widget.blind) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startSession());
    }
  }

  /// Zurück im Vordergrund. Was Android beim Einfrieren zerrissen hat, wird
  /// hier von selbst wieder aufgenommen – der Nutzer soll nicht auf einen
  /// Fehler zurückkommen, den er nur wegtippen kann.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!_retryable || _writing || _starting) return;
    if (_complete) {
      _startSession();
    } else {
      _write();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _write() {
    setState(() {
      _writing = true;
      _error = null;
      _retryable = false;
      _complete = false;
      _text = '';
    });

    _sub = context.read<DiscoveryService>().writeBriefing(widget.input).listen(
      (update) {
        if (!mounted) return;
        _dirty = true;
        setState(() {
          _title = update.title;
          _text = update.text;
          _sources = update.sources;
        });
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _error = e.toString();
          _retryable = e is GeminiException && e.retryable;
          _writing = false;
        });
        // Was schon da ist, wird gesichert – als unfertig. Ein Briefing
        // kostet Kontingent und Wartezeit; es soll nicht spurlos weg sein,
        // bloß weil die Verbindung gekappt wurde.
        unawaited(_persist(complete: false));
      },
      onDone: () async {
        if (!mounted) return;
        setState(() {
          _writing = false;
          _complete = true;
        });
        await _persist(complete: true);
        if (!mounted) return;
        // Die erste Frage schon jetzt holen – während gelesen wird, ist sie
        // fertig. Im Blind-Modus wartet die Session auf genau diesen Abruf.
        final id = _threadId;
        if (id != null) {
          unawaited(context.read<QuestionPrefetcher?>()?.prefetch(id));
        }
        // Blind heißt: nicht lesen. Also gleich weiter in die Session.
        if (widget.blind) _startSession();
      },
    );
  }

  /// Der Text kommt sofort in die Bibliothek. Ein Briefing kostet Kontingent
  /// und Wartezeit; es darf nicht verloren gehen, nur weil jemand die App
  /// zuklappt. [complete] sagt, ob der Text zu Ende geschrieben ist.
  Future<void> _persist({required bool complete}) async {
    if (_text.isEmpty || !mounted) return;
    if (_threadId != null && !_dirty) return;
    _dirty = false;
    final library = context.read<LibraryProvider>();
    final now = DateTime.now();

    if (_threadId == null) {
      final id = const Uuid().v4();
      await library.addThread(
        Thread(
          id: id,
          title: _heading,
          createdAt: now,
          source: ThreadSource.generated,
          blind: widget.blind,
          corpusComplete: complete,
          sections: [
            CorpusSection(
              id: '$id-start',
              title: widget.input,
              text: _text,
              addedAt: now,
              sources: _sources,
            ),
          ],
        ),
      );
      _threadId = id;
      return;
    }
    // Der zweite Anlauf ersetzt den halben Text von vorher.
    await library.setStartSection(
      _threadId!,
      title: _heading,
      complete: complete,
      section: CorpusSection(
        id: '${_threadId!}-start',
        title: widget.input,
        text: _text,
        addedAt: now,
        sources: _sources,
      ),
    );
  }

  /// Aus dem Briefing wird der Corpus. Extrahiert wird nichts mehr – die
  /// erste Frage entsteht in der Session, aus genau diesem Text.
  Future<void> _startSession() async {
    if (_starting || !_complete) return;
    setState(() {
      _starting = true;
      _error = null;
      _retryable = false;
    });

    try {
      await _persist(complete: true);
      if (!mounted) return;
      final threadId = _threadId;
      if (threadId == null) {
        // Kein Text angekommen, also kein Thread – daraus lässt sich nichts
        // fragen. Neu schreiben statt abstürzen.
        throw GeminiException(
          'Dazu kam kein Text zurück. Versuch es nochmal oder anders.',
        );
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => SessionScreen(threadId: threadId)),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _retryable = e is GeminiException && e.retryable;
        _starting = false;
      });
    }
  }

  /// Der Knopf unter einer Fehlermeldung: zurück an die Stelle, an der es
  /// hakte. Ohne gespeicherten Thread gibt es nichts zu starten – dann neu.
  void _retry() => _complete && _threadId != null ? _startSession() : _write();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.blind ? 'Gleich geht\'s los' : 'Zum Lesen',
          style: AppTheme.medium.copyWith(fontSize: 15, color: AppTheme.muted),
        ),
      ),
      body: SafeArea(child: widget.blind ? _buildBlind() : _buildReading()),
    );
  }

  Widget _buildBlind() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppTheme.pastel(0),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.lightbulb_outline_rounded,
                  color: AppTheme.gap, size: 28),
            ),
            const SizedBox(height: 24),
            Text(
              _heading,
              textAlign: TextAlign.center,
              style: AppTheme.title.copyWith(fontSize: 22),
            ),
            const SizedBox(height: 28),
            if (_error == null) ...[
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(height: 18),
              Text('Ich lese mich ein …', style: AppTheme.bodyMuted),
            ] else
              ErrorBlock(message: _error!, onRetry: _retry),
          ],
        ),
      ),
    );
  }

  Widget _buildReading() {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(
                AppTheme.gutter, 8, AppTheme.gutter, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_heading, style: AppTheme.display),
                const SizedBox(height: 24),
                if (_text.isEmpty && _error == null)
                  Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Ich schreib dir was auf …',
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
                  ErrorBlock(message: _error!, onRetry: _retry),
                ],
              ],
            ),
          ),
        ),
        BottomActionBar(
          child: PrimaryButton(
            label: 'Gelesen – frag mich',
            onPressed:
                !_writing && !_starting && _complete ? _startSession : null,
          ),
        ),
      ],
    );
  }
}
