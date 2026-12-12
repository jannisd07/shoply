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

(wird am Ende ergänzt)
