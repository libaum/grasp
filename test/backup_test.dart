import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/attempt.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/thread.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/services/backup.dart';
import 'package:grasp/services/corpus_store/corpus_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStore implements CorpusStore {
  final Map<String, Map<String, String>> data = {};

  @override
  Future<Map<String, String>?> read(String threadId) async => data[threadId];

  @override
  Future<void> write(String threadId, Map<String, String> texts) async =>
      data[threadId] = Map.of(texts);

  @override
  Future<void> delete(String threadId) async => data.remove(threadId);
}

Thread _thread(String id, {ThreadSource source = ThreadSource.pasted}) =>
    Thread(
      id: id,
      title: 'Thread $id',
      createdAt: DateTime(2026, 12, 1),
      source: source,
      readUpTo: source == ThreadSource.book ? 1 : null,
      sections: [
        CorpusSection(
          id: '$id-s0',
          title: 'Kapitel',
          text: 'Text von $id',
          addedAt: DateTime(2026, 12, 1),
        ),
      ],
    );

Attempt _attempt(int day) => Attempt(
      at: DateTime(2026, 12, day),
      question: 'Frage $day',
      transcript: '',
      confirmed: '',
      gap: '',
      rating: Rating.shaky,
    );

Future<LibraryProvider> _library(_MemoryStore store) async {
  final prefs = await SharedPreferences.getInstance();
  final library = LibraryProvider(prefs, corpus: store);
  await library.loaded;
  return library;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({
        'grasp_gemini_key': 'geheim',
      }));

  test('Sicherung enthält Buchtexte und Historie, aber keine Schlüssel',
      () async {
    final library = await _library(_MemoryStore());
    await library.addThread(_thread('b1', source: ThreadSource.book));
    await library.recordAttempt('b1', _attempt(2));

    final json = await library.exportBackup(at: DateTime(2026, 12, 19));
    expect(json, contains('Text von b1'));
    expect(json, contains('Frage 2'));
    expect(json, isNot(contains('geheim')));

    final threads = Backup.decode(json);
    expect(threads.single.sections.single.text, 'Text von b1');
    expect(threads.single.history, hasLength(1));
  });

  test('Einspielen auf leerem Gerät stellt alles wieder her', () async {
    final source = await _library(_MemoryStore());
    await source.addThread(_thread('b1', source: ThreadSource.book));
    await source.addThread(_thread('p1'));
    final json = await source.exportBackup();

    SharedPreferences.setMockInitialValues({});
    final store = _MemoryStore();
    final target = await _library(store);
    final result = await target.importBackup(Backup.decode(json));

    expect(result.added, 2);
    expect(store.data['b1']!['b1-s0'], 'Text von b1');
    expect(target.threadById('b1')!.isReady, isTrue);

    // Und nach einem Neustart ist es immer noch da.
    final again = await _library(store);
    expect(again.threadById('b1')!.sections.single.text, 'Text von b1');
    expect(again.threadById('p1'), isNotNull);
  });

  test('ein neuerer Stand auf dem Gerät wird nicht überschrieben', () async {
    final library = await _library(_MemoryStore());
    await library.addThread(_thread('p1'));
    final old = await library.exportBackup();
    await library.recordAttempt('p1', _attempt(3));
    await library.recordAttempt('p1', _attempt(4));

    final result = await library.importBackup(Backup.decode(old));
    expect(result.unchanged, 1);
    expect(library.threadById('p1')!.history, hasLength(2));
  });

  test('eine Sicherung mit mehr Historie ersetzt den älteren Stand', () async {
    final library = await _library(_MemoryStore());
    await library.addThread(_thread('p1'));
    await library.recordAttempt('p1', _attempt(3));
    final newer = await library.exportBackup();

    SharedPreferences.setMockInitialValues({});
    final other = await _library(_MemoryStore());
    await other.addThread(_thread('p1'));
    final result = await other.importBackup(Backup.decode(newer));
    expect(result.updated, 1);
    expect(other.threadById('p1')!.history, hasLength(1));
    expect(result.summary, '1 aktualisiert');
  });

  test('fremde oder kaputte Dateien werden verständlich abgelehnt', () {
    expect(() => Backup.decode('kein json'), throwsFormatException);
    expect(() => Backup.decode(jsonEncode({'threads': []})),
        throwsFormatException);
    expect(
      () => Backup.decode(jsonEncode({'format': 'grasp-backup', 'version': 99})),
      throwsA(isA<FormatException>().having(
          (e) => e.message, 'message', contains('neueren Version'))),
    );
  });

  test('Buchtexte ziehen beim ersten Lesen von localStorage nach IndexedDB',
      () async {
    final legacy = _MemoryStore()..data['b1'] = {'k0': 'alt'};
    final primary = _MemoryStore();
    final store = MigratingCorpusStore(primary, legacy);

    expect(await store.read('b1'), {'k0': 'alt'});
    expect(primary.data['b1'], {'k0': 'alt'});
    expect(legacy.data, isEmpty);
    expect(await store.read('fehlt'), isNull);
  });
}
