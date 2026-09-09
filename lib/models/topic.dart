import 'source_ref.dart';
import 'thread.dart';

/// Woher der Corpus kommt.
enum TopicSource {
  /// Vom Nutzer eingefügter Text.
  pasted,

  /// Von der App geschriebenes Briefing.
  generated;

  static TopicSource fromName(String name) => TopicSource.values
      .firstWhere((s) => s.name == name, orElse: () => TopicSource.pasted);
}

/// Ein Thema: der Corpus und die daraus extrahierten Zusammenhänge.
class Topic {
  Topic({
    required this.id,
    required this.title,
    required this.corpus,
    required this.createdAt,
    required this.threads,
    this.source = TopicSource.pasted,
    this.sources = const [],
    this.parentTopicId,
    this.blind = false,
    this.corpusComplete = true,
  });

  final String id;
  final String title;
  final String corpus;
  final DateTime createdAt;
  final List<Thread> threads;

  final TopicSource source;

  /// Belege hinter einem generierten Briefing.
  final List<SourceRef> sources;

  /// Gesetzt, wenn das Thema als Anschluss an ein anderes entstanden ist.
  final String? parentTopicId;

  /// Der Nutzer hat das Briefing bewusst nicht gelesen und will raten.
  /// Gilt nur für den ersten Durchgang je Zusammenhang.
  final bool blind;

  /// False, wenn das Briefing mitten im Schreiben abgerissen ist – etwa weil
  /// Android die App im Hintergrund eingefroren und die Verbindung gekappt
  /// hat. Der Text ist dann gerettet, aber als Stoff nicht zu gebrauchen:
  /// er hört mitten im Satz auf. Gefragt wird daraus nichts, geschrieben
  /// wird neu.
  final bool corpusComplete;

  /// Ein Briefing wird gespeichert, sobald es geschrieben ist – die
  /// Zusammenhänge kommen erst danach. Dazwischen kann der Nutzer die App
  /// verlassen; dann liegt hier ein Thema ohne Fäden.
  bool get hasThreads => threads.isNotEmpty;

  List<Thread> dueThreads({DateTime? today}) =>
      threads.where((t) => t.sr.isDue(today: today)).toList();

  int dueCount({DateTime? today}) => dueThreads(today: today).length;

  Topic copyWith({
    String? title,
    List<Thread>? threads,
    String? corpus,
    List<SourceRef>? sources,
    bool? corpusComplete,
  }) =>
      Topic(
        id: id,
        title: title ?? this.title,
        corpus: corpus ?? this.corpus,
        createdAt: createdAt,
        threads: threads ?? this.threads,
        source: source,
        sources: sources ?? this.sources,
        parentTopicId: parentTopicId,
        blind: blind,
        corpusComplete: corpusComplete ?? this.corpusComplete,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'corpus': corpus,
        'createdAt': createdAt.toIso8601String(),
        'threads': threads.map((t) => t.toJson()).toList(),
        'source': source.name,
        'sources': sources.map((s) => s.toJson()).toList(),
        'parentTopicId': parentTopicId,
        'blind': blind,
        'corpusComplete': corpusComplete,
      };

  factory Topic.fromJson(Map<String, dynamic> json) => Topic(
        id: json['id'] as String,
        title: json['title'] as String,
        corpus: json['corpus'] as String? ?? '',
        createdAt: DateTime.parse(json['createdAt'] as String),
        threads: (json['threads'] as List<dynamic>)
            .map((e) => Thread.fromJson(e as Map<String, dynamic>))
            .toList(),
        source: TopicSource.fromName(json['source'] as String? ?? 'pasted'),
        sources: (json['sources'] as List<dynamic>? ?? [])
            .map((e) => SourceRef.fromJson(e as Map<String, dynamic>))
            .toList(),
        parentTopicId: json['parentTopicId'] as String?,
        blind: json['blind'] as bool? ?? false,
        corpusComplete: json['corpusComplete'] as bool? ?? true,
      );
}
