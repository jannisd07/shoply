# Artikel hinzufügen neu + Plus-Fehler (Paket G4, Nacht 13.12.2026)

Owner (12.12.): „Die Vorschläge darüber sehen kacke aus: erstens nicht Liquid Glass, und man sieht die Liste im
Hintergrund nicht. Mach das anders oder schlauer. Und das mit dem Plus geht nicht.“

Belege (Screenshots) liegen in [2026-12-13-artikel-hinzufuegen/](2026-12-13-artikel-hinzufuegen/): `vorher-*` vor
dem Umbau, `nachher-*` danach (hell, dunkel, AX5, Transparenz reduzieren).

## 1. Plus-Fehler: Befund

Nachgestellt am 13.12. 01:05–01:45 auf iPhone 17 Pro, iOS 27.0, Liste „Avo-Test“, Debug-Build von `origin/main`
(157c5e1), mit Hit-Test-Protokoll (temporär, nicht committet).

| Fall | Ergebnis |
|---|---|
| Plus, Feld leer, ohne Fokus | geht: `_focusField` → Fokus, Tastatur (4 von 4 Versuchen, auch 0,35 s langer Druck) |
| Plus, Feld mit Text | geht: „Gurke“ hinzugefügt |
| Plus in einer Vorschlagszeile | geht: „Milk“ hinzugefügt |
| **Plus, Feld leer, mit Fokus** | **tut nichts**: `_focusField` läuft, Fokus ist schon da, kein Effekt, kein Feedback |

**Ursache:** `_PlusCircle` in `add_item_accessory.dart` sieht in beiden Rollen gleich aus (voller grüner Kreis). Bei
leerem Feld ist es nur Deko, ein Tipp landet im Kapsel-`GestureDetector` und fokussiert. Ist das Feld schon
fokussiert, passiert nichts. Genau in diesem Zustand steht das große grüne Plus direkt unter den Vorschlägen mit ihren
eigenen Plus-Zeichen und lädt zum Tippen ein. Das ist der reproduzierbare Teil von „das Plus geht nicht“.

Nicht reproduzierbar: ein einzelner Fehlversuch vor dem Umbau (Plus bei leerem Feld ohne Fokus, 00:50). Das Hit-Test-
Protokoll zeigt, dass Tipps auf das Plus immer beim Kapsel-`GestureDetector` ankommen (das native Glas liegt darunter
und ist nicht im Pfad, kein `PointerCancel`). iOS 26.0 konnte erst nach G1s Spike geprüft werden, siehe Abschnitt 7.

**Fix:** Das Plus zeigt seinen Zustand (iOS-Konvention wie der Senden-Knopf in Nachrichten):

- leer, ohne Fokus: volles Plus; Tipp = Fokus und Tastatur (wie bisher, jetzt mit Test).
- leer, mit Fokus: gedämpftes Plus (sichtbar „noch nichts zum Hinzufügen“); Tipp = leichte Haptik, Fokus bleibt.
- mit Text: volles Plus, Knopf „Hinzufügen“; Tipp = hinzufügen, Fokus bleibt.
- Vorschlag: Tipp fügt sofort hinzu.

## 2. Recherche

- **Apple HIG, Virtual keyboards** (developer.apple.com/design/human-interface-guidelines/virtual-keyboards):
  Bedienelemente über der Tastatur bekommen Liquid Glass; eigene Leisten über der Tastatur bleiben knapp.
- **Apple HIG, Materials / Liquid Glass**: Glas nur auf der schwebenden Ebene, kein Glas auf Glas, Text auf „regular“.
  `UIGlassContainerEffect` fasst nahe Glasformen zusammen (für uns nur mit neuem Swift, siehe G2-Funde).
- **iOS-QuickType-Leiste**: höchstens drei Vorschläge, der getippte Text steht in Anführungszeichen als eigene Option.
  Vorbild für „erster Chip = genau der getippte Text“.
- **Erinnerungen (Apple)**: neue Zeile erscheint sofort in der Liste, Fokus bleibt für die nächste. Keine Karte über
  der Liste.
