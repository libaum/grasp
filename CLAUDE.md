# Loom (Repo/Paket: grasp)

Arbeitsname der App ist **Loom** – so heißt sie überall, wo der Nutzer es
sieht (App-Titel, Startbildschirm, Web-Titel, Texte). Paket-ID, Repo-Name,
Web-URL, Speicherschlüssel (`grasp_*`), IndexedDB `grasp` und das
Sicherungsformat `grasp-backup` bleiben beim alten Namen: sie zu ändern
hieße, Installationen und gespeicherte Daten zu verlieren.


Android-Flutter-App zum Lernen von **Zusammenhängen** statt Fakten. Im Loop
erklärt der Nutzer eine Frage frei per Sprache, die App bestätigt, was saß, und
ergänzt **genau einen** fehlenden Faden. Danach schätzt der Nutzer sich selbst
ein; das steuert die Wiedervorlage.

Die Vokabel für ein Lernding ist **Thread** (`lib/models/thread.dart`): ein
Corpus plus die Erklär-Historie dazu. Kein Katalog von Themen, sondern
Zoom-Level – ein Thread wird tiefer, statt dass die Bibliothek breiter wird.

**Ein Eingang** (`entry_screen`): der Nutzer wirft rein, was er im Kopf hat.
Was daraus wird, entscheidet die Länge, nicht der Nutzer:

- **kurz** (< 200 Zeichen) = eine Absicht oder eine konkrete Frage → die App
  schreibt ein belegtes Briefing als Startkorpus; wie groß es geschnitten wird,
  entscheidet der Prompt (Absicht → Überblick, Frage → eng um die Frage).
- **lang** = das ist schon der Corpus (Artikel, Kapitel, Notizen) → Titel wird
  automatisch vergeben, es geht direkt in die Session.
- Darunter, für den Kaltstart ohne eigene Idee: die Kategorien mit Vorschlägen.
- **Buch importieren (EPUB)**: `EpubImporter` zerlegt entlang des
  Inhaltsverzeichnisses, jedes Kapitel wird eine `CorpusSection`
  (`ThreadSource.book`). Danach fragt `reading_progress_screen`, wie weit
  gelesen ist (`Thread.readUpTo`) – gefragt wird nur daraus.

Vor jedem generierten Thread wählt der Nutzer, wie er ran will: **erst lesen**
(Rekonstruktion) oder **blind raten** (Productive Failure, Spec 4.3). Blind gilt
nur für den ersten Durchgang – danach ist der Stoff berührt und es wird normal
rekonstruiert.

- Package / applicationId: `com.catchingcomets.grasp`
- Kein Backend. Alles lokal in `shared_preferences`, LLM- und STT-Calls gehen
  direkt aus der App raus.

## Build & Run — immer mit dart-defines

```bash
./install_debug.sh                # flutter run mit Keys
./install_release.sh              # Release-Build, installieren, starten
flutter run   --dart-define-from-file=dart_defines.json
flutter build apk --dart-define-from-file=dart_defines.json
flutter analyze
flutter test
```

Ohne `--dart-define-from-file` sind `GEMINI_API_KEY` und `DEEPGRAM_API_KEY`
leer; die App zeigt dann eine Meldung statt zu transkribieren oder zu antworten.

## Web

```bash
flutter run -d chrome        # bewusst OHNE dart-defines
flutter build web --release
```

Der Loop läuft im Browser genauso: `record` liefert dort PCM16 über
AudioWorklet, Deepgram authentifiziert sich über Websocket-Subprotokolle
(`['token', key]`), und die Gemini-REST-API erlaubt Cross-Origin-Aufrufe mit
`x-goog-api-key`. Mikrofon nur über HTTPS oder localhost.

Jeder Push auf `main` baut und veröffentlicht über GitHub Pages
(`.github/workflows/deploy-web.yml`, `--base-href /grasp/`).

## Secrets

- **Android**: `dart_defines.json` hält die echten Keys und ist **gitignored**.
  Nie committen, nie in Quelltext oder Chat pasten.
  `dart_defines.example.json` ist die committete Vorlage.
