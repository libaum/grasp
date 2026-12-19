import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'corpus_store.dart';

/// Android: eine Datei pro Thread im App-Verzeichnis. Geschrieben wird erst
/// in eine Nebendatei und dann umbenannt – ein abgebrochener Schreibvorgang
/// lässt so die alte Fassung stehen statt einer halben.
class FileCorpusStore implements CorpusStore {
  FileCorpusStore(this._dir);

  final Directory _dir;

  static Future<FileCorpusStore> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/corpus');
    await dir.create(recursive: true);
    return FileCorpusStore(dir);
  }

  File _file(String threadId) => File('${_dir.path}/$threadId.json');

  @override
  Future<Map<String, String>?> read(String threadId) async {
    final file = _file(threadId);
    if (!await file.exists()) return null;
    return decodeTexts(await file.readAsString());
  }

  @override
  Future<void> write(String threadId, Map<String, String> texts) async {
    final file = _file(threadId);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(texts), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> delete(String threadId) async {
    final file = _file(threadId);
    if (await file.exists()) await file.delete();
  }
}

Future<CorpusStore?> openPlatformCorpusStore(SharedPreferences prefs) =>
    FileCorpusStore.open();
