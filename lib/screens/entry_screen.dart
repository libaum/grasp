import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/category.dart';
import '../models/corpus_section.dart';
import '../models/thread.dart';
import '../providers/library_provider.dart';
import '../providers/suggestion_cache.dart';
import '../services/discovery_service.dart';
import '../services/epub_importer.dart';
import '../services/question_prefetcher.dart';
import '../theme/app_theme.dart';
import '../widgets/error_block.dart';
import '../widgets/mode_sheet.dart';
import '../widgets/primary_button.dart';
import 'briefing_screen.dart';
import 'reading_progress_screen.dart';
import 'session_screen.dart';

/// Ab hier wird ein Ding aus dem Text: darunter ist es eine Absicht oder eine
/// Frage, darüber ist es der Corpus selbst.
const int corpusThreshold = 200;

/// Der eine Eingang. Was der Nutzer im Kopf hat, kommt hier rein – eine große
/// Absicht, eine konkrete Frage oder ein ganzer Artikel. Er soll nicht vorab
/// entscheiden müssen, was davon es ist; das ändert nur, wie groß der
/// Startkorpus ausfällt.
///
/// Darunter, für den Kaltstart ohne eigene Idee: Kategorien mit Vorschlägen.
class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key, this.focusInput = false});

  /// Tastatur sofort auf. Nur wenn der Nutzer auf das Feld der Home-Karte
  /// getippt hat – wer daneben tippt, will eher die Vorschläge sehen.
  final bool focusInput;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  final _inputController = TextEditingController();

  String? _category;

  /// Konkret oder groß – gilt für die geöffnete Kategorie, bleibt beim
  /// Wechsel der Kategorie stehen.
  SuggestionScope _scope = SuggestionScope.specific;
  List<TopicSuggestion> _suggestions = [];
  bool _loading = false;

  /// Ein eingefügter Text wird gerade angelegt.
  bool _preparing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Der Knopf hängt daran, ob überhaupt etwas dasteht.
    _inputController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  /// Absenden. Die Länge entscheidet, was passiert – nicht der Nutzer.
  Future<void> _submit() async {
    final input = _inputController.text.trim();
    if (input.isEmpty || _preparing) return;

    if (input.length >= corpusThreshold) {
      await _startFromText(input);
      return;
    }

    final blind = await askLearningMode(context, input);
    if (blind == null || !mounted) return;
    // Ersetzen statt schichten: das Briefing ersetzt sich später selbst durch
    // die Session, und Zurück soll dann auf die Bibliothek führen – nicht
    // zurück in dieses Feld.
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => BriefingScreen(input: input, blind: blind),
      ),
    );
  }

  /// Ein Buch als EPUB: jedes Kapitel wird eine Sektion, danach fragt die
  /// App, wie weit gelesen ist – gefragt wird nur bis dahin.
  Future<void> _importEpub() async {
    if (_preparing) return;
    final picked = await FilePicker.pickFiles(
      // Nicht auf .epub filtern: manche Android-Dateiauswahlen kennen den
      // Typ nicht und zeigen dann gar nichts an.
      type: FileType.any,
    );
    final file = picked.firstOrNull;
    if (file == null || !mounted) return;
    if (!file.name.toLowerCase().endsWith('.epub')) {
      setState(() => _error = 'Das ist keine EPUB-Datei (${file.name}).');
      return;
    }

    setState(() {
      _preparing = true;
      _error = null;
    });
    try {
      final bytes = await file.readAsBytes();
      // Ein Buch zu zerlegen dauert einen Moment – nicht im UI-Thread.
      final book = await compute(EpubImporter.parse, bytes);
      final id = const Uuid().v4();
      final now = DateTime.now();
      final thread = Thread(
        id: id,
        title: book.author.isEmpty ? book.title : '${book.title} – ${book.author}',
        createdAt: now,
        source: ThreadSource.book,
        readUpTo: 0,
        sections: [
          for (var i = 0; i < book.chapters.length; i++)
            CorpusSection(
              id: '$id-k$i',
              title: book.chapters[i].title,
              text: book.chapters[i].text,
              addedAt: now,
            ),
        ],
      );
      if (!mounted) return;
      await context.read<LibraryProvider>().addThread(thread);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              ReadingProgressScreen(threadId: id, afterImport: true),
        ),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _preparing = false;
      });
    }
  }

  /// Eingefügter Text ist der Corpus. Es gibt nichts vorzusortieren – die
  /// Fragen entstehen erst in der Session –, also geht es direkt los. Der
  /// Titel kommt im Hintergrund nach; bis dahin steht die erste Zeile da.
  Future<void> _startFromText(String corpus) async {
    setState(() {
      _preparing = true;
      _error = null;
    });

    try {
      final id = const Uuid().v4();
      final now = DateTime.now();
      final provisional = provisionalTitle(corpus);
      final thread = Thread(
        id: id,
        title: provisional,
        createdAt: now,
        source: ThreadSource.pasted,
        sections: [
          CorpusSection(
            id: '$id-start',
            title: provisional,
            text: corpus,
            addedAt: now,
          ),
        ],
      );
      final library = context.read<LibraryProvider>();
      final discovery = context.read<DiscoveryService>();
      await library.addThread(thread);
      if (!mounted) return;
      unawaited(context.read<QuestionPrefetcher?>()?.prefetch(id));

      unawaited(
        discovery
            .titleFor(corpus)
            .then((title) => library.renameThread(id, title))
            .catchError((Object _) {}),
      );

      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => SessionScreen(threadId: id)),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _preparing = false;
      });
    }
  }

  /// Kategorie öffnen: was schon erzeugt wurde, wird gezeigt – erst wenn zu
  /// dieser Kategorie noch nichts da ist, wird generiert.
  Future<void> _open(String category) async {
    final cached = context.read<SuggestionCache>().forCategory(
          category,
          scope: _scope,
        );
    setState(() {
      _category = category;
      _error = null;
      _suggestions = cached ?? [];
    });
    if (cached == null || cached.isEmpty) await _generate(category);
  }

  /// Zwischen konkret und groß wechseln – gleiche Regel wie beim Öffnen:
  /// Gemerktes wird gezeigt, generiert wird nur, wenn nichts da ist.
  Future<void> _switchScope(SuggestionScope scope) async {
    if (scope == _scope || _loading) return;
    _scope = scope;
    await _open(_category!);
  }

  /// Neue Vorschläge anfordern. Was schon mal dran war, kommt über `exclude`
  /// nicht nochmal.
  Future<void> _generate(String category) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final cache = context.read<SuggestionCache>();
    final scope = _scope;
    final exclude = [
      ...context.read<LibraryProvider>().threads.map((t) => t.title),
      ...cache.seenTitles(category, scope: scope),
    ];

    try {
      final suggestions = await context.read<DiscoveryService>().suggestTopics(
            category: category,
            scope: scope,
            exclude: exclude,
          );
      if (!mounted) return;
      await cache.put(category, suggestions, scope: scope);
      if (!mounted) return;
      // Hat der Nutzer inzwischen umgeschaltet, gehört das Ergebnis nicht
      // mehr auf den Schirm – gemerkt ist es trotzdem.
      if (scope != _scope || category != _category) return;
      setState(() {
        _suggestions = suggestions;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pick(TopicSuggestion suggestion) async {
    final blind = await askLearningMode(context, suggestion.title);
    if (blind == null || !mounted) return;

    // Angefangenes liegt ab jetzt in der Bibliothek, nicht mehr im Vorschlag.
    await context.read<SuggestionCache>().remove(
          _category!,
          suggestion.title,
          scope: _scope,
        );
    if (!mounted) return;

    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => BriefingScreen(input: suggestion.title, blind: blind),
      ),
    );
  }

  /// Von der Vorschlagsliste zurück – ein Schritt, nicht gleich raus.
  void _backToEntry() {
    setState(() {
      _category = null;
      _suggestions = [];
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final inSuggestions = _category != null;

    return PopScope(
      // Solange eine Kategorie offen ist, fängt der Screen das Zurück selbst
      // ab, statt bis zur Themenliste durchzufallen.
      canPop: !inSuggestions,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToEntry();
      },
      child: Scaffold(
        appBar: AppBar(
          title: _category == null ? null : Text(_category!),
          leading: inSuggestions
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: _backToEntry,
                )
              : null,
        ),
        body: SafeArea(
          child: inSuggestions ? _buildSuggestions() : _buildEntry(),
        ),
      ),
    );
  }

  Widget _buildEntry() {
    final hasInput = _inputController.text.trim().isNotEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppTheme.gutter, 0, AppTheme.gutter, 36),
      children: [
        Text('Was willst du durchdringen?', style: AppTheme.display),
        const SizedBox(height: 20),
        TextField(
          controller: _inputController,
          style: AppTheme.body,
          maxLines: 8,
          minLines: 4,
          autofocus: widget.focusInput,
          enabled: !_preparing,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Eine Absicht, eine konkrete Frage – oder füg einen '
                'Artikel, ein Kapitel, deine Notizen ein.',
          ),
        ),
        const SizedBox(height: 12),
        if (_error != null && !_loading)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ErrorBlock(message: _error!, onRetry: _submit),
          ),
        _SubmitRow(
          preparing: _preparing,
          enabled: hasInput && !_preparing,
          long: _inputController.text.trim().length >= corpusThreshold,
          onSubmit: _submit,
        ),
        const SizedBox(height: 16),
        _ImportTile(onTap: _preparing ? null : _importEpub),
        const SizedBox(height: 36),
        Text('ODER LASS DIR WAS VORSCHLAGEN', style: AppTheme.label),
        const SizedBox(height: 14),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // Feste Höhe statt Seitenverhältnis, und sie wächst mit der
          // Systemschriftgröße mit – sonst läuft die Kachel unten über.
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent:
                164 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
          ),
          children: [
            for (final (i, category) in LearningCategory.all.indexed)
              _CategoryTile(
                category: category,
                tint: AppTheme.pastel(i),
                onTap: _preparing ? null : () => _open(category.name),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSuggestions() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppTheme.gutter, 4, AppTheme.gutter, 16),
          child: _ScopeToggle(scope: _scope, onChanged: _switchScope),
        ),
        Expanded(child: _buildSuggestionList()),
      ],
    );
  }

  Widget _buildSuggestionList() {
    if (_loading && _suggestions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(height: 18),
            Text('Ich such was Gutes …', style: AppTheme.bodyMuted),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.gutter),
          child: ErrorBlock(
            message: _error!,
            retryLabel: 'Nochmal',
            onRetry: () => _generate(_category!),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
          AppTheme.gutter, 0, AppTheme.gutter, 36),
      itemCount: _suggestions.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        if (i == _suggestions.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SecondaryButton(
              label: _loading ? 'Moment …' : 'Andere Vorschläge',
              icon: Icons.refresh_rounded,
              onPressed: _loading ? null : () => _generate(_category!),
            ),
          );
        }
        return _SuggestionTile(
          suggestion: _suggestions[i],
          onTap: () => _pick(_suggestions[i]),
        );
      },
    );
  }
}

