import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/services/gemini_service.dart';

void main() {
  test('erster Teil-Chunk landet komplett in der Bestätigung', () {
    final f = parseFeedback('[[CONFIRMED]]\nDein Gerüst sitzt: du hast');
    expect(f.confirmed, 'Dein Gerüst sitzt: du hast');
    expect(f.gap, isEmpty);
  });

  test('beide Abschnitte werden getrennt', () {
    final f = parseFeedback(
      '[[CONFIRMED]]\nDas saß.\n[[GAP]]\nEin Faden fehlt noch: die Rolle X.',
    );
    expect(f.confirmed, 'Das saß.');
    expect(f.gap, 'Ein Faden fehlt noch: die Rolle X.');
  });

  test('fehlender Startmarker wird toleriert', () {
    final f = parseFeedback('Das saß.\n[[GAP]]\nDazu kommt Y.');
    expect(f.confirmed, 'Das saß.');
    expect(f.gap, 'Dazu kommt Y.');
  });

  test('halb angekommener Gap-Marker landet nicht im Text', () {
    // Beim Streaming kommt der Marker zeichenweise – solange er unvollständig
    // ist, darf nichts als Lücke gerendert werden.
    final f = parseFeedback('[[CONFIRMED]]\nDas saß.\n[[GA');
    expect(f.gap, isEmpty);
    expect(f.confirmed, contains('Das saß.'));
  });

  test('die Vertiefungen hinter [[MEHR]] werden zu Angeboten', () {
    final f = parseFeedback(
      '[[CONFIRMED]]\nDas saß.\n[[GAP]]\nDazu kommt Y.\n'
      '[[MEHR]]\nDie Rolle von Z\n- Warum Y kippte\n\nDer Goldstandard',
    );
    expect(f.gap, 'Dazu kommt Y.');
    expect(f.offers, ['Die Rolle von Z', 'Warum Y kippte', 'Der Goldstandard']);
  });

  test('halb angekommener Mehr-Marker landet nicht in der Lücke', () {
    final f = parseFeedback(
      '[[CONFIRMED]]\nDas saß.\n[[GAP]]\nDazu kommt Y.\n[[ME',
    );
    expect(f.gap, 'Dazu kommt Y.');
    expect(f.offers, isEmpty);
  });

  test('ohne [[MEHR]] gibt es keine Angebote, aber die Lücke bleibt', () {
    final f = parseFeedback('[[CONFIRMED]]\nDas saß.\n[[GAP]]\nDazu kommt Y.');
    expect(f.gap, 'Dazu kommt Y.');
    expect(f.offers, isEmpty);
  });
}