- **AnyList**: Tipp auf einen Vorschlag fügt sofort hinzu; steht der Artikel schon drauf, springt die Liste zu ihm.
- **Bring!**: große Kachelwand statt Liste. Schnell, aber deckt die Liste zu (genau das, was der Owner nicht will).
- **OurGroceries / Listonic**: häufige und zuletzt gekaufte Artikel vor dem ersten Buchstaben, ein Tipp.
- **Things Quick Entry / Todoist**: eigenes Eingabefenster bzw. Sheet, keine Vorschläge. Sheets sind bei uns verboten.
- **Barrierefreiheit (HIG Accessibility)**: Ziele ≥ 44 pt, alle Textgrößen, Änderungen an VoiceOver melden, Reduce
  Motion = kurze Überblendungen.

## 3. Ansätze

1. **Eine Reihe Glas-Chips direkt über der Kapsel** (gewählt). Die Liste bleibt sichtbar, jeder Chip ist echtes Glas
   (`GlassSurface`), wenig Fläche, ein Tipp fügt hinzu. Kosten: nur so viele Vorschläge, wie in eine Zeile passen.
2. **Glas-Karte statt weißer Karte** (wie heute, nur Glas). Verworfen: deckt weiter bis 40 % der Liste zu, Glas auf
   großer Fläche mit Text dahinter ist schlecht lesbar (siehe `vorher-3-glas-kapsel-ios27.png`).
3. **Vorschläge als Zeilen in der Liste** (wie „Vielleicht auch“ heute). Verworfen: beim Tippen mit Tastatur sieht man
   sie nicht, und die Liste springt.

## 4. Entscheidungen der Nacht (Owner schläft, Begründung je Punkt)

1. **Layout:** eine Reihe Chips, 8 pt über der Kapsel, 16 pt Rand, nur so viele Chips wie ganz in die Zeile passen
   (gemessen, nichts abgeschnitten). Kein waagerechtes Scrollen: native Glas-Views in einer Scrollansicht ruckeln
   und lassen sich nicht sauber an den Rändern beschneiden. Bei großer Schrift (AX) passt evtl. nur ein Chip; ein
   einzelner zu langer Chip bricht um (Mindesthöhe, nie feste Höhe).
2. **Material:** jeder Chip ein eigenes `GlassSurface` (Kapsel). Transparenz reduzieren / Kontrast erhöhen →
   `GlassSurface` wird deckend (vorhandenes Verhalten). Chips werden per Platz-Index geschlüsselt, nicht per Text,
   damit beim Tippen keine nativen Views neu entstehen (kein Flackern). `LiquidGlassGroup` verworfen: Formen sind
   beim Erzeugen fest, jede Taste würde den View neu bauen; Nachrüsten braucht Swift (= G2, siehe Funde).
3. **Chip-Inhalt:** kleines Plus + Name, Textstil `body`. Der erste Chip beim Tippen (genau der getippte Text) ist
   getönt (Akzentfarbe) = gleiche Aktion wie Return. VoiceOver: Knopf „Gurke hinzufügen“; die Reihe heißt
   „Vorschläge“.
4. **Vor dem ersten Buchstaben** (Feld fokussiert und leer), Reihenfolge und Quellen:
   1. fällige Artikel aus dem Kaufrhythmus (`restockSuggestionsProvider`, nur wenn die Listen-Einstellung
      „Vorschläge“ an ist),
   2. meist gekaufte Artikel (`addFrequentItemNamesProvider` → `PurchaseTrackingService.getFrequentItems`, ≥ 2 Käufe),
   3. feste Starter (`list_detail_start_1..5`), solange es weniger als fünf eigene gibt.
   Ohne Dubletten, ohne Artikel, die offen auf dieser Liste stehen, ohne ausgeblendete (30 Tage). Langer Druck auf
   einen Chip → Menü „Nicht mehr vorschlagen“.
   **Für G3:** Das ist der Ersatz für „Schnell wieder hinzufügen“. Datenquelle 1 ist dieselbe wie dort
   (`restockSuggestionsProvider` / `AvoNudgeService.getRestockSuggestions`), ergänzt um 2 und 3. G3 kann den
   Abschnitt auf dem Listen-Tab streichen; die Funktion lebt im Hinzufügen jeder Liste weiter.