/// Konkret oder groß: zwei Größen von Vorschlägen als Segmentschalter.
class _ScopeToggle extends StatelessWidget {
  const _ScopeToggle({required this.scope, required this.onChanged});

  final SuggestionScope scope;
  final ValueChanged<SuggestionScope> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHigh,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall + 4),
      ),
      child: Row(
        children: [
          for (final option in SuggestionScope.values)
            _ScopeChip(
              label: option.label,
              hint: option == SuggestionScope.broad
                  ? 'ein Thema für Wochen'
                  : 'ein Zusammenhang für heute',
              selected: option == scope,
              onTap: () => onChanged(option),
            ),
        ],
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
    required this.label,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: selected ? AppTheme.surface : null,
            borderRadius: AppTheme.roundedSmall,
            boxShadow: selected ? AppTheme.softShadow : null,
          ),
          child: Column(
            children: [
              Text(
                label,
                maxLines: 1,
                style: AppTheme.semibold.copyWith(
                  fontSize: 14,
                  color: selected ? AppTheme.text : AppTheme.muted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.caption.copyWith(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Der Absende-Knopf, flankiert vom Hinweis, was gleich passiert. Kurz =
/// Briefing, lang = das ist schon der Stoff.
class _SubmitRow extends StatelessWidget {
  const _SubmitRow({
    required this.preparing,
    required this.enabled,
    required this.long,
    required this.onSubmit,
  });

  final bool preparing;
  final bool enabled;
  final bool long;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final hint = preparing
        ? 'Ich seh mir das an …'
        : !enabled
            ? 'Kurz: ich schreib dir den Stoff. Lang: das ist der Stoff.'
            : long
                ? 'Das ist schon der Stoff – es geht direkt los.'
                : 'Ich schreib dir erst den Stoff dazu.';
    return Row(
      children: [
        Expanded(
          child: Text(hint, style: AppTheme.caption),
        ),
        const SizedBox(width: 16),
        if (preparing)
          const SizedBox(
            width: 48,
            height: 48,
            child: Padding(
              padding: EdgeInsets.all(13),
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          )
        else
          FilledButton(
            onPressed: enabled ? onSubmit : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size(96, 48),
              padding: const EdgeInsets.symmetric(horizontal: 20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Los', maxLines: 1),
                SizedBox(width: 6),
                Icon(Icons.arrow_forward_rounded, size: 18),
              ],
            ),
          ),
      ],
    );
  }
}

/// Ein ganzes Buch statt eines Texts.
class _ImportTile extends StatelessWidget {
  const _ImportTile({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: AppTheme.card(shadow: false),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: AppTheme.rounded,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.pastel(1),
                    borderRadius: AppTheme.roundedSmall,
                  ),
                  child: const Icon(
                    Icons.menu_book_rounded,
                    size: 21,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Buch importieren',
                        style: AppTheme.title.copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'EPUB – gefragt wird Kapitel für Kapitel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.caption,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppTheme.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.tint,
    required this.onTap,
  });

  final LearningCategory category;
  final Color tint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: tint,
      borderRadius: AppTheme.rounded,
      child: InkWell(
        borderRadius: AppTheme.rounded,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppTheme.surface.withValues(alpha: 0.75),
                  shape: BoxShape.circle,
                ),
                child: Icon(category.icon, size: 20, color: AppTheme.text),
              ),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      category.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.title.copyWith(fontSize: 15, height: 1.25),
                    ),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Text(
                        category.hint,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.caption.copyWith(
                          fontSize: 12.5,
                          color: AppTheme.text.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({required this.suggestion, required this.onTap});

  final TopicSuggestion suggestion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: AppTheme.card(),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: AppTheme.rounded,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 14, 18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        suggestion.title,
                        style: AppTheme.title.copyWith(fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      Text(suggestion.teaser, style: AppTheme.caption),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const Icon(Icons.chevron_right_rounded, color: AppTheme.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Die erste Zeile des eingefügten Texts, gekürzt – steht als Titel, bis
/// der richtige aus dem Hintergrund kommt.
String provisionalTitle(String corpus, {int max = 60}) {
  final line = corpus
      .split('\n')
      .map((l) => l.trim())
      .firstWhere((l) => l.isNotEmpty, orElse: () => 'Ohne Titel');
  if (line.length <= max) return line;
  final cut = line.substring(0, max);
  final space = cut.lastIndexOf(' ');
  return '${(space > 20 ? cut.substring(0, space) : cut).trimRight()} …';
}
