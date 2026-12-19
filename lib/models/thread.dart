import 'attempt.dart';
import 'corpus_section.dart';
import 'pending_turn.dart';
import 'source_ref.dart';
import 'sr_state.dart';
import 'upcoming_question.dart';

/// Woher der Corpus kommt.
enum ThreadSource {
  /// Vom Nutzer eingefügter Text.
  pasted,

  /// Von der App geschriebenes Briefing.
  generated;

  static ThreadSource fromName(String? name) => ThreadSource.values.firstWhere(
        (s) => s.name == name,
        orElse: () => ThreadSource.pasted,
      );
}

/// Ein Thread: der Corpus, an dem gelernt wird, und alles, was daran schon
/// erklärt wurde.
///
/// Der Corpus ist die Themenabgrenzung – egal ob eingefügt, aus einer
/// Absicht oder aus einer Frage aufgespannt. Er ist keine feste Größe: nimmt
/// der Nutzer ein Zoom-Angebot an, kommt eine Sektion dazu. Fragen liegen
/// hier bewusst keine; die entstehen pro Zug frisch aus Corpus + [history].
class Thread {
  Thread({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.sections,
    this.source = ThreadSource.pasted,
    this.blind = false,
    this.corpusComplete = true,
    SrState? sr,
    List<Attempt>? history,
    this.pending,
    this.upcoming,
  })  : sr = sr ?? SrState.fresh(),
        history = history ?? [];

  final String id;
  final String title;
  final DateTime createdAt;

  /// Der Startkorpus zuerst, danach die angenommenen Zoom-Angebote.
  final List<CorpusSection> sections;

  final ThreadSource source;

  /// Der Nutzer hat den Stoff bewusst nicht gelesen und will raten.
  /// Gilt nur für den allerersten Durchgang – danach ist er berührt.
  final bool blind;

  /// False, wenn ein Briefing mitten im Schreiben abgerissen ist – etwa weil
  /// Android die App im Hintergrund eingefroren und die Verbindung gekappt
  /// hat. Der Text ist dann gerettet, aber als Stoff nicht zu gebrauchen:
  /// er hört mitten im Satz auf. Gefragt wird daraus nichts, geschrieben
  /// wird neu.
  final bool corpusComplete;

  /// Wann dieser Thread wieder dran ist. Die Wiedervorlage hängt am Thread,
  /// nicht an einzelnen Fragen – die gibt es als dauerhafte Dinge nicht mehr.
  final SrState sr;

  /// Die Erklär-Historie, ältester Versuch zuerst.
  final List<Attempt> history;

  /// Ein angefangener Zug, falls die letzte Session mittendrin zuging.
  /// Null, sobald eine Session sauber beendet wurde.
  final PendingTurn? pending;

  /// Die erste Frage der nächsten Session, am Ende der letzten schon geholt –
  /// damit beim Öffnen kein Spinner steht. Gilt nur, solange sie zum Stand
  /// passt ([upcomingQuestion]).
  final UpcomingQuestion? upcoming;

  /// Die vorausgeladene Frage, falls sie noch zum aktuellen Stand passt.
  UpcomingQuestion? get upcomingQuestion {
    final u = upcoming;
    if (u == null) return null;
    return u.fits(historyLength: history.length, sectionCount: sections.length)
        ? u
        : null;
  }

  String get corpus => sections.map((s) => s.text).join('\n\n');

  List<SourceRef> get sources => [for (final s in sections) ...s.sources];

  /// Ein Briefing wird gespeichert, sobald das erste Wort da ist – der Nutzer
  /// kann zwischendrin rausgehen. Bis der Text fertig ist, ist der Thread
  /// nicht bespielbar.
  bool get isReady => corpus.trim().isNotEmpty && corpusComplete;

  bool isDue({DateTime? today}) => sr.isDue(today: today);

