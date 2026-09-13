import '../models/attempt.dart';
import '../models/corpus_section.dart';
import '../models/source_ref.dart';
import 'gemini_client.dart';
import 'gemini_service.dart' show formatHistory;
import 'prompts.dart';

/// Wie groß ein vorgeschlagenes Thema geschnitten ist.
enum SuggestionScope {
  /// Ein Zusammenhang, den man in ein paar Minuten erklärt.
  specific,

  /// Eine Absicht, an der man Wochen hängt – das Briefing wird ein Überblick,
  /// die Zoom-Angebote führen von dort in die Tiefe.
  broad;

  String get label => this == broad ? 'Groß' : 'Konkret';
}

/// Ein vorgeschlagenes Thema – noch ohne Material.
class TopicSuggestion {
  const TopicSuggestion({
    required this.title,
    required this.teaser,
    this.direction,
  });

  final String title;
  final String teaser;

  /// Nur bei Zoom-Angeboten gesetzt: rein in einen Teilaspekt oder raus in
  /// den Kontext.
  final ZoomDirection? direction;

  Map<String, dynamic> toJson() => {'title': title, 'teaser': teaser};

  factory TopicSuggestion.fromJson(Map<String, dynamic> json) =>
      TopicSuggestion(
        title: json['title'] as String? ?? '',
        teaser: json['teaser'] as String? ?? '',
      );
}

/// Zwischenstand eines einlaufenden Textes. Der Titel steht in der ersten
/// Zeile und ist deshalb sofort da, der Rest wächst.
class BriefingUpdate {
  const BriefingUpdate({
    required this.title,
    required this.text,
    required this.sources,
  });

  final String title;
  final String text;
  final List<SourceRef> sources;
}

/// Der Marker, mit dem das Briefing seinen eigenen Titel mitliefert – spart
/// einen zweiten Aufruf.
const String titleMarker = '[[TITEL]]';

/// Findet Themen und schreibt den Stoff dazu – damit man nicht erst selbst
/// Material suchen muss, bevor man lernen kann.
class DiscoveryService {
  DiscoveryService({required GeminiClient client})
      // ignore: prefer_initializing_formals
      : _client = client;

  final GeminiClient _client;

  /// Konkrete Themen zu einer Kategorie.
  Future<List<TopicSuggestion>> suggestTopics({
    required String category,
    SuggestionScope scope = SuggestionScope.specific,
    List<String> exclude = const [],
  }) async {
    final parsed = await _client.postStructured(
      systemInstruction: Prompts.suggestionsSystem(
        broad: scope == SuggestionScope.broad,
      ),
      prompt: Prompts.suggestionsUser(category: category, exclude: exclude),
      schema: _suggestionsSchema,
      // Spürbar Streuung, sonst kommt bei jedem Aufruf dasselbe.
      temperature: 1.0,
    );
    return _parseSuggestions(parsed);
  }

  /// Drei Angebote, wohin der Thread wachsen könnte – rein in einen
  /// Teilaspekt oder raus in den Kontext. Angebot, nie Aufgabe: annehmen
  /// lässt den Corpus wachsen, ignorieren kostet nichts.
  Future<List<TopicSuggestion>> suggestZoomOffers({
    required String title,
    required String corpus,
    required List<Attempt> history,
  }) async {
    final parsed = await _client.postStructured(
      systemInstruction: Prompts.zoomOffersSystem,
      prompt: Prompts.zoomOffersUser(
        title: title,
        corpus: corpus,
        history: formatHistory(history),
      ),
      schema: _zoomOffersSchema,
      temperature: 0.9,
    );
    return _parseSuggestions(parsed, withDirection: true);
  }

  /// Schreibt den Startkorpus zu dem, was der Nutzer eingeworfen hat – mit
  /// Google-Search-Grounding, damit der Stoff belegt ist und nicht erfunden.
  /// Wie groß geschnitten wird, entscheidet der Prompt an der Eingabe.
  Stream<BriefingUpdate> writeBriefing(String input) => _writeGrounded(
        systemInstruction: Prompts.briefingSystem,
        prompt: Prompts.briefingUser(input),
        fallbackTitle: input,
        expectTitle: true,
      );

  /// Ein angenommenes Zoom-Angebot ausschreiben. Kommt als weitere Sektion an
  /// denselben Corpus – das Thema wird tiefer, die Bibliothek nicht breiter.
  Stream<BriefingUpdate> writeSection({
    required String threadTitle,
    required String corpus,
    required String offer,
    required ZoomDirection direction,
  }) =>
      _writeGrounded(
        systemInstruction: Prompts.sectionSystem,
        prompt: Prompts.sectionUser(
          threadTitle: threadTitle,
          corpus: corpus,
          offer: offer,
          outward: direction == ZoomDirection.outward,
        ),
        fallbackTitle: offer,
        expectTitle: false,
      );

  /// Ein kurzer Name für einen eingefügten Text – niemand soll einen Titel
  /// tippen müssen, bevor er anfangen darf.
  Future<String> titleFor(String corpus) async {
    final trimmed = corpus.length > 4000 ? corpus.substring(0, 4000) : corpus;
    try {
      final parsed = await _client.postStructured(
        systemInstruction: Prompts.titleSystem,
        prompt: Prompts.titleUser(trimmed),
        schema: _titleSchema,
      );
      final title = (parsed['title'] as String? ?? '').trim();
      if (title.isNotEmpty) return title;
    } on GeminiException {
      // Ein fehlender Titel ist kein Grund, den Text nicht anzulegen.
    }
    return 'Ohne Titel';
  }

