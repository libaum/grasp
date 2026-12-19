import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/attempt.dart';
import '../models/pending_turn.dart';
import '../models/question.dart';
import '../models/rating.dart';
import '../models/sr_state.dart';
import '../models/thread.dart';
import '../models/upcoming_question.dart';
import '../services/discovery_service.dart';
import '../services/gemini_service.dart';
import '../services/question_prefetcher.dart';
import '../services/scheduler.dart';
import '../services/stt_service.dart';
import 'library_provider.dart';

enum SessionPhase {
  /// Die nächste Frage wird gerade gesucht.
  generating,

  /// Frage steht, der Nutzer ist am Zug.
  asking,

  /// Mikrofon läuft.
  recording,

  /// Erklärung ist raus, die Rückmeldung wird geschrieben.
  responding,

  /// Rückmeldung steht, jetzt die Selbsteinschätzung.
  rating,

  /// Für heute durch.
  done,
}

/// Der Erklär-Loop einer Session: Frage → Erklärung → Ergänzung → Einschätzung.
///
/// Die Fragen kommen nicht aus einem Vorrat, sondern eine nach der anderen
/// frisch aus Corpus und Erklär-Historie. Was die Session beendet, ist
/// deshalb nicht eine leere Warteschlange, sondern der Nutzer – oder
/// [turnTarget] erklärte Fäden.
///
/// Der angefangene Zug liegt als [PendingTurn] in der Bibliothek: wer die
/// Session mittendrin zumacht, findet beim Zurückkommen dieselbe Frage und
/// dieselbe Rückmeldung wieder. Während die Rückmeldung läuft, wird die
/// nächste Frage schon vorausgeladen – nach der Einschätzung steht sie sofort.
class SessionProvider extends ChangeNotifier {
  SessionProvider({
    required Thread thread,
    required LibraryProvider library,
    required SttService stt,
    required GeminiService gemini,
    DiscoveryService? discovery,
    QuestionPrefetcher? prefetcher,
  })  : _threadId = thread.id,
        _blind = thread.blind,
        _srAtStart = thread.sr,
        // ignore: prefer_initializing_formals
        _library = library,
        // ignore: prefer_initializing_formals
        _stt = stt,
        // ignore: prefer_initializing_formals
        _gemini = gemini,
        // ignore: prefer_initializing_formals
        _discovery = discovery,
        // ignore: prefer_initializing_formals
        _prefetcher = prefetcher {
    _sttSub = _stt.updates.listen(
      (update) {
        _liveText = update.text;
        notifyListeners();
      },
      onError: (Object e) {
        // Nur die laufende Aufnahme geht davon kaputt. Kommt der Fehler
        // nachgelaufen, während schon die Rückmeldung geschrieben wird, darf
        // er die nicht abwürgen.
        if (_phase != SessionPhase.recording) return;
        _error = e.toString();
        _phase = SessionPhase.asking;
        notifyListeners();
      },
    );
    _levelSub = _stt.levels.listen((level) {
      _level = level;
      notifyListeners();
    });

    final pending = thread.pending;
    if (pending == null) {
      unawaited(_askNext());
    } else {
      _restore(pending, thread);
    }
  }

  /// Nach so vielen Erklärungen bietet die App das Ende an. Nicht als Grenze –
  /// „Noch eine" steht daneben.
  static const int turnTarget = 4;

  /// Ein liegen gebliebener Zug, der älter ist, gehört zu einer anderen
  /// Session: die Frage bleibt, der Zähler fängt neu an.
  static const Duration sessionMaxAge = Duration(hours: 12);

  final String _threadId;

  /// Der Stoff wurde bewusst nicht gelesen – der erste Durchgang wird geraten.
  final bool _blind;

  /// Die Wiedervorlage vom Sessionbeginn. Jedes Beenden rechnet von hier aus
  /// – so zählt eine Session einmal, egal wie oft „Noch eine Frage" kam.
  SrState _srAtStart;
  final LibraryProvider _library;
  final SttService _stt;
  final GeminiService _gemini;
  final DiscoveryService? _discovery;
  final QuestionPrefetcher? _prefetcher;

  SessionPhase _phase = SessionPhase.generating;

  StreamSubscription<SttUpdate>? _sttSub;
  StreamSubscription<double>? _levelSub;
  StreamSubscription<Feedback>? _feedbackSub;
  StreamSubscription<String>? _elaborateSub;

  Question? _question;

  /// Die nächste Frage, vorausgeladen während der Rückmeldung.
  Question? _next;