  Thread copyWith({
    String? title,
    List<CorpusSection>? sections,
    bool? corpusComplete,
    SrState? sr,
    List<Attempt>? history,
    PendingTurn? pending,
    bool clearPending = false,
    UpcomingQuestion? upcoming,
    bool clearUpcoming = false,
  }) =>
      Thread(
        id: id,
        title: title ?? this.title,
        createdAt: createdAt,
        sections: sections ?? this.sections,
        source: source,
        blind: blind,
        corpusComplete: corpusComplete ?? this.corpusComplete,
        sr: sr ?? this.sr,
        history: history ?? this.history,
        pending: clearPending ? null : pending ?? this.pending,
        upcoming: clearUpcoming ? null : upcoming ?? this.upcoming,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'sections': sections.map((s) => s.toJson()).toList(),
        'source': source.name,
        'blind': blind,
        'corpusComplete': corpusComplete,
        'sr': sr.toJson(),
        'history': history.map((a) => a.toJson()).toList(),
        if (pending != null) 'pending': pending!.toJson(),
        if (upcoming != null) 'upcoming': upcoming!.toJson(),
      };

  factory Thread.fromJson(Map<String, dynamic> json) => Thread(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        createdAt: DateTime.parse(json['createdAt'] as String),
        sections: (json['sections'] as List<dynamic>? ?? [])
            .map((e) => CorpusSection.fromJson(e as Map<String, dynamic>))
            .toList(),
        source: ThreadSource.fromName(json['source'] as String?),
        blind: json['blind'] as bool? ?? false,
        corpusComplete: json['corpusComplete'] as bool? ?? true,
        sr: SrState.fromJson(json['sr'] as Map<String, dynamic>),
        history: (json['history'] as List<dynamic>? ?? [])
            .map((e) => Attempt.fromJson(e as Map<String, dynamic>))
            .toList(),
        pending: json['pending'] == null
            ? null
            : PendingTurn.fromJson(json['pending'] as Map<String, dynamic>),
        upcoming: UpcomingQuestion.fromJson(json['upcoming']),
      );

  /// Ein altes `Topic` einlesen: Corpus und Belege werden zum Startkorpus,
  /// die Versuche aus allen Fragen-Pools ziehen sich zu einer Historie
  /// zusammen. Der Fragen-Pool selbst verfällt – Fragen entstehen jetzt
  /// pro Zug neu.
  factory Thread.fromLegacyTopic(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final createdAt = DateTime.parse(json['createdAt'] as String);
    final corpus = json['corpus'] as String? ?? '';
    final title = json['title'] as String? ?? '';

    final history = <Attempt>[];
    for (final raw in json['threads'] as List<dynamic>? ?? []) {
      final legacy = raw as Map<String, dynamic>;
      final question = legacy['question'] as String? ?? '';
      for (final a in legacy['history'] as List<dynamic>? ?? []) {
        final attempt = Attempt.fromJson(a as Map<String, dynamic>);
        history.add(
          Attempt(
            at: attempt.at,
            question: attempt.question.isEmpty ? question : attempt.question,
            focus: attempt.focus,
            transcript: attempt.transcript,
            confirmed: attempt.confirmed,
            gap: attempt.gap,
            rating: attempt.rating,
            usedEscapeHatch: attempt.usedEscapeHatch,
          ),
        );
      }
    }
    history.sort((a, b) => a.at.compareTo(b.at));

    return Thread(
      id: id,
      title: title,
      createdAt: createdAt,
      sections: corpus.trim().isEmpty
          ? const []
          : [
              CorpusSection(
                id: '$id-start',
                title: title,
                text: corpus,
                addedAt: createdAt,
                sources: (json['sources'] as List<dynamic>? ?? [])
                    .map((e) => SourceRef.fromJson(e as Map<String, dynamic>))
                    .toList(),
              ),
            ],
      source: ThreadSource.fromName(json['source'] as String?),
      blind: json['blind'] as bool? ?? false,
      corpusComplete: json['corpusComplete'] as bool? ?? true,
      // Fällig: alles Alte darf wieder drankommen, die Fragen sind ja neu.
      sr: SrState.fresh(today: DateTime.now()),
      history: history,
    );
  }
}
