import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grasp/models/attempt.dart';
import 'package:grasp/models/corpus_section.dart';
import 'package:grasp/models/rating.dart';
import 'package:grasp/models/thread.dart';
import 'package:grasp/services/api_keys.dart';
import 'package:grasp/services/book_focus.dart';
import 'package:grasp/services/epub_importer.dart';
import 'package:grasp/services/gemini_client.dart';
import 'package:grasp/services/gemini_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Eine kleine EPUB 2 wie aus dem Verlag: flaches Inhaltsverzeichnis, zwei
/// Kapitel in einer Datei (per Anker getrennt), eins in einer eigenen, dazu
/// ein Impressum, das kein Lernstoff ist.
Uint8List _epub() {
  String para(String word) => '<p>${List.filled(150, word).join(' ')}</p>';
  final files = <String, String>{
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml': '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>''',
    'OEBPS/content.opf': '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Ein Testbuch</dc:title><dc:creator>Anna Autorin</dc:creator>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="a" href="Text/a.xhtml" media-type="application/xhtml+xml"/>
    <item id="b" href="Text/b.xhtml" media-type="application/xhtml+xml"/>
    <item id="imp" href="Text/imp.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx"><itemref idref="a"/><itemref idref="b"/><itemref idref="imp"/></spine>
</package>''',
    'OEBPS/toc.ncx': '''<?xml version="1.0"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
  <navPoint id="n0"><navLabel><text>I. Grundlagen</text></navLabel><content src="Text/a.xhtml"/></navPoint>
  <navPoint id="n1"><navLabel><text>1. Erstes</text></navLabel><content src="Text/a.xhtml#k1"/></navPoint>
  <navPoint id="n2"><navLabel><text>2. Zweites</text></navLabel><content src="Text/a.xhtml#k2"/></navPoint>
  <navPoint id="n3"><navLabel><text>Nachwort</text></navLabel><content src="Text/b.xhtml"/></navPoint>
  <navPoint id="n4"><navLabel><text>Impressum</text></navLabel><content src="Text/imp.xhtml"/></navPoint>
</navMap></ncx>''',
    'OEBPS/Text/a.xhtml': '''<html><body>
<p>[zur Inhaltsübersicht]</p><h1>I. Grundlagen</h1>
<h2 id="k1">1. Erstes</h2>${para('alpha')}
<h2 id="k2">2. Zweites</h2>${para('beta')}
</body></html>''',
    'OEBPS/Text/b.xhtml':
        '<html><body><h1>Nachwort</h1>${para('gamma')}</body></html>',
    'OEBPS/Text/imp.xhtml':
        '<html><body><h1>Impressum</h1>${para('verlag')}</body></html>',
  };
  final archive = Archive();
  files.forEach((name, content) {
    final data = utf8.encode(content);
    archive.addFile(ArchiveFile(name, data.length, data));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

CorpusSection _section(String id, String text) => CorpusSection(
      id: id,
      title: 'Kapitel $id',
      text: text,
      addedAt: DateTime(2026, 12, 1),
    );

Attempt _attempt(String sectionId, Rating rating) => Attempt(
      at: DateTime(2026, 12, 1),
      question: 'Frage zu $sectionId',
      transcript: '',
      confirmed: '',
      gap: '',
      rating: rating,
      sectionId: sectionId,
    );

void main() {
  group('EpubImporter', () {
    test('zerlegt entlang des Inhaltsverzeichnisses, auch per Anker', () {
      final book = EpubImporter.parse(_epub());
      expect(book.title, 'Ein Testbuch');
      expect(book.author, 'Anna Autorin');
      expect(book.chapters.map((c) => c.title), [
        'I. Grundlagen › 1. Erstes',
        'I. Grundlagen › 2. Zweites',
        'Nachwort',
      ]);
      expect(book.chapters[0].text, contains('alpha'));
      expect(book.chapters[0].text, isNot(contains('beta')));
      expect(book.chapters[1].text, contains('beta'));
      expect(book.chapters[2].text, contains('gamma'));
    });

    test('Impressum und Navigationsreste fallen weg', () {
      final book = EpubImporter.parse(_epub());
      final all = book.chapters.map((c) => c.text).join();
      expect(all, isNot(contains('verlag')));
      expect(all, isNot(contains('[zur Inhaltsübersicht]')));
    });

    test('Müll wird zu einer verständlichen Meldung', () {
      expect(
        () => EpubImporter.parse(Uint8List.fromList([1, 2, 3])),
        throwsA(isA<EpubException>()),
      );
    });
  });

  group('pickFocusSection', () {
    final sections = [
      _section('a', 'A'),
      _section('b', 'B'),
      _section('c', 'C'),
    ];

    test('ohne Historie: das erste Kapitel', () {
      expect(pickFocusSection(sections, const []).id, 'a');
    });

    test('dann das nächste noch nicht gefragte', () {
      final history = [_attempt('a', Rating.solid)];
      expect(pickFocusSection(sections, history).id, 'b');
    });

    test('„nochmal“ geht vor – aber nicht direkt hintereinander', () {
      final history = [
        _attempt('a', Rating.again),
        _attempt('b', Rating.solid),
      ];
      expect(pickFocusSection(sections, history).id, 'a');

      final justNow = [_attempt('a', Rating.again)];
      expect(pickFocusSection(sections, justNow).id, 'b');
    });

    test('die laufende Frage zählt beim Vorausladen schon mit', () {
      expect(
        pickFocusSection(sections, const [], pendingSectionId: 'a').id,
        'b',
      );
    });

    test('alles gefragt: wackelig vor dem, was saß', () {
      final history = [
        _attempt('a', Rating.shaky),
        _attempt('b', Rating.solid),
        _attempt('c', Rating.solid),
      ];
      expect(pickFocusSection(sections, history).id, 'a');
    });
  });

  test('Lesestand begrenzt, woraus gefragt wird', () {
    final thread = Thread(
      id: 'b1',
      title: 'Buch',
      createdAt: DateTime(2026, 12, 1),
      source: ThreadSource.book,
      readUpTo: 1,
      sections: [_section('a', 'Gelesen.'), _section('b', 'Ungelesen.')],
    );
    expect(thread.readableSections.map((s) => s.id), ['a']);
    expect(thread.readableCorpus, isNot(contains('Ungelesen')));
    expect(thread.copyWith(readUpTo: 0).isReady, isFalse);
    final back = Thread.fromJson(thread.toJson());
    expect(back.isBook, isTrue);
    expect(back.readUpTo, 1);
  });

  test('im Buchmodus steht genau ein Kapitel im Prompt', () async {
    SharedPreferences.setMockInitialValues({'grasp_gemini_key': 'test-key'});
    final prefs = await SharedPreferences.getInstance();
    String? prompt;
    final gemini = GeminiService(
      client: GeminiClient(
        keys: ApiKeys(prefs),
        client: MockClient((request) async {
          prompt = request.body;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'question': 'Warum B?',
                          'keyPoints': ['weil'],
                          'focus': 'B',
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      ),
    );

    final question = await gemini.nextQuestion(
      corpus: 'egal',
      history: [_attempt('a', Rating.solid)],
      book: BookContext(
        title: 'Buch',
        readable: [_section('a', 'TEXT-A'), _section('b', 'TEXT-B')],
      ),
    );

    expect(question.sectionId, 'b');
    expect(prompt, contains('TEXT-B'));
    expect(prompt, isNot(contains('TEXT-A')));
    expect(prompt, contains('Kapitel a'), reason: 'Inhaltsverzeichnis');
  });
}
