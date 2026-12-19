import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers/library_provider.dart';
import 'providers/suggestion_cache.dart';
import 'screens/home_screen.dart';
import 'services/api_keys.dart';
import 'services/corpus_store/corpus_store.dart';
import 'services/corpus_store/platform_stub.dart'
    if (dart.library.io) 'services/corpus_store/file_corpus_store.dart'
    if (dart.library.js_interop) 'services/corpus_store/idb_corpus_store.dart';
import 'services/persistent_storage_stub.dart'
    if (dart.library.js_interop) 'services/persistent_storage_web.dart';
import 'services/discovery_service.dart';
import 'services/gemini_client.dart';
import 'services/gemini_service.dart';
import 'services/question_prefetcher.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  // Nicht abwarten: der Browser fragt eventuell nach, der Start soll nicht
  // daran hängen.
  unawaited(requestPersistentStorage());
  final keys = ApiKeys(prefs);
  // Ein HTTP-Client für alle Gemini-Aufrufe.
  final gemini = GeminiClient(keys: keys, prefs: prefs);
  // Buchtexte: auf dem Gerät als Dateien, im Browser in IndexedDB.
  final corpus =
      await openPlatformCorpusStore(prefs) ?? PrefsCorpusStore(prefs);
  final library = LibraryProvider(prefs, corpus: corpus);
  // Ein paar Millisekunden – dafür steht kein Buch kurz ohne Text da.
  await library.loaded;
  final questions = GeminiService(client: gemini);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: keys),
        ChangeNotifierProvider.value(value: library),
        ChangeNotifierProvider(create: (_) => SuggestionCache(prefs)),
        Provider.value(value: questions),
        Provider(
          create: (_) =>
              QuestionPrefetcher(library: library, gemini: questions),
        ),
        Provider(create: (_) => DiscoveryService(client: gemini)),
      ],
      child: const GraspApp(),
    ),
  );
}

class GraspApp extends StatelessWidget {
  const GraspApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Loom',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: const HomeScreen(),
    );
  }
}