- **Web**: dort wird **nie** ein Schlüssel eingebaut – er stünde im
  ausgelieferten JavaScript und wäre öffentlich. Der Nutzer trägt ihn im
  `keys_screen` ein, `lib/services/api_keys.dart` legt ihn in
  `shared_preferences` (im Browser: localStorage) ab.
- `ApiKeys` löst in dieser Reihenfolge auf: was per `--dart-define` im Build
  steckt, sonst das Eingetragene. Deshalb sieht die Android-Version den
  Schlüssel-Screen gar nicht erst (`isBakedIn`).

## Fragen entstehen pro Zug, nicht im Vorrat

Es gibt **keinen gespeicherten Fragen-Pool**. Jede Frage wird frisch generiert
aus zwei Zutaten: dem **Corpus** und der **Erklär-Historie** des Threads
(`GeminiService.nextQuestion`). Ein Vorrat wird beim dritten Durchgang
repetitiv – und genau das ist der Tod des Loops.

Daraus fällt das gewünschte Verhalten von selbst heraus: was wackelig war,
kommt anders angefasst wieder; was saß, wird Sprungbrett für den angrenzenden
Faden; ohne Historie fängt es bewusst grob an. Die Regeln dafür stehen in
`Prompts.nextQuestionSystem`, die Historie wird von `formatHistory()`
komprimiert (Strang-Label + Einschätzung, keine Transkripte, letzte 12).

Drei Ausnahmen, die keinen Pool ergeben:

- **Eine Frage wird vorausgeladen.** Sobald das Transkript steht, holt
  `SessionProvider._prefetchNext()` die nächste Frage parallel zur
  Rückmeldung – sie kennt den laufenden Zug als „noch offen"
  (`formatHistory(pending:)`) und steht nach der Einschätzung sofort da.
- **Die erste Frage der nächsten Session** wird am Sessionende geholt
  (`SessionProvider._prefetchUpcoming()`) und als `Thread.upcoming`
  (`UpcomingQuestion`) abgelegt. Sie gilt nur, solange Historie und Sektionen
  seitdem gleich geblieben sind (`Thread.upcomingQuestion`), und wird beim
  Öffnen verbraucht – auch das ist eine Frage, kein Vorrat.
- **Vorausladen, wo der nächste Schritt absehbar ist:**
  `QuestionPrefetcher` (`lib/services/question_prefetcher.dart`) holt die
  erste Frage als `Thread.upcoming`, sobald das Briefing fertig ist (während
  gelesen wird), nach einem angehängten Zoom-Stück, nach gesetztem Lesestand,
  nach eingefügtem Text und beim Öffnen der Thread-Übersicht. Pro Thread läuft
  höchstens ein Abruf; startet die Session währenddessen, wartet sie darauf
  (`inFlight`) statt einen zweiten zu schicken. Eine für den Rate-Modus
  gezogene Frage (`UpcomingQuestion.blind`) passt nur zu einer ratenden
  Session.
- **Der angefangene Zug bleibt liegen.** `Thread.pending` (`PendingTurn`)
  hält Frage, Transkript, Rückmeldung, Vertiefungen und den Sessionstand.
  Wer die Session mittendrin zumacht, kommt ohne einen Aufruf genau dahin
  zurück; `finish()` räumt ihn weg.

Folgen davon:

- Die Wiedervorlage sitzt am **Thread**, nicht an einzelnen Fragen. Am
  Sessionende schreibt `sessionRating()` (die wackeligste Einschätzung des
  Tages) den SR-Zustand fort.
- Eine Session endet nicht an einer leeren Warteschlange, sondern an
  „Für heute reicht's" – oder die App bietet das Ende nach vier Erklärungen
  einmal an (`SessionProvider.turnTarget`), „Noch eine Frage" bleibt daneben.
- Der Corpus **wächst**: nimmt der Nutzer am Sessionende ein Zoom-Angebot an
  (rein in einen Teilaspekt, raus in den Kontext), hängt `section_screen` eine
  weitere `CorpusSection` an denselben Thread. Kein neues Thema.

