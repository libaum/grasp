import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/providers/library_provider.dart';
import 'package:grasp/providers/suggestion_cache.dart';
import 'package:grasp/screens/home_screen.dart';
import 'package:grasp/services/api_keys.dart';
import 'package:grasp/services/discovery_service.dart';
import 'package:grasp/services/gemini_client.dart';
import 'package:grasp/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpHome(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({
    'grasp_gemini_key': 'x',
    'grasp_deepgram_key': 'x',
  });
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ApiKeys(prefs)),
        ChangeNotifierProvider(create: (_) => LibraryProvider(prefs)),
        ChangeNotifierProvider(create: (_) => SuggestionCache(prefs)),
        Provider(
          create: (_) =>
              DiscoveryService(client: GeminiClient(keys: ApiKeys(prefs))),
        ),
      ],
      child: MaterialApp(theme: AppTheme.theme, home: const HomeScreen()),
    ),
  );
  await tester.pump();
}

bool _inputFocused(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

void main() {
  testWidgets('Tipp auf das Feld der Eingangskarte öffnet die Tastatur',
      (tester) async {
    await _pumpHome(tester);
    await tester.tap(find.text('Worum geht’s?'));
    await tester.pumpAndSettle();
    expect(_inputFocused(tester), isTrue);
  });

  testWidgets('Tipp daneben zeigt den Eingang ohne Tastatur', (tester) async {
    await _pumpHome(tester);
    await tester.tap(find.text('Was willst du durchdringen?'));
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsOneWidget);
    expect(_inputFocused(tester), isFalse);
  });
}