  /// Wie viele Sektionen der Corpus hatte, als [_next] geholt wurde. Wächst
  /// er zwischendurch, ist die Frage zu einem anderen Stoff.
  int _nextSections = 0;

  String _liveText = '';
  double _level = 0;
  String _transcript = '';
  Feedback _feedback = const Feedback();
  List<Elaboration> _extras = const [];
  bool _elaborating = false;
  String? _error;
  bool _revealed = false;
  DateTime _startedAt = DateTime.now();

  /// Alle Einschätzungen dieser Session.
  List<Rating> _ratings = [];
  int _answered = 0;

  /// Das Ende wurde schon einmal angeboten. Danach entscheidet allein der
  /// Nutzer, wann Schluss ist – zwei Mal ungefragt abbrechen wäre Bevormundung.
  bool _offeredEnd = false;

  List<TopicSuggestion> _zoomOffers = const [];
  bool _zoomLoading = false;
  bool _zoomStarted = false;

  SessionPhase get phase => _phase;
  Question? get question => _question;
  String get liveText => _liveText;
  double get level => _level;
  String get transcript => _transcript;
  Feedback get feedback => _feedback;
  String? get error => _error;

  /// Was der Nutzer zur Rückmeldung nachgefragt hat, samt Antworten.
  List<Elaboration> get extras => _extras;

  /// Eine Vertiefung läuft gerade ein.
  bool get elaborating => _elaborating;

  /// True, wenn der Nutzer den Fluchtweg genommen hat statt zu erklären.
  bool get revealed => _revealed;

  /// Wie viele Fäden in dieser Session erklärt wurden.
  int get answered => _answered;

  /// Die Zoom-Angebote fürs Sessionende – schon während des letzten Zugs
  /// geholt, damit die Done-Ansicht nicht erst noch wartet.
  List<TopicSuggestion> get zoomOffers => _zoomOffers;
  bool get zoomLoading => _zoomLoading;

  String get threadId => _threadId;

  Thread? get thread => _library.threadById(_threadId);

  /// Rate-Modus: nur bei der allerersten Frage zu einem Stoff, den der Nutzer
  /// bewusst nicht gelesen hat. Danach ist er berührt und es wird normal
  /// rekonstruiert.
  bool get isGuessing => _blind && (thread?.history.isEmpty ?? false);

  /// Den liegen gebliebenen Zug wieder aufnehmen – ohne einen einzigen
  /// Aufruf, solange nichts fehlt.
  void _restore(PendingTurn pending, Thread thread) {
    _question = pending.question;
    _next = pending.next;
    _nextSections = thread.readableSections.length;
    _transcript = pending.transcript;
    _feedback = Feedback(
      confirmed: pending.confirmed,
      gap: pending.gap,
      offers: pending.offers,
    );
    _extras = pending.extras;
    _revealed = pending.revealed;

    final stale = DateTime.now().difference(pending.startedAt) > sessionMaxAge;
    if (stale) {
      _startedAt = DateTime.now();
    } else {
      _startedAt = pending.startedAt;
      _ratings = [...pending.ratings];
      _answered = pending.answered;
      _offeredEnd = pending.offeredEnd;
      _srAtStart = pending.srAtStart;
    }

    if (pending.awaitsRating) {
      _phase = SessionPhase.rating;
    } else if (pending.awaitsFeedback) {
      // Erklärt, aber die Rückmeldung ist unterwegs verloren gegangen –
      // die holen wir nach, das Transkript ist ja da.
      _phase = SessionPhase.responding;
      unawaited(_afterTranscript(pending.question));
    } else {
      _phase = SessionPhase.asking;
    }
  }

  /// Den Stand dieses Zugs in die Bibliothek schreiben.
  void _persistTurn() {
    final current = _question;
    if (current == null) return;
    unawaited(
      _library.setPending(
        _threadId,
        PendingTurn(
          question: current,
          next: _next,
          transcript: _transcript,
          confirmed: _feedback.confirmed,
          gap: _feedback.gap,
          offers: _feedback.offers,
          extras: _extras,
          revealed: _revealed,
          ratings: _ratings,
          answered: _answered,
          offeredEnd: _offeredEnd,
          srAtStart: _srAtStart,
          startedAt: _startedAt,
        ),
      ),
    );
  }

