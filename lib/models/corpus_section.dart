import 'source_ref.dart';

/// In welche Richtung ein nachgeschriebenes Stück den Corpus erweitert hat.
/// Null beim Startkorpus – der ist keine Bewegung, er ist der Anfang.
enum ZoomDirection {
  /// Tiefer in einen Teilaspekt hinein.
  inward,

  /// Heraus in den Kontext, der das Thema erst erklärt.
  outward;

  static ZoomDirection? fromName(String? name) {
    if (name == null) return null;
    for (final d in ZoomDirection.values) {
      if (d.name == name) return d;
    }
    return null;
  }
}

/// Ein Stück Corpus. Ein Thema fängt mit einem an und bekommt weitere dazu,
/// wenn der Nutzer ein Zoom-Angebot annimmt – so wächst das Thema in die
/// Tiefe, statt dass die Bibliothek in die Breite wächst.
class CorpusSection {
  const CorpusSection({
    required this.id,
    required this.title,
    required this.text,
    required this.addedAt,
    this.sources = const [],
    this.direction,
  });

  final String id;

  /// Wonach gefragt wurde, als dieses Stück geschrieben wurde. Beim
  /// Startkorpus ist das die Eingabe des Nutzers (bei eingefügtem Text der
  /// Titel) – daraus wird ein abgerissenes Briefing neu geschrieben.
  final String title;

  final String text;
  final DateTime addedAt;
  final List<SourceRef> sources;

  /// Null beim Startkorpus.
  final ZoomDirection? direction;

  CorpusSection copyWith({String? text, List<SourceRef>? sources}) =>
      CorpusSection(
        id: id,
        title: title,
        text: text ?? this.text,
        addedAt: addedAt,
        sources: sources ?? this.sources,
        direction: direction,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'text': text,
        'addedAt': addedAt.toIso8601String(),
        'sources': sources.map((s) => s.toJson()).toList(),
        'direction': direction?.name,
      };

  factory CorpusSection.fromJson(Map<String, dynamic> json) => CorpusSection(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        text: json['text'] as String? ?? '',
        addedAt: DateTime.parse(json['addedAt'] as String),
        sources: (json['sources'] as List<dynamic>? ?? [])
            .map((e) => SourceRef.fromJson(e as Map<String, dynamic>))
            .toList(),
        direction: ZoomDirection.fromName(json['direction'] as String?),
      );
}
