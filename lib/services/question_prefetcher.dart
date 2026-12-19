import 'dart:async';

import '../models/thread.dart';
import '../models/upcoming_question.dart';
import '../providers/library_provider.dart';
import 'gemini_service.dart';

/// Holt die nächste Frage eines Threads, bevor jemand danach fragt.
///
/// Überall, wo absehbar ist, dass als Nächstes eine Session startet – das
/// Briefing ist fertig geschrieben und wird gelesen, ein Kapitel-Lesestand
/// wurde gesetzt, die Thread-Übersicht ist offen, eine Session ging zu Ende –,
/// wird die Frage schon geholt und als [Thread.upcoming] abgelegt. Während
/// der Nutzer liest, ist sie fertig.
///
/// Pro Thread läuft höchstens ein Abruf. Startet die Session, während er
/// noch läuft, wartet sie auf ihn ([inFlight]) statt einen zweiten zu
/// schicken – das spart Zeit und Kontingent.
class QuestionPrefetcher {
  QuestionPrefetcher({
    required LibraryProvider library,
    required GeminiService gemini,
  })  : _library = library, // ignore: prefer_initializing_formals
        _gemini = gemini; // ignore: prefer_initializing_formals

  final LibraryProvider _library;
  final GeminiService _gemini;
  final Map<String, Future<void>> _inFlight = {};

  /// Der laufende Abruf für [threadId], falls einer läuft.
  Future<void>? inFlight(String threadId) => _inFlight[threadId];

  /// Startet den Abruf, wenn er etwas bringt: der Thread ist bespielbar, es
  /// liegt kein angefangener Zug und keine passende Frage bereit.
  Future<void> prefetch(String threadId) {
    final running = _inFlight[threadId];
    if (running != null) return running;
    final t = _library.threadById(threadId);
    if (t == null || !t.isReady || t.pending != null) return Future.value();
    if (t.upcomingQuestion != null) return Future.value();

    // Block-Body, kein Pfeil: `remove` gibt die Future selbst zurück, und
    // whenComplete würde dann auf sich selbst warten.
    final future = _fetch(t).whenComplete(() {
      _inFlight.remove(threadId);
    });
    _inFlight[threadId] = future;
    return future;
  }

  Future<void> _fetch(Thread t) async {
    final blind = t.blind && t.history.isEmpty;
    try {
      final question = await _gemini.nextQuestion(
        corpus: t.readableCorpus,
        history: t.history,
        blind: blind,
        book: t.isBook
            ? BookContext(title: t.title, readable: t.readableSections)
            : null,
      );
      // Inzwischen weitergelernt oder Stoff dazugekommen? Dann passt sie
      // nicht mehr.
      final now = _library.threadById(t.id);
      if (now == null ||
          now.history.length != t.history.length ||
          now.readableSections.length != t.readableSections.length) {
        return;
      }
      await _library.setUpcoming(
        t.id,
        UpcomingQuestion(
          question: question,
          historyLength: t.history.length,
          sectionCount: t.readableSections.length,
          blind: blind,
        ),
      );
    } on Object {
      // Kein Drama: dann wird in der Session eben normal gefragt.
    }
  }
}
