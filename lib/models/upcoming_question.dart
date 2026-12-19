import 'question.dart';

/// Die erste Frage der nächsten Session, schon am Ende der letzten geholt.
///
/// Kein Pool: es ist genau eine Frage, gezogen aus genau dem Stand, den der
/// Thread beim Holen hatte. Ist seitdem etwas dazugekommen – ein Versuch,
/// eine Sektion –, passt sie nicht mehr und wird verworfen ([fits]).
class UpcomingQuestion {
  const UpcomingQuestion({
    required this.question,
    required this.historyLength,
    required this.sectionCount,
    this.blind = false,
  });

  final Question question;

  /// So lang war die Erklär-Historie, als die Frage gezogen wurde.
  final int historyLength;

  /// So viele Sektionen hatte der Corpus.
  final int sectionCount;

  /// Für den Rate-Modus gezogen (mit Anker, ohne gelesenen Stoff). Passt nur,
  /// wenn die Session auch rät.
  final bool blind;

  bool fits({required int historyLength, required int sectionCount}) =>
      historyLength == this.historyLength && sectionCount == this.sectionCount;

  Map<String, dynamic> toJson() => {
    'question': question.toJson(),
    'historyLength': historyLength,
    'sectionCount': sectionCount,
    if (blind) 'blind': true,
  };

  static UpcomingQuestion? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final q = json['question'];
    if (q is! Map<String, dynamic>) return null;
    return UpcomingQuestion(
      question: Question.fromJson(q),
      historyLength: json['historyLength'] as int? ?? -1,
      sectionCount: json['sectionCount'] as int? ?? -1,
      blind: json['blind'] as bool? ?? false,
    );
  }
}
