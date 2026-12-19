// Rendert jeden Screen mit Beispieldaten als PNG – für Design-Reviews.
// Nicht Teil der normalen Suite:
//   SCREENS=1 flutter test test/screens --update-goldens
// Die Bilder landen in test/screens/goldens/ (gitignored).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/attempt.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/pending_turn.dart';
import 'package:grasp/models/question.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/source_ref.dart';
import 'package:grasp/models/sr_state.dart';
import 'package:grasp/models/thread.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/providers/session_provider.dart';
import 'package:grasp/providers/suggestion_cache.dart';
import 'package:grasp/screens/briefing_screen.dart';
import 'package:grasp/screens/entry_screen.dart';
import 'package:grasp/screens/home_screen.dart';
import 'package:grasp/screens/keys_screen.dart';
import 'package:grasp/screens/reading_progress_screen.dart';
import 'package:grasp/screens/session_screen.dart';
import 'package:grasp/screens/thread_screen.dart';
import 'package:grasp/services/api_keys.dart';
import 'package:grasp/services/discovery_service.dart';
import 'package:grasp/services/gemini_client.dart';
import 'package:grasp/services/gemini_service.dart';
import 'package:grasp/theme/app_theme.dart';
import 'package:grasp/widgets/mode_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lorem =
    'Japan war in den 1930er-Jahren fast vollständig auf importiertes Öl '
    'angewiesen, das zum größten Teil aus den USA kam. Als Japan 1941 in '
    'den Süden Französisch-Indochinas einmarschierte, froren die USA '
    'japanische Guthaben ein und verhängten ein Ölembargo.\n\n'
    'Die japanische Führung sah damit nur noch zwei Wege: den Rückzug aus '
    'China, den das Militär als Gesichtsverlust ablehnte, oder die Eroberung '
    'der Ölfelder Niederländisch-Indiens. Dafür musste die US-Pazifikflotte '
    'ausgeschaltet werden – zumindest für die Monate, die eine Eroberung '
    'brauchte.';

Future<void> _loadFonts() async {
  final dm = FontLoader('DMSans')
    ..addFont(rootBundle.load('assets/fonts/DMSans-VariableFont_opsz,wght.ttf'));
  await dm.load();
  final sdk = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  final icons = File(
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
}

Thread _generated({PendingTurn? pending}) => Thread(
      id: 'g1',
      title: 'Warum griff Japan Pearl Harbor an?',
      createdAt: DateTime(2026, 12, 1),
      source: ThreadSource.generated,
      pending: pending,
      sr: SrState.fresh(today: DateTime(2026, 12, 18)),
      sections: [
        CorpusSection(
          id: 'g1-start',
          title: 'Pearl Harbor',
          text: _lorem,
          addedAt: DateTime(2026, 12, 1),
          sources: const [
            SourceRef(title: 'Britannica – Pearl Harbor attack', uri: 'https://example.org/a'),
            SourceRef(title: 'Bundeszentrale für politische Bildung', uri: 'https://example.org/b'),
          ],
        ),
      ],
      history: [
        Attempt(
          at: DateTime(2026, 12, 10),
          question: 'Warum war das Ölembargo für Japan so bedrohlich?',
          focus: 'Ölabhängigkeit Japans',
          transcript: '…',
          confirmed: '…',
          gap: 'Die Vorräte reichten nur für etwa zwei Jahre – die Zeit lief.',
          rating: Rating.shaky,
        ),
        Attempt(
          at: DateTime(2026, 12, 12),
          question: 'Welche Optionen sah die Führung?',
          focus: 'Rückzug oder Expansion',
          transcript: '…',
          confirmed: '…',
          gap: '',
          rating: Rating.solid,
        ),
      ],
    );

Thread _book() => Thread(
      id: 'b1',
      title: 'Miteinander reden 1 – Schulz von Thun',
      createdAt: DateTime(2026, 12, 2),
      source: ThreadSource.book,
      readUpTo: 6,
      sections: [
        for (final (i, t) in const [
          'Einführung und persönlicher Hintergrund',
          'Teil A: Grundlagen › 1. Sachinhalt',
          'Teil A: Grundlagen › 2. Selbstoffenbarung',
          'Teil A: Grundlagen › 3. Beziehung',
          'Teil A: Grundlagen › 4. Appell',
          'II. Mit vier Ohren empfangen',
          'II. Mit vier Ohren empfangen › 1. «Freie Auswahl» des Empfängers',
          'II. Mit vier Ohren empfangen › 2. Einseitige Empfangsgewohnheiten',
          'III. Die Begegnung mit dem Empfangsresultat (Feedback)',
          'IV. Interaktion › 2. Interpunktion',
        ].indexed)
          CorpusSection(
            id: 'b1-k$i',
            title: t,
            text: List.filled(400 + i * 900, 'x').join(),
            addedAt: DateTime(2026, 12, 2),
          ),
      ],
    );

const _question = Question(
  text: 'Warum sah die japanische Führung im Angriff auf Pearl Harbor den '
      'einzigen Ausweg – obwohl sie wusste, dass sie einen langen Krieg '
      'gegen die USA nicht gewinnen konnte?',
  keyPoints: [
    'Das Ölembargo ließ Japan nur noch begrenzte Vorräte.',
    'Ein Rückzug aus China galt dem Militär als unannehmbar.',
    'Die Ölfelder Niederländisch-Indiens waren das eigentliche Ziel.',
  ],
  anchor: 'Japan bezog den Großteil seines Öls aus den USA.',
  focus: 'Japans Kalkül',
);

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget Function() screen, {
  List<Thread> threads = const [],
  Future<void> Function(WidgetTester)? then,
}) async {
  SharedPreferences.setMockInitialValues({
    'grasp_gemini_key': 'x',
    'grasp_deepgram_key': 'x',
  });
  final prefs = await SharedPreferences.getInstance();
  final library = LibraryProvider(prefs);
  for (final t in threads.reversed) {
    await library.addThread(t);
  }
  final keys = ApiKeys(prefs);
  // Kein Netz: jeder Aufruf scheitert sofort, das ist hier egal.
  final client = GeminiClient(keys: ApiKeys(prefs));

  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: keys),
        ChangeNotifierProvider.value(value: library),
        ChangeNotifierProvider(create: (_) => SuggestionCache(prefs)),
        Provider(create: (_) => GeminiService(client: client)),
        Provider(create: (_) => DiscoveryService(client: client)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.theme,
        home: screen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  if (then != null) await then(tester);
  await tester.pump(const Duration(milliseconds: 400));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );
}

