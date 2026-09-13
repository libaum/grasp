import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/attempt.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/pending_turn.dart';
import 'package:grasp/models/question.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/source_ref.dart';
import 'package:grasp/models/sr_state.dart';
import 'package:grasp/models/thread.dart';

Thread _thread({
  List<CorpusSection>? sections,
  List<Attempt>? history,
  SrState? sr,
  bool blind = false,
  ThreadSource source = ThreadSource.pasted,
  bool corpusComplete = true,
}) =>
    Thread(
      id: 't1',
      title: 'Südostasien',
      createdAt: DateTime(2026, 8, 30),
      sections: sections ??
          [
            CorpusSection(
              id: 't1-start',
              title: 'Südostasien',
              text: 'Ein langer Artikel …',
              addedAt: DateTime(2026, 8, 30),
            ),
          ],
      history: history,
      sr: sr,
      blind: blind,
      source: source,
      corpusComplete: corpusComplete,
    );

Thread _roundTrip(Thread thread) => Thread.fromJson(
      jsonDecode(jsonEncode(thread.toJson())) as Map<String, dynamic>,
    );

void main() {
  test('Thread überlebt einen JSON-Round-Trip', () {
    final thread = _thread(
      history: [
        Attempt(
          at: DateTime(2026, 8, 30, 12, 15),
          question: 'Welche Rolle spielte Thailand im Zweiten Weltkrieg?',
          focus: 'Thailands Bündnis mit Japan',
          transcript: 'Thailand war …',
          confirmed: 'Das Gerüst saß.',
          gap: 'Der Faden zur Pufferstaat-Rolle fehlte noch.',
          rating: Rating.shaky,
        ),
      ],
    );

    final restored = _roundTrip(thread);

    expect(restored.title, thread.title);
    expect(restored.corpus, thread.corpus);
    expect(restored.sr.ease, thread.sr.ease);
    expect(restored.history.single.question, contains('Thailand'));
    expect(restored.history.single.focus, contains('Japan'));
    expect(restored.history.single.rating, Rating.shaky);
    expect(restored.history.single.gap, contains('Pufferstaat'));
  });

  test('ein angefangener Zug überlebt den Round-Trip', () {
    final pending = PendingTurn(
      question: const Question(
        text: 'Warum kam es dazu?',
        keyPoints: ['a', 'b'],
        anchor: 'Ausgangslage.',
        contested: true,
        focus: 'Vorgeschichte',
      ),
      next: const Question(text: 'Und dann?', keyPoints: ['c']),
      transcript: 'Weil …',
      confirmed: 'Das saß.',
      gap: 'Dazu kommt Y.',
      offers: const ['Die Rolle von Z'],
      extras: const [Elaboration(label: 'Die Rolle von Z', text: 'Z war …')],
      ratings: const [Rating.solid, Rating.shaky],
      answered: 2,
      offeredEnd: false,
      srAtStart: SrState.fresh(today: DateTime(2026, 9, 1)),
      startedAt: DateTime(2026, 9, 13, 10),
    );
    final back = _roundTrip(_thread().copyWith(pending: pending)).pending!;

    expect(back.question.text, 'Warum kam es dazu?');
    expect(back.question.contested, isTrue);
    expect(back.question.focus, 'Vorgeschichte');
    expect(back.next?.text, 'Und dann?');
    expect(back.transcript, 'Weil …');
    expect(back.gap, 'Dazu kommt Y.');
    expect(back.offers, ['Die Rolle von Z']);
    expect(back.extras.single.text, 'Z war …');
    expect(back.ratings, [Rating.solid, Rating.shaky]);
    expect(back.answered, 2);
    expect(back.awaitsRating, isTrue);
    expect(back.startedAt, DateTime(2026, 9, 13, 10));
  });

  test('altes JSON ohne pending lädt, clearPending räumt auf', () {
    final json = _thread().toJson()..remove('pending');
    final thread = Thread.fromJson(json);
    expect(thread.pending, isNull);

    final withPending = thread.copyWith(
      pending: PendingTurn(
        question: const Question(text: 'F', keyPoints: ['a']),
        srAtStart: SrState.fresh(),
        startedAt: DateTime.now(),
      ),
    );
    expect(withPending.pending, isNotNull);
    expect(withPending.copyWith(title: 'x').pending, isNotNull);
    expect(withPending.copyWith(clearPending: true).pending, isNull);
  });

  test('der Corpus ist die Summe seiner Sektionen, samt Quellen', () {
    final thread = _thread(
      sections: [
        CorpusSection(
          id: 'a',
          title: 'Start',
          text: 'Der Anfang.',
          addedAt: DateTime(2026, 8, 30),
          sources: const [
            SourceRef(title: 'wikipedia.org', uri: 'https://w/1'),
          ],
        ),
        CorpusSection(
          id: 'b',
          title: 'Der größere Kontext',
          text: 'Das Drumherum.',
          addedAt: DateTime(2026, 9, 1),
          sources: const [
            SourceRef(title: 'britannica.com', uri: 'https://b/2'),
          ],
          direction: ZoomDirection.outward,
        ),
      ],
    );

    final restored = _roundTrip(thread);

    expect(restored.corpus, 'Der Anfang.\n\nDas Drumherum.');
    expect(restored.sources, hasLength(2));
    expect(restored.sections.last.direction, ZoomDirection.outward);
  });

  test('generierter Thread behält Quellen und Blind-Flag', () {
    final restored = _roundTrip(
      _thread(
        source: ThreadSource.generated,
        blind: true,
        sections: [
          CorpusSection(
            id: 't1-start',
            title: 'Warum Thailand nie kolonisiert wurde',
            text: 'Briefing …',
            addedAt: DateTime(2026, 8, 30),
            sources: const [
              SourceRef(
                title: 'wikipedia.org',
                uri: 'https://de.wikipedia.org/x',
              ),
            ],
          ),
        ],
      ),
    );

    expect(restored.source, ThreadSource.generated);
    expect(restored.sources.single.title, 'wikipedia.org');
    expect(restored.blind, isTrue);
  });

  test('copyWith verliert die unveränderlichen Felder nicht', () {
    final thread = _thread(source: ThreadSource.generated, blind: true);
    final updated = thread.copyWith(title: 'Neu');
    expect(updated.source, ThreadSource.generated);
    expect(updated.blind, isTrue);
    expect(updated.title, 'Neu');
    expect(updated.corpus, thread.corpus);
  });

  test('ein abgerissener Startkorpus ist nicht bespielbar', () {
    expect(_thread(corpusComplete: false).isReady, isFalse);
    expect(_thread(sections: const []).isReady, isFalse);
    expect(_thread().isReady, isTrue);
  });

  test('ein frischer Thread ist sofort dran', () {
    expect(_thread().isDue(), isTrue);
  });

  test('isDue richtet sich nach dem Fälligkeitsdatum des Threads', () {
    final today = DateTime(2026, 8, 30);
    SrState due(DateTime date) => SrState(
          dueDate: date,
          intervalDays: 1,
          ease: SrState.defaultEase,
          reps: 1,
        );

    expect(
      _thread(
        sr: due(today.subtract(const Duration(days: 1))),
      ).isDue(today: today),
      isTrue,
    );
    expect(_thread(sr: due(today)).isDue(today: today), isTrue);
    expect(
      _thread(sr: due(today.add(const Duration(days: 1)))).isDue(today: today),
      isFalse,
    );
  });

  group('Migration aus grasp_topics_v1', () {
    // So sah ein gespeichertes Thema aus, als Fragen noch vorab extrahiert
    // und mit dem Thema gespeichert wurden.
    Map<String, dynamic> legacy() => {
          'id': 't1',
          'title': 'Südostasien',
          'corpus': 'Ein Artikel …',
          'createdAt': '2026-08-30T00:00:00.000',
          'source': 'generated',
          'blind': true,
          'sources': [
            {'title': 'wikipedia.org', 'uri': 'https://w/1'},
          ],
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
              'history': [
                {
                  'at': '2026-08-31T10:00:00.000',
                  'transcript': 'X hing mit Y …',
                  'confirmed': 'Der Bogen saß.',
                  'gap': 'Der Anlass fehlte.',
                  'rating': 'shaky',
                  'usedEscapeHatch': false,
                },
              ],
            },
            {
              'id': 'th2',
              'question': 'Und warum?',
              'keyPoints': ['noch ein Faden'],
              'contested': false,
              'sr': {
                'dueDate': '2026-08-30T00:00:00.000',
                'intervalDays': 0,
                'ease': 2.3,
                'reps': 0,
              },
              'history': [
                {
                  'at': '2026-08-31T09:00:00.000',
                  'transcript': 'Weil …',
                  'confirmed': '',
                  'gap': '',
                  'rating': 'solid',
                  'usedEscapeHatch': true,
                },
              ],
            },
          ],
        };

    test('Corpus und Belege werden zum Startkorpus', () {
      final thread = Thread.fromLegacyTopic(legacy());
      expect(thread.sections, hasLength(1));
      expect(thread.corpus, 'Ein Artikel …');
      expect(thread.sources.single.title, 'wikipedia.org');
      expect(thread.source, ThreadSource.generated);
      expect(thread.blind, isTrue);
    });

    test('die Versuche aller Fragen werden eine Historie, chronologisch', () {
      final thread = Thread.fromLegacyTopic(legacy());
      expect(thread.history, hasLength(2));
      expect(thread.history.first.question, 'Und warum?');
      expect(thread.history.first.usedEscapeHatch, isTrue);
      expect(thread.history.last.gap, 'Der Anlass fehlte.');
    });

    test('der migrierte Thread ist sofort dran', () {
      expect(Thread.fromLegacyTopic(legacy()).isDue(), isTrue);
    });

    test('ein Thema ohne Corpus kommt ohne Sektion an', () {
      final thread = Thread.fromLegacyTopic({...legacy(), 'corpus': ''});
      expect(thread.sections, isEmpty);
      expect(thread.isReady, isFalse);
    });
  });
}
