import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/pending_turn.dart';
import 'package:grasp/models/question.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/sr_state.dart';
import 'package:grasp/models/thread.dart';
import 'package:grasp/models/upcoming_question.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/providers/session_provider.dart';
import 'package:grasp/services/api_keys.dart';
import 'package:grasp/services/gemini_client.dart';
import 'package:grasp/services/gemini_service.dart';
import 'package:grasp/services/question_prefetcher.dart';
import 'package:grasp/services/stt_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ein Mikrofon, das immer dasselbe gehört hat.
class _FakeStt implements SttService {
  final _updates = StreamController<SttUpdate>.broadcast();
  final _levels = StreamController<double>.broadcast();

  @override
  Stream<SttUpdate> get updates => _updates.stream;
  @override
  Stream<double> get levels => _levels.stream;
  @override
  bool isRecording = false;
  @override
  Future<void> start() async => isRecording = true;
  @override
  Future<String> stop() async {
    isRecording = false;
    return 'Weil die Reparationen drückten.';
  }

  @override
  Future<void> dispose() async {
    await _updates.close();
    await _levels.close();
  }
}

String _questionJson(String text) => jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({
                  'question': text,
                  'keyPoints': ['ein Faden'],
                  'anchor': '',
                  'contested': false,
                  'focus': 'Strang $text',
                }),
              },
            ],
          },
        },
      ],
    });

String _sse(String text) => 'data: ${jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': text},
                ],
              },
            },
          ],
        })}\n\n';

Thread _thread({PendingTurn? pending}) => Thread(
      id: 't1',
      title: 'Bretton Woods',
      createdAt: DateTime(2026, 9, 1),
      pending: pending,
      sections: [
        CorpusSection(
          id: 't1-start',
          title: 'Bretton Woods',
          text: 'Der Startkorpus.',
          addedAt: DateTime(2026, 9, 1),
        ),
      ],
    );

const _question = Question(
  text: 'Warum kam es dazu?',
  keyPoints: ['ein Faden'],
  focus: 'Vorgeschichte',
);

Future<({LibraryProvider library, GeminiService gemini, List<String> urls})>
    _setup(Thread thread) async {
  SharedPreferences.setMockInitialValues({'grasp_gemini_key': 'test-key'});
  final prefs = await SharedPreferences.getInstance();
  final library = LibraryProvider(prefs);
  await library.addThread(thread);

  final urls = <String>[];
  var questions = 0;
  final gemini = GeminiService(
    client: GeminiClient(
      keys: ApiKeys(prefs),
      client: MockClient((request) async {
        urls.add(request.url.path);
        if (request.url.path.contains('streamGenerateContent')) {
          // Als Bytes, sonst würde das ß über Latin-1 laufen.
          return http.Response.bytes(
            utf8.encode(
              _sse(
                '[[CONFIRMED]]\nDas saß.\n[[GAP]]\nDazu kommt Y.\n'
                '[[MEHR]]\nDie Rolle von Z',
              ),
            ),
            200,
          );
        }
        questions++;
        return http.Response(_questionJson('Frage $questions'), 200);
      }),
    ),
  );
  return (library: library, gemini: gemini, urls: urls);
}