  /// Die nächste Frage holen. Passiert beim Start, nach jeder Einschätzung
  /// ohne vorausgeladene Frage und wenn der Nutzer nach einem Fehler
  /// „Nochmal" tippt.
  Future<void> _askNext() async {
    final current = thread;
    if (current == null) return;

    _resetTurn();

    // Wird die Frage gerade schon vorausgeladen (Briefing fertig, Übersicht
    // offen …)? Dann auf diesen Abruf warten, statt einen zweiten zu schicken.
    final running = _prefetcher?.inFlight(_threadId);
    if (running != null) {
      _question = null;
      _phase = SessionPhase.generating;
      notifyListeners();
      await running;
    }
    final latest = thread ?? current;

    // Schon vorausgeladen? Dann steht sie sofort.
    final upcoming = latest.upcomingQuestion;
    if (upcoming != null && upcoming.blind == isGuessing) {
      _question = upcoming.question;
      _phase = SessionPhase.asking;
      unawaited(_library.setUpcoming(_threadId, null));
      _persistTurn();
      notifyListeners();
      return;
    }

    _question = null;
    _phase = SessionPhase.generating;
    notifyListeners();

    try {
      _question = await _gemini.nextQuestion(
        corpus: current.readableCorpus,
        history: current.history,
        blind: isGuessing,
        book: _bookOf(current),
      );
      _phase = SessionPhase.asking;
      _persistTurn();
    } on Object catch (e) {
      _error = e.toString();
    }
    notifyListeners();
  }

  /// Die übernächste Frage schon holen, während die Rückmeldung läuft. Sie
  /// kennt den laufenden Zug als „noch offen" – nur die Einschätzung fehlt
  /// ihr. Schlägt es fehl, wird nach der Einschätzung eben normal gefragt.
  Future<void> _prefetchNext(Question current) async {
    if (_next != null) return;
    final t = thread;
    if (t == null) return;
    final sections = t.readableSections.length;
    try {
      final next = await _gemini.nextQuestion(
        corpus: t.readableCorpus,
        history: t.history,
        book: _bookOf(t),
        // Nach dem ersten Versuch ist der Stoff berührt – geraten wird nur
        // beim allerersten Mal.
        blind: false,
        pending: current,
      );
      // Inzwischen bewertet und weiter? Dann gehört die Frage nicht mehr
      // hierher.
      if (_question != current) return;
      _next = next;
      _nextSections = sections;
      _persistTurn();
    } on Object {
      // Kein Drama: dann wartet der Nutzer nach der Einschätzung kurz.
    }
  }

  /// Nach einem Fehler beim Fragenholen.
  Future<void> retry() => _askNext();

  Future<void> startRecording() async {
    if (_phase != SessionPhase.asking) return;
    _error = null;
    _liveText = '';
    _feedback = const Feedback();
    _phase = SessionPhase.recording;
    notifyListeners();
    try {
      await _stt.start();
    } on Object catch (e) {
      _error = e.toString();
      _phase = SessionPhase.asking;
      notifyListeners();
    }
  }

  /// Aufnahme beenden und die Erklärung zur Rückmeldung schicken.
  Future<void> stopAndSubmit() async {
    if (_phase != SessionPhase.recording) return;
    final current = _question;
    if (current == null) return;

    _phase = SessionPhase.responding;
    notifyListeners();

    try {
      _transcript = await _stt.stop();
    } on Object catch (e) {
      _error = e.toString();
      _phase = SessionPhase.asking;
      notifyListeners();
      return;
    }

    if (_transcript.trim().isEmpty) {
      _error = 'Ich habe nichts gehört. Nochmal?';
      _phase = SessionPhase.asking;
      notifyListeners();
      return;
    }

    _persistTurn();
    await _afterTranscript(current);
  }

  /// Sobald die Erklärung steht, läuft dreierlei parallel: die Rückmeldung,
  /// die nächste Frage – und beim letzten Zug vor dem angebotenen Ende die
  /// Zoom-Angebote.
  Future<void> _afterTranscript(Question current) async {
    unawaited(_prefetchNext(current));
    if (_answered >= turnTarget - 1) _loadZoomOffers();
    await _streamFeedback(current, canRetry: true);
  }

