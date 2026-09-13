# Konzeptpapier: Lern-App mit assoziativem Erklär-Loop

*Arbeitstitel offen. Dieses Dokument beschreibt die grundlegende Idee, die Kern-Designentscheidungen und einen empfohlenen MVP-Scope. Es ist als Ausgangspunkt für die Umsetzung mit einem Coding-Agenten gedacht.*

---

## 1. Grundidee in einem Satz

Eine Allzweck-Lern-App, mit der man **zusammenhängendes Verständnis** eines Themas aufbaut, indem man Zusammenhänge frei (per Audio) erklärt, gezielt auf Lücken gestoßen wird und über viele Sessions Faden für Faden ein Wissensnetz rekonstruiert – statt isolierte Fakten zu pauken.

## 2. Das Problem, das sie löst

Klassische Lern-Apps (Anki, Quizlet) sind gut im Abrufen **einzelner Fakten**, aber schwach darin, ob man ein **Modell** von einem Thema im Kopf hat – also die Zusammenhänge versteht. Für Ziele wie „ich will grob verstehen, wie es zum Israel/Palästina-Konflikt kam" oder „wie hing Kolonialismus, Ausbeutung und kommunistischer Einfluss in Südostasien zusammen" ist Faktenabruf das falsche Werkzeug. Was fehlt, ist ein Werkzeug, das **Verständnis von Zusammenhängen** trainiert – und das mit möglichst wenig Reibung, damit man es tatsächlich wiederholt nutzt.

## 3. Der Kern-Mechanismus: der Erklär-Loop

Das Herzstück ist ein wiederholbarer Loop pro Thema:

