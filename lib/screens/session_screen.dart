import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/corpus_section.dart';
import '../models/pending_turn.dart';
import '../models/question.dart';
import '../models/thread.dart';
import '../providers/library_provider.dart';
import '../providers/session_provider.dart';
import '../services/api_keys.dart';
import '../services/deepgram_stt_service.dart';
import '../services/discovery_service.dart';
import '../services/gemini_service.dart';
import '../services/question_prefetcher.dart';
import '../theme/app_theme.dart';
import '../widgets/error_block.dart';
import '../widgets/feedback_card.dart';
import '../widgets/live_transcript.dart';
import '../widgets/mic_button.dart';
import '../widgets/rating_bar.dart';
import 'section_screen.dart';

/// Der Erklär-Loop für einen Thread.
class SessionScreen extends StatelessWidget {
  const SessionScreen({super.key, required this.threadId});

  final String threadId;

  @override
  Widget build(BuildContext context) {
    final library = context.read<LibraryProvider>();
    final thread = library.threadById(threadId);
    if (thread == null) return const Scaffold(body: SizedBox.shrink());

    return ChangeNotifierProvider(
      create: (_) => SessionProvider(
        thread: thread,
        library: library,
        stt: DeepgramSttService(apiKey: context.read<ApiKeys>().deepgram),
        gemini: context.read<GeminiService>(),
        discovery: context.read<DiscoveryService>(),
        prefetcher: context.read<QuestionPrefetcher?>(),
      ),
      child: _SessionView(threadId: threadId),
    );
  }
}

class _SessionView extends StatelessWidget {
  const _SessionView({required this.threadId});

  final String threadId;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionProvider>();
    // Der Corpus kann während der Session wachsen – deshalb hier frisch aus
    // der Bibliothek und nicht aus dem Konstruktor.
    final thread = context.watch<LibraryProvider>().threadById(threadId);
    if (thread == null) return const Scaffold(body: SizedBox.shrink());

    return Scaffold(
      appBar: AppBar(
        title: Text(thread.title, style: AppTheme.title.copyWith(fontSize: 17)),
        actions: [
          if (session.phase != SessionPhase.done && session.answered > 0)
            Padding(
              padding: const EdgeInsets.only(right: 20),
              child: Center(
                child: Text(
                  '${session.answered} erklärt',
                  style: AppTheme.caption,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: session.phase == SessionPhase.done
            ? _DoneView(thread: thread, session: session)
            : _LoopView(session: session),
      ),
    );
  }
}

class _LoopView extends StatelessWidget {
  const _LoopView({required this.session});

  final SessionProvider session;

  @override
  Widget build(BuildContext context) {
    final question = session.question;

    if (question == null) {
      return _Searching(session: session);
    }

    // Mic und Knöpfe folgen direkt auf die Frage, statt am unteren Rand zu
    // kleben – sonst klafft zwischen Frage und Mikrofon ein leerer Block.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (session.isGuessing && question.anchor.isNotEmpty) ...[
            Text(question.anchor, style: AppTheme.bodyMuted),
            const SizedBox(height: 18),
          ],
          Text(question.text, style: AppTheme.question),
          if (session.revealed) ...[
            const SizedBox(height: 30),
            _RevealedThreads(question: question),
            _Extras(session: session),
            if (session.phase == SessionPhase.rating)
              _MoreRow(session: session, offers: const []),
          ] else if (!session.feedback.isEmpty) ...[
            const SizedBox(height: 30),
            FeedbackCard(
              confirmed: session.feedback.confirmed,
              gap: session.feedback.gap,
              confirmedLabel: session.isGuessing ? 'DEIN GEDANKE' : 'DAS SASS',
              gapLabel: switch ((session.isGuessing, question.contested)) {
                (_, true) => 'SO SEHEN ES ANDERE',
                (true, false) => 'SO HING ES ZUSAMMEN',
                (false, false) => 'EIN FADEN FEHLTE NOCH',
              },
            ),
            _Extras(session: session),
            if (session.phase == SessionPhase.rating)
              _MoreRow(session: session, offers: session.feedback.offers),
          ] else if (session.phase == SessionPhase.responding) ...[
            const SizedBox(height: 30),
            const _Waiting(label: 'Ich hör dir noch nach …'),
          ],
          const SizedBox(height: 28),
          _Controls(session: session),
        ],
      ),
    );
  }
}