  /// Die Rückmeldung einsammeln. Reißt die Verbindung, bevor ein Wort da war
  /// – etwa weil die App kurz im Hintergrund lag –, wird einmal neu gefragt:
  /// der Nutzer hat gerade erklärt, ihn dafür mit einem Fehler stehen zu
  /// lassen wäre das Gegenteil dessen, was der Loop tut. Ist schon Text
  /// angekommen, bleibt es dabei; ein zweiter Anlauf würde ihn doppeln.
  Future<void> _streamFeedback(
    Question question, {
    required bool canRetry,
  }) async {
    await _feedbackSub?.cancel();
    final completer = Completer<void>();
    _feedbackSub = _gemini
        .feedback(
      question: question.text,
      keyPoints: question.keyPoints,
      contested: question.contested,
      transcript: _transcript,
      mode: isGuessing ? FeedbackMode.guess : FeedbackMode.reconstruct,
    )
        .listen(
      (partial) {
        _feedback = partial;
        notifyListeners();
      },
      onError: (Object e) {
        final again = canRetry &&
            _feedback.isEmpty &&
            e is GeminiException &&
            e.retryable;
        if (again) {
          // Die Phase bleibt `responding` – für den Nutzer läuft das
          // Schreiben einfach weiter.
          _streamFeedback(question, canRetry: false).whenComplete(() {
            if (!completer.isCompleted) completer.complete();
          });
          return;
        }
        _error = e.toString();
        _phase = SessionPhase.rating;
        notifyListeners();
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        if (_phase == SessionPhase.responding) {
          _phase = SessionPhase.rating;
          _persistTurn();
          notifyListeners();
        }
        if (!completer.isCompleted) completer.complete();
      },
    );
    await completer.future;
  }

  /// Nachfragen zur Rückmeldung – ein Vertiefungs-Vorschlag oder eigener
  /// Text. Die Antwort läuft unter die Rückmeldung; erklären, nicht prüfen.
  Future<void> askMore(String ask) async {
    final current = _question;
    final t = thread;
    final trimmed = ask.trim();
    if (current == null || t == null || trimmed.isEmpty) return;
    if (_phase != SessionPhase.rating || _elaborating) return;

    _elaborating = true;
    _error = null;
    _extras = [..._extras, Elaboration(label: trimmed, text: '')];
    final index = _extras.length - 1;
    notifyListeners();

    final completer = Completer<void>();
    _elaborateSub = _gemini
        .elaborate(
      question: current.text,
      transcript: _transcript,
      feedback:
          _revealed ? Feedback(gap: current.keyPoints.join(' ')) : _feedback,
      corpus: t.contextFor(current.sectionId),
      ask: trimmed,
    )
        .listen(
      (text) {
        _extras = [
          for (var i = 0; i < _extras.length; i++)
            i == index ? _extras[i].copyWith(text: text) : _extras[i],
        ];
        notifyListeners();
      },
      onError: (Object e) {
        _error = e.toString();
        if (_extras[index].text.isEmpty) {
          _extras = [..._extras]..removeAt(index);
        }
        _elaborating = false;
        notifyListeners();
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        _elaborating = false;
        _persistTurn();
        notifyListeners();
        if (!completer.isCompleted) completer.complete();
      },
    );
    await completer.future;
  }

  /// Fluchtweg: „Weiß nicht – sag's mir." Kein Zwang, kein Schuld-Framing.
  Future<void> reveal() async {
    final current = _question;
    if (current == null) return;
    if (_phase == SessionPhase.recording) {
      try {
        _transcript = await _stt.stop();
      } on Object {
        // Was gesagt wurde, ist nebensächlich – der Nutzer will es gezeigt
        // bekommen, nicht rekonstruieren.
        _transcript = '';
      }
    }
    // Eine halb geschriebene Rückmeldung braucht niemand mehr.
    await _feedbackSub?.cancel();
    _feedbackSub = null;
    _revealed = true;
    _error = null;
    _phase = SessionPhase.rating;
    _persistTurn();
    notifyListeners();
    unawaited(_prefetchNext(current));
    if (_answered >= turnTarget - 1) _loadZoomOffers();
  }

  /// Selbsteinschätzung verbuchen und weiter. Was wackelte, kommt nicht über
  /// eine Warteschlange zurück, sondern über die Historie – die nächste Frage
  /// greift den Faden von selbst wieder auf.
  Future<void> rate(Rating rating) async {
    final current = _question;
    if (current == null) return;
    await _elaborateSub?.cancel();
    _elaborateSub = null;
    _elaborating = false;

    await _library.recordAttempt(
      _threadId,
      Attempt(
        at: DateTime.now(),
        question: current.text,
        focus: current.focus,
        transcript: _transcript,
        confirmed: _feedback.confirmed,
        gap: _revealed ? current.keyPoints.join(' · ') : _feedback.gap,
        rating: rating,
        usedEscapeHatch: _revealed,
        sectionId: current.sectionId,
      ),
    );
    _ratings.add(rating);
    _answered++;

    if (!_offeredEnd && _answered >= turnTarget) {
      await finish();
      return;
    }

    final next = _next;
    final fresh = next != null && _nextSections == thread?.readableSections.length;
    if (!fresh) {
      _next = null;
      // Die bewertete Frage darf nicht liegen bleiben – sonst stünde sie
      // beim Zurückkommen ein zweites Mal da.
      await _library.setPending(_threadId, null);
      await _askNext();
      return;
    }
    // Die nächste Frage liegt schon bereit – kein Spinner.
    _resetTurn();
    _next = null;
    _question = next;
    _phase = SessionPhase.asking;
    _persistTurn();
    notifyListeners();
  }

