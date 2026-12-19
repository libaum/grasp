import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_keys.dart';
import 'timing.dart';

class GeminiException implements Exception {
  GeminiException(this.message, {this.retryable = false});
  final String message;

  /// Nichts ist inhaltlich schiefgegangen – es lohnt sich, denselben Aufruf
  /// später einfach nochmal zu machen. Gilt für abgerissene Verbindungen.
  final bool retryable;

  @override
  String toString() => message;
}

/// Eine Reihe gleichwertiger Modelle, bestes zuerst.
///
/// Auf der kostenlosen Stufe hat **jedes** Modell seinen eigenen Topf
/// (RPM/RPD). Ein einzelnes Flash-Modell ist nach 20 Anfragen am Tag dicht –
/// das ist eine halbe Session. Statt dann abzubrechen, rutscht der Aufruf auf
/// das nächste Modell der Reihe. Wer 429 sagt, ist für eine Weile draußen
/// ([_Cooldown]), damit wir nicht bei jedem Aufruf erneut anklopfen.
class ModelChain {
  const ModelChain(this.models);
  final List<String> models;

  /// Rückmeldung im Loop – das ist die Stelle, an der Qualität zählt.
  /// Erst die großen Flash-Modelle (je 20/Tag), dann die Lites (je 500/Tag).
  static const ModelChain quality = ModelChain([
    'gemini-3.7-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash',
    'gemini-2.5-flash',
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
  ]);

  /// Kurze, strukturierte Aufrufe (Vorschläge, Extraktion, Anschlüsse).
  /// Die fangen bei den Lites an: großes Kontingent, und die Aufgabe ist
  /// eng genug geführt, dass das reicht.
  static const ModelChain quick = ModelChain([
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-2.5-flash-lite',
    'gemini-3.6-flash',
    'gemini-3.5-flash',
    'gemini-2.5-flash',
  ]);

  /// Briefings brauchen Google-Search-Grounding. Das gibt es auf der freien
  /// Stufe nur in der 2.5-Familie – bei Gemini 3 ist das Such-Kontingent 0,
  /// der Aufruf käme sofort als 429 zurück. Deshalb hier nur zwei Modelle.
  ///
  /// Für neue Schlüssel ist 2.5-flash inzwischen abgeschaltet (404). Dann
  /// geht es auf die 3er-Reihe weiter – ob deren Such-Kontingent reicht,
  /// sagt die Antwort; ein 429 rutscht ohnehin zum nächsten.
  static const ModelChain grounded = ModelChain([
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
    'gemini-3.5-flash-lite',
    'gemini-3.6-flash',
    'gemini-3.5-flash',
    'gemini-3.1-flash-lite',
  ]);
}

/// Was wir über ein zugemachtes Modell wissen: bis wann es draußen ist und
/// wie oft es hintereinander dicht war. Zweimal 429 kurz nacheinander heißt
/// meist nicht „zu schnell", sondern „Tageskontingent leer" – dann wächst die
/// Sperre, bis das Modell faktisch bis morgen aus dem Rennen ist.
class _Cooldown {
  _Cooldown(this.until, this.strikes);
  DateTime until;
  int strikes;

  Map<String, dynamic> toJson() =>
      {'until': until.toIso8601String(), 'strikes': strikes};

  static _Cooldown? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final until = DateTime.tryParse(json['until'] as String? ?? '');
    if (until == null) return null;
    return _Cooldown(until, json['strikes'] as int? ?? 1);
  }
}

/// Transport zur Gemini-API: ein Client, zwei Aufrufarten (fertig oder
/// gestreamt). Kein SDK – das offizielle Dart-Paket ist deprecated, und wir
/// brauchen genau diese zwei Endpunkte.
class GeminiClient {
  GeminiClient({
    required ApiKeys keys,
    http.Client? client,
    SharedPreferences? prefs,
  })  : _keys = keys, // ignore: prefer_initializing_formals
        _client = client ?? http.Client(),
        _prefs = prefs { // ignore: prefer_initializing_formals
    _loadCooldowns();
  }

  final ApiKeys _keys;
  final http.Client _client;

