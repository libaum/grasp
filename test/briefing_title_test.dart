import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/services/discovery_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('splitTitle', () {
    test('trennt die Titelzeile vom Text', () {
      final (title, text) = splitTitle(
        '[[TITEL]] Bretton Woods\nDas System entstand …',
        fallback: 'egal',
      );
      expect(title, 'Bretton Woods');
      expect(text, 'Das System entstand …');
    });

    test('solange der Titel noch einläuft, trägt der Rückfallwert', () {
      final (title, text) = splitTitle(
        '[[TITEL]] Bretton',
        fallback: 'Was der Nutzer tippte',
      );
      expect(title, 'Bretton');
      expect(text, isEmpty);

      final (early, nothing) = splitTitle('[[TI', fallback: 'Eingabe');
      expect(early, 'Eingabe');
      expect(nothing, isEmpty);
    });

    test('ohne Marker ist alles Text', () {
      final (title, text) = splitTitle(
        'Das System entstand …',
        fallback: 'Eingabe',
      );
      expect(title, 'Eingabe');
      expect(text, 'Das System entstand …');
    });

    test('ein anders geschriebener Marker zählt trotzdem', () {
      for (final raw in [
        '[[Titel]] Bretton Woods\nText',
        '**[[TITEL]]** Bretton Woods\nText',
        '[TITEL]: Bretton Woods\nText',
      ]) {
        final (title, text) = splitTitle(raw, fallback: 'x');
        expect(title, 'Bretton Woods', reason: raw);
        expect(text, 'Text', reason: raw);
      }
    });

    test('ein Text, der bloß mit „[" anfängt, wird nicht verschluckt', () {
      final (title, text) = splitTitle(
        '[Bretton Woods] war ein System …',
        fallback: 'x',
      );
      expect(title, 'x');
      expect(text, '[Bretton Woods] war ein System …');
    });

    test('Anführungszeichen um den Titel fallen weg', () {
      final (title, _) = splitTitle(
        '[[TITEL]] „Bretton Woods"\nText',
        fallback: 'x',
      );
      expect(title, 'Bretton Woods');
    });
  });

  test('alte Themen wandern beim ersten Start in die neue Ablage', () async {
    SharedPreferences.setMockInitialValues({
      LibraryProvider.legacyStorageKey: jsonEncode([
        {
          'id': 't1',
          'title': 'Südostasien',
          'corpus': 'Ein Artikel …',
          'createdAt': '2026-08-30T00:00:00.000',
          'threads': [
            {
              'id': 'th1',
              'question': 'Wie hing X mit Y zusammen?',
              'keyPoints': ['ein Faden'],
              'contested': false,
              'sr': {
                'dueDate': '2026-08-30T00:00:00.000',
                'intervalDays': 0,
                'ease': 2.3,
                'reps': 0,
              },
              'history': [],
            },
          ],
        },
      ]),
    });
    final prefs = await SharedPreferences.getInstance();

    final library = LibraryProvider(prefs);
    expect(library.threads.single.title, 'Südostasien');
    expect(library.threads.single.corpus, 'Ein Artikel …');
    expect(library.dueCount, 1);

    // Ab jetzt liegt es unter dem neuen Schlüssel und wird nicht nochmal
    // migriert.
    await Future<void>.delayed(Duration.zero);
    expect(prefs.getString(LibraryProvider.storageKey), isNotNull);
    expect(LibraryProvider(prefs).threads, hasLength(1));
  });
}