5. **Beim Tippen** (ab dem ersten Zeichen): Chip 1 = genau der getippte Text; dahinter höchstens zwei lokale
   Ergänzungen (Wortanfang, Umlaute gleichwertig zu ae/oe/ue): eigene meist gekaufte Artikel, erledigte Artikel dieser
   Liste, Artikel der letzten Einkäufe (`TripHistoryCache`), zuletzt Stichwörter der Kategorien. Ohne Netz, ohne KI.
   Menge und Einheit bleiben erhalten („2 Mil“ → „2 Milchreis“).
6. **Angebote:** keine eigenen Angebotszeilen mehr. Hat der Markt der Liste ein passendes Angebot zum getippten Text,
   trägt der getippte Chip ein kleines Preisschild („0,79 €“) an der oberen Ecke (liegt darüber, schiebt nichts).
   Tipp fügt mit Angebot hinzu, langer Druck öffnet das Angebot. Fehlt die PLZ: einmal pro Sitzung ein letzter Chip
   „PLZ für Angebote“ (öffnet die Region-Einstellung).
7. **„Vielleicht auch“** (Abschnitt in der Liste) entfällt: dieselbe Quelle steckt jetzt in den Chips vor dem ersten
   Buchstaben. Ausblenden (30 Tage) und die Einstellung „Vorschläge“ bleiben.
8. **Nach dem Tipp auf einen Chip:** Haptik (leicht), Artikel wird hinzugefügt, Fokus bleibt, die Liste scrollt zum
   neuen Artikel und hebt ihn kurz hervor (`HighlightableRow`), VoiceOver meldet „Gurke hinzugefügt“. Kein Hinweis-
   Toast für einzelne Artikel (Rückgängig per Wischen bleibt). Der Chip verschwindet, weil der Artikel jetzt offen
   auf der Liste steht. Gleiches Scrollen und Hervorheben bei Return und Plus.
9. **`ItemsNotifier.addItem`** liefert die gespeicherte Zeile (`Future<ShoppingItemModel?>`, neu oder zusammengeführt).
   `offer_actions._savedRow` rät nicht mehr.
10. **Keine Sheets, keine Slider**, Bewegung über `AvoMotion` (Reduce Motion = Überblendung).
11. **Chips stehen still, solange getippt wird** (Abnahme, Fund 2; ersetzt den Platz-Index aus Punkt 2): Chips
   hängen an einer festen Kennung (Name, beim getippten Text eine feste). Nach einem Tipp zeigt der Chip einen Haken
   und nimmt keinen Tipp mehr an, die Reihe bleibt, wie sie war, und rückt erst nach etwa 0,7 s ohne Tipp nach (sofort,
   sobald getippt wird). Ein Generationszähler hätte den zweiten schnellen Tipp nur still verworfen; so trifft jeder
   schnelle Tipp den Artikel, auf den der Finger gezielt hat. Während die Reihe nachrückt (und unter Reduce Motion
   150 ms nach dem Sprung), nimmt sie keine Tipps an (`AbsorbPointer`): ein Tipp in die Bewegung fügt nichts hinzu,
   statt den Nachbarn zu treffen, der gerade unter dem Finger durchläuft.
