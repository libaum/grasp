import 'dart:async';

import '../models/attempt.dart';
import '../models/corpus_section.dart';
import '../models/question.dart';
import 'book_focus.dart';
import 'gemini_client.dart';
import 'prompts.dart';
import 'timing.dart';

export 'gemini_client.dart' show GeminiException;

/// Rückmeldung zu einer Erklärung. Wächst während des Streamings.
class Feedback {
  const Feedback({this.confirmed = '', this.gap = '', this.offers = const []});
  final String confirmed;
  final String gap;

  /// Zwei bis drei Vertiefungen, an die man mit einem Tipp nachfragen kann.
  /// Kommen als letzter Teil des Streams – kein zweiter Aufruf nötig.
  final List<String> offers;

  bool get isEmpty => confirmed.isEmpty && gap.isEmpty;
}

/// Zwei Situationen, zwei Tonlagen.
enum FeedbackMode {
  /// Der Nutzer kennt das Material – bestätigen und einen Faden ergänzen.
  reconstruct,

  /// Der Nutzer hat geraten – erst den Versuch spiegeln, dann auflösen.
  guess,
}

/// Was die Fragengenerierung von einem Buch braucht: den Titel und die
/// Kapitel, die schon gelesen sind.
class BookContext {
  const BookContext({required this.title, required this.readable});
  final String title;
  final List<CorpusSection> readable;
}

/// Fragen stellen und auf Erklärungen antworten.
class GeminiService {
  GeminiService({required GeminiClient client})
      // ignore: prefer_initializing_formals
      : _client = client;

  final GeminiClient _client;

  /// Sehr lange Corpora werden gekappt – ein Artikel passt locker darunter.
  static const int maxCorpusChars = 60000;

  /// Fürs Nachfragen reicht weniger: die Rückmeldung steht schon, das
  /// Material ist nur noch Rückhalt.
  static const int maxElaborateChars = 20000;

  /// Die nächste Frage – frisch aus Corpus und Erklär-Historie, nicht aus
  /// einem gespeicherten Pool. Das ist die Stelle, an der sich entscheidet,
  /// ob der Loop beim dritten Mal noch interessant ist; deshalb das stärkere
  /// Modell.
  ///
  /// [pending] ist die Frage, die gerade noch erklärt wird – gesetzt, wenn
  /// die nächste schon während der Rückmeldung vorausgeladen wird. Sie geht
  /// als „noch offen" in die Historie, damit der Fokus trotzdem weiterwandert.
  Future<Question> nextQuestion({
    required String corpus,
    required List<Attempt> history,
    bool blind = false,
    Question? pending,
    BookContext? book,
  }) async {
    if (book != null) {
      return _nextBookQuestion(book, history: history, pending: pending);
    }
    final trimmed = corpus.length > maxCorpusChars
        ? corpus.substring(0, maxCorpusChars)
        : corpus;

    final parsed = await Timing.measure(
      'nextQuestion${pending == null ? '' : ' (vorausgeladen)'}',
      () => _client.postStructured(
        systemInstruction: Prompts.nextQuestionSystem,
        prompt: Prompts.nextQuestionUser(
          corpus: trimmed,
          history: formatHistory(history, pending: pending),
          blind: blind,
        ),
        schema: _questionSchema,
        chain: ModelChain.quality,
        // Etwas Streuung, damit zwei Sessions am selben Stand nicht dieselbe
        // Frage produzieren.
        temperature: 0.9,
        // Gedeckelt statt dynamisch: eine Frage braucht etwas Überlegung, aber
        // nicht die Sekunden, die das Modell sich sonst gern nimmt.
        thinkingBudget: 512,
      ),
      detail: (_) => 'Corpus ${trimmed.length} Zeichen'
          '${corpus.length > trimmed.length ? ' (gekappt von ${corpus.length})' : ''}',
    );

    return _toQuestion(parsed);
  }

