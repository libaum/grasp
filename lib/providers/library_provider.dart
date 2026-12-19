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
import '../services/backup.dart';
import '../services/corpus_store/corpus_store.dart';
import '../services/scheduler.dart';

/// Alle Threads des Nutzers, als JSON in den SharedPreferences.
///
/// Bücher sind die Ausnahme: ihre Kapiteltexte liegen im [CorpusStore], der
/// Index hält nur Titel und IDs der Kapitel. Wer nach dem Start auf die
/// Texte angewiesen ist, wartet auf [loaded].
class LibraryProvider extends ChangeNotifier {
  LibraryProvider(this._prefs, {CorpusStore? corpus})
      : _corpus = corpus ?? PrefsCorpusStore(_prefs) {
    _load();
    loaded = _hydrate();
  }

  static const String storageKey = 'grasp_threads_v1';

  /// Der Schlüssel vor der Umstellung auf dynamische Fragen. Wird einmal
  /// gelesen und dann in Ruhe gelassen.
  static const String legacyStorageKey = 'grasp_topics_v1';

  /// Markiert im Index einen Thread, dessen Texte im [CorpusStore] liegen.
  static const String externalKey = 'textsStored';

  final SharedPreferences _prefs;
  final CorpusStore _corpus;
  List<Thread> _threads = [];

  /// Threads, deren Texte nachweislich im [CorpusStore] stehen. Nur deren
  /// Texte fehlen im Index – bis dahin bleiben sie sicherheitshalber drin.
  final Set<String> _external = {};

  /// Ids, die im Index als ausgelagert markiert waren.
  final Set<String> _markedExternal = {};

  /// Fertig, sobald die Buchtexte gelesen (bzw. beim ersten Start mit dem
  /// neuen Speicher dorthin umgezogen) sind.
  late final Future<void> loaded;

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
      final list = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
      _threads = list.map(Thread.fromJson).toList();
      for (final json in list) {
        if (json[externalKey] == true) _markedExternal.add(json['id'] as String);
      }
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

  /// Buchtexte holen – oder, wenn sie noch im Index stehen (Daten von vor
  /// dem eigenen Speicher), einmalig dorthin umziehen.
  Future<void> _hydrate() async {
    var migrated = false;
    for (final thread in _threads.where((t) => t.isBook).toList()) {
      try {
        if (_markedExternal.contains(thread.id)) {
          final texts = await _corpus.read(thread.id);
          if (texts == null) {
            debugPrint('grasp: Buchtext für ${thread.id} fehlt');
            continue;
          }
          _external.add(thread.id);
          _replace(thread.copyWith(sections: [
            for (final s in thread.sections)
              s.copyWith(text: texts[s.id] ?? ''),
          ]));
        } else {
          await _storeTexts(thread);
          migrated = true;
        }
      } on Object catch (e) {
        debugPrint('grasp: Buchtext ${thread.id} nicht verfügbar ($e)');
      }
    }
    if (migrated) await _save();
    notifyListeners();
  }

  Future<void> _storeTexts(Thread thread) async {
    await _corpus.write(thread.id, {
      for (final s in thread.sections) s.id: s.text,
    });
    _external.add(thread.id);
  }

  Map<String, dynamic> _indexJson(Thread thread) {
    final json = thread.toJson();
    if (!_external.contains(thread.id) &&
        !_markedExternal.contains(thread.id)) {
      return json;
    }
    // Als ausgelagert markiert, aber (noch) nicht gelesen: die Texte im
    // Speicher sind leer – sie dürfen den Speicher nicht überschreiben, und
    // die Markierung bleibt, damit der nächste Start es erneut versucht.
    json[externalKey] = true;
    json['sections'] = [
      for (final s in json['sections'] as List<dynamic>)
        Map<String, dynamic>.of(s as Map<String, dynamic>)..remove('text'),
    ];
    return json;
  }

  Future<void> _save() async {
    await _prefs.setString(
      storageKey,
      jsonEncode(_threads.map(_indexJson).toList()),
    );
  }

  Future<void> addThread(Thread thread) async {
    _threads = [thread, ..._threads];
    if (thread.isBook) await _storeTexts(thread);
    await _save();
    notifyListeners();
  }

  Future<void> deleteThread(String threadId) async {
    final wasExternal = _external.remove(threadId) |
        _markedExternal.remove(threadId);
    _threads = _threads.where((t) => t.id != threadId).toList();
    await _save();
    notifyListeners();
    if (wasExternal) await _corpus.delete(threadId);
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
    await _storeIfBook(threadId);
    await _save();
    notifyListeners();
  }

  /// Ein angenommenes Zoom-Angebot: der Corpus wächst, statt dass ein neues
  /// Thema entsteht.
  Future<void> appendSection(String threadId, CorpusSection section) async {
    final thread = threadById(threadId);
    if (thread == null) return;
    _replace(thread.copyWith(sections: [...thread.sections, section]));
    await _storeIfBook(threadId);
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

  /// Alle Threads als Sicherungsdatei – mit Buchtexten, ohne Schlüssel.
  Future<String> exportBackup({DateTime? at}) async {
    await loaded;
    return Backup.encode(_threads, at: at ?? DateTime.now());
  }

  /// Eine Sicherung einspielen, ohne etwas zu verlieren: Unbekanntes kommt
  /// dazu; einen vorhandenen Thread ersetzt die Sicherung nur, wenn sie
  /// mehr Erklär-Historie hat – sonst wäre der neuere Stand weg.
  Future<ImportResult> importBackup(List<Thread> imported) async {
    await loaded;
    var added = 0, updated = 0, unchanged = 0;
    for (final thread in imported) {
      final existing = threadById(thread.id);
      if (existing == null) {
        if (thread.isBook) await _storeTexts(thread);
        _threads = [..._threads, thread];
        added++;
      } else if (thread.history.length > existing.history.length) {
        if (thread.isBook) await _storeTexts(thread);
        _replace(thread);
        updated++;
      } else {
        unchanged++;
      }
    }
    _threads.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _save();
    notifyListeners();
    return ImportResult(added: added, updated: updated, unchanged: unchanged);
  }

  Future<void> _storeIfBook(String threadId) async {
    final thread = threadById(threadId);
    if (thread != null && thread.isBook) await _storeTexts(thread);
  }

  void _replace(Thread updated) {
    _threads = _threads.map((t) => t.id == updated.id ? updated : t).toList();
  }
}