12. **Return geht über die Plattform, nicht über einen eigenen Tasten-Handler** (Abnahme, Fund 1): Auf iOS liest die
   App die Return-Taste nicht selbst. UIKit schickt nach dem letzten Buchstaben die Aktion `done`/`send`, also kann
   Return die letzten Buchstaben nicht mehr überholen („T1 Apfe“). Abgeschickt wird in `onEditingComplete`, nicht in
   `onSubmitted`: mit `onSubmitted` baut Flutter nach jeder Aktion die Tastatur-Verbindung neu auf (flutter#84240),
   und Tasten in dieser Lücke gingen verloren (im Simulator kam nur der erste von 10 Artikeln an). Android behält
   einen Tasten-Handler, weil dort Return im mehrzeiligen Feld einen Zeilenumbruch einfügen würde.
13. **Spät-Filter statt späterem Leeren** (Abnahme, Fund 1): Das Feld wird beim Absenden sofort geleert (der nächste
   Artikel soll gleich getippt werden können). Bekommt UIKit das Leeren erst nach weiteren Tasten mit, schickt es den
   alten Text vorn mit („KiwiP“). Ein Formatter schneidet ihn ab. Scharf wird er nur, wenn das erste späte Update
   alter Text plus 1–3 Zeichen ist; ein eingefügtes oder diktiertes „Milchreis“ nach „Milch“ bleibt so stehen. Danach
   schneidet er weiter, solange UIKit hinterherhinkt (der alte Text plus unser Text, oder Autokorrektur auf dem alten
   Text), höchstens 1 s nach dem letzten Schnitt, und hört bei Fokusverlust und Text aus dem Code auf. Echte
   Hardware-Tasten reiht die iOS-Engine ohnehin hinter Flutter ein (`FlutterKeyboardManager` wartet auf die
   Antwort), dort tritt das nicht auf. Betroffen sind die Bildschirmtastatur bei schnellem Tippen, während Dart
   beschäftigt ist, und Eingaben, die direkt in UIKit landen (der Typ-Befehl des Simulators, etwa 100 Zeichen pro
   Sekunde). Verworfen: erst nach dem Abgleich mit UIKit leeren (es gibt keine Rückmeldung, wann UIKit den Stand
   übernommen hat) und die Verbindung nach jedem Absenden neu aufbauen (verliert Tasten, siehe Punkt 12).
14. **Leerzustand rückt bei Fokus über Feld und Chips** (Gesamttest G11, Fund 1): In einer leeren Liste mit offener
   Tastatur lag die Chip-Reihe über dem Link „Zettel importieren“. Die Liste scrollt sich selbst hoch, bis das Ende
   des Links 8 pt über Feld und Chips steht, mit derselben Bewegung wie beim Aufdecken einer neuen Zeile. Die Person
   kann es nicht selbst tun: ein Tipp auf die Liste schließt die Tastatur. Ein größerer Abstand unten allein bewegt den
   Leerzustand nicht (er steht oben unter dem Kopf), und Zentrieren über den Chips passt bei AX-Größen nicht (Kopf und
   Leerzustand sind höher als der Platz). Gemessen wird die echte Lage von Feld und Chips, weil der gerechnete Wert bei
   AX-Größen zwei Chip-Zeilen annimmt (bei AX5 69 pt zu viel). Bei AX5 mit langem Text und zwei Chip-Zeilen ist nur
   das Ende des Links unter der Werkzeugleiste zu sehen, nie unter den Chips. Der Leerzustand „Alles erledigt“ hat
   vermutlich dasselbe und bleibt offen.
15. **Höchstens 200 Zeichen im Hinzufügen-Feld** (Gesamttest G11, Fund 2): Standardwert in `AddItemAccessory`, damit
   jeder Aufrufer ihn hat; Zähler ab 190 wie im Avo-Composer. Die Grenze sitzt hinter dem Spät-Filter (ein spätes
   „200 Zeichen + B“ wird zu „B“, statt an der Grenze abgelehnt zu werden), dahinter merkt sich das Feld, was die
   Grenze übrig ließ (sonst kam nach Return der abgelehnte alte Text zurück). Text aus dem Code (Diktat, Wiederherstellen
   nach Fehler) begrenzt sie nicht, Formatter sehen nur Tastatur-Eingaben.

## 5. Bausteine und Dateien

| Teil | Datei | Inhalt |
|---|---|---|
| A | `lib/presentation/widgets/design/suggestion_chips.dart` (neu) + Test + Layout-Test | `SuggestionChipRow`, `SuggestionChipData` |
| B | `lib/presentation/screens/lists/widgets/add_suggestions.dart` (neu) + Test | Quellen, Mischung, Ergänzungen |
| C | `state/items_provider.dart` (`addItem`), `offer_actions.dart`, `widgets/design/add_item_accessory.dart` | Rückgabe der Zeile, Plus-Zustände |
| D | `screens/lists/widgets/offer_suggestions_bar.dart` | Angebot zum getippten Text, Preisschild, PLZ-Chip |
| E | `list_detail_composer.dart`, `list_detail_screen.dart`, `list_maybe_also.dart`, Übersetzungen | Einbau, Scrollen, Aufräumen |

`add_suggestion_panel.dart` wird gelöscht.

## 6. Prüfen

Hell, dunkel, AX5, Transparenz reduzieren, 10 Artikel schnell hintereinander, offline (Flugmodus im Simulator ist
nicht schaltbar: Offline über die Warteschlangen-Tests in `items_provider` und einen Versuch mit gestopptem Netz).

## 7. Ergebnis

**Was jetzt geht (Simulator iOS 27.0, Liste „Avo-Test“, Bilder `nachher-*` im Unterordner):**

- Plus: ohne Fokus holt es Fokus und Tastatur; mit Fokus und leerem Feld ist es auf 40 % gedimmt und gibt nur einen
  Auswahl-Tick; mit Text fügt es hinzu. Auf iOS 26.0 war der Fehler vorher derselbe (Teil 1); die Korrektur ist reiner
  Dart-Code und läuft dort gleich, eine zweite Runde auf 26.0 gab es nicht.
- Mit Fokus liegen höchstens so viele Glas-Chips über dem Feld, wie in eine Zeile passen (`nachher-1`): eigene Käufe,
  danach Grundvorrat, ohne was schon offen auf der Liste steht. Beim Tippen: der getippte Chip getönt vorn, dahinter bis
  zu zwei Ergänzungen mit Menge („2 To“ → „2 Toast“, „2 Tomato“, `nachher-2`). Ein Ergänzungs-Chip legt „Tomato · 2 pcs“
  an, die Zeile ist sofort sichtbar, das Feld leer, die Tastatur bleibt.
- Die Liste bleibt sichtbar, nichts Deckendes liegt über ihr; dunkel (`nachher-3`) und AX5 mit „Kontrast erhöhen“
  (`nachher-4`: Chips deckend, zwei passen, nichts abgeschnitten) sehen richtig aus. Das Feld steht bündig mit der
  System-Kapsel der Tab-Bar (`ShellInsets.tabBarSide`).

**Abweichungen vom Konzept (Entscheidungen der Nacht):** Postleitzahl-Hinweis als Chip in Slot 1 statt eigener Zeile;
Chips nur mit Fokus (ohne Fokus gehört der Platz der Liste); hinzufügen über den Angebots-Chip leuchtet die Zeile
nicht auf (der Angebotsweg hat keine `onShown`-Rückmeldung); `AccessoryDock` hält 16 pt Rand mit Tastatur oder ohne
Tab-Bar.

**Review (opus, 0 kritisch, 3 wichtig, alle behoben in `c5e4905`):** Aufleuchten wartete auf den Server (jetzt
`onShown`), Chip-Namen wurden neu zerlegt (jetzt strukturiert über `onAddItem`), Einstellungstext stimmte nicht mehr
(„Nachkauf-Vorschläge“). Dazu klein: kein Scrollen gegen den Finger, VoiceOver-Aktion fürs lange Drücken,
Abstände mit Zweizeilen-Chip.

**Prüfungen:** `dart analyze` 0 Fehler/0 Warnungen; design_check 313 Dateien ohne Funde; 9372 betroffene Tests grün
(Listen, Angebote, State, alle Design-Bausteine, Slots, Tipps, Übersetzungen, alle Layout-Matrizen, Avo, Einstellungen);
`flutter build ios --simulator --debug` grün.

**Nacharbeit nach der Abnahme (13.12., Abnahme „freigegeben mit Auflagen“ und Gesamttest G11):**

- Return mit Hardware-Tastatur (§4 Punkte 12, 13): 10 Artikel schnell hintereinander. Widget-Tests: 10 Artikel mit
  Return, Fokus und Tastatur-Verbindung bleiben; Stoß „Kiwi/Plum/Fig“ mit spätem Plattform-Update; Autokorrektur auf
  altem Text; spätes Update nach dem Leeren bringt nichts zurück. Simulator (27.0, 11:20–11:35): nicht aussagekräftig. Der Mac lief
  unter Last (Load 150–390, die iOS-27-Dienste des Simulators allein 400–700 % CPU, auch nach einem Neustart),
  Eingaben kamen mit 30 s und mehr Verzögerung und tropfenweise an (vom Stoß „Yams⏎Walnuts⏎…“ nur „Yam“). Damit
  läuft UIKit der App nicht voraus, der Fall ist so nicht nachstellbar. Bleibt für das Gerät (OPEN-ISSUES).
- Chips (§4 Punkt 11): zwei schnelle Tipps treffen zwei verschiedene Artikel, ein Tipp in die Bewegung fügt nichts
  hinzu (Tests in `suggestion_chips_test.dart`, `add_item_composer_test.dart`).
- Verwaiste Übersetzungen `offer_suggest_row_*`, `list_detail_added_one`, `list_detail_maybe_also` entfernt; die in
  `list_detail_screen.dart` kopierten Chip-Maße ersetzt `SuggestionChipRow.restingHeight`.
- Doppelte Zeile vor dem ersten Laden: Hinzufügen fasst jetzt auch mit wartenden Zeilen zusammen. Der Beleg-Test in
  `items_offline_test.dart` („a write during the first load … still shows the list“) war rot, bis G10 (`0e487d8`) das
  verworfene Laden neu anstößt; er ist grün und bleibt als Schutz drin (von G10 behoben, Test von G4).
- G11: Leerzustand über den Chips (§4 Punkt 14, 10 Tests, 8 davon vorher rot), Feld höchstens 200 Zeichen (§4
  Punkt 15, 5 Tests).
- Review (opus, 0 kritisch): **wichtig 1**, die 200 Zeichen schneiden eine eingefügte Liste („Milch, Eier, …“, über 200
  Zeichen) mitten im Wort ab, Return legt dann das Bruchstück an. Bleibt so: die Grenze war Auftrag aus G11, lange
  Listen gehören in „Zettel importieren“, der Zähler zeigt „0“. Als Produktfrage in OPEN-ISSUES. Klein und offen:
  bis 1 s nach einem Schnitt schneidet der Spät-Filter auch eine Änderung ab, die mit dem gesendeten Text beginnt
  (neuer Artikel beginnt wie der alte und wird korrigiert); ein zweiter gleicher Artikel kann vor dem ersten Laden
  doppelt entstehen, wenn der erste schon gesendet ist (Bereich G10); während der 0,7 s Halt bleibt der getippte Chip
  antippbar, und `_composerTopOf` rechnet schon mit den neuen Chips.
- Prüfungen: `dart analyze` 0 Fehler/0 Warnungen; design_check 315 Dateien ohne Funde; 9040 Tests grün (Design,
  Listen, Angebote, State, Layout, Avo, Slots, Tipps) plus Übersetzungen; `flutter build ios --simulator --debug` grün.

**Offen / nicht geprüft:**

- **Hardware-Tastatur:** in der Nacharbeit behoben (siehe unten). Auf dem Gerät noch prüfen: Bildschirmtastatur
  schnell, iPad- oder Mac-Tastatur, Enter auf dem Ziffernblock (geht auf iOS jetzt an UIKit; ob UIKit dort die Aktion
  schickt, zeigt nur ein Gerät).
- Offline im Simulator nicht geschaltet (Netz des Rechners); abgedeckt durch `test/state/items_offline_test.dart`.
- `addFrequentItemNamesProvider` merkt sich ein leeres Ergebnis für die Sitzung, wenn der erste Abruf offline war
  (älter als G4).
- Glas (für G2): die Feld-Kapsel zeigt Listentext hinter dem Platzhalter durch; `LiquidGlassGroup` braucht
  änderbare Formen, damit Chips und Feld wie bei Apple verschmelzen; `isInteractive` fehlt.