  /// „Für heute reicht's." Die Wiedervorlage des Threads wird mit der
  /// wackeligsten Einschätzung der Session fortgeschrieben.
  Future<void> finish() async {
    await _feedbackSub?.cancel();
    _feedbackSub = null;
    await _elaborateSub?.cancel();
    _elaborateSub = null;
    _elaborating = false;
    final rating = sessionRating(_ratings);
    if (rating != null) {
      await _library.applySessionRating(_threadId, rating, from: _srAtStart);
    }
    _offeredEnd = true;
    _resetTurn();
    _question = null;
    _next = null;
    _phase = SessionPhase.done;
    // Der Zug ist verbraucht – beim nächsten Öffnen beginnt eine neue Session.
    await _library.setPending(_threadId, null);
    if (_answered > 0) {
      _loadZoomOffers();
      unawaited(_prefetchUpcoming());
    }
    notifyListeners();
  }

  /// Die erste Frage der nächsten Session jetzt schon holen – die Historie
  /// ist komplett, und beim nächsten Öffnen soll kein Spinner stehen. Sie
  /// liegt am Thread, nicht hier: die Session ist bis dahin längst zu.
  Future<void> _prefetchUpcoming() async {
    final prefetcher = _prefetcher;
    if (prefetcher != null) {
      await prefetcher.prefetch(_threadId);
      return;
    }
    final t = thread;
    if (t == null || t.upcomingQuestion != null) return;
    try {
      final question = await _gemini.nextQuestion(
        corpus: t.readableCorpus,
        history: t.history,
        book: _bookOf(t),
      );
      // Inzwischen weitergelernt oder Stoff angehängt? Dann passt sie nicht
      // mehr – [Thread.upcomingQuestion] würde sie ohnehin verwerfen.
      final now = thread;
      if (now == null ||
          now.history.length != t.history.length ||
          now.readableSections.length != t.readableSections.length) {
        return;
      }
      await _library.setUpcoming(
        _threadId,
        UpcomingQuestion(
          question: question,
          historyLength: t.history.length,
          sectionCount: t.readableSections.length,
        ),
      );
    } on Object {
      // Kein Drama: dann wird beim nächsten Mal eben normal gefragt.
    }
  }

  /// Von der Done-Ansicht aus doch noch eine Frage.
  Future<void> resume() => _askNext();

  /// Die Zoom-Angebote einmal holen. Angebote sind ein Angebot, kein Muss –
  /// wer keins bekommt, hat auch nichts verloren.
  void _loadZoomOffers() {
    final discovery = _discovery;
    final t = thread;
    // Ein Buch wächst nicht durch generierte Sektionen – es hat seinen Stoff.
    if (_zoomStarted || discovery == null || t == null || t.isBook) return;
    _zoomStarted = true;
    _zoomLoading = true;
    notifyListeners();
    discovery
        .suggestZoomOffers(title: t.title, corpus: t.corpus, history: t.history)
        .then((offers) => _zoomOffers = offers)
        .catchError((Object _) => _zoomOffers)
        .whenComplete(() {
      _zoomLoading = false;
      notifyListeners();
    });
  }

  /// Bei Büchern steht pro Frage nur ein Kapitel im Prompt.
  static BookContext? _bookOf(Thread t) => t.isBook
      ? BookContext(title: t.title, readable: t.readableSections)
      : null;

  void _resetTurn() {
    _liveText = '';
    _transcript = '';
    _feedback = const Feedback();
    _extras = const [];
    _revealed = false;
    _error = null;
    _level = 0;
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _sttSub?.cancel();
    _levelSub?.cancel();
    _feedbackSub?.cancel();
    _elaborateSub?.cancel();
    _stt.dispose();
    super.dispose();
  }
}
