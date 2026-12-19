import 'rating.dart';

/// Ein Erklär-Versuch: was gefragt wurde, was gesagt wurde, was die App
/// zurückgemeldet hat, wie der Nutzer sich selbst eingeschätzt hat.
///
/// Die Kette dieser Versuche ist die **Erklär-Historie** – die zweite Zutat
/// jeder Fragengenerierung neben dem Corpus. Sie ist der Grund, warum der
/// Fokus über die Sessions durch den Stoff wandert.
class Attempt {
  const Attempt({
    required this.at,
    required this.question,
    required this.transcript,
    required this.confirmed,
    required this.gap,
    required this.rating,
    this.focus = '',
    this.usedEscapeHatch = false,
    this.sectionId = '',
  });

  final DateTime at;

  /// Die gestellte Frage. Sie existiert sonst nirgends – Fragen werden nicht
  /// gespeichert, nur ihre Spur hier.
  final String question;

  /// Kurzes Label des Strangs, den die Frage angefasst hat.
  final String focus;

  final String transcript;

  /// Was saß – die Bestätigung der App.
  final String confirmed;

  /// Der eine ergänzte Faden. Leer, wenn nichts Wesentliches fehlte.
  final String gap;

  final Rating rating;

  /// True, wenn der Nutzer „Weiß nicht – sag's mir" genutzt hat.
  final bool usedEscapeHatch;

  /// Die Sektion, aus der die Frage kam (nur bei Büchern). Daran sieht die
  /// Fokuswahl, welche Kapitel schon dran waren und wie sie saßen.
  final String sectionId;

  Map<String, dynamic> toJson() => {
        'at': at.toIso8601String(),
        'question': question,
        'focus': focus,
        'transcript': transcript,
        'confirmed': confirmed,
        'gap': gap,
        'rating': rating.name,
        'usedEscapeHatch': usedEscapeHatch,
        if (sectionId.isNotEmpty) 'sectionId': sectionId,
      };

  factory Attempt.fromJson(Map<String, dynamic> json) => Attempt(
        at: DateTime.parse(json['at'] as String),
        question: json['question'] as String? ?? '',
        focus: json['focus'] as String? ?? '',
        transcript: json['transcript'] as String? ?? '',
        confirmed: json['confirmed'] as String? ?? '',
        gap: json['gap'] as String? ?? '',
        rating: Rating.fromName(json['rating'] as String? ?? 'shaky'),
        usedEscapeHatch: json['usedEscapeHatch'] as bool? ?? false,
        sectionId: json['sectionId'] as String? ?? '',
      );
}
