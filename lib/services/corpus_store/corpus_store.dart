import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Wo die Kapiteltexte von Büchern liegen – getrennt vom Thread-Index.
///
/// Der Index (`grasp_threads_v1`) wird bei jeder Einschätzung neu
/// geschrieben. Ein Buch hat Hunderttausende Zeichen, die sich nach dem
/// Import nie mehr ändern; die gehören nicht in jeden dieser Schreibvorgänge.
/// Deshalb: Text pro Thread einmal ablegen, beim Start einmal lesen.
///
/// Abgelegt wird je Thread eine Zuordnung Sektions-ID → Text.
abstract class CorpusStore {
  Future<Map<String, String>?> read(String threadId);

  Future<void> write(String threadId, Map<String, String> texts);

  Future<void> delete(String threadId);
}

/// Für Web und Tests: ein eigener Schlüssel pro Thread in den
/// SharedPreferences. Im Browser ist das localStorage – die Grenze von
/// etwa 5 MB je Seite gilt dort für alles zusammen.
///
/// Auf Android nicht verwenden: dort schreibt SharedPreferences bei jeder
/// Änderung die ganze Datei neu, mit allen Schlüsseln.
class PrefsCorpusStore implements CorpusStore {
  PrefsCorpusStore(this._prefs);

  static const String keyPrefix = 'grasp_corpus_v1_';

  final SharedPreferences _prefs;

  @override
  Future<Map<String, String>?> read(String threadId) async {
    final raw = _prefs.getString('$keyPrefix$threadId');
    return raw == null ? null : decodeTexts(raw);
  }

  @override
  Future<void> write(String threadId, Map<String, String> texts) async {
    final ok = await _prefs.setString('$keyPrefix$threadId', jsonEncode(texts));
    if (!ok) throw StateError('Buchtext nicht gespeichert');
  }

  @override
  Future<void> delete(String threadId) =>
      _prefs.remove('$keyPrefix$threadId');
}

Map<String, String> decodeTexts(String raw) =>
    (jsonDecode(raw) as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, v as String));

/// Liest zuerst aus [primary]; was dort fehlt, aber noch in [legacy] liegt,
/// zieht beim ersten Lesen um. So wandern Bücher aus localStorage nach
/// IndexedDB, ohne dass jemand etwas tun muss.
class MigratingCorpusStore implements CorpusStore {
  MigratingCorpusStore(this.primary, this.legacy);

  final CorpusStore primary;
  final CorpusStore legacy;

  @override
  Future<Map<String, String>?> read(String threadId) async {
    final found = await primary.read(threadId);
    if (found != null) return found;
    final old = await legacy.read(threadId);
    if (old == null) return null;
    await primary.write(threadId, old);
    // Erst nach erfolgreichem Schreiben weg – sonst wäre der Text nirgends.
    await legacy.delete(threadId);
    return old;
  }

  @override
  Future<void> write(String threadId, Map<String, String> texts) async {
    await primary.write(threadId, texts);
    await legacy.delete(threadId);
  }

  @override
  Future<void> delete(String threadId) async {
    await primary.delete(threadId);
    await legacy.delete(threadId);
  }
}
