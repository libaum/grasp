import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

/// Ein Kapitel, wie es aus der EPUB kommt: Titel (mit Pfad, z. B.
/// „Teil A › I. Die Anatomie einer Nachricht“) und reiner Text.
class ImportedChapter {
  const ImportedChapter({required this.title, required this.text});
  final String title;
  final String text;
}

class ImportedBook {
  const ImportedBook({
    required this.title,
    required this.author,
    required this.chapters,
  });

  final String title;
  final String author;
  final List<ImportedChapter> chapters;

  int get length => chapters.fold(0, (sum, c) => sum + c.text.length);
}

class EpubException implements Exception {
  EpubException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Liest eine EPUB (2 oder 3) und zerlegt sie entlang des
/// Inhaltsverzeichnisses in Kapitel.
///
/// Warum das Inhaltsverzeichnis und nicht die Dateien: Verlage packen mal ein
/// Kapitel pro Datei, mal zehn in eine, mal eins über drei. Das
/// Inhaltsverzeichnis ist die Gliederung, die der Autor gemeint hat. Jeder
/// Eintrag zeigt auf eine Datei und optional einen Anker darin; ein Kapitel
/// reicht von seinem Anker bis zum Anker des nächsten Eintrags, auch über
/// Dateigrenzen hinweg.
///
/// Einträge ohne eigenen Text (etwa „Teil A“, direkt gefolgt von „I.“)
/// verschwinden nicht, sie wandern als Pfad in den Titel des nächsten
/// Kapitels. Sehr kleine Stücke (unter [minChars]) werden an das vorige
/// gehängt, damit kein Kapitel aus einer Überschrift und zwei Sätzen besteht.
class EpubImporter {
  EpubImporter._();

  static const int minChars = 600;

  /// Einträge, die kein Lernstoff sind.
  static final RegExp _skipTitle = RegExp(
    r'^(inhalt|inhaltsverzeichnis|contents|table of contents|impressum|'
    r'copyright|literatur|literaturverzeichnis|bibliographie|bibliography|'
    r'register|index|danksagung|anmerkungen|über (den|die) autor(in)?|'
    r'cover|titel|titelseite|title page)\b',
    caseSensitive: false,
  );

  static ImportedBook parse(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw EpubException('Das ist keine lesbare EPUB-Datei.');
    }

    String? read(String path) {
      final file = archive.findFile(path);
      if (file == null) return null;
      return utf8.decode(file.content as List<int>, allowMalformed: true);
    }

    if (archive.findFile('META-INF/encryption.xml') != null) {
      // Font-Verschleierung legt die Datei auch an – nur echtes DRM blockt.
      final enc = read('META-INF/encryption.xml') ?? '';
      if (!enc.contains('http://www.idpf.org/2008/embedding') &&
          !enc.contains('http://ns.adobe.com/pdf/enc#RC')) {
        throw EpubException(
          'Diese EPUB ist kopiergeschützt (DRM) und lässt sich nicht lesen.',
        );
      }
    }

    final container = read('META-INF/container.xml');
    if (container == null) {
      throw EpubException('Der EPUB fehlt ihr Inhaltsverzeichnis (container).');
    }
    final opfPath = XmlDocument.parse(container)
        .findAllElements('rootfile')
        .first
        .getAttribute('full-path');
    if (opfPath == null) throw EpubException('Kein OPF in der EPUB gefunden.');
    final opfText = read(opfPath);
    if (opfText == null) throw EpubException('OPF fehlt: $opfPath');
    final opf = XmlDocument.parse(opfText);
    final base = _dir(opfPath);

    String meta(String name) =>
        opf.findAllElements(name, namespace: '*').firstOrNull?.innerText
            .trim() ??
        '';

    // Manifest: id → (Pfad, Typ, Eigenschaften)
    final manifest = <String, ({String href, String type, String props})>{};
    for (final item in opf.findAllElements('item', namespace: '*')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id == null || href == null) continue;
      manifest[id] = (
        href: _join(base, Uri.decodeFull(href)),
        type: item.getAttribute('media-type') ?? '',
        props: item.getAttribute('properties') ?? '',
      );
    }

    final spine = <String>[
      for (final ref in opf.findAllElements('itemref', namespace: '*'))
        if (manifest[ref.getAttribute('idref')] case final m?) m.href,
    ];
    if (spine.isEmpty) throw EpubException('Die EPUB hat keinen Lesefluss.');

    final toc = _readToc(opf, manifest, read);

    // Jede Datei des Leseflusses als Folge von Textblöcken, mit den Ankern,
    // an denen ein Inhaltsverzeichnis-Eintrag beginnt.
    final wanted = <String, Set<String>>{};
    for (final e in toc) {
      (wanted[e.file] ??= {}).add(e.anchor ?? '');
    }

