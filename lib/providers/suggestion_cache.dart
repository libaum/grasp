import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/discovery_service.dart';

/// Merkt sich die Vorschläge je Kategorie – über Appstarts hinweg.
///
/// Vorschläge sind nicht kostenlos und ändern sich nicht von allein: einmal
/// erzeugt, bleiben sie stehen, bis der Nutzer ausdrücklich neue anfordert.
class SuggestionCache extends ChangeNotifier {
  SuggestionCache(this._prefs) {
    _load();
  }

  static const String storageKey = 'grasp_suggestions_v1';
  static const String seenStorageKey = 'grasp_suggestions_seen_v1';

  /// So viele frühere Titel je Kategorie bleiben gemerkt. Genug, damit
  /// mehrmaliges „Andere Vorschläge" wirklich Neues bringt, wenig genug, dass
  /// der Prompt nicht ausufert.
  static const int maxSeenPerCategory = 24;

  final SharedPreferences _prefs;
  Map<String, List<TopicSuggestion>> _byCategory = {};
  Map<String, List<String>> _seen = {};

  void _load() {
    final raw = _prefs.getString(storageKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _byCategory = decoded.map(
        (category, list) => MapEntry(
          category,
          (list as List<dynamic>)
              .map((e) => TopicSuggestion.fromJson(e as Map<String, dynamic>))
              .toList(),
        ),
      );
    } on Object catch (e) {
      debugPrint('grasp: gespeicherte Vorschläge nicht lesbar ($e)');
      _byCategory = {};
    }

    final rawSeen = _prefs.getString(seenStorageKey);
    if (rawSeen == null) return;
    try {
      _seen = (jsonDecode(rawSeen) as Map<String, dynamic>).map(
        (category, titles) => MapEntry(
          category,
          (titles as List<dynamic>).map((t) => t as String).toList(),
        ),
      );
    } on Object catch (_) {
      _seen = {};
    }
  }

  Future<void> _save() async {
    await _prefs.setString(
      storageKey,
      jsonEncode(
        _byCategory.map(
          (category, list) =>
              MapEntry(category, list.map((s) => s.toJson()).toList()),
        ),
      ),
    );
    await _prefs.setString(seenStorageKey, jsonEncode(_seen));
  }

  /// Konkrete und große Vorschläge liegen getrennt. Der Schlüssel für
  /// „konkret" bleibt der nackte Kategoriename, damit Gemerktes von vor der
  /// Umstellung weiter gilt.
  static String _key(String category, SuggestionScope scope) =>
      scope == SuggestionScope.broad ? '$category|broad' : category;

  /// Die gemerkten Vorschläge, oder null wenn zu dieser Kategorie in dieser
  /// Größe noch nichts erzeugt wurde.
  List<TopicSuggestion>? forCategory(
    String category, {
    SuggestionScope scope = SuggestionScope.specific,
  }) {
    final list = _byCategory[_key(category, scope)];
    return list == null ? null : List.unmodifiable(list);
  }

  /// Alle Titel, die zu dieser Kategorie schon mal vorgeschlagen wurden – auch
  /// aus früheren Runden. Damit liefert „Andere Vorschläge" wirklich Neues.
  List<String> seenTitles(
    String category, {
    SuggestionScope scope = SuggestionScope.specific,
  }) =>
      List.unmodifiable(_seen[_key(category, scope)] ?? const []);

  Future<void> put(
    String category,
    List<TopicSuggestion> suggestions, {
    SuggestionScope scope = SuggestionScope.specific,
  }) async {
    final key = _key(category, scope);
    _byCategory[key] = suggestions;

    final seen = [...?_seen[key]];
    for (final suggestion in suggestions) {
      if (!seen.contains(suggestion.title)) seen.add(suggestion.title);
    }
    _seen[key] = seen.length > maxSeenPerCategory
        ? seen.sublist(seen.length - maxSeenPerCategory)
        : seen;

    await _save();
    notifyListeners();
  }

  /// Ein angefangenes Thema verschwindet aus den Vorschlägen – es liegt ab
  /// jetzt in der Bibliothek.
  Future<void> remove(
    String category,
    String title, {
    SuggestionScope scope = SuggestionScope.specific,
  }) async {
    final key = _key(category, scope);
    final list = _byCategory[key];
    if (list == null) return;
    _byCategory[key] = list.where((s) => s.title != title).toList();
    await _save();
    notifyListeners();
  }
}