  /// Ein Buch: genau ein Kapitel im Prompt, gewählt von [pickFocusSection].
  Future<Question> _nextBookQuestion(
    BookContext book, {
    required List<Attempt> history,
    Question? pending,
  }) async {
    final focus = pickFocusSection(
      book.readable,
      history,
      pendingSectionId: pending?.sectionId ?? '',
    );
    final chapter = focus.text.length > maxCorpusChars
        ? focus.text.substring(0, maxCorpusChars)
        : focus.text;

    final parsed = await Timing.measure(
      'nextQuestion Buch${pending == null ? '' : ' (vorausgeladen)'}',
      () => _client.postStructured(
        systemInstruction: Prompts.nextQuestionSystem,
        prompt: Prompts.nextQuestionBookUser(
          bookTitle: book.title,
          outline: formatOutline(book.readable, history, focus),
          chapterTitle: focus.title,
          chapter: chapter,
          history: formatHistory(history, pending: pending),
        ),
        schema: _questionSchema,
        chain: ModelChain.quality,
        temperature: 0.9,
        thinkingBudget: 512,
      ),
      detail: (_) => 'Kapitel ${chapter.length} Zeichen',
    );
    return _toQuestion(parsed, sectionId: focus.id);
  }

  Question _toQuestion(Map<String, dynamic> parsed, {String sectionId = ''}) {
    final text = (parsed['question'] as String? ?? '').trim();
    final keyPoints = (parsed['keyPoints'] as List<dynamic>? ?? [])
        .map((k) => (k as String).trim())
        .where((k) => k.isNotEmpty)
        .toList();

    if (text.isEmpty || keyPoints.isEmpty) {
      throw GeminiException(
        'Aus diesem Text ließ sich keine Frage ziehen. Er ist vielleicht zu '
        'kurz oder zu sehr Stichwortliste.',
      );
    }

    return Question(
      text: text,
      keyPoints: keyPoints,
      anchor: (parsed['anchor'] as String? ?? '').trim(),
      contested: parsed['contested'] as bool? ?? false,
      focus: (parsed['focus'] as String? ?? '').trim(),
      sectionId: sectionId,
    );
  }

  /// Rückmeldung zu einer Erklärung – gestreamt, damit sie einläuft wie eine
  /// Antwort im Gespräch statt nach zehn Sekunden Stille aufzuploppen.
  Stream<Feedback> feedback({
    required String question,
    required List<String> keyPoints,
    required bool contested,
    required String transcript,
    FeedbackMode mode = FeedbackMode.reconstruct,
  }) async* {
    final body = {
      'system_instruction': {
        'parts': [
          {
            'text': mode == FeedbackMode.guess
                ? Prompts.guessFeedbackSystem
                : Prompts.feedbackSystem,
          },
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'text': Prompts.feedbackUser(
                question: question,
                keyPoints: keyPoints,
                contested: contested,
                transcript: transcript,
              ),
            },
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.7,
        // Ohne Denkpause: die Regeln sind klar, und jede Sekunde Stille vor
        // dem ersten Wort fühlt sich nach zehn an.
        'thinkingConfig': {'thinkingBudget': 0},
      },
    };

    final buffer = StringBuffer();
    final watch = Stopwatch()..start();
    await for (final chunk in _client.stream(body)) {
      final text = GeminiClient.textOf(chunk);
      if (text == null || text.isEmpty) continue;
      if (buffer.isEmpty) Timing.log('feedback erstes Wort', watch.elapsed);
      buffer.write(text);
      yield parseFeedback(buffer.toString());
    }
    Timing.log('feedback komplett', watch.elapsed,
        detail: '${buffer.length} Zeichen');

    if (buffer.isEmpty) {
      throw GeminiException('Die Rückmeldung kam leer zurück.');
    }
  }

  /// Nachfragen zur Rückmeldung – gestreamt, der Text wächst mit jedem Chunk.
  /// [ask] ist ein Vertiefungs-Vorschlag oder das, was der Nutzer selbst
  /// getippt hat.
  Stream<String> elaborate({
    required String question,
    required String transcript,
    required Feedback feedback,
    required String corpus,
    required String ask,
  }) async* {
    final trimmed = corpus.length > maxElaborateChars
        ? corpus.substring(0, maxElaborateChars)
        : corpus;
    final body = {
      'system_instruction': {
        'parts': [
          {'text': Prompts.elaborateSystem},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'text': Prompts.elaborateUser(
                question: question,
                transcript: transcript,
                confirmed: feedback.confirmed,
                gap: feedback.gap,
                corpus: trimmed,
                ask: ask,
              ),
            },
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.7,
        'thinkingConfig': {'thinkingBudget': 0},
      },
    };

    final buffer = StringBuffer();
    await for (final chunk in _client.stream(body)) {
      final text = GeminiClient.textOf(chunk);
      if (text == null || text.isEmpty) continue;
      buffer.write(text);
      yield buffer.toString();
    }

    if (buffer.isEmpty) {
      throw GeminiException('Dazu kam nichts zurück.');
    }
  }

