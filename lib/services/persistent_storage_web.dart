import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Bittet den Browser, den Speicher dieser Seite nicht von selbst zu räumen.
///
/// Ohne diese Zusage darf ein Browser localStorage bei Platznot oder nach
/// längerer Nichtnutzung löschen – mit allen Threads und Büchern darin.
/// Chrome gewährt sie installierten Web-Apps meist stillschweigend.
Future<bool> requestPersistentStorage() async {
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return true;
    return (await storage.persist().toDart).toDart;
  } on Object {
    return false;
  }
}
