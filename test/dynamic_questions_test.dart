import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/attempt.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/thread.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/services/api_keys.dart';
import 'package:grasp/services/gemini_client.dart';
import 'package:grasp/services/gemini_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _questionJson() => jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({
                  'question': 'Wie hing X mit Y zusammen?',
                  'keyPoints': ['ein Faden', 'noch einer'],
                  'anchor': 'X lag zwischen A und B.',
                  'contested': false,
                  'focus': 'X und Y',
                }),
              },
            ],
          },
        },
      ],
    });

Attempt _attempt({
  required String question,
  required String focus,
  required Rating rating,
  String gap = '',
  bool escaped = false,
}) =>
    Attempt(
      at: DateTime(2026, 9, 1),
      question: question,
      focus: focus,
      transcript: 'irgendwas',
      confirmed: '',
      gap: gap,
      rating: rating,
      usedEscapeHatch: escaped,
    );

void main() {
  group('formatHistory', () {
    test('ohne Historie steht das ausdrücklich da', () {
      expect(formatHistory(const []), contains('erste Frage'));
    });

    test('Strang, Frage und Einschätzung landen in einer Zeile', () {
      final line = formatHistory([
        _attempt(
          question: 'Warum kam es dazu?',
          focus: 'Vorgeschichte',
          rating: Rating.shaky,
          gap: 'Die Reparationen fehlten.',
        ),
      ]);
      expect(line, contains('Vorgeschichte'));
      expect(line, contains('Warum kam es dazu?'));
      expect(line, contains('wackelig'));
      expect(line, contains('Die Reparationen fehlten.'));
    });

    test('der Fluchtweg wird als solcher vermerkt, ohne Lücke', () {
      final line = formatHistory([
        _attempt(
          question: 'Und warum?',
          focus: 'Folgen',
          rating: Rating.again,
          gap: 'die Fäden · aus dem Material',
          escaped: true,
        ),
      ]);
      expect(line, contains('zeigen lassen'));
      expect(line, isNot(contains('aus dem Material')));
    });

    test('nur die jüngsten Versuche wandern in den Prompt', () {
      final many = [
        for (var i = 0; i < historyDepth + 5; i++)
          _attempt(
            question: 'Frage $i',
            focus: 'Strang $i',
            rating: Rating.solid,
          ),
      ];
      final formatted = formatHistory(many);
      expect(formatted.split('\n'), hasLength(historyDepth));
      expect(formatted, isNot(contains('Frage 0')));
      expect(formatted, contains('Frage ${historyDepth + 4}'));
    });
  });

  test('nextQuestion schickt Corpus und Historie mit', () async {
    SharedPreferences.setMockInitialValues({'grasp_gemini_key': 'test-key'});
    final prefs = await SharedPreferences.getInstance();

    String? sentBody;
    final gemini = GeminiService(
      client: GeminiClient(
        keys: ApiKeys(prefs),
        client: MockClient((request) async {
          sentBody = request.body;
          return http.Response(_questionJson(), 200);
        }),
      ),
    );

    final question = await gemini.nextQuestion(
      corpus: 'Der Corpus über Bretton Woods.',
      history: [
        _attempt(
          question: 'Warum kam es dazu?',
          focus: 'Vorgeschichte',
          rating: Rating.shaky,
        ),
      ],
    );

    expect(question.text, 'Wie hing X mit Y zusammen?');
    expect(question.keyPoints, hasLength(2));
    expect(question.focus, 'X und Y');

    expect(sentBody, isNotNull);
    final sent = jsonDecode(sentBody!) as Map<String, dynamic>;
    final prompt = jsonEncode(sent['contents']);
    expect(prompt, contains('Bretton Woods'));
    expect(prompt, contains('Vorgeschichte'));
    expect(prompt, contains('wackelig'));
  });

  test('ein angenommenes Zoom-Angebot hängt an, statt neu anzulegen', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final library = LibraryProvider(prefs);

    await library.addThread(
      Thread(
        id: 't1',
        title: 'Bretton Woods',
        createdAt: DateTime(2026, 9, 1),
        sections: [
          CorpusSection(
            id: 't1-start',
            title: 'Bretton Woods',
            text: 'Der Startkorpus.',
            addedAt: DateTime(2026, 9, 1),
          ),
        ],
      ),
    );

    await library.appendSection(
      't1',
      CorpusSection(
        id: 'zoom',
        title: 'Der Goldstandard davor',
        text: 'Das Drumherum.',
        addedAt: DateTime(2026, 9, 2),
        direction: ZoomDirection.outward,
      ),
    );

    expect(library.threads, hasLength(1));
    final thread = library.threads.single;
    expect(thread.sections, hasLength(2));
    expect(thread.corpus, contains('Der Startkorpus.'));
    expect(thread.corpus, contains('Das Drumherum.'));

    // Und es überlebt den Neustart.
    final reloaded = LibraryProvider(prefs).threads.single;
    expect(reloaded.sections, hasLength(2));
    expect(reloaded.sections.last.direction, ZoomDirection.outward);
  });
}