## Bücher: ein Kapitel pro Frage

Ein Buch passt nicht in einen Prompt (`maxCorpusChars` kappt sonst nach den
ersten 60 000 Zeichen). Bei `ThreadSource.book` steht deshalb pro Frage genau
ein Kapitel im Prompt, dazu das Inhaltsverzeichnis des Gelesenen
(`Prompts.nextQuestionBookUser`, `formatOutline`). Welches Kapitel, entscheidet
`pickFocusSection()` in `lib/services/book_focus.dart` ohne Modellaufruf aus der
Historie: erst „nochmal“, dann Ungefragtes in Lesereihenfolge, dann
Wackeliges, sonst das am längsten nicht Gefragte – nie zweimal dasselbe
hintereinander. `Question.sectionId` / `Attempt.sectionId` halten fest, woher
eine Frage kam; Nachfragen (`elaborate`) stützen sich auf genau dieses Kapitel
(`Thread.contextFor`). Zoom-Angebote gibt es bei Büchern nicht – ein Buch hat
seinen Stoff.

Die Kapiteltexte liegen **nicht** im Thread-Index (`grasp_threads_v1`, wird
bei jeder Einschätzung neu geschrieben), sondern im `CorpusStore`
(`lib/services/corpus_store/`): auf dem Gerät eine Datei pro Buch
(`FileCorpusStore`, App-Verzeichnis `corpus/`), im Browser IndexedDB
(`IdbCorpusStore`, Datenbank `grasp`, Speicher `corpus`). Was noch unter
`grasp_corpus_v1_<id>` in localStorage liegt (`PrefsCorpusStore`, auch der
Rückfall ohne IndexedDB), zieht beim ersten Lesen um
(`MigratingCorpusStore`). Die Plattform wählt `main()` per bedingtem Import. Geschrieben wird nur
beim Import, gelesen einmal beim Start (`LibraryProvider.loaded`, `main()`
wartet darauf). Im Index steht dafür `textsStored: true` und die Kapitel ohne
`text`. Bücher, die noch mit Text im Index liegen, ziehen beim Start einmal
um. Fehlt der Text im Speicher, bleibt die Markierung stehen – nichts wird
mit leerem Text überschrieben. Der Index selbst bleibt in localStorage
(dort ~5 MB Grenze, für Threads und Historie reichlich). Im Web fragt
`main()` per `navigator.storage.persist()` an, dass der Browser nicht von
selbst räumt. `path_provider` ist auf Versionen
ohne JNI gepinnt (siehe `pubspec.yaml`).

## Sicherung

Alle Daten liegen nur auf dem Gerät bzw. im Browser – kein Server, kein
Abgleich. Deshalb gibt es im Menü oben rechts auf dem Home-Screen
(`lib/widgets/backup_menu.dart`) „Alles sichern“ / „Sicherung einspielen“:
eine JSON-Datei mit allen Threads samt Buchtexten und Historie
(`lib/services/backup.dart`), **ohne API-Schlüssel**. Einspielen verliert
nie etwas: Unbekanntes kommt dazu, ein vorhandener Thread wird nur ersetzt,
wenn die Sicherung mehr Erklär-Historie hat
(`LibraryProvider.importBackup`).

## Die drei Regeln, die das Produkt ausmachen

Sie stecken in `lib/services/prompts.dart` und in der Session-UI. Wer sie
verwässert, baut eine andere App:

1. **Ergänzen statt benoten.** Keine Note, kein Prozentwert, kein Lob-Vokabular
   („richtig", „sehr gut"). Die App sagt, *was* sie gehört hat, nie *wie gut*.
2. **Gefragt wird nur, was im Corpus steht.** Auch bei generierten Threads:
   erst schreibt die App den Stoff, dann werden die Fragen daraus gezogen.
   Nie wird abgefragt, was der Nutzer nie gesehen hat. Deshalb ist auch das
   Briefing per Google-Search-Grounding belegt und zeigt seine Quellen. Das
   gilt genauso für angehängte Sektionen.