  /// Gegroundetes Schreiben, gestreamt – damit der Text einläuft statt nach
  /// zehn Sekunden aufzuploppen.
  Stream<BriefingUpdate> _writeGrounded({
    required String systemInstruction,
    required String prompt,
    required String fallbackTitle,
    required bool expectTitle,
  }) async* {
    final buffer = StringBuffer();
    final sources = <String, SourceRef>{};

    final body = {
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
      'tools': [
        {'google_search': <String, dynamic>{}},
      ],
      'generationConfig': {'temperature': 0.8},
    };

    await for (final chunk in _client.stream(
      body,
      chain: ModelChain.grounded,
    )) {
      _collectSources(chunk, sources);
      final text = GeminiClient.textOf(chunk);
      if (text != null && text.isNotEmpty) buffer.write(text);
      final split = expectTitle
          ? splitTitle(buffer.toString(), fallback: fallbackTitle)
          : (fallbackTitle, buffer.toString());
      yield BriefingUpdate(
        title: split.$1,
        text: split.$2,
        sources: sources.values.toList(),
      );
    }

    if (buffer.isEmpty) {
      throw GeminiException(
        'Dazu kam kein Text zurück. Versuch es nochmal oder anders.',
      );
    }
  }

  /// Die Belege stehen in `groundingMetadata`, meist erst im letzten Chunk.
  void _collectSources(
    Map<String, dynamic> chunk,
    Map<String, SourceRef> into,
  ) {
    final candidates = chunk['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return;
    final metadata =
        (candidates.first as Map<String, dynamic>)['groundingMetadata'];
    if (metadata is! Map<String, dynamic>) return;

    for (final entry in metadata['groundingChunks'] as List<dynamic>? ?? []) {
      final web = (entry as Map<String, dynamic>)['web'];
      if (web is! Map<String, dynamic>) continue;
      final uri = web['uri'] as String? ?? '';
      if (uri.isEmpty) continue;
      into[uri] ??= SourceRef(title: web['title'] as String? ?? uri, uri: uri);
    }
  }

  List<TopicSuggestion> _parseSuggestions(
    Map<String, dynamic> parsed, {
    bool withDirection = false,
  }) {
    final suggestions = (parsed['suggestions'] as List<dynamic>? ?? [])
        .map((e) => e as Map<String, dynamic>)
        .map(
          (s) => TopicSuggestion(
            title: (s['title'] as String? ?? '').trim(),
            teaser: (s['teaser'] as String? ?? '').trim(),
            direction: withDirection
                ? ZoomDirection.fromName(s['direction'] as String?) ??
                    ZoomDirection.inward
                : null,
          ),
        )
        .where((s) => s.title.isNotEmpty)
        .toList();

    if (suggestions.isEmpty) {
      throw GeminiException('Es kamen keine Vorschläge zurück. Nochmal?');
    }
    return suggestions;
  }

  static const Map<String, dynamic> _suggestionsSchema = {
    'type': 'OBJECT',
    'properties': {
      'suggestions': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'title': {'type': 'STRING'},
            'teaser': {'type': 'STRING'},
          },
          'required': ['title', 'teaser'],
        },
      },
    },
    'required': ['suggestions'],
  };

  static const Map<String, dynamic> _zoomOffersSchema = {
    'type': 'OBJECT',
    'properties': {
      'suggestions': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'title': {'type': 'STRING'},
            'teaser': {'type': 'STRING'},
            'direction': {
              'type': 'STRING',
              'enum': ['inward', 'outward'],
            },
          },
          'required': ['title', 'teaser', 'direction'],
        },
      },
    },
    'required': ['suggestions'],
  };

  static const Map<String, dynamic> _titleSchema = {
    'type': 'OBJECT',
    'properties': {
      'title': {'type': 'STRING'},
    },
    'required': ['title'],
  };
}

/// Wie das Modell den Marker tatsächlich schreibt – nicht immer buchstabengetreu:
/// `[[Titel]]`, `[TITEL]`, fett gesetzt. Alles davon zählt.
final RegExp _titleMarkerPattern = RegExp(
  r'\*{0,2}\[{1,2}\s*titel\s*\]{1,2}\*{0,2}:?',
  caseSensitive: false,
);

/// Trennt die Titelzeile vom Text. Beim Streaming ist der Titel meist im
/// ersten Chunk da; solange nicht, trägt der Rückfallwert.
(String, String) splitTitle(String raw, {required String fallback}) {
  final match = _titleMarkerPattern.firstMatch(raw);
  if (match == null) {
    // Noch kein Marker: entweder er läuft gerade erst ein – dann ist der
    // Anfang ein Stück des Markers –, oder das Modell hat ihn vergessen, dann
    // ist alles Text. Nur ein angefangener Marker wird zurückgehalten; sonst
    // würde ein ganzes Briefing verschluckt, bloß weil es mit „[" anfängt.
    final head = raw.trimLeft();
    final partial = head.length < titleMarker.length &&
        titleMarker.toLowerCase().startsWith(head.toLowerCase());
    return (fallback, partial ? '' : raw);
  }
  final after = raw.substring(match.end);
  final newline = after.indexOf('\n');
  if (newline < 0) return (_cleanTitle(after, fallback), '');
  return (
    _cleanTitle(after.substring(0, newline), fallback),
    after.substring(newline + 1).trimLeft(),
  );
}

String _cleanTitle(String raw, String fallback) {
  final title =
      raw.trim().replaceAll(RegExp(r'^[\s"„»*]+|[\s"“«.*]+$'), '').trim();
  return title.isEmpty ? fallback : title;
}
