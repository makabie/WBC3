# Walross Battle Cry

> *Die Legende des Eises erwacht. Ihr seid die Walrosse.*

Ein albernes LAN-Party-Spiel für 2–12 Spieler: Walrosse rutschen, rammen und **brüllen** sich gegenseitig von einer schmelzenden Eisscholle. Gebrüllt wird echt – ins Headset-Mikrofon.

Gebaut mit **Godot 4** (GDScript). Läuft unter **Windows und Linux**, jeder Spieler an seinem eigenen PC im selben Netzwerk.

---

## Inhalt

1. [Godot installieren](#1-godot-installieren)
2. [Projekt öffnen und starten](#2-projekt-öffnen-und-starten)
3. [Hosten und beitreten](#3-hosten-und-beitreten)
4. [Steuerung](#4-steuerung)
5. [Mikrofon & Brüll-Test](#5-mikrofon--brüll-test)
6. [Spielmodus „Eisscholle“](#6-spielmodus-eisscholle)
   - [6b. Spielmodus „Battle-Cry-Arena“](#6b-spielmodus-battle-cry-arena)
   - [6c. Spielmodus „Bauchrutsch-Rennen“](#6c-spielmodus-bauchrutsch-rennen)
   - [6d. Spielmodus „Herde gegen Eisbär“](#6d-spielmodus-herde-gegen-eisbär)
7. [Mit mehreren Instanzen auf einem PC testen](#7-mit-mehreren-instanzen-auf-einem-pc-testen)
8. [Exporte bauen (Windows & Linux)](#8-exporte-bauen-windows--linux)
9. [Windows-Firewall](#9-windows-firewall)
10. [Einstellungen anpassen](#10-einstellungen-anpassen)
11. [Projektaufbau](#11-projektaufbau)
12. [Einen neuen Spielmodus hinzufügen](#12-einen-neuen-spielmodus-hinzufügen)
13. [Hilfe, es geht nicht!](#13-hilfe-es-geht-nicht)
14. [Texte und Stimme ändern](#14-texte-und-stimme-ändern)
15. [Quellen und Lizenzen](#15-quellen-und-lizenzen)

---

## 1. Godot installieren

1. Auf <https://godotengine.org/download> die aktuelle **Godot 4.7** herunterladen.
   - Die normale Version nehmen, **nicht** „.NET“ (wir verwenden GDScript, kein C#).
2. Die ZIP-Datei entpacken, z. B. nach `C:\Tools\Godot\`. Eine Installation ist nicht nötig.
3. Darin liegen zwei Programme:
   - `Godot_v4.7.x-stable_win64.exe` – der Editor (zum Arbeiten)
   - `Godot_v4.7.x-stable_win64_console.exe` – dasselbe, zeigt aber zusätzlich ein Konsolenfenster mit Meldungen (praktisch zur Fehlersuche)

## 2. Projekt öffnen und starten

1. Godot starten → **Importieren** → die Datei `project.godot` in diesem Ordner auswählen → **Importieren & Bearbeiten**.
2. Beim ersten Öffnen liest Godot alle Dateien ein (dauert einen Moment).
3. **F5** (oder ▶ oben rechts) startet das Spiel: Erst läuft das **Intro** (rund 40 s, mit Erzählerstimme, Untertiteln und Musik, am Ende das Titelbild), danach kommt das Hauptmenü. **Jede Taste** (außer F11) oder ein Mausklick überspringt das Intro.
4. **Steuerung allein ausprobieren:** Im Dateisystem-Dock (unten links) `core/walrus/sandbox.tscn` öffnen und **F6** drücken. Das ist der **Übungsplatz**: Du spielst gegen 3 dumme Bots, ganz ohne Netzwerk.

## 3. Hosten und beitreten

**Einer hostet** (der „Host“ rechnet die ganze Physik):

1. Namen eingeben → **Spiel hosten**.
2. In der Lobby steht die eigene IP-Adresse (z. B. `192.168.178.20`).
3. Unter dem Spielmodus stehen seine **Optionen** (bei der Eisscholle: welche Scholle und ob Zufallsevents und Power-ups kommen). Nur der Host kann sie ändern, alle anderen sehen sie ausgegraut.
4. Sobald alle da sind → **Match starten!** (ab 2 Spielern). Der Host schickt dabei die fertigen Einstellungen an alle.

**Alle anderen treten bei:**

1. Namen eingeben.
2. Das Spiel des Hosts erscheint automatisch in der Liste **„Spiele im LAN“** → auswählen → **Beitreten**.
3. Taucht es nicht auf: IP-Adresse des Hosts eintippen → **Per IP beitreten**.

**Mein Walross gestalten:** Gleich im Hauptmenü (unter dem Namen) und auch in der Lobby öffnet **„Mein Walross gestalten …“** eine eigene Seite mit Live-Vorschau. Wer in Ruhe vor der Party basteln will, muss also kein Spiel hosten:

- **Farbe:** Wunschfarbe anklicken. In der Lobby sind Farben, die schon jemand hat, gesperrt – jede Farbe gibt es nur einmal. Im Hauptmenü ist nichts gesperrt: Die Farbe ist dann ein **Wunsch**. Beim Hosten oder Beitreten bekommst du sie, wenn sie in der Lobby noch frei ist, sonst die erste freie. Der Wunsch bleibt gespeichert und gilt beim nächsten Mal wieder.
- **Hut** (Zylinder, Wikingerhelm, Krone, Pudelmütze), **Brille** (Sonnenbrille, Nerdbrille, Monokel) und **Schnurrbart** (Kaiser, Buschig, Dünn).
- **Titel** (höchstens 24 Zeichen), z. B. „der Schreckliche“. Er steht in der Spielerliste, bei Rundensiegen und bei der Siegerehrung.
- **Stimme** (eigener Reiter): **Grunzen**, **Brüllen**, **Urschrei** und **Platsch-Schrei** selbst aufnehmen – siehe [Abschnitt 5](#5-mikrofon--brüll-test).
- **Foto** (eigener Reiter): Dein Gesicht auf dem Walross. **„Bild auswählen …“** öffnet ein PNG oder JPG (höchstens 20 MB). Dann den runden Ausschnitt **verschieben** (mit der Maus ziehen), **zoomen** (Mausrad oder Regler) und bei Bedarf **um 90° drehen** (Handyfotos kommen manchmal quer an). Erst **„Übernehmen“** speichert und verschickt das Foto. **„Foto entfernen“** bringt das gezeichnete Gesicht zurück. In der Spielerliste erscheint das Foto als kleines rundes Symbol.

Alles wird sofort auf deinem PC gespeichert und automatisch an die Mitspieler geschickt (im Hauptmenü gestaltet: sobald du hostest oder beitrittst) – sie sehen dein Walross in der Lobby und im Match. **„Fertig“** führt dorthin zurück, wo du herkamst: in die Lobby oder ins Hauptmenü. Während „Verbinde mit …“ ist der Knopf im Hauptmenü kurz gesperrt. Solange noch Extras übertragen werden, zeigt der Host-Knopf „(Extras laden noch bei … Spielern)“ – starten kann er trotzdem jederzeit.

Nach dem Match geht es automatisch zurück in die Lobby. Wer mitten im Match geht, scheidet aus – das Spiel läuft für die anderen weiter.

**Namen sind eindeutig:** Gibt es einen Namen schon (Groß-/Kleinschreibung egal), hängt der Host eine Nummer an – das zweite „Walross“ heißt „Walross 2“.

**Mit Bots spielen:** Zu wenige Leute? In der Lobby hat der Host unter der Spielerliste den Bereich **Bots**. **+ Bot hinzufügen** holt einen festen Bot dazu (Bot Bernd, Bot Berta, …), **Entfernen** schickt ihn wieder weg. Mit **Freie Plätze auffüllen bis: N Spieler** füllt das Spiel Lücken selbst mit Bots auf; tritt jemand bei, macht ein auffüllender Bot Platz, feste Bots bleiben. Bots zählen für die Mindestzahl von 2 Walrossen – man kann also auch ganz allein spielen. Sie holen Punkte und Rundensiege wie alle anderen, stehen aber nicht in der Abend-Wertung. Das Auffüll-Ziel merkt sich der Host für das nächste Mal.

### Abend-Wertung & Siegerehrung

Der Host zählt alle Matches des Abends zusammen: Matchsiege, Rundensiege, Punkte, Rausschubser, Selbst-Platscher, geworfene Fische (als Geister-Möwe) und den lautesten Schrei. Gezählt wird **nach Spielername** – wer sich neu verbindet, behält seine Werte, solange er denselben Namen benutzt. Wer mitten am Abend seinen Namen ändert, bekommt eine zweite Zeile. Bricht ein Match ab („Zu wenige Walrosse übrig!“), zählen Punkte und Statistik, aber kein Matchsieg.

**Siegerehrung starten** kann nur der Host: auf dem Endbildschirm eines Matches (neben „Zurück zur Lobby“) oder in der Lobby (sobald mindestens ein Match gewertet ist). Alle PCs zeigen dann:

1. die vier **Sonderpreise**: lautester Schrei (mit dem eigenen Urschrei, falls aufgenommen), meiste Rausschubser, meiste Selbst-Platscher, fleißigste Geister-Möwe – bei Gleichstand teilen sich alle den Preis, ohne Wert heißt es „nicht vergeben“,
2. das **Podest** mit Platz 3, 2 und 1,
3. den **Walross-Häuptling des Abends** mit Konfetti. Rangfolge: Matchsiege, dann Rundensiege, dann Punkte, bei völligem Gleichstand alphabetisch.

Am Schluss stehen Podest und alle Preise gemeinsam auf dem Schirm. Der Host bringt alle mit **„Zurück zur Lobby“** zurück, andere verlassen mit zweimal **Esc**. Während der Siegerehrung kann niemand neu beitreten.

**„Neuer Abend“** (Lobby, nur Host, mit Rückfrage) löscht die Wertung. Der Stand wird nach jedem Match gespeichert (siehe [Abschnitt 10](#10-einstellungen-anpassen)), übersteht also einen Absturz; ist er älter als 12 Stunden, beginnt automatisch ein neuer Abend.

## 4. Steuerung

| Aktion | Taste | Wirkung | Abklingzeit |
| --- | --- | --- | --- |
| Rutschen | **W A S D** | Langsam beschleunigen, wenig Reibung | – |
| Bauchklatscher-Sprint | **Leertaste** | Kurzer Sprint. Wer dich dabei rammt, prallt ab – wen du rammst, fliegt! | 3 s |
| Stoßzahn-Hieb | **F** | Kurzer Stoß nach vorn | 1 s |
| Bremsen / Ankern | **Shift** | Stark bremsen, kurz unbeweglich und schwer zu schubsen | 2 s |
| Battle Cry | **Mikrofon** oder **E** | Druckwelle im Kreis – je lauter, desto stärker | 8 s |
| Vollbild | **F11** | an/aus | – |
| Intro überspringen | **beliebige Taste** (außer F11) oder Mausklick | direkt ins Hauptmenü | – |
| Fisch-Kanone (nur Arena) | **linke Maustaste** halten, zielen mit der **Maus** | Fisch-Schuss zum Mauszeiger | 0,35 s |
| Robben-Granate (nur Arena) | **rechte Maustaste** (einmal pro Druck) | Bogenwurf zum Mauszeiger, Explosion | 5 s |
| Eiszapfen-Falle (nur Arena) | **Q** | Falle unter dir legen | 6 s |
| Brüll-Super (nur Arena, statt Battle Cry) | **E** halten oder ins **Mikrofon** brüllen, loslassen | Lädt auf – je lauter und länger, desto schneller; Schallwelle in drei Stufen | 6 s |
| Match verlassen | **Esc** zweimal | | – |

**Battle Cry per Taste:** E halten lädt auf, Loslassen brüllt. Kurz = Grunzen, länger = Brüllen, ganz lang (ca. 1 s) = **Urschrei**.

Wer brüllt, steht 0,5 s still. Brüllen zwei gleichzeitig, heben sich die Schreie teilweise auf.

**Brüll-Super (Arena):** Dort ist Brüllen kein einzelner Schrei, sondern wird gehalten – Details in Abschnitt 6b.

## 5. Mikrofon & Brüll-Test

In der Lobby unter **Battle Cry**:

- **Auslösen per:** *Taste E*, *Mikrofon* oder *Mikrofon + Taste E*.
- **Push-to-Roar:** Das Mikro zählt nur, solange du **E** hältst. Gut, wenn deine Sitznachbarn laut sind.
- **Mikrofon:** das richtige Gerät auswählen (Headset!).
- **Brüll-Test starten:** Erst 3 Sekunden normal sprechen, dann 3 Sekunden so laut brüllen, wie du dich traust. Daraus berechnet das Spiel deine persönlichen Schwellen für **Grunzen**, **Brüllen** und **Urschrei**. Das wird auf deinem PC gespeichert, du musst es also nur einmal machen.

Danach kannst du in der Lobby testen: Erkannte Schreie werden direkt angezeigt.

**Eigene Schreie aufnehmen:** Auf der Seite **„Mein Walross gestalten …“** im Reiter **„Stimme“** – das geht auch ohne Lobby direkt aus dem Hauptmenü (in der Lobby öffnet sich der Reiter nach dem ersten gelungenen Brüll-Test öffnet er sich von selbst, solange noch Aufnahmen fehlen):

- Vier Sounds: **Grunzen**, **Brüllen** und **Urschrei** (die drei Stufen des Battle Cry) und den **Platsch-Schrei**, wenn dein Walross ins Wasser fällt.
- **Aufnehmen** → losbrüllen → **Stopp** (nach spätestens **3 Sekunden** stoppt die Aufnahme von selbst). Stille am Anfang und Ende wird abgeschnitten, die Lautstärke angeglichen. War es zu leise oder zu kurz, heißt es: „Nochmal, LAUTER!“
- **Anhören** spielt die Aufnahme ab, **Neu aufnehmen** ersetzt sie, **Standard** löscht sie.
- Ohne Aufnahme gelten die Standard-Sounds (beim Platsch-Schrei: nur der Platscher).
- Aufnehmen geht auch, wenn der Battle Cry per **Taste E** ausgelöst wird – das Mikro ist dann nur während der Aufnahme an.
- Die Aufnahmen werden auf deinem PC gespeichert und automatisch an die Mitspieler geschickt. Im Match hören alle deine Schreie in deiner Stimme.

Gut zu wissen:

- Ein Schrei muss mindestens **0,3 Sekunden** laut sein – Husten oder Lachen zählt nicht.
- Live-Ton verlässt deinen PC nie: Beim Battle Cry geht **nur das Ergebnis** („Stufe 3, -8 dB“) übers Netzwerk. Nur bewusst aufgenommene Sounds (Reiter „Stimme“) gehen an die Mitspieler – und die behalten sie nur im Arbeitsspeicher, bis die Sitzung endet.
- Spielt dein PC über **Lautsprecher**, können die Schreie anderer dein Mikro auslösen. Headset oder **Push-to-Roar** hilft.
- Der lauteste Schrei landet in der Statistik am Matchende.

## 6. Spielmodus „Eisscholle“

Wer als **letztes Walross noch auf der Scholle** ist, gewinnt die Runde. Wer zuerst **5 Runden** gewinnt, gewinnt das Match.

**Schollen** (in der Lobby wählbar):

- **Die Klassische:** runde Scholle, in der Mitte der Kern.
- **Der Donut:** ein Ring mit einem Loch voller Wasser in der Mitte – wer quer rüber will, geht baden. Der Kern ist hier der innere Ring ums Loch.
- **Treibeis:** sieben kleine Inseln, die langsam auseinandertreiben und alle Walrosse und Fische mitnehmen. Über den Spalt kommt man nur mit einem **Sprint** – wer sprintet, springt. Statt Randstücken versinkt ab Sekunde 30 alle 10 Sekunden eine ganze Außeninsel (4 Sekunden Vorwarnung, genug für einen Absprung); in der Mitte bleibt die Kern-Insel.
- **Zufall:** Jede Runde wird neu ausgelost.

1. **Start:** Alle stehen im Kreis auf der Scholle, 3-Sekunden-Countdown. Je mehr Spieler, desto größer die Scholle.
2. **Ab Sekunde 30:** Die Scholle bricht stückweise vom Rand ab. Risse blinken 2 Sekunden vorher.
3. **Ab Sekunde 90: Sudden Death.** Nur noch der Kern bleibt, und das Eis wird noch glatter.
4. **Ende:** Kurze Zeitlupe des letzten Platschers, dann der Punktestand.

**Zufallsevents** (Häkchen „Zufallsevents“ in der Lobby): Etwa alle 20 Sekunden (16–24 s nach dem Beginn des vorigen) passiert etwas – immer mit Vorwarnung und groß angesagt, nie zwei zugleich und nicht zweimal dasselbe hintereinander:

- **Orca-Angriff:** Eine Rückenflosse kommt 2,5 Sekunden lang auf den Rand zu (rot markiert, wo er zubeißt), dann springt der Orca und beißt ein rundes Stück Eis weg. Der Kern bleibt heil, im Sudden Death kommt kein Orca mehr. Auf Treibeis beißt er nur die Außenränder an.
- **Schneesturm:** Nach 1,5 Sekunden Einblenden schiebt 8 Sekunden lang Wind alle Walrosse in eine Richtung. Man sieht nur noch die Umgebung des eigenen Walrosses. **Ankern** hält dagegen. Geister-Möwen sehen fast alles.
- **Robbenparade:** Fünf Robben watscheln hintereinander quer durch die Mitte (im Wasser schwimmen sie). Wer im Weg steht, wird weggeschubst – der Punkt für einen Rausschubser bleibt aber bei dem, der dich vorher berührt hat.

Einzelne Events schaltet man in `config/spielmodi.cfg` ab (`event_orca`, `event_schneesturm`, `event_robben`), den Takt mit `event_intervall` und `event_streuung`.

**Power-ups** (Häkchen „Power-ups“ in der Lobby): Alle 8 Sekunden taucht ein leuchtender Fisch mit Buchstaben auf dem Eis auf (höchstens drei zugleich, nach 15 Sekunden verschwindet er wieder – kurz vorher blinkt er). Wer drüberrutscht, sammelt ihn ein; bricht das Eis unter ihm weg, ist er weg. Was dein Walross gerade hat, steht oben in der Statuszeile; die anderen sieht man am Walross:

- **H – Hering:** Battle Cry sofort wieder bereit.
- **B – Blubber-Schicht:** 8 Sekunden doppelt so schwer – Stöße und Schreie schieben dich nur halb so weit (dicker gelber Ring).
- **S – Spikes:** 8 Sekunden lang kein Rutschen: Das Walross fährt genau dorthin, wohin du lenkst, und bleibt beim Loslassen stehen. Fische, Wind und das glatte Eis im Sudden Death wirken nicht (Zacken rundherum).
- **M – Megafon:** Der nächste Battle Cry wird ein **Urschrei**, egal wie laut du brüllst (Megafon neben dem Kopf).

Erneutes Einsammeln startet die 8 Sekunden neu, verschiedene Power-ups wirken gleichzeitig. Am Rundenende ist alles weg. Einzelne Typen schaltet man in `config/spielmodi.cfg` ab (`powerup_hering`, `powerup_blubber`, `powerup_spikes`, `powerup_megafon`), Dauer und Takt mit `powerup_dauer`, `powerup_intervall`, `powerup_max` und `powerup_lebensdauer`.

**Geister-Möwen:** Wer rausfliegt, ist nicht raus – er fliegt als Möwe weiter (**WASD**) und kann alle 10 Sekunden mit der **Leertaste** einen Fisch fallen lassen. Wer drauftritt, rutscht aus.

**Der Ansager** ruft die großen Momente aus – auf allen PCs gesprochen und oben im Bild: **Doppel-Platsch!** (zwei Walrosse fallen binnen einer Sekunde), **Schollenbruch!** (erster Riss der Runde), **Urschrei!** (Battle Cry der höchsten Stufe), **Letztes Walross!** (Runde endet mit einem Überlebenden) und **Sudden Death!**. Damit er nicht nervt, spricht er nur einen Ruf zur Zeit; was zu lange warten müsste, entfällt.

**Punkte:** 3 für den Rundensieg, 1 für jedes Walross, das du zuletzt berührt hast (in den letzten 6 Sekunden), bevor es ins Wasser fiel.

## 6b. Spielmodus „Battle-Cry-Arena“

Ein Top-down-Shooter in einer rechteckigen Eis-Arena mit Eisblöcken als Deckung. Wer als **letztes Walross steht**, gewinnt die Runde. Wer zuerst **3 Runden** gewinnt, gewinnt das Match (höchstens 9 Runden). In der Lobby unter **Spielmodus** auswählen.

- **Leben:** Jedes Walross hat **100 Lebenspunkte** (Balken über dem Kopf, eigene Zahl oben links). Wer auf null ist, scheidet aus und schaut bis zum Rundenende zu – Wiederbelebung gibt es erst in der nächsten Runde.
- **Zielen:** Das Walross schaut immer zum **Mauszeiger** (Fadenkreuz), auch im Stehen. Laufen mit **WASD**, der **Sprint** geht in Laufrichtung.
- **Fisch-Kanone:** **Linke Maustaste** halten – alle 0,35 s fliegt ein Fisch (10 Schaden, kleiner Stoß, Reichweite 870 Pixel). Fische fliegen nicht durch Eisblöcke, und man trifft sich nie selbst. Beim Ausrutschen, Ankern und Brüllen schießt man nicht.
- **Robben-Granate:** **Rechte Maustaste** (einmal pro Druck, 5 s Pause) – das Walross ruft „Ork!“ und wirft eine Granate im Bogen über Hindernisse zum Mauszeiger (höchstens 420 Pixel weit). Nach 0,8 s explodiert sie: im Radius 110 gibt es **35 Schaden in der Mitte, 15 am Rand** und einen Stoß – auch hinter Wänden. Der Werfer selbst nimmt nur den halben Schaden.
- **Eiszapfen-Falle:** **Q** (6 s Pause) legt unter dir eine Falle. Nach 1 s ist sie scharf und hält 25 s; höchstens 2 pro Spieler (die älteste verschwindet). Gegner im Umkreis von 34 Pixeln nehmen **25 Schaden** und **rutschen 1,2 s aus**. Die eigene Falle wirkt nie; Gegner sehen sie nur blass. Granaten und Fallen verschwinden am Rundenende, und die **Schallwelle des Brüll-Supers löscht gegnerische Granaten und Fallen** im Radius.
- **Eis:** In der Arena ist das Eis griffig – die Walrosse sind flinker und rutschen kaum.
- **Frostring:** Ab **Sekunde 60** zieht sich ein Frostkreis um die Mitte zusammen; nach 45 Sekunden (Sekunde 105) ist die sichere Zone weg. Außerhalb kostet es **8 Leben pro Sekunde**. So endet jede Runde.
- **Brüll-Super** (statt des normalen Battle Cry): **E halten** oder ins **Mikrofon brüllen** lädt einen Super auf – je **lauter und länger**, desto schneller. Bei Urschrei-Lautstärke ist er nach 2,5 s voll, per Taste E nach gut 3,5 s, beim leisen Grunzen nach rund 6 s. Ein wachsender Ring um das Walross zeigt allen die Ladung (weiß → gelb → rot), unten im HUD läuft der eigene Balken.
  - **Wer lädt, ist verwundbar:** Er steht still, kann nicht schießen und nimmt **1,5-fachen Schaden**. Kurzes Luftholen (bis 0,25 s) unterbricht nicht; wer bei 100 % weiterbrüllt, bleibt verwundbar.
  - **Loslassen** (oder verstummen) löst eine **Schallwelle** aus. Sie geht durch Eisblöcke und fegt gegnerische Fische weg:

    | Stufe | ab Ladung | Radius | Schaden | Stoß |
    | --- | --- | --- | --- | --- |
    | 1 Grunzen | 35 % | 180 | 20 | 300 |
    | 2 Brüllen | 70 % | 280 | 40 | 480 |
    | 3 Urschrei | 100 % | 420 | 65 | 700 |

  - Danach **6 s Pause**. Unter 35 % verpufft die Ladung (1 s Pause), Ausrutschen bricht das Laden ab. Nach einer Pause zählt erst **neues** Brüllen – einmal kurz still sein.
  - Beim Mikrofon zählt nur die Lautstärke als Zahl (wie beim Battle Cry geht kein Ton übers Netz). Push-to-Roar gilt auch hier.
- **Power-ups:** Alle 8 s liegt ein Fundstück in der Arena (höchstens 3, je 15 s); wer in 40 Pixel Reichweite kommt, sammelt es ein. Erkennbar an Symbol, Farbe und Buchstabe. In der Lobby schaltet das Häkchen **Power-ups** alle ein/aus; in der Config lässt sich jeder Typ einzeln abschalten (`powerup_netzteil`, `powerup_pizza`, `powerup_schischa`).
  - **Netzteil (N):** Der nächste Granatenwurf (rechte Maustaste) ist ein explodierendes PC-Netzteil – unabhängig von der Pause. Zünder 1,5 s, Radius 190, **60 Schaden in der Mitte → 25 am Rand**, starker Stoß. Getroffene haben 2 s **Kurzschluss**: keine Waffen, kein Brüllen.
  - **Scharfe Pizza (P):** 6 s **Feuerspucken** statt Fisch (Kegel 170 Pixel, 50°, 3 Schaden alle 0,1 s, nicht durch Wände) und **Tempo ×1,3**.
  - **Schischa (S):** Eine Rauchwolke (Radius 160, 8 s) am Fundort. Der Finder **heilt** darin 6 Leben pro Sekunde (höchstens bis 100); wer im Rauch steht, ist **von außen unsichtbar** (Bots zielen nicht auf ihn).
  - Erneutes Einsammeln setzt die Dauer neu; verschiedene Power-ups wirken gleichzeitig.
- **Hieb, Anker** funktionieren wie auf der Eisscholle.
- **Ende:** Nach dem letzten Abschuss läuft die Runde noch 1 Sekunde weiter (ohne Schaden), dann kommt der Punktestand. Fallen die letzten beiden im selben Moment, ist es ein Unentschieden.

**Punkte:** 3 für den Rundensieg, 1 für jeden Abschuss (wer den letzten Treffer setzt). Am Matchende zeigt die Statistik **Abschüsse** und **Schaden**. Siege und Punkte zählen wie gewohnt zur Abend-Wertung.

Alle Zahlen (Leben, Arenagröße, Frost, Kanone, Granate, Falle, Brüll-Super, Power-ups, Tempo) stehen in `config/spielmodi.cfg` im Abschnitt `[arena]`.

## 6c. Spielmodus „Bauchrutsch-Rennen“

Auf dem Bauch um die Wette: 2–12 Walrosse rutschen über eine geschlossene Eisstrecke mit Schneewänden. Ein Rennen ist eine Runde im Match. In der Lobby unter **Spielmodus** auswählen; dort stellt der Host auch die **Umläufe** ein (2, 3 oder 5, Standard 3 – ein Rennen dauert dann gut eine Minute), die **Strecke** (auch **Zufall**: jedes Rennen wird neu ausgelost) und das Häkchen **Hindernisse**.

- **Steuerung:** wie immer – **WASD** sind Himmelsrichtungen, **Leertaste** der Sprint, **F** der Hieb, **Shift** der Anker. Die Kamera fährt mit dem eigenen Walross mit (mit etwas Vorausblick), dreht sich aber nicht. Unten rechts zeigt die **Minikarte** die Strecke und alle Walrosse (du bist der große Punkt).
- **Start:** Im ersten Rennen stehen alle ausgelost in zwei Spalten hinter der Startlinie (Schachbrett). In den folgenden Rennen steht der Letzte des vorigen Rennens vorn.
- **Wertung:** Oben links steht z. B. „Platz 2/5 · Umlauf 1/3 · 0:24“. Der Weg wird entlang der Strecke gemessen: Wer rückwärts fährt, verliert Weg („Falsche Richtung!“), Hin und Her über die Linie bringt nichts. „Letzter Umlauf!“ meldet sich einmal, sobald der Erste ihn beginnt.
- **Ziel:** Wer nach allen Umläufen die Linie überfährt, steht danach auf der **Zielscholle** neben der Startgeraden und schaut zu; die Kamera folgt dem Besten, der noch fährt.
- **Ende:** Sobald alle im Ziel sind, **25 Sekunden nach dem ersten Zieleinlauf** oder spätestens nach **180 Sekunden**. Ist dann noch niemand im Ziel, gewinnt der Führende. Wer geht, scheidet aus der Wertung aus.
- **Wände:** Sie sind aus Schnee: Wer dagegen rutscht, prallt ab. Wer trotzdem hinausgerät, fällt ins Wasser (ohne Hindernisse: wird auf die Strecke zurückgesetzt).
- **Battle Cry und Rammen:** Der Battle Cry wirkt hier noch wie auf der Eisscholle (Druckwelle). Ein Sprint-Treffer schubst nur halb so stark (300 statt 600).
- **Bots** (`--bot`) fahren der Mittellinie nach und sprinten ab und zu auf den Geraden.

**Strecken:**

| Strecke | Charakter |
|---|---|
| **Gletscherring** | Einsteigerstrecke (rund 6900 px lang, 320 px breit), kein Wasser, dazu 2 Eisberge und 1 Fischschwarm |
| **Robbenbucht** | breit (380 px), zwei offene Kanten zur Bucht, 2 Wasserlöcher, 3 Fischschwärme – hier wird geschubst |
| **Eisbergpass** | schmal (280 px), S-Kurven, 5 Eisberge, 2 Blankeis-Stücke, 1 Schwarm – hier zählt Steuern |

**Hindernisse** (Häkchen in der Lobby; aus = alle Wände zu, keine Eisberge, Löcher, Blankeis und Schwärme):

- **Eisberge** sind feste Kreise: Man prallt ab.
- **Offene Kanten** haben keine Wand; ab halber Breite + 10 px fällt man ins Wasser. **Wasserlöcher**: Mit der Mitte hinein heißt Sturz.
- **Sturz:** Platscher wie auf der Eisscholle (Statistik zählt mit dem letzten Schubser, keine Punkte). Nach 1,5 s kommt das Walross auf der Mittellinie zurück, 100 px hinter der Sturzstelle (und weiter zurück, bis 60 px ringsum keine Gefahr liegt); der Weg wird auf diesen Punkt gesetzt. Wer im Wasser liegt, wird vom Schrei nicht getroffen. Nach dem Zieleinlauf, dem Rennende oder Verlassen des Spiels kommt niemand mehr zurück.
- **Blankeis** ist sehr rutschig (Reibung 0,25 statt 0,6).
- **Fischschwärme:** 9 Fische pendeln quer über die Bahn (überall gleich, aus der Rennzeit berechnet). Unter 60 px Abstand rutscht man 0,8 s lang aus – je Walross höchstens alle 2,5 s.
- **Bots** fahren vor Eisberg oder Loch durch die breitere Lücke.

**Schrei-Bremse:** Ein Battle Cry bremst alle, die im Rennen in Reichweite **vor** dir fahren (Grunzen 220 px / 0,8 s, Brüllen 320 px / 1,4 s, Urschrei 450 px / 2,0 s; Tempo ×0,7 / ×0,55 / ×0,4). Du selbst verlierst kein Tempo, der Schrei klingt nach 6 s wieder ab. Gebremste haben einen eisblauen Ring, danach sind sie 2,5 s immun; Sprint hilft dagegen. Die Werte stehen in [rennen] (schrei_*).

**Punkte:** 5 / 3 / 2 / 1 für die Plätze 1–4. Wer zuerst **3 Rennen** gewinnt, gewinnt das Match (höchstens 5 Rennen). Am Matchende zeigt die Statistik **Rennsiege** und **Zieleinläufe**.

Alle Zahlen (Umläufe, Punkte, Nachlauf, Zeitlimit, Fahrwerte) stehen in `config/spielmodi.cfg` im Abschnitt `[rennen]`; die Strecken samt Hindernissen sind reine Daten in `modes/rennen/race_tracks.gd` (Bauregeln dort im Kopf, `tests/test_rennen.gd` erzwingt sie).

## 6d. Spielmodus „Herde gegen Eisbär“

Ein Team-Modus für 2–12 Spieler: **Einer jagt als Eisbär, alle anderen sammeln als Herde gemeinsam Fische** und lassen sich nicht fangen. In der Lobby unter **Spielmodus** auswählen; die Option **Runden** legt fest, wie lange das Match dauert (Standard: jeder ist einmal Bär, sonst 3 oder 6 Runden).

- **Das Feld:** Ein rundes Eisfeld mit Schneewall – niemand fällt ins Wasser. Sechs Eisblöcke geben Deckung. Je mehr Spieler, desto größer das Feld.
- **Der Bär** wechselt jede Runde (gemischt, nie zweimal hintereinander). Er startet in der Mitte und darf erst nach **3 Sekunden** los. Er ist dreimal so schwer und träger als ein Walross, sprintet aber schneller (Sprint alle 4 Sekunden). Hut, Brille und Foto behält jeder auch als Bär; der Ring um seinen Körper trägt die Spielerfarbe. In den ersten Sekunden zeigt ein Pfeil „EISBÄR“ auf ihn.
- **Fangen** heißt berühren (rund 60 Pixel). Wer gefangen ist, scheidet bis zum Rundenende aus und schaut zu.
- **Fische:** Die Herde gewinnt, sobald sie gemeinsam **5 Fische je Walross** gesammelt hat. Es liegen immer ein paar Fische auf dem Feld (Ersatz nach 1,5 Sekunden); wer zuerst dran ist, sammelt. Der Bär sammelt nicht.
- **Sieg der Herde:** Jedes Walross, das dann noch frei ist, bekommt den Rundensieg. **Sieg des Bären:** Er gewinnt, wenn alle gefangen sind oder die Zeit (75 Sekunden) abläuft. Sind beides im selben Moment der Fall, gewinnt der Bär.
- **Verlassen:** Geht der Bär, endet die Runde ohne Sieger. Geht ein freies Walross, scheidet es ohne Fang-Punkt aus und das Fischziel sinkt um seine 5 Fische.
- **Gemeinsam brüllen verjagt den Bären:** Brüllen genug Walrosse (mindestens Stufe 2, höchstens 420 Pixel vom Bären entfernt) innerhalb von **1 Sekunde**, flieht er **4 Sekunden** lang von selbst, fängt dabei niemanden und lässt sich danach **6 Sekunden** nicht mehr verjagen. Nötig sind 2 Schreie bei 2–6 freien Walrossen, 3 bei 7–9 und 4 bei 10–11. Das letzte freie Walross schafft es allein, aber nur mit einem Urschrei und nur für 2 Sekunden. Die Punkte über dem Bären zeigen, wie viele Schreie noch fehlen (grau = er ist gerade unbeeindruckt), der Kreis um ihn die Reichweite.
- **Battle Cry:** Walrosse stoßen sich beim Brüllen nicht gegenseitig weg. Zwischen Walross und Bär wirkt die normale Druckwelle (den schweren Bären bewegt sie nur wenig).
- **Tipp:** Für diesen Modus ist **Push-to-Roar** zu empfehlen. Sitzen mehrere im selben Raum, löst ein lauter Nachbar sonst auch die Mikrofone der anderen aus.
- Oben in der Statuszeile steht „Fische 7/20 · Walrosse 4/5 · 0:43“ (verbleibende Zeit); der Bär liest vorweg „Du bist der EISBÄR – fang alle!“.

**Punkte:** 1 für jeden Fisch, 2 fürs Überleben beim Sieg der Herde, 2 für jeden Fang, 3 für den Sieg des Bären, 1 fürs Mitbrüllen beim Verjagen. Der Rundensieg zählt für alle Gewinner. Die Statistik zeigt **Fänge**, **Fische** und **Bär verjagt**.

Alle Zahlen (Feldgröße, Rundenzeit, Bärwerte, Fischziel, Punkte) stehen in `config/spielmodi.cfg` im Abschnitt `[eisbaer]`.

## 7. Mit mehreren Instanzen auf einem PC testen

**Im Editor:** Menü **Debug → Customize Run Instances …** (in der deutschen Oberfläche sinngemäß „Ausführungsinstanzen anpassen“) → mehrere Instanzen aktivieren, Anzahl z. B. **3**. Dann startet F5 drei Fenster. In einem hosten, in den anderen per IP `127.0.0.1` beitreten.

**Per Kommandozeile** (schneller, alles nach dem einzelnen `--` gehört dem Spiel):

```bat
set GODOT=C:\Tools\Godot\Godot_v4.7.2-stable_win64_console.exe

start "" %GODOT% --path . -- --profil=horst --name=Horst --host --autostart=3
start "" %GODOT% --path . -- --profil=erna  --name=Erna  --join=127.0.0.1
start "" %GODOT% --path . -- --profil=kalle --name=Kalle --join=127.0.0.1
```

| Test-Argument | Wirkung |
| --- | --- |
| `--name=Horst` | Spielername |
| `--host` | sofort hosten |
| `--modus=arena` | nur mit `--host`: diesen Spielmodus wählen (`eisscholle`, `arena`, `rennen`, ID aus `config/spielmodi.cfg`; ohne: der erste, also die Eisscholle) |
| `--bots=3` | nur mit `--host`: 3 feste Bots in die Lobby holen (mit `--autostart` zählen sie mit) |
| `--join=IP` | sofort beitreten |
| `--autostart=3` | Host startet das Match, sobald 3 Spieler da sind |
| `--autostart-delay=30` | … aber erst 30 Sekunden danach |
| `--profil=horst` | eigene Einstellungen und Extras unter `profile/horst/` (nur a–z, 0–9, `_`, `-`) – so hat jede Instanz ihren eigenen Skin |
| `--extras-test` | füllt alle Extras mit Maximalgröße (ohne zu speichern) und meldet, wann alle fremden Extras da sind |
| `--bot` | ein Bot steuert das eigene Walross |
| `--mode-set=siege_fuer_match:2,schrumpfen_ab:5.0,scholle:donut,event_intervall:6.0` | Modus-Einstellungen überschreiben (kürzere Testrunden). Wirkt nur beim Host – er schickt die Einstellungen an alle |
| `--quit=60` | nach 60 Sekunden beenden (auch mitten im Match) |
| `--screenshot=bild.png --screenshot-delay=5` | Bildschirmfoto speichern |
| `--intro` | Intro trotzdem zeigen (z. B. mit `--screenshot=intro.png --screenshot-delay=38` für das Titelbild) |

Mit `--headless` vor dem `--` laufen Instanzen ganz ohne Fenster (z. B. als Bots).

Mit irgendeinem Test-Argument oder mit `--headless` startet das Spiel ohne Intro direkt im Hauptmenü – Tests und Bots bleiben so schnell.

**Automatische Tests:**

```bat
rem Schrei-Erkennung, Brüllstärke für den Brüll-Super (Schwelle, Push-to-Roar, ohne Brüll-Test)
%GODOT% --headless --path . -s res://tests/test_mikrofon.gd
rem Ansager: Warteschlange, Sperrzeiten, alle Rufe im Modus Eisscholle
%GODOT% --headless --path . -s res://tests/test_ansager.gd
rem Extras: Skin, Stimme, Foto, Speichern, Verteilen, Farbwünsche
%GODOT% --headless --path . -s res://tests/test_extras.gd
rem Abend-Wertung und Siegerehrung: Addieren, Namen, Preise, Speichern, Podest
%GODOT% --headless --path . -s res://tests/test_abend.gd
rem Intro: Hauptszene, Dauer, Bilder und Texte, Titelbild, Überspringen (nicht mit F11)
%GODOT% --headless --path . -s res://tests/test_intro.gd
rem Lobby-Optionen: Standardwerte, ungültige Werte, fertige Match-Einstellungen
%GODOT% --headless --path . -s res://tests/test_lobby_optionen.gd
rem Schollen: Klassisch wie bisher, Donut-Loch, Treibeis-Drift und Sprung, Startplätze für 2–12 Spieler
%GODOT% --headless --path . -s res://tests/test_schollen.gd
rem Zufallsevents: Schalter, Takt 16–24 s, Orca/Schneesturm/Robben auf allen Schollen, Kern bleibt, Wind weg nach Reset
%GODOT% --headless --path . -s res://tests/test_ereignisse.gd
rem Power-ups: Schalter, Auslegen auf allen Schollen, Einsammeln, alle vier Wirkungen, Ablauf nach 8 s
%GODOT% --headless --path . -s res://tests/test_powerups.gd
rem Arena: Startplätze für 2–12 Spieler, Fisch-Kanone (Treffer, Wände, Reichweite), Abschuss, Doppel-K.-o., Frostring, Bots, Zielen,
rem        Brüll-Super (Ladetempo, Verwundbarkeit, Luftholen, Stufen, Verpuffen, kein doppelter Battle Cry, danach Eisscholle),
rem        Robben-Granate und Eiszapfen-Falle (Flanke, Pausen, Schaden, Stoß, Höchstzahl, Lebensdauer, Löschen per Schallwelle, Rundenende)
%GODOT% --headless --path . -s res://tests/test_arena.gd
rem Rennen: Strecke und Startplätze für 2–12 Spieler, Umläufe, Plätze, Ziel, Nachlauf, Zeitlimit, Wände, Bot-Rennen, place_at, Schrei-Bremse, Hindernisse, drei Strecken, revive
%GODOT% --headless --path . -s res://tests/test_rennen.gd
rem Herde gegen Eisbär: Team-Sieg im Match, Haken im Kern, Feld und Startplätze für 2–12 Spieler, Rollen und Bärwerte,
rem        jeder einmal Bär, Fangen, Fische, Ende (Herde/Bär), Verlassen, gemeinsames Brüllen (Schwelle, Flucht, Pause),
rem        Wall hält, Bots (vorher einmal --headless --import)
%GODOT% --headless --path . -s res://tests/test_eisbaer.gd
rem Hauptmenü: „Mein Walross“ aus Hauptmenü und Lobby, Rückweg, Farben, gilt in jedem Modus
%GODOT% --headless --path . -s res://tests/test_menue.gd
rem Bots: hinzufügen/entfernen, Auffüllen, Platz machen, Farben, LAN-Zählung, Lobby-Bereich, ein Match Eisscholle mit 3 Bots (gut 1 Minute)
%GODOT% --headless --path . -s res://tests/test_bots.gd
rem Bildvergleich: Walross ohne Skin sieht aus wie vorher, Foto sitzt richtig (braucht ein Fenster, also ohne --headless)
%GODOT% --path . -s res://tests/test_walross_bild.gd
```

**Eisscholle mit 3 Bots** (eine einzige Instanz ohne Fenster; das eigene Walross steuert `--bot`):

```bat
%GODOT% --headless --path . -- --profil=horst --name=Horst --host --bots=3 --autostart=4 --bot --mode-set=siege_fuer_match:1 --quit=180
```

**Arena mit Bots** (Host und zwei Clients ohne Fenster; alle drei schreiben dieselben `[Arena]`-Zeilen):

```bat
start "" %GODOT% --headless --path . -- --profil=horst --name=Horst --host --modus=arena --autostart=3 --bot --mode-set=siege_fuer_match:2,frost_ab:20.0 --quit=120
start "" %GODOT% --headless --path . -- --profil=erna  --name=Erna  --join=127.0.0.1 --bot --quit=120
start "" %GODOT% --headless --path . -- --profil=kalle --name=Kalle --join=127.0.0.1 --bot --quit=120
```

**Rennen mit Bots** (Host und zwei Clients ohne Fenster; alle drei schreiben dieselben `[Rennen]`-Zeilen):

```bat
start "" %GODOT% --headless --path . -- --profil=horst --name=Horst --host --modus=rennen --autostart=3 --bot --mode-set=umlaeufe:2,siege_fuer_match:1 --quit=200
start "" %GODOT% --headless --path . -- --profil=erna  --name=Erna  --join=127.0.0.1 --bot --quit=200
start "" %GODOT% --headless --path . -- --profil=kalle --name=Kalle --join=127.0.0.1 --bot --quit=200
```

**Herde gegen Eisbär mit Bots** (alle drei schreiben dieselben `[Eisbaer]`-Zeilen):

```bat
start "" %GODOT% --headless --path . -- --profil=horst --name=Horst --host --modus=eisbaer --autostart=3 --bot --mode-set=runden:3,rundenzeit:30.0 --quit=180
start "" %GODOT% --headless --path . -- --profil=erna  --name=Erna  --join=127.0.0.1 --bot --quit=180
start "" %GODOT% --headless --path . -- --profil=kalle --name=Kalle --join=127.0.0.1 --bot --quit=180
```

**Lasttest** mit 12 Instanzen (dauert gut 3½ Minuten, braucht Python 3):

```bat
python tests\lasttest_extras.py --godot %GODOT%
```

Er startet 12 Instanzen ohne Fenster und vergleicht die Zeit vom Matchstart bis Runde 1 mit und ohne Extras (Lauf A: Start 30 s nach dem Beitreten, alle Extras müssen vorher da sein; Lauf B: sofortiger Start). Erlaubt sind höchstens 0,5 s Unterschied. Die Ausgaben jeder Instanz liegen danach in `build/lasttest/`.

## 8. Exporte bauen (Windows & Linux)

Einmalig: **Export-Vorlagen installieren** → im Editor **Editor → Manage Export Templates …** („Export-Vorlagen verwalten“) **→ Download and Install** (ca. 1 GB).

Dann:

1. **Project → Export …** („Projekt → Exportieren“)
2. Die Vorlagen **Windows** und **Linux** sind schon eingerichtet.
3. **Export All …** („Alle exportieren“) → **Release**.
4. Ergebnis:
   - `build/windows/WalrossBattleCry.exe`
   - `build/linux/WalrossBattleCry.x86_64`

Jeweils **eine einzige Datei** – einfach auf die anderen PCs kopieren (USB-Stick, Netzlaufwerk …).

Oder per Kommandozeile:

```bat
%GODOT% --headless --path . --export-release "Windows" build/windows/WalrossBattleCry.exe
%GODOT% --headless --path . --export-release "Linux" build/linux/WalrossBattleCry.x86_64
```

**Unter Linux** die Datei einmal ausführbar machen:

```sh
chmod +x WalrossBattleCry.x86_64
./WalrossBattleCry.x86_64
```

## Fertige Builds aus GitHub Actions

Jeder Push auf `main` und jeder Pull Request baut automatisch (`.github/workflows/build.yml`) eine Windows- und eine Linux-Version – ganz ohne lokale Godot-Installation:

- **Download:** GitHub → *Actions* → den Lauf öffnen → unten bei *Artifacts* `WalrossBattleCry-windows-<hash>` bzw. `WalrossBattleCry-linux-<hash>` (jeweils eine ZIP).
- **Release erstellen:** Tag pushen, z. B. `git tag v0.1 && git push origin v0.1`. Der Workflow legt dann ein GitHub-Release mit beiden ZIPs an.
- **Windows-SmartScreen:** Die `.exe` ist nicht signiert. Bei der Warnung „Der Computer wurde durch Windows geschützt“ auf **Weitere Informationen → Trotzdem ausführen** klicken.
- **Linux:** Nach dem Entpacken ggf. `chmod +x WalrossBattleCry.x86_64`.
- Die Godot-Version steht zentral in `GODOT_VERSION` in der Workflow-Datei.

## 9. Windows-Firewall

Das Spiel nutzt **UDP-Port 24680** (Spiel) und **UDP-Port 24681** (Spiele im LAN finden).

Beim ersten Hosten fragt Windows meist von selbst: **„Zugriff zulassen“** klicken und dabei **„Private Netzwerke“** anhaken. Das LAN der Party muss in Windows als **privates Netzwerk** eingestellt sein (Einstellungen → Netzwerk & Internet → Eigenschaften → Netzwerkprofil: *Privat*).

Klappt es trotzdem nicht, auf dem **Host-PC** in einer **Eingabeaufforderung als Administrator**:

```bat
netsh advfirewall firewall add rule name="Walross Battle Cry" dir=in action=allow protocol=UDP localport=24680-24681
```

Unter Linux (falls eine Firewall aktiv ist, z. B. `ufw`):

```sh
sudo ufw allow 24680:24681/udp
```

## 10. Einstellungen anpassen

**Spielregeln** (Rundenzahl, Zeiten, Schollengröße, Arena-Werte wie Leben, Frost, Fisch-Kanone, Granate, Falle und Brüll-Super, Rennen-Werte wie Umläufe, Punkte und Fahrwerte, Eisbär-Werte wie Rundenzeit, Fischziel, Bärstärke und Flucht …): `config/spielmodi.cfg`. Die Datei ist mit jedem Texteditor lesbar und kommentiert. Danach das Spiel neu starten. Es zählt die Datei des **Hosts** – er schickt die Einstellungen beim Start an alle.

**Lobby-Optionen:** Mit `lobby_optionen` legt ein Modus fest, was der Host in der Lobby einstellen kann. Ein Eintrag mit `"werte"` wird eine Auswahlliste, ohne `"werte"` ein Häkchen; voreingestellt ist der gleichnamige Wert im Abschnitt (z. B. `scholle="klassisch"`, `zufallsevents=true`, `powerups=true`). Bei Exporten wird sie **ins Spiel eingebaut** – nach Änderungen also neu exportieren.

**Walross-Physik** (Tempo, Rutschigkeit, Sprint-Stärke …): `core/walrus/walrus.tscn` im Editor öffnen, den Knoten *Walrus* anklicken – rechts im Inspektor stehen alle Werte mit Erklärung.

**Persönliche Einstellungen** (Name, Mikrofon, Brüll-Test, Aussehen des Walrosses im Abschnitt `[skin]`) speichert jeder PC selbst:

- Windows: `%APPDATA%\Godot\app_userdata\Walross Battle Cry\einstellungen.cfg`
- Linux: `~/.local/share/godot/app_userdata/Walross Battle Cry/einstellungen.cfg`
- Mit `--profil=NAME` stattdessen im Unterordner `profile/NAME/`

**Abend-Wertung** (nur auf dem Host): `abend.cfg` im selben Ordner. Löschen oder „Neuer Abend“ in der Lobby = neuer Abend.

Einmal gestaltet, gilt dein Walross (Farbwunsch, Hut, Brille, Schnurrbart, Titel, Stimme, Foto) in **allen Spielmodi** – auch in künftigen. Es gibt genau ein Walross pro PC (bzw. pro `--profil`), keine Varianten je Modus.

**Eigene Aufnahmen** (Reiter „Stimme“) liegen daneben im Unterordner `extras/` als `schrei_1.pcm` … `platsch_schrei.pcm` (rohes 16-Bit-PCM, mono, 22 050 Hz). Löschen = Standard-Sound.

**Das eigene Foto** (Reiter „Foto“) liegt dort als `extras/foto.png` – nur der zugeschnittene Ausschnitt (256×256 Pixel, neu gespeichert, ohne Ortsangaben oder andere Metadaten des Originals). Löschen = gezeichnetes Gesicht.

Was Mitspieler dir schicken (ihr Skin, ihre Schreie, ihr Foto), liegt nur im Arbeitsspeicher und ist nach dem Verlassen der Lobby wieder weg.

**Sounds austauschen:** eigene `.wav`- oder `.ogg`-Dateien mit gleichem Namen in `assets/sounds/` ablegen. Die Platzhalter erzeugt `tools/platzhalter_sounds.py`.

## 11. Projektaufbau

```
core/                 Gemeinsamer Kern (für alle Spielmodi)
  network.gd          Hosten, Beitreten, Spielerliste (Autoload „Network“)
  lan_discovery.gd    Spiele im LAN finden (Autoload „LanDiscovery“)
  input_sync.gd       Tasten, Zielpunkt der Maus → Host (Autoload „InputSync“)
  microphone.gd       Mikrofon, Brüll-Test, Schrei-Erkennung (Autoload „Mic“)
  extras/extras.gd    Eigene Extras (Skin, Stimme, Foto) laden und an alle verteilen (Autoload „Extras“)
  extras/voice_clip.gd  Aufnahmen aufbereiten, prüfen, abspielbar machen
  extras/face_photo.gd  Foto laden, zuschneiden, prüfen, als Textur bereitstellen
  stats.gd            Statistik eines Matches (Autoload „Stats“)
  evening.gd          Abend-Wertung über alle Matches, startet die Siegerehrung (Autoload „Evening“)
  sfx.gd              Soundeffekte (Autoload „Sfx“)
  announcer.gd        Ansager- und Erzählerstimme mit Untertiteln (Autoload „Announcer“)
  music.gd            Musik (Autoload „Music“)
  settings.gd         Persönliche Einstellungen (Autoload „Settings“)
  mode_registry.gd    Liste der Spielmodi aus config/ (Autoload „ModeRegistry“)
  match/              Match-Ablauf, Spielmodus-Schnittstelle, HUD
  walrus/             Das Walross (Physik, Grafik, Aussehen), die Herde, Übungsplatz
  effects/            Effekte (Druckwellen-Ringe)
modes/
  eisscholle/         Spielmodus „Eisscholle“
    events/           Zufallsevents (Ablaufsteuerung, Orca, Schneesturm, Robbenparade)
    power_ups.gd      Power-up-Fische (Hering, Blubber-Schicht, Spikes, Megafon)
  rennen/             Spielmodus „Bauchrutsch-Rennen“
    race_tracks.gd    Strecken als reine Daten (Kontrollpunkte, Breite)
    race_track.gd     Strecke: Linie, Abfragen, Zeichnung, Schneewände und Eisberge (Host)
    race_hazards.gd   Hindernisse: Eisberge, Löcher, offene Kanten, Blankeis, Fischschwärme
    race_progress.gd  Rennlogik: Weg, Umlauf, Platz, Ziel (ohne Szene testbar)
    minimap.gd        Minikarte unten rechts
  eisbaer/            Spielmodus „Herde gegen Eisbär“
    snow_field.gd     Eisfeld (Schneewall, Eisblöcke, Startplätze, freie Punkte)
    fish_spots.gd     Zeichnet die Fische
    bear_painter.gd   Zeichnet den Eisbären
    bear_overlay.gd   „EISBÄR“-Pfeil, Brüll-Anzeige und Flucht-Zeichen am Bären
    roar_pact.gd      Gemeinsames Brüllen: Schwelle und Zeitfenster (ohne Szene testbar)
  arena/              Spielmodus „Battle-Cry-Arena“
    arena_map.gd      Karte (16:9, Eisblöcke, Wände, Startplätze)
    arena_weapons.gd  Fisch-Kanone, Robben-Granate, Eiszapfen-Falle
    arena_roar.gd     Brüll-Super (Laden, Verwundbarkeit, Schallwelle)
    arena_power_ups.gd Power-ups (Netzteil, scharfe Pizza, Schischa)
    arena_overlay.gd  Lebensbalken, Frostring, Ladering, Fadenkreuz
ui/                   Intro (Startszene), Hauptmenü/Lobby, Mikrofon-Bereich, Seite „Mein Walross“,
                      Siegerehrung (award_ceremony), Spieler-Porträt (player_portrait.gd)
assets/titelbild.png  Titelbild (Intro, Hauptmenü, Programmsymbol)
assets/intro/         Bilder des Intros (bild_1.svg … bild_5.svg; eigene bild_N.png/.jpg gehen vor)
assets/sounds/        Sounds
assets/voice/         Gesprochene Texte (erzeugt von tools/stimme_erzeugen.py)
assets/music/         Musik (erzeugt von tools/musik.py)
config/spielmodi.cfg  Einstellungen pro Spielmodus
config/stimme.cfg     Alle gesprochenen Texte (Untertitel + Vorlage für die Stimme)
tests/                Automatische Tests und Lasttest
tools/                Hilfsskripte (Sounds, Stimme und Musik erzeugen)
```

**Wie das Netzwerk funktioniert (kurz):** Der Host ist der Chef. Nur er rechnet die Physik. Die anderen PCs schicken ihm 60-mal pro Sekunde ihre Tasten (und Battle Cries), er schickt 60-mal pro Sekunde zurück, wo alle Walrosse sind. Dadurch sehen alle dasselbe und niemand kann schummeln.

**Extras (Skin, Stimme, Foto):** Wer beitritt, schickt seine Extras an den Host. Der Host prüft sie und reicht sie an alle anderen weiter – in kleinen Teilen mit Quittung, damit die Leitung für das Spiel frei bleibt (im Match nur noch gedrosselt). Kaputte oder zu große Daten werden verworfen; dann sieht das Walross einfach aus wie ohne Skin bzw. Foto und klingt wie ohne Aufnahme. Ein Foto muss genau 256×256 Pixel groß sein – das wird schon im Dateikopf geprüft, bevor das Bild überhaupt ausgepackt wird.

## 12. Einen neuen Spielmodus hinzufügen

Am Kern muss dafür **nichts** geändert werden:

1. Ordner `modes/<id>/` anlegen, z. B. `modes/beispiel/`.
2. Darin eine Szene `beispiel.tscn` mit einem Skript, das mit `extends GameMode` beginnt. Am einfachsten `modes/eisscholle/` kopieren und umbauen.
3. In `config/spielmodi.cfg` einen Abschnitt ergänzen:

   ```ini
   [beispiel]
   name="Beispiel"
   beschreibung="Kurze Beschreibung für die Lobby."
   szene="res://modes/beispiel/beispiel.tscn"
   siege_fuer_match=5
   ; optional: Einstellungen, die der Host in der Lobby wählt
   lobby_optionen=[{"key": "turbo", "name": "Turbo"}]
   turbo=false
   ```

4. Fertig – der Modus erscheint in der Lobby-Auswahl.

Was ein Modus tun muss, steht ausführlich in `core/match/game_mode.gd`:

| Funktion / Signal | Wann | Aufgabe |
| --- | --- | --- |
| `setup_mode()` | einmal, auf allen PCs | Szene vorbereiten |
| `prepare_round(n)` | Host, vor dem Countdown | Walrosse aufstellen (Steuerung aus) |
| `begin_round()` | Host, nach dem Countdown | Steuerung an, los |
| `round_finished.emit(sieger)` | Host | Runde ist vorbei |
| `team_round_finished.emit(sieger_ids, text)` | Host | Runde ist vorbei, mehrere Sieger (leer = niemand), eigener Text |
| `points_awarded.emit(id, punkte, grund)` | Host, jederzeit | Punkte vergeben |
| `callout.emit(key)` | Host, jederzeit | Ansager-Ruf bei allen, z. B. `"doppel_platsch"` (Schlüssel aus `config/stimme.cfg`) |
| `end_round()` | Host | aufräumen |
| `is_match_over(...)` | Host | optional: eigene Regel fürs Matchende |
| `get_abilities()` | alle PCs | optional: eigene Fähigkeiten-Zeile im HUD (`{"key", "label", "ready"}`; leer = die vier Standard-Fähigkeiten) |
| `get_charge()` | alle PCs | optional: eigener Ladebalken 0..1 (-1 = Taste-E-Balken) |
| `get_stat_columns()` | alle PCs | optional: eigene Spalten der Statistik am Matchende, z. B. `[["Abschüsse", "abschuesse"]]` |

**Bausteine für Shooter-Modi:** Jede Eingabe enthält `aim` (Zielpunkt der Maus in Weltkoordinaten) und `fire` (linke Maustaste) – immer mit `input.get("fire", false)` lesen, Bots liefern sie nicht unbedingt. Mit `walrus.face_aim = true` schaut das Walross zum Zielpunkt, `walrus.knock_out()` lässt es ohne Wasser ausscheiden, `herd.splash_on_death = false` schaltet den Platscher dabei ab und `herd.bot_extra` ergänzt die Bot-Eingabe (z. B. Zielen). Vorbild: `modes/arena/`.

**Bausteine für Rennmodi:** `walrus.place_at(pos, blick)` setzt ein Walross sofort an einen Ort (Tempo null, hält auch gegen die Physik), `herd.bot_driver` lässt die Bots nach eigener Logik fahren statt zu jagen, `continuous_cd` verhindert das Tunneln durch dünne Wände, `herd.cry_effect` (func(Schreier, Ziel, Stufe, Gegenschrei-Faktor)) und `herd.cry_radius` ersetzen die Druckwelle des Battle Cry, `walrus.revive(pos, blick)` holt ein ins Wasser gefallenes Walross zurück, `walrus.brake(dauer, faktor)` bremst ein Walross aus und `walrus.roar_slows = false` lässt das Brüllen kein Tempo kosten. Vorbild: `modes/rennen/`.

**Bausteine für Team-Modi:** `walrus.mass_factor` macht ein Walross schwerer oder leichter, `walrus.painter` (`func(ci, w)`, auf allen PCs setzen) ersetzt seine Zeichnung und `herd.bot_driver` (`func(w) -> Dictionary`) steuert die Bots komplett – alle drei sind ungesetzt wie bisher. Soll die Druckwelle nur bestimmte Paare treffen (z. B. keine Mitstreiter), setzt der Modus `herd.cry_effect` und ruft darin für die übrigen `herd.push_by_cry(schreier, ziel, stufe, faktor)`. Vorbild: `modes/eisbaer/`.

**Gehaltenes Brüllen:** Mit `InputSync.hold_roar = true` (in `setup_mode`, in `_exit_tree` wieder `false`) enthält jede Eingabe `roar` (Brüllstärke 0..1: Taste E = 0,7, Mikrofon über `Mic.roar_strength()` 0,4 … 1,0) und `roar_db` (Pegel, 0 = Taste); einzelne Battle-Cry-Ereignisse ruhen dann. `herd.battle_cry_enabled = false` schaltet die Druckwelle der Herde ab.

Die Walrosse bringt man mit dem fertigen Baustein `core/walrus/walrus_herd.gd` (Knoten *WalrusHerd*) ins Spiel – siehe `modes/eisscholle/eisscholle.tscn`.

**Aussehen gehört dem Spieler, nicht dem Modus.** Wer die *WalrusHerd* benutzt, bekommt Skin, Farbe und Stimme automatisch. Wer selbst zeichnet, nimmt `WalrusPainter` mit `Extras.get_look(id)` und `Network.player_color(id)`, für Schreie `Extras.play_voice()` und für Namen `Extras.full_name()`. Ein Modus speichert nie ein eigenes Aussehen.

## 13. Hilfe, es geht nicht!

| Problem | Lösung |
| --- | --- |
| Das Spiel taucht nicht in der LAN-Liste auf | IP des Hosts eintippen. Firewall prüfen (Abschnitt 9). Alle im selben Netzwerk/WLAN? |
| „Keine Verbindung zum Host möglich“ | Firewall auf dem **Host**-PC (Abschnitt 9). IP richtig? |
| „Falsche Spielversion“ | Alle müssen denselben Export verwenden. |
| „Das Match läuft bereits“ | Warten, bis der Host wieder in der Lobby ist. |
| Ich bin allein – reicht das? | Ja: hosten und in der Lobby **+ Bot hinzufügen** (Abschnitt 3, „Mit Bots spielen“). |
| Brüllen wird nicht erkannt | In der Lobby das richtige Mikrofon wählen und den Brüll-Test wiederholen. Bei Push-to-Roar: E halten! |
| Brüllen wird ständig erkannt | Brüll-Test wiederholen und dabei beim „normal sprechen“ ruhig etwas lauter sprechen. Oder Push-to-Roar einschalten. |
| Kein Ton | Lautstärke des Systems prüfen. Sounds liegen in `assets/sounds/`. |
| Der Ansager löst mein Mikrofon aus | Über Lautsprecher hört das Mikro den Ansager (wie alle Effekte). Headset benutzen, den Brüll-Test wiederholen oder Push-to-Roar einschalten (Abschnitt 5). |
| Fehlermeldungen sehen | Die `…_console.exe` von Godot verwenden, oder im Editor unten das Fenster **Ausgabe** öffnen. |

## 14. Texte und Stimme ändern

Alles, was im Spiel gesprochen wird (Intro, Ansager, Siegerehrung), steht in **`config/stimme.cfg`**. Dieselbe Datei liefert die Untertitel im Spiel und die Vorlage für die Sprachausgabe. Zu jedem Schlüssel gehört eine Audiodatei `assets/voice/<schlüssel>.wav` (oder `.ogg`, geht vor). Fehlt sie, erscheint im Spiel nur der Text.

Die Stimme erzeugt **Piper** (Text-zu-Sprache, läuft offline) mit der deutschen Stimme **de_DE-thorsten-high**. Werkzeug und Stimmmodell (gut 100 MB) liegen außerhalb des Projekts in `~/.cache/walross-piper` und kommen nicht ins Repo. Einmalig einrichten (Python 3 nötig; unter Linux `venv/bin/python` statt `venv\Scripts\python`):

```bat
python -m venv %USERPROFILE%\.cache\walross-piper\venv
%USERPROFILE%\.cache\walross-piper\venv\Scripts\python -m pip install piper-tts==1.8.0
%USERPROFILE%\.cache\walross-piper\venv\Scripts\python -m piper.download_voices de_DE-thorsten-high --data-dir %USERPROFILE%\.cache\walross-piper
```

Dann im Projektordner:

```bat
rem alle Texte neu einsprechen
python tools\stimme_erzeugen.py
rem nur einen Text neu (nach einer Änderung in stimme.cfg)
python tools\stimme_erzeugen.py --nur urschrei
rem prüfen, ob zu jedem Text eine Audiodatei da ist (ohne Piper)
python tools\stimme_erzeugen.py --pruefen
```

Danach Godot einmal öffnen (oder `%GODOT% --headless --path . --import`), damit die neuen Dateien eingelesen werden, und die `.wav`- und `.import`-Dateien mit einchecken.

- **Betonung falsch?** Im Abschnitt `[aussprache]` denselben Schlüssel mit einer Lautschrift-Hilfe eintragen, z. B. `sudden_death="Sadden Dess!"`. Das ändert nur den gesprochenen Text, der Untertitel bleibt.
- **Klang:** Das Skript normalisiert den Pegel und senkt die Abtastrate im WAV-Kopf um rund 8 % – die Stimme klingt dadurch tiefer und getragener. Ansager-Rufe werden schneller gesprochen als die Erzählung.
- **Eigene Aufnahme statt Piper:** einfach eine `.wav`/`.ogg` mit dem Schlüssel als Namen nach `assets/voice/` legen.
- **Neuer Ruf:** Schlüssel in `[ansager]` eintragen, Stimme erzeugen, im Modus `callout.emit("schlüssel")` aufrufen (Abschnitt 12).

**Musik:** `python tools/musik.py` erzeugt `assets/music/intro.wav` (45 s) und `assets/music/siegerehrung.wav` (30 s, Schleife) – rein synthetisch, ohne Zusatzpakete. Ein schöneres Stück einfach als `assets/music/intro.ogg` bzw. `siegerehrung.ogg` ablegen (geht vor) und die Quelle unten ergänzen. Die Musik läuft 10 dB leiser als die Stimme; beides folgt der Effekt-Lautstärke.

## 15. Quellen und Lizenzen

| Was | Quelle | Lizenz |
| --- | --- | --- |
| Sprachausgabe-Werkzeug | Piper, <https://github.com/OHF-Voice/piper1-gpl> (Paket `piper-tts` 1.8.0; Nachfolger von rhasspy/piper) | GPL-3.0 – nur zum Erzeugen benutzt, nicht Teil des Spiels |
| Stimme | `de_DE-thorsten-high`, <https://huggingface.co/rhasspy/piper-voices/tree/main/de/de_DE/thorsten/high>; Datensatz Thorsten-Voice von Thorsten Müller, <https://github.com/thorstenMueller/Thorsten-Voice> | Datensatz laut Modellkarte CC0 |
| Gesprochene Texte (`assets/voice/`) | mit dieser Stimme aus `config/stimme.cfg` erzeugt | Teil des Projekts |
| Musik (`assets/music/`) | `tools/musik.py`, synthetisch | Teil des Projekts |
| Soundeffekte (`assets/sounds/`) | `tools/platzhalter_sounds.py`, synthetisch | Teil des Projekts |
| Titelbild (`assets/titelbild.png`) | eigenes Bild des Projekts | Teil des Projekts |
| Intro-Bilder (`assets/intro/`) | eigene Zeichnungen (SVG, nur Formen und Verläufe) | Teil des Projekts |