3. **Fluchtweg ohne Schuld.** „Weiß nicht – sag's mir" ist im Loop immer einen
   Tap entfernt und wird nie kommentiert.

## Architektur

- **`lib/models/`** — `Thread` (Corpus + Erklär-Historie + SR-Zustand;
  `corpusComplete` = false für ein abgerissenes Briefing, `isReady` sagt, ob
  daraus gefragt werden kann), `CorpusSection` (ein Stück Corpus, mit
  `ZoomDirection` für nachgewachsene), `Question` (**nicht** serialisierbar –
  gilt für genau einen Zug), `Attempt` (ein Eintrag der Historie: Frage,
  Strang-Label, Transkript, Rückmeldung, Einschätzung), `SrState`, `Rating`.
- **`lib/services/scheduler.dart`** — `nextSrState(state, rating)`,
  vereinfachtes SM-2, und `sessionRating(ratings)` = die wackeligste
  Einschätzung einer Session. `nochmal` → Intervall 0, `wackelig` → ×1.2,
  `saß gut` → ×ease. Ease 1.3–2.8, Intervall max. 365 Tage. Reine Funktionen,
  in `test/scheduler_test.dart` abgedeckt.
- **`lib/services/gemini_client.dart`** — der Transport: `post`,
  `postStructured` (mit `responseSchema`), `stream` (SSE), Fehlermeldungen,
  Key-Prüfung, `ModelChain` (die eine austauschbare Stelle für die
  Modellwahl). Ein gekappter Socket (Android friert die App im Hintergrund
  ein) wird einmal wiederholt und sonst als `GeminiException(retryable: true)`
  gemeldet – daran hängt, dass Briefing und Rückmeldung von selbst wieder
  aufnehmen. Ein Client für alle Aufrufe, in `main()` erzeugt und an beide
  Services gereicht. Kein SDK: `google_generative_ai` ist deprecated.
  Die 429-Sperren werden in `grasp_model_cooldowns_v1` gespeichert, damit ein
  Kaltstart nicht erst wieder alle erschöpften Modelle durchprobiert.
- **`lib/services/timing.dart`** — `Timing.log`/`measure`: jede Wartephase
  (Modellaufruf samt Status, `nextQuestion`, erstes Wort der Rückmeldung,
  STT-Flush) als `[grasp/t]`-Zeile auf die Konsole und in einen Ringpuffer.
  Am Gerät: langer Druck auf den Titel im Home-Screen (`timing_screen`).
- **`lib/services/gemini_service.dart`** — `nextQuestion()` zieht die nächste
  Frage aus Corpus + Historie (`ModelChain.quality` – hier entscheidet sich,
  ob der Loop trägt); `feedback(mode:)` streamt die Rückmeldung in zwei
  Tonlagen (`reconstruct` = bestätigen und ergänzen, `guess` = Versuch
  spiegeln und auflösen). Der Antworttext ist in `[[CONFIRMED]]` / `[[GAP]]`
  / `[[MEHR]]` geteilt – hinter dem letzten stehen 2–3 Vertiefungs-Chips –
  und wird von `parseFeedback()` auch halb angekommen sauber zerlegt
  (Test: `test/feedback_parser_test.dart`). `elaborate()` streamt die
  Antwort auf einen Chip oder eine freie Nachfrage; das landet **nicht** im
  Corpus, daraus wird nie gefragt. Dazu `formatHistory()`.
- **`lib/services/discovery_service.dart`** — `suggestTopics()` (8 Vorschläge
  je Kategorie), `writeBriefing()` (gestreamt, mit
  `"tools":[{"google_search":{}}]`; Quellen aus
  `groundingMetadata.groundingChunks`; der Titel kommt als `[[TITEL]]`-Zeile
  im Stream mit, `splitTitle()` trennt ihn ab), `writeSection()` (dasselbe für
  ein angenommenes Zoom-Angebot), `suggestZoomOffers()` (3 Angebote mit
  Richtung), `titleFor()` (Titel für eingefügten Text).
