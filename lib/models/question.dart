/// Eine Frage, frisch für genau einen Zug generiert.
///
/// Es gibt keinen Fragen-Pool: ein Vorrat wird beim dritten Durchgang
/// repetitiv, und genau das soll der Loop nicht werden. Was liegen bleiben
/// darf, ist genau der eine angefangene Zug – plus die eine vorausgeladene
/// nächste Frage – in [PendingTurn]. Was von einer Frage dauerhaft bleibt,
/// ist ihr Eintrag in der Erklär-Historie.
class Question {
  const Question({
    required this.text,
    required this.keyPoints,
    this.anchor = '',
    this.contested = false,
    this.focus = '',
    this.sectionId = '',
  });

  final String text;

  /// Die 3–6 Fäden, die eine gute Erklärung berührt. Referenz fürs Feedback –
  /// dem Nutzer nur sichtbar, wenn er den Fluchtweg nimmt.
  final List<String> keyPoints;

  /// Ein bis zwei Sätze Kontext, mit denen man raten *kann*, ohne dass die
  /// Antwort verraten ist. Nur im Blind-Modus sichtbar.
  final String anchor;

  /// Deutungsoffen: hier stellt die App Perspektiven nebeneinander, statt
  /// eine Wahrheit zu ergänzen.
  final bool contested;

  /// Kurzes Label des Strangs („Motive Japans in Südostasien"). Landet in der
  /// Historie und zeigt der nächsten Generierung, wo der Fokus schon war –
  /// ohne dass ganze Transkripte in den Prompt müssen.
  final String focus;

  /// Aus welcher Sektion die Frage gezogen wurde – nur bei Büchern gesetzt,
  /// wo pro Frage nur ein Kapitel im Prompt steht. Leer sonst.
  final String sectionId;

  Map<String, dynamic> toJson() => {
        'text': text,
        'keyPoints': keyPoints,
        'anchor': anchor,
        'contested': contested,
        'focus': focus,
        if (sectionId.isNotEmpty) 'sectionId': sectionId,
      };

  factory Question.fromJson(Map<String, dynamic> json) => Question(
        text: json['text'] as String? ?? '',
        keyPoints: (json['keyPoints'] as List<dynamic>? ?? [])
            .map((k) => k as String)
            .toList(),
        anchor: json['anchor'] as String? ?? '',
        contested: json['contested'] as bool? ?? false,
        focus: json['focus'] as String? ?? '',
        sectionId: json['sectionId'] as String? ?? '',
      );
}
