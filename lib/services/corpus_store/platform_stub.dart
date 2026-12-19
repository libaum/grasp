import 'package:shared_preferences/shared_preferences.dart';

import 'corpus_store.dart';

/// Weder Dateien noch IndexedDB – der Aufrufer nimmt dann den
/// [PrefsCorpusStore].
Future<CorpusStore?> openPlatformCorpusStore(SharedPreferences prefs) async =>
    null;