    final stream = <_Piece>[];
    for (final file in spine) {
      final source = read(file);
      if (source == null) continue;
      stream.add(_Piece.mark(file, ''));
      final doc = html_parser.parse(source);
      final body = doc.body;
      if (body == null) continue;
      _walk(body, file, wanted[file] ?? const {}, stream);
    }

    final chapters = toc.isEmpty
        ? _byFile(stream)
        : _byToc(stream, toc);

    final cleaned = _merge(
      chapters.where((c) => !_skipTitle.hasMatch(_leaf(c.title))).toList(),
    );
    if (cleaned.isEmpty) {
      throw EpubException('In der EPUB war kein Text zu finden.');
    }

    return ImportedBook(
      title: meta('title').isEmpty ? 'Unbenanntes Buch' : meta('title'),
      author: meta('creator'),
      chapters: cleaned,
    );
  }

  // --- Inhaltsverzeichnis --------------------------------------------------

  static List<_TocEntry> _readToc(
    XmlDocument opf,
    Map<String, ({String href, String type, String props})> manifest,
    String? Function(String) read,
  ) {
    // EPUB 3: nav-Dokument
    final nav = manifest.values.where((m) => m.props.contains('nav'));
    if (nav.isNotEmpty) {
      final source = read(nav.first.href);
      if (source != null) {
        final entries = _navEntries(source, _dir(nav.first.href));
        if (entries.isNotEmpty) return entries;
      }
    }
    // EPUB 2: NCX
    final spineEl = opf.findAllElements('spine', namespace: '*').firstOrNull;
    final ncxId = spineEl?.getAttribute('toc');
    final ncx = manifest[ncxId] ??
        manifest.values
            .where((m) => m.type == 'application/x-dtbncx+xml')
            .firstOrNull;
    if (ncx == null) return const [];
    final source = read(ncx.href);
    if (source == null) return const [];
    final doc = XmlDocument.parse(source);
    final navMap = doc.findAllElements('navMap', namespace: '*').firstOrNull;
    if (navMap == null) return const [];
    final out = <_TocEntry>[];
    void visit(XmlElement el, List<String> path) {
      for (final point in el.childElements.where((e) => e.localName == 'navPoint')) {
        final label = point
                .findAllElements('text', namespace: '*')
                .firstOrNull
                ?.innerText
                .trim() ??
            '';
        final src = point
            .findAllElements('content', namespace: '*')
            .firstOrNull
            ?.getAttribute('src');
        if (src != null) {
          out.add(_TocEntry.from(_dir(ncx.href), src, [...path, label]));
        }
        visit(point, [...path, label]);
      }
    }

    visit(navMap, const []);
    return out;
  }

  static List<_TocEntry> _navEntries(String source, String base) {
    final doc = html_parser.parse(source);
    final navs = doc.getElementsByTagName('nav');
    final toc = navs.firstWhere(
      (n) => (n.attributes['epub:type'] ?? n.attributes['type'] ?? '')
          .contains('toc'),
      orElse: () => navs.isEmpty ? dom.Element.tag('nav') : navs.first,
    );
    final out = <_TocEntry>[];
    void visit(dom.Element list, List<String> path) {
      for (final li in list.children.where((e) => e.localName == 'li')) {
        final a = li.children
            .where((e) => e.localName == 'a' || e.localName == 'span')
            .firstOrNull;
        final label = a?.text.trim() ?? '';
        final href = a?.attributes['href'];
        if (href != null) out.add(_TocEntry.from(base, href, [...path, label]));
        for (final sub in li.children.where((e) => e.localName == 'ol')) {
          visit(sub, [...path, label]);
        }
      }
    }

    for (final ol in toc.children.where((e) => e.localName == 'ol')) {
      visit(ol, const []);
    }
    return out;
  }

  // --- Text sammeln --------------------------------------------------------

  static const Set<String> _blocks = {
    'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'blockquote',
    'section', 'article', 'tr', 'pre', 'figcaption', 'dd', 'dt', 'br',
  };

  static void _walk(
    dom.Element el,
    String file,
    Set<String> anchors,
    List<_Piece> out,
  ) {
    final id = el.id;
    if (id.isNotEmpty && anchors.contains(id)) {
      out.add(_Piece.mark(file, id));
    }
    final name = el.localName ?? '';
    if (name == 'script' || name == 'style') return;
    for (final node in el.nodes) {
      if (node is dom.Text) {
        final t = node.text.replaceAll(RegExp(r'\s+'), ' ');
        if (t.trim().isNotEmpty) out.add(_Piece.text(t));
      } else if (node is dom.Element) {
        _walk(node, file, anchors, out);
      }
    }
    if (_blocks.contains(name)) out.add(const _Piece.text('\n'));
  }

  static List<ImportedChapter> _byToc(List<_Piece> stream, List<_TocEntry> toc) {
    // Position jedes Eintrags im Strom; Einträge ohne Treffer fallen weg.
    final positions = <int, _TocEntry>{};
    final used = <String>{};
    for (final entry in toc) {
      final key = '${entry.file}#${entry.anchor ?? ''}';
      if (used.contains(key)) continue;
      final at = stream.indexWhere(
        (p) => p.isMark && p.file == entry.file && p.anchor == (entry.anchor ?? ''),
      );
      if (at < 0) continue;
      used.add(key);
      positions[at] = entry;
    }
    final starts = positions.keys.toList()..sort();
    final out = <ImportedChapter>[];
    // Viele Inhaltsverzeichnisse sind flach: „I. Die Anatomie …“ und
    // „1. Sachinhalt“ stehen auf derselben Ebene. Dann wird jeder nicht
    // nummerierte Eintrag (römisch, „Teil …“, „Nachwort“) zum Elternteil der
    // folgenden nummerierten, damit „1. Sachinhalt“ nicht allein dasteht.
    String? parent;
    for (var i = 0; i < starts.length; i++) {
      final from = starts[i];
      final to = i + 1 < starts.length ? starts[i + 1] : stream.length;
      final text = _text(stream.sublist(from, to));
      final entry = positions[from]!;

      final String title;
      if (entry.path.length > 1) {
        // Echte Hierarchie: die letzten zwei Ebenen reichen zur Orientierung.
        final p = entry.path.where((e) => e.trim().isNotEmpty).toList();
        title = _title(p.length > 2 ? p.sublist(p.length - 2) : p);
      } else {
        final own = entry.path.isEmpty ? '' : entry.path.single.trim();
        if (_numbered.hasMatch(own) && parent != null) {
          title = '$parent › $own';
        } else {
          parent = own;
          title = own;
        }
      }
      // Nur eine Überschrift ohne Text: sie lebt als Elternteil weiter.
      if (text.length < 80) continue;
      out.add(ImportedChapter(title: title, text: text));
    }
    return out;
  }

  /// „1. Sachinhalt“, „2.3 Der Rest“ – nicht aber „I. Grundlagen“.
  static final RegExp _numbered = RegExp(r'^\d+(\.\d+)*\.?\s');

  static List<ImportedChapter> _byFile(List<_Piece> stream) {
    final out = <ImportedChapter>[];
    var start = 0;
    for (var i = 1; i <= stream.length; i++) {
      if (i == stream.length || (stream[i].isMark && stream[i].anchor == '')) {
        final text = _text(stream.sublist(start, i));
        if (text.isNotEmpty) {
          final firstLine = text.split('\n').first.trim();
          out.add(ImportedChapter(
            title: firstLine.length > 80
                ? '${firstLine.substring(0, 77)}…'
                : firstLine,
            text: text,
          ));
        }
        start = i;
      }
    }
    return out;
  }

  static List<ImportedChapter> _merge(List<ImportedChapter> chapters) {
    final out = <ImportedChapter>[];
    for (final c in chapters) {
      if (out.isNotEmpty && c.text.length < minChars) {
        final prev = out.removeLast();
        out.add(ImportedChapter(title: prev.title, text: '${prev.text}\n\n${c.text}'));
      } else {
        out.add(c);
      }
    }
    return out;
  }

  static String _text(List<_Piece> pieces) {
    final raw = pieces.where((p) => !p.isMark).map((p) => p.value).join();
    return raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !_navLine.hasMatch(l))
        .join('\n')
        .trim();
  }

  /// Navigationsreste wie „[zur Inhaltsübersicht]“ als eigene Zeile.
  static final RegExp _navLine = RegExp(r'^\[[^\]]{4,40}\]$');

  static String _title(List<String> path) =>
      path.where((p) => p.trim().isNotEmpty).join(' › ');

  static String _leaf(String title) => title.split(' › ').last.trim();

  static String _dir(String path) {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i + 1);
  }

  static String _join(String base, String href) {
    final parts = <String>[];
    for (final seg in '$base$href'.split('/')) {
      if (seg == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (seg.isNotEmpty && seg != '.') {
        parts.add(seg);
      }
    }
    return parts.join('/');
  }
}

class _TocEntry {
  _TocEntry(this.file, this.anchor, this.path);
  final String file;
  final String? anchor;
  final List<String> path;

  factory _TocEntry.from(String base, String src, List<String> path) {
    final hash = src.indexOf('#');
    final file = hash < 0 ? src : src.substring(0, hash);
    final anchor = hash < 0 ? null : src.substring(hash + 1);
    return _TocEntry(
      EpubImporter._join(base, Uri.decodeFull(file)),
      anchor == null || anchor.isEmpty ? null : anchor,
      path,
    );
  }
}

class _Piece {
  const _Piece.text(this.value)
      : isMark = false,
        file = '',
        anchor = '';
  const _Piece.mark(this.file, this.anchor)
      : isMark = true,
        value = '';
  final bool isMark;
  final String value;
  final String file;
  final String anchor;
}