/// Zwischen zwei Fragen. Die nächste steht nicht im Vorrat – sie entsteht
/// gerade aus dem Corpus und dem, was schon erklärt wurde.
class _Searching extends StatelessWidget {
  const _Searching({required this.session});

  final SessionProvider session;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: session.error != null
            ? ErrorBlock(message: session.error!, onRetry: session.retry)
            : const _Waiting(
                label: 'Ich such die nächste Frage …',
                centered: true,
              ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.label, this.centered = false});

  final String label;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment:
          centered ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 1.6,
            color: AppTheme.thread,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(child: Text(label, style: AppTheme.bodyMuted)),
      ],
    );
  }
}

/// Fluchtweg-Ansicht: die Fäden aus dem Material, ohne Vorwurf.
class _RevealedThreads extends StatelessWidget {
  const _RevealedThreads({required this.question});

  final Question question;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'DIE FÄDEN AUS DEINEM MATERIAL',
          style: AppTheme.label.copyWith(color: AppTheme.thread),
        ),
        const SizedBox(height: 14),
        for (final point in question.keyPoints)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10, right: 12),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.thread,
                    ),
                  ),
                ),
                Expanded(child: Text(point, style: AppTheme.body)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Die Vertiefungen unter der Rückmeldung – was nachgefragt wurde und was
/// die App dazu geschrieben hat.
class _Extras extends StatelessWidget {
  const _Extras({required this.session});

  final SessionProvider session;

  @override
  Widget build(BuildContext context) {
    if (session.extras.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final extra in session.extras) ...[
          const SizedBox(height: 28),
          _ExtraBlock(extra: extra),
        ],
      ],
    );
  }
}

class _ExtraBlock extends StatelessWidget {
  const _ExtraBlock({required this.extra});

  final Elaboration extra;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Container(
                width: 18,
                height: 1,
                color: AppTheme.thread.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                extra.label.toUpperCase(),
                style: AppTheme.label.copyWith(color: AppTheme.thread),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (extra.text.isEmpty)
          const _Waiting(label: 'Moment …')
        else
          Text(extra.text, style: AppTheme.body),
      ],
    );
  }
}

/// Nachfragen: die Vertiefungen aus der Rückmeldung als Chips, darunter ein
/// Feld für alles andere. Erklären, nicht prüfen – die Einschätzung bleibt
/// darunter erreichbar.
class _MoreRow extends StatefulWidget {
  const _MoreRow({required this.session, required this.offers});

  final SessionProvider session;
  final List<String> offers;

  @override
  State<_MoreRow> createState() => _MoreRowState();
}

class _MoreRowState extends State<_MoreRow> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send([String? text]) async {
    final ask = (text ?? _controller.text).trim();
    if (ask.isEmpty || widget.session.elaborating) return;
    _controller.clear();
    FocusScope.of(context).unfocus();
    await widget.session.askMore(ask);
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.session.elaborating;
    // Was schon nachgefragt wurde, wird nicht nochmal angeboten.
    final asked = widget.session.extras.map((e) => e.label).toSet();
    final offers = widget.offers.where((o) => !asked.contains(o)).toList();

    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('MEHR DAZU?', style: AppTheme.label),
          if (offers.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final offer in offers)
                  ActionChip(
                    label: Text(offer),
                    labelStyle: AppTheme.body.copyWith(
                      fontSize: 14,
                      color: busy ? AppTheme.muted : AppTheme.text,
                    ),
                    backgroundColor: AppTheme.surface,
                    side: BorderSide(
                      color: AppTheme.thread.withValues(alpha: 0.35),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    onPressed: busy ? null : () => _send(offer),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    style: AppTheme.body.copyWith(fontSize: 15),
                    cursorColor: AppTheme.thread,
                    enabled: !busy,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Frag nach …',
                      hintStyle: AppTheme.bodyMuted.copyWith(fontSize: 15),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                  color: AppTheme.thread,
                  disabledColor: AppTheme.faint,
                  onPressed: busy ? null : _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.session});

  final SessionProvider session;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (session.error != null) ...[
          Text(
            session.error!,
            textAlign: TextAlign.center,
            style: AppTheme.caption.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
          const SizedBox(height: 14),
        ],
        switch (session.phase) {
          SessionPhase.asking ||
          SessionPhase.recording =>
            _RecordControls(session: session),
          SessionPhase.responding => const SizedBox(height: 8),
          SessionPhase.rating => RatingBar(onRate: session.rate),
          SessionPhase.generating ||
          SessionPhase.done =>
            const SizedBox.shrink(),
        },
      ],
    );
  }
}

