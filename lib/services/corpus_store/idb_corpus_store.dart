import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import 'corpus_store.dart';

/// Browser: die Buchtexte in IndexedDB statt in localStorage. localStorage
/// fasst etwa 5 MB für alles; IndexedDB darf einen guten Teil des freien
/// Gerätespeichers belegen – Platz für eine Bibliothek, nicht nur ein Buch.
///
/// Eine Datenbank `grasp`, ein Objektspeicher `corpus`, Schlüssel ist die
/// Thread-ID, Wert der JSON-Text (Sektions-ID → Text).
class IdbCorpusStore implements CorpusStore {
  IdbCorpusStore._(this._db);

  static const String _dbName = 'grasp';
  static const String _storeName = 'corpus';

  final web.IDBDatabase _db;

  static Future<IdbCorpusStore> open() async {
    final request = web.window.indexedDB.open(_dbName, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_storeName)) {
        db.createObjectStore(_storeName);
      }
    }).toJS;
    final db = await _result(request) as web.IDBDatabase;
    return IdbCorpusStore._(db);
  }

  @override
  Future<Map<String, String>?> read(String threadId) async {
    final store = _db
        .transaction(_storeName.toJS, 'readonly')
        .objectStore(_storeName);
    final value = await _result(store.get(threadId.toJS));
    if (value == null || value.isUndefinedOrNull) return null;
    return decodeTexts((value as JSString).toDart);
  }

  @override
  Future<void> write(String threadId, Map<String, String> texts) async {
    final tx = _db.transaction(_storeName.toJS, 'readwrite');
    tx.objectStore(_storeName).put(jsonEncode(texts).toJS, threadId.toJS);
    await _committed(tx);
  }

  @override
  Future<void> delete(String threadId) async {
    final tx = _db.transaction(_storeName.toJS, 'readwrite');
    tx.objectStore(_storeName).delete(threadId.toJS);
    await _committed(tx);
  }
}

Future<JSAny?> _result(web.IDBRequest request) {
  final done = Completer<JSAny?>();
  request.onsuccess = ((web.Event _) => done.complete(request.result)).toJS;
  request.onerror = ((web.Event _) => done.completeError(
        StateError('IndexedDB: ${request.error?.message ?? 'Fehler'}'),
      )).toJS;
  return done.future;
}

/// Erst wenn die Transaktion durch ist, liegt der Text wirklich auf der
/// Platte – ein erfolgreiches put() allein heißt das noch nicht.
Future<void> _committed(web.IDBTransaction tx) {
  final done = Completer<void>();
  tx.oncomplete = ((web.Event _) => done.complete()).toJS;
  tx.onerror = ((web.Event _) => done.completeError(
        StateError('IndexedDB: ${tx.error?.message ?? 'Fehler'}'),
      )).toJS;
  tx.onabort = ((web.Event _) {
    if (!done.isCompleted) {
      done.completeError(StateError('IndexedDB: abgebrochen'));
    }
  }).toJS;
  return done.future;
}

/// Im Browser: IndexedDB, mit Umzug aus localStorage. Gibt es kein
/// IndexedDB (manche privaten Fenster), bleibt es bei localStorage.
Future<CorpusStore?> openPlatformCorpusStore(SharedPreferences prefs) async {
  try {
    return MigratingCorpusStore(
      await IdbCorpusStore.open(),
      PrefsCorpusStore(prefs),
    );
  } on Object catch (e) {
    debugPrint('grasp: kein IndexedDB ($e) – Buchtexte in localStorage');
    return null;
  }
}