void main() {
  final enabled = Platform.environment['SCREENS'] == '1';
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async => call.method == 'hasPermission' ? true : null,
    );
    await _loadFonts();
  });

  testWidgets('01 home', skip: !enabled, (t) async {
    await _shoot(t, '01_home', () => const HomeScreen(),
        threads: [_generated(), _book()]);
  });
  testWidgets('02 home leer', skip: !enabled, (t) async {
    await _shoot(t, '02_home_leer', () => const HomeScreen());
  });
  testWidgets('03 eingang', skip: !enabled, (t) async {
    await _shoot(t, '03_eingang', () => const EntryScreen());
  });
  testWidgets('04 modus', skip: !enabled, (t) async {
    await _shoot(
      t,
      '04_modus',
      () => Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () =>
                  askLearningMode(context, 'Wie der Kolonialismus die Erde formte'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      then: (t) async {
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
      },
    );
  });
  testWidgets('05 briefing', skip: !enabled, (t) async {
    await _shoot(t, '05_briefing', () => BriefingScreen.resume(_generated()),
        threads: [_generated()]);
  });
  testWidgets('06 thread', skip: !enabled, (t) async {
    await _shoot(t, '06_thread', () => const ThreadScreen(threadId: 'g1'),
        threads: [_generated()]);
  });
  testWidgets('07 buch', skip: !enabled, (t) async {
    await _shoot(t, '07_buch', () => const ThreadScreen(threadId: 'b1'),
        threads: [_book()]);
  });
  testWidgets('08 lesestand', skip: !enabled, (t) async {
    await _shoot(
        t, '08_lesestand', () => const ReadingProgressScreen(threadId: 'b1'),
        threads: [_book()]);
  });
  testWidgets('09 frage', skip: !enabled, (t) async {
    await _shoot(t, '09_frage', () => const SessionScreen(threadId: 'g1'),
        threads: [
          _generated(
            pending: PendingTurn(
              question: _question,
              srAtStart: SrState.fresh(),
              startedAt: DateTime.now(),
              answered: 1,
            ),
          ),
        ]);
  });
  testWidgets('10 rueckmeldung', skip: !enabled, (t) async {
    await _shoot(t, '10_rueckmeldung', () => const SessionScreen(threadId: 'g1'),
        threads: [
          _generated(
            pending: PendingTurn(
              question: _question,
              srAtStart: SrState.fresh(),
              startedAt: DateTime.now(),
              transcript: 'Weil das Öl knapp wurde …',
              confirmed: 'Du hast den Faden vom Ölembargo zur Zeitnot gezogen: '
                  'Japans Vorräte schrumpften, jeder Monat Warten machte die '
                  'Lage schlechter.',
              gap: 'Das eigentliche Ziel war nicht Hawaii, sondern das Öl '
                  'Niederländisch-Indiens. Pearl Harbor sollte nur verhindern, '
                  'dass die US-Flotte diese Eroberung stört.',
              offers: const [
                'Warum Niederländisch-Indien?',
                'Gab es Stimmen gegen den Angriff?',
                'Rolle Chinas',
              ],
            ),
          ),
        ]);
  });
  testWidgets('11 ende', skip: !enabled, (t) async {
    await _shoot(t, '11_ende', () => const SessionScreen(threadId: 'g1'),
        threads: [
          _generated(
            pending: PendingTurn(
              question: _question,
              srAtStart: SrState.fresh(),
              startedAt: DateTime.now(),
              answered: 3,
            ),
          ),
        ], then: (t) async {
      final ctx = t.element(find.byType(Scaffold).first);
      await Provider.of<SessionProvider>(ctx, listen: false).finish();
    });
  });
  testWidgets('12 schluessel', skip: !enabled, (t) async {
    await _shoot(t, '12_schluessel', () => const KeysScreen());
  });
}
