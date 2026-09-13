import 'question.dart';
import 'rating.dart';
import 'sr_state.dart';

/// Eine Vertiefung zur Rückmeldung: was der Nutzer nachgefragt hat und was
/// die App dazu geschrieben hat.
class Elaboration {
  const Elaboration({required this.label, required this.text});

  final String label;
  final String text;

  Elaboration copyWith({String? text}) =>
      Elaboration(label: label, text: text ?? this.text);

  Map<String, dynamic> toJson() => {'label': label, 'text': text};

  factory Elaboration.fromJson(Map<String, dynamic> json) => Elaboration(
        label: json['label'] as String? ?? '',
        text: json['text'] as String? ?? '',
      );
}

/// Der eine angefangene Zug eines Threads – alles, was der Nutzer verliert,
/// wenn die Session mittendrin zugeht: die gestellte Frage, seine Erklärung,
/// die Rückmeldung, die Vertiefungen, der Stand der Session. Wer zurückkommt,
/// steht genau da, wo er aufgehört hat, und es wird nichts neu generiert.
///
/// Das ist kein Fragen-Pool: hier liegt genau eine Frage (plus die eine
/// vorausgeladene [next]), und mit der Einschätzung ist sie verbraucht.
class PendingTurn {
  const PendingTurn({
    required this.question,
    required this.srAtStart,
    required this.startedAt,
    this.next,
    this.transcript = '',
    this.confirmed = '',
    this.gap = '',
    this.offers = const [],
    this.extras = const [],
    this.revealed = false,
    this.ratings = const [],
    this.answered = 0,
    this.offeredEnd = false,
  });

  final Question question;

  /// Die nächste Frage, während der Rückmeldung vorausgeladen.
  final Question? next;

  final String transcript;
  final String confirmed;
  final String gap;

  /// Die Vertiefungs-Vorschläge aus der Rückmeldung.
  final List<String> offers;

  /// Was der Nutzer nachgefragt hat, samt Antwort.
  final List<Elaboration> extras;

  final bool revealed;

  /// Stand der Session, zu der dieser Zug gehört.
  final List<Rating> ratings;
  final int answered;
  final bool offeredEnd;
  final SrState srAtStart;
  final DateTime startedAt;

  /// Die Rückmeldung ist da (oder der Fluchtweg genommen) – es fehlt nur
  /// noch die Einschätzung.
  bool get awaitsRating => revealed || gap.isNotEmpty;

  /// Erklärt, aber die Rückmeldung kam nicht mehr an.
  bool get awaitsFeedback => !revealed && transcript.isNotEmpty && gap.isEmpty;

  Map<String, dynamic> toJson() => {
        'question': question.toJson(),
        if (next != null) 'next': next!.toJson(),
        'transcript': transcript,
        'confirmed': confirmed,
        'gap': gap,
        'offers': offers,
        'extras': extras.map((e) => e.toJson()).toList(),
        'revealed': revealed,
        'ratings': ratings.map((r) => r.name).toList(),
        'answered': answered,
        'offeredEnd': offeredEnd,
        'srAtStart': srAtStart.toJson(),
        'startedAt': startedAt.toIso8601String(),
      };

  factory PendingTurn.fromJson(Map<String, dynamic> json) => PendingTurn(
        question: Question.fromJson(json['question'] as Map<String, dynamic>),
        next: json['next'] == null
            ? null
            : Question.fromJson(json['next'] as Map<String, dynamic>),
        transcript: json['transcript'] as String? ?? '',
        confirmed: json['confirmed'] as String? ?? '',
        gap: json['gap'] as String? ?? '',
        offers: (json['offers'] as List<dynamic>? ?? [])
            .map((o) => o as String)
            .toList(),
        extras: (json['extras'] as List<dynamic>? ?? [])
            .map((e) => Elaboration.fromJson(e as Map<String, dynamic>))
            .toList(),
        revealed: json['revealed'] as bool? ?? false,
        ratings: (json['ratings'] as List<dynamic>? ?? [])
            .map((r) => Rating.fromName(r as String))
            .toList(),
        answered: json['answered'] as int? ?? 0,
        offeredEnd: json['offeredEnd'] as bool? ?? false,
        srAtStart: SrState.fromJson(json['srAtStart'] as Map<String, dynamic>),
        startedAt: DateTime.parse(json['startedAt'] as String),
      );
}