class _RecordControls extends StatelessWidget {
  const _RecordControls({required this.session});

  final SessionProvider session;

  @override
  Widget build(BuildContext context) {
    final recording = session.phase == SessionPhase.recording;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Der Mitlauf-Text braucht seinen Platz nur, solange aufgenommen wird;
        // davor soll die Frage den Raum haben.
        if (recording) LiveTranscript(text: session.liveText),
        MicButton(
          isRecording: recording,
          level: session.level,
          onTap: recording ? session.stopAndSubmit : session.startRecording,
        ),
        Text(
          recording
              ? 'Tipp, wenn du fertig bist'
              : session.isGuessing
                  ? "Rate ruhig, auch wenn du's nicht weißt"
                  : 'Erklär es mir laut',
          style: AppTheme.caption,
          textAlign: TextAlign.center,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Immer sichtbar, nie mit Schuld belegt: der Fluchtweg ist der
            // Regler, mit dem der Nutzer seinen eigenen Schwierigkeitsgrad
            // findet.
            Flexible(
              child: TextButton(
                onPressed: session.reveal,
                child: Text(
                  "Weiß nicht – sag's mir",
                  textAlign: TextAlign.center,
                  style: AppTheme.body.copyWith(
                    fontSize: 14,
                    color: AppTheme.muted,
                  ),
                ),
              ),
            ),
            Text('·', style: AppTheme.caption),
            // Ohne Warteschlange endet die Session nicht von selbst – hier
            // hört sie auf, wann der Nutzer will.
            Flexible(
              child: TextButton(
                onPressed: session.finish,
                child: Text(
                  "Für heute reicht's",
                  textAlign: TextAlign.center,
                  style: AppTheme.body.copyWith(
                    fontSize: 14,
                    color: AppTheme.muted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Sessionende – und die Einladung weiterzugehen: rein in einen Teilaspekt
/// oder raus in den Kontext. Angenommen, wächst der Corpus dieses Threads;
/// ignoriert, kostet es nichts. Die Angebote hat der Provider schon während
/// des letzten Zugs geholt.
class _DoneView extends StatelessWidget {
  const _DoneView({required this.thread, required this.session});

  final Thread thread;
  final SessionProvider session;

  void _accept(BuildContext context, TopicSuggestion offer) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => SectionScreen(
          threadId: thread.id,
          offer: offer.title,
          direction: offer.direction ?? ZoomDirection.inward,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final answered = session.answered;
    final offers = session.zoomOffers;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Text(
          answered == 0 ? 'Kein Faden geworden.' : 'Das war\'s für heute.',
          style: AppTheme.question.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 12),
        Text(
          answered == 0
              ? 'Auch gut. Der Stoff läuft nicht weg.'
              : answered == 1
                  ? 'Ein Faden erklärt. Der nächste wartet.'
                  : '$answered Fäden erklärt.',
          style: AppTheme.bodyMuted,
        ),
        const SizedBox(height: 30),
        if (session.zoomLoading)
          const _Waiting(label: 'Wo könnte es weitergehen …'),
        if (offers.isNotEmpty) ...[
          Text('WO ES WEITERGEHT', style: AppTheme.label),
          const SizedBox(height: 12),
          for (final offer in offers) ...[
            _OfferTile(offer: offer, onTap: () => _accept(context, offer)),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            TextButton(
              onPressed: session.resume,
              child: Text(
                'Noch eine Frage',
                style: AppTheme.body.copyWith(color: AppTheme.thread),
              ),
            ),
            Text('·', style: AppTheme.caption),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Zurück',
                style: AppTheme.body.copyWith(
                  fontSize: 15,
                  color: AppTheme.muted,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({required this.offer, required this.onTap});

  final TopicSuggestion offer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final outward = offer.direction == ZoomDirection.outward;
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    outward
                        ? Icons.open_in_full_rounded
                        : Icons.close_fullscreen_rounded,
                    size: 13,
                    color: AppTheme.thread,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    outward ? 'DRUMHERUM' : 'TIEFER',
                    style: AppTheme.label.copyWith(color: AppTheme.thread),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(offer.title, style: AppTheme.body),
              const SizedBox(height: 6),
              Text(offer.teaser, style: AppTheme.caption),
            ],
          ),
        ),
      ),
    );
  }
}
