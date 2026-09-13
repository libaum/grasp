import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/attempt.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/pending_turn.dart';
import 'package:grasp/models/question.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/sr_state.dart';
import 'package:grasp/models/thread.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/screens/home_screen.dart';
import 'package:grasp/services/api_keys.dart';
import 'package:grasp/services/gemini_client.dart';
import 'package:grasp/services/gemini_service.dart';
import 'package:grasp/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ein Thread, wie er nach einem geschriebenen Briefing dasteht.
Thread _thread({
  bool blind = false,
  bool corpusComplete = true,
  List<Attempt>? history,
  SrState? sr,
}) =>
    Thread(
      id: 'offen',
      title: 'Bretton Woods',
      createdAt: DateTime.now(),
      source: ThreadSource.generated,
      blind: blind,
      corpusComplete: corpusComplete,
      history: history,
      sr: sr,
      sections: [
        CorpusSection(
          id: 'offen-start',
          title: 'Bretton Woods',
          text: 'Das geschriebene Briefing …',
          addedAt: DateTime.now(),
        ),
      ],
    );

Attempt _attempt(Rating rating) => Attempt(
      at: DateTime.now(),
      question: 'Warum?',
      transcript: 'Weil …',
      confirmed: 'Der Bogen saß.',
      gap: '',
      rating: rating,
    );

Future<LibraryProvider> _pumpHome(WidgetTester tester, Thread thread) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final library = LibraryProvider(prefs);
  await library.addThread(thread);

  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: library),
        ChangeNotifierProvider(create: (_) => ApiKeys(prefs)),
        // Ohne Schlüssel kommt kein Aufruf zustande – im Test geht nichts raus.
        Provider(
          create: (_) =>
              GeminiService(client: GeminiClient(keys: ApiKeys(prefs))),
        ),
      ],
      child: MaterialApp(theme: AppTheme.theme, home: const HomeScreen()),
    ),
  );
  await tester.pump();
  return library;
}

void main() {
  testWidgets(
    'ein Thread ohne Erklär-Historie sagt, dass der Stoff bereitliegt',
    (tester) async {
      await _pumpHome(tester, _thread());

      expect(find.text('Bretton Woods'), findsOneWidget);
      expect(find.text('Der Stoff liegt bereit'), findsOneWidget);
    },
  );

  testWidgets('ein blinder Thread verrät den Text auf der Übersicht nicht', (
    tester,
  ) async {
    await _pumpHome(tester, _thread(blind: true));

    expect(find.text('Wartet auf dich – blind, ungelesen'), findsOneWidget);
    expect(find.text('Das geschriebene Briefing …'), findsNothing);
  });

  testWidgets('ein abgerissenes Briefing wird als solches ausgewiesen', (
    tester,
  ) async {
    await _pumpHome(tester, _thread(corpusComplete: false));

    expect(find.text('Abgerissen – nochmal schreiben'), findsOneWidget);
  });

  testWidgets('aus einem abgerissenen Briefing wird keine Session', (
    tester,
  ) async {
    await _pumpHome(tester, _thread(corpusComplete: false));

    await tester.tap(find.text('Bretton Woods'));
    await tester.pumpAndSettle();

    expect(
      find.text('Das Briefing ist beim letzten Mal abgerissen.'),
      findsOneWidget,
    );
    expect(find.text('Nochmal versuchen'), findsOneWidget);
    // Der halbe Text ist gerettet und steht da – aber der Weg in die Session
    // bleibt zu, solange er mitten im Satz aufhört.
    expect(find.text('Das geschriebene Briefing …'), findsOneWidget);
    final button = tester.widget<InkWell>(
      find.ancestor(
        of: find.text('Gelesen – frag mich'),
        matching: find.byType(InkWell),
      ),
    );
    expect(button.onTap, isNull);
  });

  testWidgets('ein angefangener Zug wird als solcher ausgewiesen', (
    tester,
  ) async {
    final thread = _thread().copyWith(
      pending: PendingTurn(
        question: const Question(text: 'Warum?', keyPoints: ['a']),
        srAtStart: SrState.fresh(),
        startedAt: DateTime.now(),
      ),
    );
    await _pumpHome(tester, thread);
    expect(find.text('Angefangen – weiter?'), findsOneWidget);
  });

  testWidgets('ein Tipp auf den Thread öffnet die Übersicht, nicht den Loop', (
    tester,
  ) async {
    await _pumpHome(tester, _thread(history: [_attempt(Rating.shaky)]));

    await tester.tap(find.text('Bretton Woods'));
    await tester.pumpAndSettle();

    expect(find.text('DER STOFF'), findsOneWidget);
    expect(find.text('Das geschriebene Briefing …'), findsOneWidget);
    expect(find.text('Weiterlernen'), findsOneWidget);
    expect(find.text('Der Bogen saß.'), findsNothing);
    expect(find.text('Warum?'), findsOneWidget);
  });

  testWidgets('erklärte Fäden und Fälligkeit stehen in der Zeile', (
    tester,
  ) async {
    await _pumpHome(tester, _thread(history: [_attempt(Rating.shaky)]));
    expect(find.text('1 Faden erklärt · dran'), findsOneWidget);
  });

  testWidgets('was nicht fällig ist, sagt wann es wiederkommt', (tester) async {
    final today = dateOnly(DateTime.now());
    await _pumpHome(
      tester,
      _thread(
        history: [_attempt(Rating.solid), _attempt(Rating.solid)],
        sr: SrState(
          dueDate: today.add(const Duration(days: 4)),
          intervalDays: 4,
          ease: SrState.defaultEase,
          reps: 2,
        ),
      ),
    );
    expect(find.text('2 Fäden erklärt · in 4 Tagen'), findsOneWidget);
  });
}
