import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/attempt.dart';
import '../models/corpus_section.dart';
import '../models/pending_turn.dart';
import '../models/rating.dart';
import '../models/sr_state.dart';
import '../models/thread.dart';
import '../models/upcoming_question.dart';
import '../services/scheduler.dart';

/// Alle Threads des Nutzers, als JSON in den SharedPreferences.
class LibraryProvider extends ChangeNotifier {
  LibraryProvider(this._prefs) {
    _load();
  }

  static const String storageKey = 'grasp_threads_v1';

  /// Der Schlüssel vor der Umstellung auf dynamische Fragen. Wird einmal
  /// gelesen und dann in Ruhe gelassen.
  static const String legacyStorageKey = 'grasp_topics_v1';

  final SharedPreferences _prefs;
  List<Thread> _threads = [];

  List<Thread> get threads => List.unmodifiable(_threads);

  bool get isEmpty => _threads.isEmpty;

  /// Wie viele Threads heute dran sind.
  int get dueCount => _threads.where((t) => t.isReady && t.isDue()).length;

  Thread? threadById(String id) {
    for (final thread in _threads) {
      if (thread.id == id) return thread;
    }
    return null;
  }

  void _load() {
    final raw = _prefs.getString(storageKey);
    if (raw == null) {
      _migrate();
      return;
    }
    try {
      _threads = (jsonDecode(raw) as List<dynamic>)
          .map((e) => Thread.fromJson(e as Map<String, dynamic>))
          .toList();
    } on Object catch (e) {
      debugPrint('grasp: gespeicherte Threads nicht lesbar ($e)');
      _threads = [];
    }
  }

  /// Alte Themen übernehmen: Corpus und Belege werden Startkorpus, die
  /// Versuche werden zur Erklär-Historie, der Fragen-Pool verfällt.
  void _migrate() {
    final raw = _prefs.getString(legacyStorageKey);
    if (raw == null) return;
    try {
      _threads = (jsonDecode(raw) as List<dynamic>)
          .map((e) => Thread.fromLegacyTopic(e as Map<String, dynamic>))
          .toList();
    } on Object catch (e) {
      debugPrint('grasp: alte Themen nicht übernehmbar ($e)');
      _threads = [];
      return;
    }
    unawaited(_save());
  }

  Future<void> _save() async {
    await _prefs.setString(
      storageKey,
      jsonEncode(_threads.map((t) => t.toJson()).toList()),
    );
  }

  Future<void> addThread(Thread thread) async {
    _threads = [thread, ..._threads];
    await _save();
    notifyListeners();
  }

  Future<void> deleteThread(String threadId) async {
    _threads = _threads.where((t) => t.id != threadId).toList();
    await _save();
    notifyListeners();
  }

  /// Den Startkorpus fortschreiben. Gebraucht wird das, wenn ein Briefing
  /// abreißt: der halbe Text wird gesichert und als unfertig markiert, ein
  /// zweiter Anlauf ersetzt ihn dann komplett.
  Future<void> setStartSection(
    String threadId, {
    required CorpusSection section,
    required bool complete,
    String? title,
  }) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    final rest = thread.sections.skip(1).toList();
    _replace(
      thread.copyWith(
        title: title,
        sections: [section, ...rest],
        corpusComplete: complete,
      ),
    );
    await _save();
    notifyListeners();
  }

  /// Ein angenommenes Zoom-Angebot: der Corpus wächst, statt dass ein neues
  /// Thema entsteht.
  Future<void> appendSection(String threadId, CorpusSection section) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    _replace(thread.copyWith(sections: [...thread.sections, section]));
    await _save();
    notifyListeners();
  }

  /// Einen Erklär-Versuch in die Historie schreiben. Sie steuert, was als
  /// Nächstes gefragt wird – deshalb landet sie sofort auf der Platte.
  Future<void> recordAttempt(String threadId, Attempt attempt) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    _replace(thread.copyWith(history: [...thread.history, attempt]));
    await _save();
    notifyListeners();
  }

  /// Am Sessionende: die Wiedervorlage des Threads fortschreiben. [from] ist
  /// der Zustand vom Sessionbeginn – wer die Session nach dem angebotenen
  /// Ende noch einmal beendet, schreibt denselben Tag fort, nicht den
  /// eben erst fortgeschriebenen.
  Future<void> applySessionRating(
    String threadId,
    Rating rating, {
    required SrState from,
  }) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    _replace(thread.copyWith(sr: nextSrState(from, rating)));
    await _save();
    notifyListeners();
  }

  /// Den angefangenen Zug festhalten – oder mit null löschen, wenn die
  /// Session sauber zu Ende ging. Wer die App mittendrin zumacht, findet
  /// beim Zurückkommen dieselbe Frage und dieselbe Rückmeldung wieder.
  Future<void> setPending(String threadId, PendingTurn? pending) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    _replace(
      pending == null
          ? thread.copyWith(clearPending: true)
          : thread.copyWith(pending: pending),
    );
    await _save();
    notifyListeners();
  }

  /// Die erste Frage der nächsten Session ablegen – oder mit null verwerfen,
  /// sobald sie verbraucht ist.
  Future<void> setUpcoming(String threadId, UpcomingQuestion? upcoming) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    _replace(
      upcoming == null
          ? thread.copyWith(clearUpcoming: true)
          : thread.copyWith(upcoming: upcoming),
    );
    await _save();
    notifyListeners();
  }

  /// Bei Büchern: bis zu welchem Kapitel gelesen ist (Anzahl von vorn).
  Future<void> setReadUpTo(String threadId, int upTo) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    _replace(thread.copyWith(readUpTo: upTo.clamp(0, thread.sections.length)));
    await _save();
    notifyListeners();
  }

  /// Titel nachziehen – etwa wenn er für eingefügten Text erst im
  /// Hintergrund geschrieben wird.
  Future<void> renameThread(String threadId, String title) async {
    final thread = threadById(threadId);
    if (thread == null || title.trim().isEmpty) return;
    _replace(thread.copyWith(title: title.trim()));
    await _save();
    notifyListeners();
  }

  void _replace(Thread updated) {
    _threads = _threads.map((t) => t.id == updated.id ? updated : t).toList();
  }
}