  /// Wo die Sperren den Neustart überleben. Ohne das klopft jeder Kaltstart
  /// erst wieder bei allen Modellen an, deren Tageskontingent längst leer
  /// ist – jedes 429 ist eine volle Netzwerkrunde, bevor es weitergeht.
  final SharedPreferences? _prefs;
  static const String _cooldownKey = 'grasp_model_cooldowns_v1';

  static const String _host = 'generativelanguage.googleapis.com';

  /// Erste Sperre nach einem 429; verdoppelt sich je weiterem Fehlschlag.
  static const Duration _firstCooldown = Duration(seconds: 60);
  static const Duration _maxCooldown = Duration(hours: 6);

  /// Wartezeit vor dem zweiten Anlauf nach einem Verbindungsabbruch.
  static const Duration _retryDelay = Duration(seconds: 2);

  /// Länger wartet kein Aufruf auf eine Antwort bzw. das erste Byte. Ohne
  /// Deckel hängt ein toter Socket, bis das Betriebssystem aufgibt – und der
  /// Nutzer starrt minutenlang auf einen Spinner.
  static const Duration requestTimeout = Duration(seconds: 45);

  final Map<String, _Cooldown> _cooldowns = {};
  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'x-goog-api-key': _keys.gemini,
      };

  Uri _uri(String model, String method, {bool sse = false}) => Uri.https(
        _host,
        '/v1beta/models/$model:$method',
        sse ? {'alt': 'sse'} : null,
      );

  /// Die Modelle der Reihe, freie zuerst, danach die, deren Sperre am ehesten
  /// abläuft. Probiert wird notfalls trotzdem alles – eine Sperre ist eine
  /// Vermutung, kein Beweis.
  List<String> _ordered(ModelChain chain) {
    final now = DateTime.now();
    final models = [...chain.models];
    models.sort((a, b) {
      final ua = _cooldowns[a]?.until ?? now;
      final ub = _cooldowns[b]?.until ?? now;
      if (!ua.isAfter(now) && !ub.isAfter(now)) {
        return chain.models.indexOf(a).compareTo(chain.models.indexOf(b));
      }
      return ua.compareTo(ub);
    });
    return models;
  }

  bool _isBusy(int status) => status == 429 || status == 503;

  /// Das Modell gibt es für diesen Schlüssel nicht (mehr) – Google schaltet
  /// ältere Modelle für neue Nutzer ab. Kein Grund aufzugeben: nächstes.
  bool _isGone(int status) => status == 404;

  /// Für eine Woche aus dem Rennen; die Sperre wird gespeichert, damit nicht
  /// jeder Start wieder dort anklopft.
  void _sawGone(String model) {
    _cooldowns[model] =
        _Cooldown(DateTime.now().add(const Duration(days: 7)), 99);
    _saveCooldowns();
  }

  void _sawSuccess(String model) {
    if (_cooldowns.remove(model) != null) _saveCooldowns();
  }

  void _loadCooldowns() {
    final raw = _prefs?.getString(_cooldownKey);
    if (raw == null) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final now = DateTime.now();
      map.forEach((model, value) {
        final c = _Cooldown.fromJson(value);
        // Abgelaufene Sperren braucht niemand mehr.
        if (c != null && c.until.isAfter(now)) _cooldowns[model] = c;
      });
    } on Object {
      // Kaputter Eintrag: dann eben ohne Gedächtnis starten.
    }
  }

  void _saveCooldowns() {
    final prefs = _prefs;
    if (prefs == null) return;
    unawaited(
      prefs.setString(
        _cooldownKey,
        jsonEncode(_cooldowns.map((m, c) => MapEntry(m, c.toJson()))),
      ),
    );
  }

  void _sawBusy(String model, http.BaseResponse response) {
    final previous = _cooldowns[model];
    final strikes = (previous?.strikes ?? 0) + 1;
    var wait = _firstCooldown * (1 << (strikes - 1));
    if (wait > _maxCooldown) wait = _maxCooldown;

    // Wenn der Server selbst sagt, wann wieder, glauben wir ihm.
    final retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
    if (retryAfter != null && Duration(seconds: retryAfter) > wait) {
      wait = Duration(seconds: retryAfter);
    }
    _cooldowns[model] = _Cooldown(DateTime.now().add(wait), strikes);
    _saveCooldowns();
  }

  /// Kein Modell der Reihe hat geantwortet. Waren alle abgeschaltet, ist
  /// das die ehrlichere Meldung als „Kontingent aufgebraucht“.
  GeminiException _exhausted(ModelChain chain, String? goneMessage) {
    final now = DateTime.now();
    final allGone = chain.models.every(
      (m) => (_cooldowns[m]?.strikes ?? 0) >= 99 &&
          _cooldowns[m]!.until.isAfter(now),
    );
    if (allGone && goneMessage != null) return GeminiException(goneMessage);
    return _allBusy(chain);
  }

  GeminiException _allBusy(ModelChain chain) {
    final now = DateTime.now();
    final free = chain.models
        .map((m) => _cooldowns[m]?.until ?? now)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final minutes = free.difference(now).inMinutes;
    if (minutes <= 1) {
      return GeminiException(
        'Das Kontingent ist gerade aufgebraucht. Gleich nochmal.',
      );
    }
    if (minutes < 90) {
      return GeminiException(
        'Das Kontingent ist gerade aufgebraucht – '
        'in etwa $minutes Minuten geht es weiter.',
      );
    }
    return GeminiException(
      'Das Tageskontingent ist aufgebraucht. '
      'Morgen geht es weiter.',
    );
  }

  /// Ein abgerissener Socket ist kein Fehler des Modells. Meist steckt
  /// Android dahinter: sobald die App in den Hintergrund geht, wandert der
  /// Prozess in den cached-Bucket, wird eingefroren – und die offene
  /// TLS-Verbindung stirbt mit. `package:http` verpackt das (samt
  /// `SocketException`) in eine `ClientException`.
  static bool _isConnectionLoss(Object e) =>
      e is http.ClientException || e is TimeoutException;

  static GeminiException _connectionLost() => GeminiException(
        'Die Verbindung ist abgerissen – im Hintergrund hält Android die App '
        'an. Nochmal?',
        retryable: true,
      );

  /// Führt [send] aus und klopft nach einem Verbindungsabbruch genau einmal
  /// erneut an. Alles andere geht unverändert nach oben.
  Future<T> _connected<T>(Future<T> Function() send) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await send();
      } on Object catch (e) {
        if (!_isConnectionLoss(e)) rethrow;
        if (attempt > 0) throw _connectionLost();
        await Future<void>.delayed(_retryDelay);
      }
    }
  }

  void requireKey() {
    if (!_keys.hasGemini) {
      throw GeminiException(
        'Kein Gemini-Schlüssel hinterlegt. Trag ihn unter '
        'Schlüssel ein.',
      );
    }
  }

  /// Ein Aufruf, eine fertige Antwort. Rutscht bei 429/503 auf das nächste
  /// Modell der Reihe.
  Future<Map<String, dynamic>> post(
    Map<String, dynamic> body, {
    ModelChain chain = ModelChain.quality,
  }) async {
    requireKey();
    String? goneMessage;
    for (final model in _ordered(chain)) {
      final watch = Stopwatch()..start();
      final res = await _connected(
        () => _client
            .post(
              _uri(model, 'generateContent'),
              headers: _headers,
              body: jsonEncode(body),
            )
            .timeout(requestTimeout),
      );
      Timing.log('gemini $model', watch.elapsed,
          detail: 'Status ${res.statusCode}');
      if (res.statusCode == 200) {
        _sawSuccess(model);
        return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      }
      if (_isGone(res.statusCode)) {
        goneMessage = errorMessage(res.statusCode, res.body);
        _sawGone(model);
        continue;
      }
      if (!_isBusy(res.statusCode)) {
        throw GeminiException(errorMessage(res.statusCode, res.body));
      }
      _sawBusy(model, res);
    }
    throw _exhausted(chain, goneMessage);
  }

  /// Wie [post], aber die Antwort ist als JSON-Schema erzwungen und wird
  /// gleich geparst.
  Future<Map<String, dynamic>> postStructured({
    required String systemInstruction,
    required String prompt,
    required Map<String, dynamic> schema,
    double temperature = 0.4,
    ModelChain chain = ModelChain.quick,
    int? thinkingBudget,
  }) async {
    final response = await post({
      'system_instruction': {
        'parts': [
          {'text': systemInstruction},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': prompt},
          ],
        },
      ],
      'generationConfig': {
        'temperature': temperature,
        'responseMimeType': 'application/json',
        'responseSchema': schema,
        if (thinkingBudget != null)
          'thinkingConfig': {'thinkingBudget': thinkingBudget},
      },
    }, chain: chain);

    final text = textOf(response);
    if (text == null) throw GeminiException('Die Antwort kam leer zurück.');
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } on FormatException {
      throw GeminiException('Unerwartetes Antwortformat.');
    }
  }

  /// Gestreamte Antwort – liefert die decodierten SSE-Chunks. Das Modell
  /// wechselt nur, solange noch nichts geflossen ist; mitten im Text
  /// umzuschalten würde die Antwort zerreißen.
  Stream<Map<String, dynamic>> stream(
    Map<String, dynamic> body, {
    ModelChain chain = ModelChain.quality,
  }) async* {
    requireKey();
    http.StreamedResponse? open;
    String? goneMessage;
    for (final model in _ordered(chain)) {
      // Der Request wird im Closure gebaut: ein abgeschickter ist
      // finalisiert und lässt sich kein zweites Mal senden.
      final watch = Stopwatch()..start();
      final res = await _connected(
        () => _client
            .send(
              http.Request(
                'POST',
                _uri(model, 'streamGenerateContent', sse: true),
              )
                ..headers.addAll(_headers)
                ..body = jsonEncode(body),
            )
            .timeout(requestTimeout),
      );
      // Bei einem Stream ist das die Zeit bis zu den Headern, nicht bis zum
      // ersten Wort – das misst der Aufrufer.
      Timing.log('gemini-stream $model', watch.elapsed,
          detail: 'Status ${res.statusCode}');
      if (res.statusCode == 200) {
        _sawSuccess(model);
        open = res;
        break;
      }
      final err = await res.stream.bytesToString();
      if (_isGone(res.statusCode)) {
        goneMessage = errorMessage(res.statusCode, err);
        _sawGone(model);
        continue;
      }
      if (!_isBusy(res.statusCode)) {
        throw GeminiException(errorMessage(res.statusCode, err));
      }
      _sawBusy(model, res);
    }
    if (open == null) throw _exhausted(chain, goneMessage);

    // Reißt die Verbindung mitten im Text, wird nicht neu angefragt: das
    // Modell finge von vorne an und der Empfänger hätte den Anfang doppelt.
    // Was bis dahin kam, ist schon geflossen – der Aufrufer entscheidet, was
    // er damit macht.
    try {
      await for (final line in open.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;
        yield jsonDecode(payload) as Map<String, dynamic>;
      }
    } on Object catch (e) {
      if (_isConnectionLoss(e)) throw _connectionLost();
      rethrow;
    }
  }

  /// Der Text aus einer (Teil-)Antwort, oder null wenn nichts drin ist.
  static String? textOf(Map<String, dynamic> response) {
    final candidates = response['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return null;
    final content = (candidates.first as Map<String, dynamic>)['content'];
    if (content is! Map<String, dynamic>) return null;
    final parts = content['parts'] as List<dynamic>?;
    if (parts == null) return null;
    final text = parts
        .map((p) => (p as Map<String, dynamic>)['text'] as String? ?? '')
        .join();
    return text.isEmpty ? null : text;
  }

  static String errorMessage(int status, String body) {
    try {
      final error = (jsonDecode(body) as Map<String, dynamic>)['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        return 'Gemini ($status): ${error['message']}';
      }
    } on FormatException {
      // Fällt auf die generische Meldung zurück.
    }
    return 'Gemini antwortete mit Status $status.';
  }

  void close() => _client.close();
}