- **`lib/services/stt_service.dart` / `deepgram_stt_service.dart`** —
  Live-Transkription: `record`-Stream (PCM16, 16 kHz) → Deepgram
  `nova-3`-Websocket, `language=de`, `interim_results`. Beim Stoppen wird
  `finalize()` geschickt und kurz auf das nachlaufende Segment gewartet, damit
  der letzte Satz nicht verloren geht. Androids eigene Spracherkennung wurde
  bewusst nicht genommen: sie bricht bei Denkpausen ab.
- **`lib/providers/library_provider.dart`** — alle Threads, JSON unter dem Key
  `grasp_threads_v1`. Beim ersten Start wird einmalig aus `grasp_topics_v1`
  migriert (Corpus → Startsektion, alle Fragen-Historien → eine Thread-
  Historie, der Fragen-Pool verfällt).
- **`lib/providers/suggestion_cache.dart`** — die Vorschläge je Kategorie
  und Größe (`SuggestionScope`: konkret = ein Zusammenhang für heute, groß =
  ein Thema für Wochen wie „Der Zweite Weltkrieg"; Schlüssel `Kategorie`
  bzw. `Kategorie|broad` in `grasp_suggestions_v1`) plus die Titel früherer Runden
  (`grasp_suggestions_seen_v1`, gedeckelt auf 24). Eine Kategorie zu öffnen
  generiert **nichts** – erzeugt wird nur beim ersten Mal und auf
  „Andere Vorschläge". Die Merkliste geht in `exclude`, damit Nachschlag auch
  wirklich neu ist.
- **`lib/providers/session_provider.dart`** — der Loop-Zustand:
  `generating → asking → recording → responding → rating`, `reveal()` für den
  Fluchtweg, `finish()`/`resume()` fürs Sessionende.
- **`lib/screens/`** — `home_screen` (Eingangskarte + Bibliothek mit
  Fälligkeiten), `thread_screen` (Übersicht ohne Aufruf: Stoff-Vorschau,
  Erklär-Historie, „Weiterlernen"/„Fortsetzen"), `entry_screen` (das eine Feld, darunter die Kategorien aus
  `lib/models/category.dart` mit Vorschlagsliste), `briefing_screen`
  (Startkorpus schreiben, Thread anlegen, in die Session springen),
  `section_screen` (ein angenommenes Zoom-Angebot an den Corpus hängen),
  `session_screen` (der Loop, inkl. Blind-Zweig und Zoom-Angeboten am Ende).
  Die Wahl lesen/blind fragt `lib/widgets/mode_sheet.dart` ab – **vor** dem
  Briefing, sonst hätte man beim Blind-Modus schon gelesen.
- **`lib/theme/app_theme.dart`** — alle Farben, Maße und Textstile. Keine
  Inline-Farben in Widgets. Hell und ruhig: warmes Papier (`bg`), weiße
  Karten (`card()`), gedecktes Taubenblau als Akzent (`thread`/`threadSoft`),
  Salbei für „das saß" (`confirm`), Pfirsich für die Lücke (`gap`),
  Pastellflächen (`pastel(i)`) nur als Hintergrund, nie als Schrift.
- **`lib/widgets/primary_button.dart`** — das Button-System:
  `PrimaryButton` (gefüllt, die eine Hauptaktion), `SecondaryButton`
  (getönt), `QuietButton` (Text), `BottomActionBar` (feste Leiste unten).
  Beschriftungen brechen nie um – lieber kleiner gesetzt.
- **`test/screens/`** — rendert jeden Screen mit Beispieldaten als PNG für
  Design-Reviews: `SCREENS=1 flutter test test/screens --update-goldens`,
  Bilder in `test/screens/goldens/` (gitignored). Ohne `SCREENS=1`
  übersprungen.

## Bewusst (noch) nicht drin

Expansions-Fragen über den Corpus hinaus, thread-übergreifende Brücken-Fragen
(„das erinnert an letzte Woche"), Audio als Corpus, Sync. Beides Letztere sind
laut Konzept §10 bewusst später – sie tragen erst, wenn mehrere Threads mit
echter Historie existieren. Der `SttService`-Schnitt und die zentralen Prompts
halten das offen.