void main() {
  test(
    'ein liegen gebliebener Zug wird ohne Aufruf wieder aufgenommen',
    () async {
      final env = await _setup(
        _thread(
          pending: PendingTurn(
            question: _question,
            transcript: 'Weil …',
            confirmed: 'Das saß.',
            gap: 'Dazu kommt Y.',
            ratings: const [Rating.solid],
            answered: 1,
            srAtStart: SrState.fresh(),
            startedAt: DateTime.now(),
          ),
        ),
      );

      final session = SessionProvider(
        thread: env.library.threads.single,
        library: env.library,
        stt: _FakeStt(),
        gemini: env.gemini,
      );
      await Future<void>.delayed(Duration.zero);

      expect(session.phase, SessionPhase.rating);
      expect(session.question?.text, 'Warum kam es dazu?');
      expect(session.feedback.gap, 'Dazu kommt Y.');
      expect(session.answered, 1);
      expect(env.urls, isEmpty);
      session.dispose();
    },
  );

  test('eine gestellte, noch unbeantwortete Frage bleibt stehen', () async {
    final env = await _setup(
      _thread(
        pending: PendingTurn(
          question: _question,
          srAtStart: SrState.fresh(),
          startedAt: DateTime.now(),
        ),
      ),
    );

    final session = SessionProvider(
      thread: env.library.threads.single,
      library: env.library,
      stt: _FakeStt(),
      gemini: env.gemini,
    );
    await Future<void>.delayed(Duration.zero);

    expect(session.phase, SessionPhase.asking);
    expect(session.question?.text, 'Warum kam es dazu?');
    expect(env.urls, isEmpty);
    session.dispose();
  });

  test('die nächste Frage ist nach der Einschätzung sofort da', () async {
    final env = await _setup(_thread());
    final session = SessionProvider(
      thread: env.library.threads.single,
      library: env.library,
      stt: _FakeStt(),
      gemini: env.gemini,
    );
    await Future<void>.delayed(Duration.zero);
    expect(session.phase, SessionPhase.asking);
    expect(session.question?.text, 'Frage 1');
    // Die Frage liegt schon in der Bibliothek.
    expect(env.library.threads.single.pending?.question.text, 'Frage 1');

    await session.startRecording();
    await session.stopAndSubmit();
    await Future<void>.delayed(Duration.zero);

    expect(session.phase, SessionPhase.rating);
    expect(session.feedback.offers, ['Die Rolle von Z']);
    final saved = env.library.threads.single.pending!;
    expect(saved.gap, 'Dazu kommt Y.');
    expect(saved.next?.text, 'Frage 2');

    final before = env.urls.length;
    await session.rate(Rating.solid);
    expect(session.phase, SessionPhase.asking);
    expect(session.question?.text, 'Frage 2');
    expect(env.urls.length, before, reason: 'kein weiterer Aufruf');
    expect(env.library.threads.single.history, hasLength(1));
    expect(env.library.threads.single.pending?.answered, 1);

    await session.finish();
    expect(env.library.threads.single.pending, isNull);
    session.dispose();
  });

  test('am Sessionende liegt die erste Frage fürs nächste Mal bereit',
      () async {
    final env = await _setup(_thread());
    final first = SessionProvider(
      thread: env.library.threads.single,
      library: env.library,
      stt: _FakeStt(),
      gemini: env.gemini,
    );
    await Future<void>.delayed(Duration.zero);
    await first.startRecording();
    await first.stopAndSubmit();
    await Future<void>.delayed(Duration.zero);
    await first.rate(Rating.solid);
    await first.finish();
    // Der Abruf läuft im Hintergrund.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    first.dispose();

    final stored = env.library.threads.single.upcomingQuestion;
    expect(stored, isNotNull);

    final before = env.urls.length;
    final second = SessionProvider(
      thread: env.library.threads.single,
      library: env.library,
      stt: _FakeStt(),
      gemini: env.gemini,
    );
    await Future<void>.delayed(Duration.zero);
    expect(second.phase, SessionPhase.asking);
    expect(second.question?.text, stored!.question.text);
    expect(env.urls.length, before, reason: 'kein Aufruf beim Öffnen');
    await Future<void>.delayed(Duration.zero);
    expect(env.library.threads.single.upcoming, isNull, reason: 'verbraucht');
    second.dispose();
  });

  test('läuft der Vorauslader schon, wartet die Session auf ihn', () async {
    final env = await _setup(_thread());
    final prefetcher =
        QuestionPrefetcher(library: env.library, gemini: env.gemini);
    // Briefing fertig, der Nutzer liest – die Frage wird schon geholt.
    final running = prefetcher.prefetch('t1');
    final session = SessionProvider(
      thread: env.library.threads.single,
      library: env.library,
      stt: _FakeStt(),
      gemini: env.gemini,
      prefetcher: prefetcher,
    );
    await running;
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(session.phase, SessionPhase.asking);
    expect(session.question?.text, 'Frage 1');
    expect(env.urls, hasLength(1), reason: 'kein zweiter Abruf');
    session.dispose();
  });

  test('eine vorausgeladene Frage verfällt, wenn sich der Stand ändert', () {
    final stale = _thread().copyWith(
      upcoming: const UpcomingQuestion(
        question: _question,
        historyLength: 3,
        sectionCount: 1,
      ),
    );
    expect(stale.upcomingQuestion, isNull);

    final fitting = _thread().copyWith(
      upcoming: const UpcomingQuestion(
        question: _question,
        historyLength: 0,
        sectionCount: 1,
      ),
    );
    final roundTrip = Thread.fromJson(fitting.toJson());
    expect(roundTrip.upcomingQuestion?.question.text, 'Warum kam es dazu?');
  });

  test('die vorausgeladene Frage kennt den laufenden Zug als offen', () {
    final history = formatHistory(const [], pending: _question);
    expect(history, contains('Vorgeschichte'));
    expect(history, contains('noch offen'));
  });
}
