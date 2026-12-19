import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:grasp/services/api_keys.dart';
import 'package:grasp/services/gemini_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android friert die App im Hintergrund ein und kappt dabei die offene
/// Verbindung. Das kommt als `ClientException` an – und ist kein Fehler, den
/// der Nutzer sehen müsste, solange ein zweiter Anlauf hilft.
Future<GeminiClient> _client(http.Client http_) async {
  SharedPreferences.setMockInitialValues({'grasp_gemini_key': 'test-key'});
  final prefs = await SharedPreferences.getInstance();
  return GeminiClient(keys: ApiKeys(prefs), client: http_);
}

String _answer(String text) => jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text}
            ]
          }
        }
      ]
    });

void main() {
  test('ein abgerissener Aufruf wird einmal wiederholt', () async {
    var calls = 0;
    final client = await _client(MockClient((request) async {
      calls++;
      if (calls == 1) {
        throw http.ClientException(
            'Connection closed while receiving data', request.url);
      }
      return http.Response(_answer('da'), 200);
    }));

    final response = await client.post({'contents': <dynamic>[]});

    expect(calls, 2);
    expect(GeminiClient.textOf(response), 'da');
  });

  test('bleibt die Verbindung weg, kommt ein verständlicher Fehler', () async {
    final client = await _client(MockClient((request) async {
      throw http.ClientException('Connection closed', request.url);
    }));

    await expectLater(
      client.post({'contents': <dynamic>[]}),
      throwsA(isA<GeminiException>()
          .having((e) => e.retryable, 'retryable', isTrue)
          .having((e) => e.message, 'message', contains('abgerissen'))),
    );
  });

  test('ein Abbruch mitten im Stream reißt den Rest nicht mit', () async {
    final client = await _client(MockClient.streaming((request, body) async {
      final controller = StreamController<List<int>>();
      controller.add(utf8.encode('data: ${_answer('erst')}\n'));
      controller.addError(
          http.ClientException('Connection closed', request.url));
      unawaited(controller.close());
      return http.StreamedResponse(controller.stream, 200);
    }));

    final seen = <String>[];
    await expectLater(
      client.stream({'contents': <dynamic>[]}).map((c) {
        seen.add(GeminiClient.textOf(c) ?? '');
        return c;
      }).drain<void>(),
      throwsA(isA<GeminiException>()
          .having((e) => e.retryable, 'retryable', isTrue)),
    );
    expect(seen, ['erst']);
  });

  test('eine Sperre nach 429 überlebt den Neustart', () async {
    SharedPreferences.setMockInitialValues({'grasp_gemini_key': 'test-key'});
    final prefs = await SharedPreferences.getInstance();
    final hits = <String>[];
    Future<http.Response> handler(http.Request request) async {
      final model = request.url.pathSegments.last.split(':').first;
      hits.add(model);
      if (model == ModelChain.quality.models.first) {
        return http.Response('{}', 429);
      }
      return http.Response(_answer('da'), 200);
    }

    final first = GeminiClient(
      keys: ApiKeys(prefs),
      client: MockClient(handler),
      prefs: prefs,
    );
    await first.post({'contents': <dynamic>[]});
    expect(hits, [ModelChain.quality.models[0], ModelChain.quality.models[1]]);

    // Neuer Client = Kaltstart der App.
    hits.clear();
    final second = GeminiClient(
      keys: ApiKeys(prefs),
      client: MockClient(handler),
      prefs: prefs,
    );
    await second.post({'contents': <dynamic>[]});
    expect(hits, [ModelChain.quality.models[1]],
        reason: 'das gesperrte Modell wird nicht erneut angefragt');
  });

  test('ein abgeschaltetes Modell (404) wird übersprungen', () async {
    SharedPreferences.setMockInitialValues({'grasp_gemini_key': 'test-key'});
    final prefs = await SharedPreferences.getInstance();
    final hits = <String>[];
    final client = GeminiClient(
      keys: ApiKeys(prefs),
      prefs: prefs,
      client: MockClient((request) async {
        final model = request.url.pathSegments.last.split(':').first;
        hits.add(model);
        if (model == 'gemini-2.5-flash') {
          return http.Response(
            '{"error":{"message":"no longer available to new users"}}',
            404,
          );
        }
        return http.Response(_answer('da'), 200);
      }),
    );

    final response =
        await client.post({'contents': <dynamic>[]}, chain: ModelChain.grounded);
    expect(GeminiClient.textOf(response), 'da');
    expect(hits, ['gemini-2.5-flash', 'gemini-2.5-flash-lite']);

    hits.clear();
    await client.post({'contents': <dynamic>[]}, chain: ModelChain.grounded);
    expect(hits, ['gemini-2.5-flash-lite'], reason: 'gesperrt, nicht nochmal');
  });
}
