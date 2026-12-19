import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/attempt.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/thread.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/services/corpus_store/corpus_store.dart';
import 'package:grasp/services/corpus_store/file_corpus_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Merkt sich, wie oft geschrieben wurde – darum geht es ja.
class _CountingStore implements CorpusStore {
  final Map<String, Map<String, String>> data = {};
  int writes = 0;

  @override
  Future<Map<String, String>?> read(String threadId) async => data[threadId];

  @override
  Future<void> write(String threadId, Map<String, String> texts) async {
    writes++;
    data[threadId] = Map.of(texts);
  }

  @override
  Future<void> delete(String threadId) async => data.remove(threadId);
}

final _longText = List.filled(2000, 'Vier Ohren hat der Empfänger.').join(' ');

Thread _book({String id = 'b1'}) => Thread(
      id: id,
      title: 'Miteinander reden 1',
      createdAt: DateTime(2026, 12, 1),
      source: ThreadSource.book,
      readUpTo: 2,
      sections: [
        for (var i = 0; i < 3; i++)
          CorpusSection(
            id: '$id-k$i',
            title: 'Kapitel $i',
            text: '$i: $_longText',
            addedAt: DateTime(2026, 12, 1),
          ),
      ],
    );

Attempt _attempt() => Attempt(
      at: DateTime(2026, 12, 2),
      question: 'Was sind die vier Seiten?',
      transcript: '',
      confirmed: '',
      gap: '',
      rating: Rating.solid,
      sectionId: 'b1-k0',
    );

String _index(SharedPreferences prefs) =>
    prefs.getString(LibraryProvider.storageKey)!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Buchtext steht im eigenen Speicher, nicht im Index', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingStore();
    final library = LibraryProvider(prefs, corpus: store);
    await library.loaded;
    await library.addThread(_book());

    expect(_index(prefs), isNot(contains('Vier Ohren')));
    expect(_index(prefs).length, lessThan(2000));
    expect(store.data['b1']!['b1-k1'], startsWith('1: Vier Ohren'));

    // Neustart: die Texte kommen aus dem Speicher zurück.
    final again = LibraryProvider(prefs, corpus: store);
    await again.loaded;
    final thread = again.threadById('b1')!;
    expect(thread.sections[2].text, startsWith('2: Vier Ohren'));
    expect(thread.readableCorpus, contains('1: Vier Ohren'));
    expect(thread.isReady, isTrue);
  });

  test('eine Einschätzung schreibt den Buchtext nicht neu', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingStore();
    final library = LibraryProvider(prefs, corpus: store);
    await library.loaded;
    await library.addThread(_book());
    expect(store.writes, 1);

    await library.recordAttempt('b1', _attempt());
    await library.setReadUpTo('b1', 3);
    await library.setPending('b1', null);
    expect(store.writes, 1);
    expect(library.threadById('b1')!.history, hasLength(1));
  });

  test('Bücher von vor dem eigenen Speicher ziehen einmal um', () async {
    // So lag ein Buch bisher da: alles im Index.
    SharedPreferences.setMockInitialValues({
      LibraryProvider.storageKey: jsonEncode([_book().toJson()]),
    });
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingStore();
    final library = LibraryProvider(prefs, corpus: store);
    await library.loaded;

    expect(store.data['b1']!['b1-k0'], startsWith('0: Vier Ohren'));
    expect(_index(prefs), isNot(contains('Vier Ohren')));
    expect(library.threadById('b1')!.sections[0].text,
        startsWith('0: Vier Ohren'));

    final again = LibraryProvider(prefs, corpus: store);
    await again.loaded;
    expect(store.writes, 1);
    expect(again.threadById('b1')!.sections[1].text,
        startsWith('1: Vier Ohren'));
  });

  test('Löschen nimmt den Buchtext mit', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingStore();
    final library = LibraryProvider(prefs, corpus: store);
    await library.loaded;
    await library.addThread(_book());
    await library.deleteThread('b1');
    expect(store.data, isEmpty);
  });

  test('fehlt der Buchtext, bleibt die Markierung und nichts geht verloren',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingStore();
    final library = LibraryProvider(prefs, corpus: store);
    await library.loaded;
    await library.addThread(_book());
    final saved = Map.of(store.data['b1']!);

    // Ein Start, an dem der Speicher den Text nicht liefert …
    final empty = _CountingStore();
    final broken = LibraryProvider(prefs, corpus: empty);
    await broken.loaded;
    expect(broken.threadById('b1')!.isReady, isFalse);
    await broken.recordAttempt('b1', _attempt());
    expect(empty.writes, 0);

    // … und der nächste mit Text: alles wieder da, samt neuem Versuch.
    store.data['b1'] = saved;
    final healed = LibraryProvider(prefs, corpus: store);
    await healed.loaded;
    expect(healed.threadById('b1')!.sections[0].text,
        startsWith('0: Vier Ohren'));
    expect(healed.threadById('b1')!.history, hasLength(1));
  });

  test('andere Threads bleiben, wie sie waren', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingStore();
    final library = LibraryProvider(prefs, corpus: store);
    await library.loaded;
    await library.addThread(Thread(
      id: 'p1',
      title: 'Notizen',
      createdAt: DateTime(2026, 12, 1),
      source: ThreadSource.pasted,
      sections: [
        CorpusSection(
          id: 'p1-start',
          title: '',
          text: 'Eingefügter Text',
          addedAt: DateTime(2026, 12, 1),
        ),
      ],
    ));
    expect(_index(prefs), contains('Eingefügter Text'));
    expect(store.writes, 0);
  });

  test('FileCorpusStore: schreiben, lesen, löschen', () async {
    final dir = await Directory.systemTemp.createTemp('grasp_corpus');
    addTearDown(() => dir.delete(recursive: true));
    final store = FileCorpusStore(dir);

    expect(await store.read('b1'), isNull);
    await store.write('b1', {'k0': 'eins', 'k1': 'zwei „Ü"'});
    expect(await store.read('b1'), {'k0': 'eins', 'k1': 'zwei „Ü"'});
    await store.write('b1', {'k0': 'neu'});
    expect(await store.read('b1'), {'k0': 'neu'});
    expect(dir.listSync().map((f) => f.path).where((p) => p.endsWith('.tmp')),
        isEmpty);
    await store.delete('b1');
    expect(await store.read('b1'), isNull);
  });
}
