import '../models/attempt.dart';
import '../models/corpus_section.dart';
import '../models/rating.dart';

/// Welches Kapitel eines Buchs als Nächstes dran ist.
///
/// Ein Buch passt nicht in einen Prompt, also steht pro Frage genau ein
/// Kapitel darin. Welches, entscheidet diese Funktion – deterministisch und
/// ohne Modellaufruf, aus der Erklär-Historie:
///
/// 1. Was zuletzt „nochmal“ war, kommt zuerst wieder.
/// 2. Dann, was noch nie dran war – in Lesereihenfolge. So wandert der Fokus
///    mit dem Lesestand mit.
/// 3. Dann, was wackelig war.
/// 4. Sonst das, was am längsten nicht dran war.
///
/// Dasselbe Kapitel zweimal hintereinander gibt es nur, wenn es nichts
/// anderes gibt. [pendingSectionId] ist die Frage, die gerade noch erklärt
/// wird (beim Vorausladen) – sie zählt, als wäre sie schon dran gewesen.
CorpusSection pickFocusSection(
  List<CorpusSection> readable,
  List<Attempt> history, {
  String pendingSectionId = '',
}) {
  assert(readable.isNotEmpty);
  if (readable.length == 1) return readable.single;

  final last = <String, Attempt>{};
  final lastIndex = <String, int>{};
  for (var i = 0; i < history.length; i++) {
    final a = history[i];
    if (a.sectionId.isEmpty) continue;
    last[a.sectionId] = a;
    lastIndex[a.sectionId] = i;
  }
  final justAsked = pendingSectionId.isNotEmpty
      ? pendingSectionId
      : (history.isNotEmpty ? history.last.sectionId : '');

  int rank(CorpusSection s) {
    if (s.id == pendingSectionId) return 10; // läuft gerade
    final a = last[s.id];
    if (a == null) return 1;
    switch (a.rating) {
      case Rating.again:
        return 0;
      case Rating.shaky:
        return 2;
      case Rating.solid:
        return 3;
    }
  }

  final candidates = readable.where((s) => s.id != justAsked).toList();
  final pool = candidates.isEmpty ? readable : candidates;
  final order = {for (var i = 0; i < readable.length; i++) readable[i].id: i};

  pool.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    // Bei „saß gut“ und „wackelig“: was am längsten her ist, zuerst.
    final la = lastIndex[a.id] ?? -1;
    final lb = lastIndex[b.id] ?? -1;
    if (la != lb) return la.compareTo(lb);
    return order[a.id]!.compareTo(order[b.id]!);
  });
  return pool.first;
}

/// Das Inhaltsverzeichnis fürs Modell: alle lesbaren Kapitel mit Markierung,
/// welches gerade dran ist und welche schon gefragt wurden. Gibt der Frage
/// Orientierung, ohne den Text der anderen Kapitel mitzuschicken.
String formatOutline(
  List<CorpusSection> readable,
  List<Attempt> history,
  CorpusSection focus,
) {
  final asked = <String, int>{};
  for (final a in history) {
    if (a.sectionId.isNotEmpty) {
      asked[a.sectionId] = (asked[a.sectionId] ?? 0) + 1;
    }
  }
  return [
    for (final s in readable)
      '- ${s.title}'
          '${(asked[s.id] ?? 0) > 0 ? ' (schon ${asked[s.id]}× gefragt)' : ''}'
          '${s.id == focus.id ? '  ← DIESES KAPITEL' : ''}',
  ].join('\n');
}