1. **Die App stellt eine Frage** zu einem Zusammenhang (z. B. „Welche Rolle spielte Thailand im Zweiten Weltkrieg?").
2. **Der Nutzer erklärt frei per Audio**, was er verstanden hat – in eigenen Worten, zusammenhängend.
3. **Die App gibt Rückmeldung**: Sie bestätigt, was saß, und benennt gezielt **einen** übersprungenen Faden oder eine Lücke – und ergänzt ihn.
4. **Der Nutzer bewertet sich selbst** (saß gut / war wackelig / nochmal). Diese Selbsteinschätzung steuert, wann das Thema wiederkommt (Spaced-Repetition-Logik).
5. **Nächste Session**: erneutes Erklären, das Netz wird dichter.

Warum Audio: Freies Erklären ist ein härteres und ehrlicheres Retrieval-Signal als das Umdrehen einer Karte (man kann sich beim Sprechen weniger sauber-editieren als beim Tippen). Es senkt außerdem die Aktivierungsenergie – es fühlt sich mehr nach einem interessierten Gespräch an als nach Pauken. Der Nachteil (schlecht in der Öffentlichkeit nutzbar) wird bewusst in Kauf genommen.

Auch für **unbekannte** Themen gedacht: Der Loop funktioniert nicht nur zum Festigen von Bekanntem. Selbst ein stümperhafter Erklärversuch bei einem fremden Thema, gefolgt von der Korrektur, schlägt passives Lesen – der Versuch baut die Haken, an denen die Korrektur hängenbleibt (*productive failure*). „Erst holprig erklären → korrigiert werden → wieder erklären" ist also auch am Anfang der Lernkurve valide, nicht nur am Ende.

## 4. Die drei Kern-Designentscheidungen

Diese drei Prinzipien sind das Rückgrat des Produkts. Sie sind aus einer Analyse der offensichtlichen Fallstricke abgeleitet und sollten bei der Umsetzung nicht verwässert werden.

### 4.1 Ergänzen statt benoten

Die App vergibt **keine Verständnis-Note** (kein „62 % verstanden", kein Bestehen/Durchfallen). Stattdessen **ergänzt** sie: „Dein Gerüst sitzt, hier fehlen zwei Fäden."

Begründung: Verständnis fair zu benoten ist technisch unscharf und für den Nutzer frustrierend – wenn die App sagt „du hast X nicht verstanden", man es aber nur anders formuliert hat, verliert man sofort Vertrauen. „Hier fehlt noch Aspekt X" ist eine Aufgabe, in der LLMs stark sind; „das ist zu 73 % verstanden" ist eine, in der sie schlecht sind. Ergänzen umgeht das Fairness-Problem komplett.

### 4.2 Rekonstruktions- vs. Expansions-Fragen (getrennt und unterschiedlich)

Es gibt **zwei klar unterscheidbare Fragetypen**:

- **Rekonstruktions-Fragen** speisen sich aus dem **eigenen Corpus** des Nutzers (importierter Text, siehe unten). Sie testen, ob sitzt, was man schon berührt hat. Referenz = der eigene Input → kein Halluzinations-Risiko. **Das ist der robuste Kern.**
- **Expansions-Fragen** zeigen bewusst **über den eigenen Corpus hinaus** – sie schlagen neue Fäden vor, an die der Nutzer noch nicht gedacht hat. Sie sind immer ein **Angebot**, nie eine Prüfung („das hättest du wissen müssen" wäre unfair, weil man es nie reingegeben hat). Nimmt der Nutzer den Faden an, wird er Teil des Corpus und ab dann rekonstruierbar.

So wächst das Wissensnetz **entlang des Interesses des Nutzers**, nicht entlang dessen, was ein LLM für vollständig hält. Die App nimmt das Kuratieren nicht ab – sie erweitert die Menge, aus der kuratiert wird.

### 4.3 Erst selbst raten, dann Fluchtweg

Bevor die App eine Einsicht liefert (v. a. bei Expansions-Fragen), fordert sie den Nutzer auf, **erst selbst zu raten oder herzuleiten** – explizit auch dann, wenn er sich unsicher ist („Rate ruhig, auch wenn du's nicht weißt").

Begründung: *Productive failure* / *Pretesting-Effekt* – wer erst einen eigenen Versuch macht und **dann** die Erklärung bekommt, lernt messbar besser, selbst wenn der Versuch falsch war. Das Gehirn baut beim Versuchen die „Haken", an denen die Antwort später hängen bleibt.

**Wichtig – der Fluchtweg:** Der eigene Versuch wird immer *angeboten und normalisiert*, aber nie *erzwungen*. Ein „weiß nicht, sag's mir" ist jederzeit einen Tap entfernt, ohne Schuldgefühl. Der Fluchtweg ist der Regler, mit dem der Nutzer je nach Tagesform seinen eigenen Schwierigkeits-Sweet-Spot findet. Zwang würde die niedrige Reibung killen, die das ganze Produkt zusammenhält.

Idealer Ablauf einer Expansions-Frage: **Anker legen** (genug Kontext, dass Raten möglich ist) → **zum Raten auffordern** → **den Versuch zurückspiegeln, bevor ergänzt wird** („Was du gerade selbst hergeleitet hast, ist genau …") → so hängt die Erklärung am eigenen Gedanken.

## 5. Dynamische Fragen statt statischem Set (zentral)

**Problem, das dies löst:** Ein vorab generierter, gespeicherter Fragen-Pool wird schnell repetitiv und langweilig – man bekommt zum selben Thema immer die gleichen Fragen. Das ist der Tod des Loops.

**Lösung:** Fragen werden **nicht** vorab erzeugt und gespeichert. Sie werden **bei jeder Session frisch generiert** – aus zwei Zutaten:

1. dem **Corpus** (der hochgeladene/generierte Text des Threads), und
2. einer **Erklär-Historie**: einem laufenden Protokoll dessen, was der Nutzer schon erklärt hat und wie sicher es jeweils saß.

Daraus ergibt sich automatisch das gewünschte Verhalten:

- Was letztes Mal **wackelig** war → kommt wieder, leicht anders formuliert.
- Was **saß** → wird nicht stumpf wiederholt, sondern als Sprungbrett für die *nächste, angrenzende* Frage genommen.
- Der Fokus **wandert** so über die Zeit durch den Corpus – vom Groben ins Feine. Die erste Session ist bewusst grob („Erklär in eigenen Worten, warum es überhaupt zu X kam"); mit jedem sitzenden Strang zoomt die nächste Frage in einen Teilaspekt.

**Wichtige Konsequenz – „Themen" sind Zoom-Level, keine Kategorien.** Ein spezifischer Punkt wie „Rolle Thailands im Zweiten Weltkrieg" ist kein eigenes Thema, sondern ein tiefer Zoom *innerhalb* eines großen Threads – er taucht auf, *wenn* der grobe Pazifikkriegs-Strang schon steht. Die App bewegt sich zwischen Zoom-Stufen, statt Themen zu katalogisieren.

Die App muss die assoziative Vernetzung von Wissen also **nicht explizit modellieren**. Sie entsteht im Kopf des Nutzers, wenn der Fokus durch den Corpus wandert und Fragen benachbarte Fäden aufgreifen. Die App muss Assoziationen nicht abbilden – nur *provozieren*. Das ist ein deutlich leichteres Problem.

## 6. Was ist ein Thread? (Themenabgrenzung)

Ein Thread braucht **keine objektiv saubere Grenze** – nur einen **Startkorpus**, aus dem die erste Frage kommt. Es gibt drei Wege hinein, die **alle im selben Loop** landen:

- **Gelieferter Corpus:** Buch, Artikel, Vorlesungsskript, Chatverlauf, Notizen → der Nutzer pastet/lädt den Text. **Der Text IST der Thread** – er definiert die Grenze. Das ist der sauberste Leitfall („Ich will dieses Buch wirklich durchdringen"): Das Buch ist die Database, das LLM darunter füllt Lücken und korrigiert, aber die Exploration bewegt sich *innerhalb* des Textes.
- **Generierter Corpus (top-down):** Der Nutzer nennt ein großes offenes Thema („Ich will die Geschichte des Zweiten Weltkriegs verstehen"). Zu groß für eine Frage, aber perfekt, damit das **LLM einen kompakten Startkorpus schreibt** (die großen Stränge: Vorgeschichte, Verlauf, Akteure, Folgen). Dieser Überblick wird der Thread.
- **Frage als Einstieg (bottom-up):** Der Nutzer hat eine konkrete Frage („Welche Rolle spielte Thailand im Zweiten Weltkrieg?") und will von dort aus explorieren. Die App macht daraus den **Startpunkt** eines Threads (kein isoliertes Q&A): Sie erzeugt einen eng geschnittenen Startkorpus rund um die Frage, und der Loop läuft normal. Das ist oft der natürlichste Fall – so funktioniert Neugier meistens (man startet an einem konkreten Punkt, nicht an einem Lehrplan).

**Ein Eingang aus Nutzersicht.** Der Nutzer soll *nicht* vorab entscheiden müssen, ob er top-down oder bottom-up will. Er wirft rein, was er im Kopf hat – große Absicht, konkrete Frage oder Text – auf die eine Aufforderung „Was willst du durchdringen?". Ob Satz, Frage oder Buchkapitel ändert nur, **wie groß der Startkorpus** ausfällt.

**Die Zoom-Achse – rein und raus.** Alle drei Eingänge sitzen nur an unterschiedlichen Stellen derselben Achse, und der Fokus wandert von dort:

- **Top-down** (großes Thema): Start grob → Fokus zoomt *hinein* in Teilaspekte.
- **Bottom-up** (konkrete Frage): Start eng → Fokus zoomt *heraus* in den Kontext, der die Frage erst erklärt („Das ergibt mehr Sinn, wenn man den japanischen Plan für ganz Südostasien kennt – willst du da raus?").

Der Loop dazwischen ist in allen Fällen identisch – nur Startgröße und Zoom-Richtung unterscheiden sich. Man muss nicht wählen, welches „das Modell" ist; die App dockt an beiden Enden an.

**Wichtig – Rauszoomen ist ein Angebot, kein Zwang.** Bei einer engen Startfrage muss die App erspüren, *wie weit raus* der Nutzer will: Manche wollen nur die eine Sache verstehen und dann fertig sein, andere den ganzen Rattenschwanz. Zu aggressives Rauszoomen fühlt sich an, als zerre die App einen von der eigenen Frage weg. Deshalb gehört das Rauszoomen – wie jede Expansion (Abschnitt 4.2/4.3) – ins **Angebot mit Fluchtweg** („Willst du den größeren Kontext, oder reicht dir Thailand?"), nie ungefragt.

Die Themenabgrenzung ist damit gelöst, ohne sie „lösen" zu müssen: **Der Corpus ist die Abgrenzung**, egal ob geliefert, top-down generiert oder aus einer Frage aufgespannt.

### Vernetzung zwischen Threads – bewusst später

Reale Themen überschneiden sich (Erster Weltkrieg → Zweiter Weltkrieg → Kalter Krieg). Die Versuchung ist, das im System zu modellieren (Graph, sich berührende Threads). **Nicht tun** – das ist schwer sauber zu bauen und liefert meist wolkige, nutzlose „hängt zusammen"-Hinweise.

Stattdessen, wenn überhaupt, über **einzelne Brücken-Fragen** (eine Sonderform der Expansion): Ist man im WK2-Thread und ein Punkt grenzt an WK1, wirft die App *eine* generierte Frage – „Du hast die Reparationszahlungen erwähnt – die kommen aus dem Ersten Weltkrieg. Was weißt du über die Verbindung?" Das ist eine einzelne Frage, kein modellierter Zusammenhang. Sagt der Nutzer ja, wird der Faden Teil des Corpus.

Threads bleiben also getrennt (der jeweilige Corpus grenzt sie ab); Überschneidungen entstehen durch punktuelle Brücken-Fragen, nicht durch ein Verknüpfungssystem. Das echte thread-übergreifende Verknüpfen ist ein **Skalierungs-Feature für später** – es funktioniert ohnehin erst gut, wenn mehrere Threads mit echter Erklär-Historie existieren.

## 7. Reibungs-Philosophie

Reibung ist nicht der Feind – **sinnlose** Reibung ist der Feind. Lernen erfordert Anstrengung; ohne sie lernt man nicht.

- **Erwünschte Reibung** (*desirable difficulties*, Bjork): Anstrengung, die auf den Inhalt gerichtet ist – sich beim Erklären winden, etwas herleiten müssen, eine Lücke bemerken. **Behalten.**
- **Sinnlose Reibung**: Anstrengung neben dem Inhalt – unfaire Bewertungen wegdiskutieren, vage Fragen mehrfach lesen, gegen ein Missverstehen der App ankämpfen, umständliches Interface. **Eliminieren.**

Die drei Designentscheidungen minimieren sinnlose Reibung schon strukturell (ergänzen statt benoten killt Streit-Reibung; der Fluchtweg dosiert die gute Reibung selbst-reguliert).

## 8. Input – radikal simpel

Für den gelieferten Corpus: **ein Textfeld, in das alles rein kann** – Chatverlauf, Artikel, Notizen, Transkripte, Buchkapitel. Die App unterscheidet die Quelle nicht. Kein Import-Zauber, kein Format-Parsing am Anfang.

Hinweis: Der ursprünglich angedachte „AI-Chatverlauf importieren"-Flow ist nur ein **Spezialfall** von Paste – und der inhaltlich schwächste, weil Explorationsgespräche oft redundant und assoziativ sind. Ein Buch oder guter Artikel liefert eine sauberere Referenzstruktur.

## 9. Umgang mit kontroversen Themen

Bei Themen wie Israel/Palästina darf keine Ergänzung und keine „richtige Herleitung" eine **Wertung** sein. Historisch konsensfähige Zusammenhänge (z. B. „widersprüchliche Kolonialversprechen als Kriegstaktik") können bestätigt werden. Sobald es in „wer hat recht"-Territorium geht, wechselt die App von „hier ist die Einsicht" zu „hier sind die Perspektiven, die verschiedene Seiten einnehmen". Sonst entsteht ein Meinungs-Verstärker statt eines Verständnis-Werkzeugs – das entscheidet über die Vertrauenswürdigkeit der App.

## 10. Empfohlener MVP-Scope

Nicht alles auf einmal bauen – sonst testet man mehrere unsichere Annahmen gleichzeitig und weiß bei Frust nicht, welche schuld war.

**MVP = der Rekonstruktions-Loop mit dynamischen Fragen, an einem gelieferten Corpus:**

1. Ein Paste-Feld für einen Corpus (Leitfall: ein Buch/Kapitel oder Artikel, das man wirklich durchdringen will – z. B. dein aktuelles Südostasien-Material). Der Text ist der Thread.
2. Bei jeder Session: Frage **dynamisch** generieren aus Corpus + Erklär-Historie (Abschnitt 5) – nicht ein statisches Set vorab.
3. Der Loop: Frage → Audio-Erklärung (Speech-to-Text) → LLM-Rückmeldung (bestätigen + *eine* Lücke ergänzen, nicht benoten) → Selbstbewertung.
4. Erklär-Historie persistieren (was kam vor, wie sicher) – sie ist die zweite Zutat der Fragengenerierung und der Kern des Ganzen.
5. Einfaches Spaced-Repetition-Scheduling auf Basis der Selbstbewertung.

Der **generierte Corpus** (offenes Thema ohne Text → LLM schreibt Startkorpus, Abschnitt 6) ist ein kleiner Zusatz, der denselben Loop nutzt – kann in den MVP, muss aber nicht.

**Bewusst später (nicht im MVP):**

- Expansions-Fragen (riskanter, können schnell generisch/nervig werden – erst dazunehmen, wenn der Kern trägt).
- Thread-übergreifende Brücken-Fragen und automatische Vernetzung („das erinnert an das, was du letzte Woche über X gesagt hast"). Später der eigentliche Moat, am Anfang reiner Ballast – funktioniert ohnehin erst mit mehreren gefüllten Threads.

**Nicht der Ziel-Use-Case: klassisches Prüfungspauken.** Für isoliertes Faktenwissen ist Anki besser, und das ist okay. Die App glänzt dort, wo Zusammenhang zählt und Fakten sekundär sind. Der eine Studiums-Fall, der passt, ist wieder Buch-als-Thread: ein Vorlesungsskript hochladen und die *Konzepte* darin erklären lernen – nicht Prüfungsfakten abfragen. Dem breiteren Studiums-Use-Case nicht hinterherrennen; er verwässert die Stärke.

**Die eigentliche offene Frage** ist nicht technisch (das ist alles Standard-Bausteine: LLM-Generierung, Speech-to-Text, SR-Scheduler). Sie lautet: **Fühlt sich der Erklär-Loop nach dem dritten Mal noch gut an, oder wird das Nachfragen mechanisch?** Und daran hängend: **Was bringt jemanden dazu, an Tag 9 wiederzukommen?** Deshalb der minimale Scope – man will genau diese eine Annahme so schnell wie möglich an einem echten Thema am eigenen Leib testen. Die dynamische Fragengenerierung (Abschnitt 5) ist dabei kein Extra, sondern genau das, was verhindert, dass der Loop beim dritten Mal langweilig wird.

## 11. Technische Notiz: Modell als austauschbare Variable

Die Modellwahl sollte **eine einzige austauschbare Stelle im Code** sein. Default: ein günstiges Modell. Nur an den Stellen, wo die Ausgabequalität (v. a. die Rückmeldung) mit dem günstigen Modell hörbar leidet, auf ein besseres hochstufen. Für Eigennutzung sind die Kosten damit vernachlässigbar (Cents bis wenige Euro/Monat); die Kostenoptimierung für viele Nutzer (Modell-Routing, Prompt-Caching des gleichbleibenden Corpus, Free-/Paid-Tiers) ist ein Skalierungsproblem für später, kein MVP-Thema.

## 12. Nordstern

Lernen, das sich wie ein **interessiertes Gespräch** anfühlt statt wie Training – bei erhaltener, produktiver Reibung. Wenn das gelingt, ist die Wiederkehr-Frage geknackt, ohne die Anstrengung rauszunehmen, die das Lernen überhaupt erst bewirkt.