  static const Map<String, dynamic> _questionSchema = {
    'type': 'OBJECT',
    'properties': {
      'question': {'type': 'STRING'},
      'keyPoints': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'anchor': {'type': 'STRING'},
      'contested': {'type': 'BOOLEAN'},
      'focus': {'type': 'STRING'},
    },
    'required': ['question', 'keyPoints', 'anchor', 'contested', 'focus'],
  };
}

/// Wie viele Versuche höchstens in den Prompt wandern. Was länger her ist,
/// steuert die nächste Frage ohnehin nicht mehr.
const int historyDepth = 12;

/// Die Erklär-Historie als kompakte Liste für den Prompt.
///
/// Absichtlich ohne Transkripte: die sind lang, verrauscht und sagen weniger
/// darüber, wo der Fokus hin soll, als Fokus-Label und Selbsteinschätzung.
///
/// [pending] ist die Frage, die gerade erklärt wird und noch keine
/// Einschätzung hat – so weiß die vorausgeladene nächste Frage, welchen
/// Strang sie nicht gleich nochmal anfassen soll.
String formatHistory(List<Attempt> history, {Question? pending}) {
  if (history.isEmpty && pending == null) return Prompts.noHistory;

  final recent = history.length > historyDepth
      ? history.sublist(history.length - historyDepth)
      : history;

  final lines = recent.map((a) {
    final parts = <String>[
      if (a.focus.isNotEmpty) 'Strang: ${a.focus}',
      'Frage: ${a.question}',
      'Einschätzung: ${a.rating.label}',
      if (a.usedEscapeHatch)
        'Er hat nicht erklärt, sondern sich den Faden zeigen lassen.',
      if (!a.usedEscapeHatch && a.gap.isNotEmpty)
        'Ergänzt wurde: ${_shorten(a.gap)}',
    ];
    return '- ${parts.join(' | ')}';
  }).toList();

  if (pending != null) {
    lines.add(
      '- ${[
        if (pending.focus.isNotEmpty) 'Strang: ${pending.focus}',
        'Frage: ${pending.text}',
        'Einschätzung: noch offen – wird gerade erklärt'
      ].join(' | ')}',
    );
  }
  return lines.join('\n');
}

String _shorten(String text, {int max = 220}) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length <= max ? flat : '${flat.substring(0, max)}…';
}

const String confirmedMarker = '[[CONFIRMED]]';
const String gapMarker = '[[GAP]]';
const String moreMarker = '[[MEHR]]';

/// Zerlegt den (auch nur teilweise angekommenen) Antworttext in die drei
/// Abschnitte. Toleriert fehlende Marker, damit beim Streaming nichts flackert.
Feedback parseFeedback(String raw) {
  var text = raw;
  final start = text.indexOf(confirmedMarker);
  if (start >= 0) text = text.substring(start + confirmedMarker.length);

  var offers = const <String>[];
  final moreAt = text.indexOf(moreMarker);
  if (moreAt >= 0) {
    offers = text
        .substring(moreAt + moreMarker.length)
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^[\-–•*\d.)\s]+'), '').trim())
        .where((l) => l.isNotEmpty)
        .take(3)
        .toList();
    text = text.substring(0, moreAt);
  }

  final gapAt = text.indexOf(gapMarker);
  if (gapAt < 0) {
    return Feedback(
      confirmed: _stripPartialMarker(text),
      gap: '',
      offers: offers,
    );
  }
  return Feedback(
    confirmed: text.substring(0, gapAt).trim(),
    gap: _stripPartialMarker(text.substring(gapAt + gapMarker.length)),
    offers: offers,
  );
}

/// Ein Marker, der erst zur Hälfte angekommen ist („[[ME"), soll nicht kurz
/// als Text aufblitzen – er wird abgeschnitten, bis er ganz da ist.
String _stripPartialMarker(String text) {
  final trimmed = text.trimRight();
  final open = trimmed.lastIndexOf('[[');
  if (open >= 0) {
    final tail = trimmed.substring(open);
    if (!tail.contains(']]') &&
        (moreMarker.startsWith(tail) || gapMarker.startsWith(tail))) {
      return trimmed.substring(0, open).trim();
    }
  }
  return trimmed.trim();
}
