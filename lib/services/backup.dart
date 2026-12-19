import 'dart:convert';

import '../models/thread.dart';

/// Die Sicherungsdatei: alle Threads samt Corpus (auch Buchtexte) und
/// Erklär-Historie als eine JSON-Datei.
///
/// Bewusst **ohne** API-Schlüssel – eine Sicherung landet schnell in einer
/// Cloud oder einem Chat, ein Schlüssel darin wäre verbrannt.
class Backup {
  /// Interne Kennung – bleibt beim alten Namen, damit frühere Sicherungen
  /// lesbar bleiben.
  static const String format = 'grasp-backup';
  static const int version = 1;

  static String encode(List<Thread> threads, {required DateTime at}) =>
      jsonEncode({
        'format': format,
        'version': version,
        'exportedAt': at.toIso8601String(),
        'threads': threads.map((t) => t.toJson()).toList(),
      });

  /// Wirft [FormatException] mit einer Meldung für den Nutzer.
  static List<Thread> decode(String raw) {
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Das ist keine Loom-Sicherung.');
    }
    if (json is! Map<String, dynamic> || json['format'] != format) {
      throw const FormatException('Das ist keine Loom-Sicherung.');
    }
    if ((json['version'] as int? ?? 0) > version) {
      throw const FormatException(
        'Diese Sicherung stammt aus einer neueren Version der App.',
      );
    }
    try {
      return (json['threads'] as List<dynamic>)
          .map((e) => Thread.fromJson(e as Map<String, dynamic>))
          .toList();
    } on Object {
      throw const FormatException('Die Sicherung ist beschädigt.');
    }
  }

  static String fileName(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'loom-sicherung-${at.year}-${two(at.month)}-${two(at.day)}.json';
  }
}

/// Was beim Einspielen passiert ist.
class ImportResult {
  const ImportResult({
    required this.added,
    required this.updated,
    required this.unchanged,
  });

  final int added;
  final int updated;
  final int unchanged;

  String get summary {
    final parts = [
      if (added > 0) '$added neu',
      if (updated > 0) '$updated aktualisiert',
      if (unchanged > 0) '$unchanged schon aktuell',
    ];
    return parts.isEmpty ? 'Die Sicherung war leer.' : parts.join(' · ');
  }
}
