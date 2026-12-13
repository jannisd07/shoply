# Abnahme G4: Artikel hinzufügen neu + Plus-Fehler (unabhängiges Review, 13.12.2026)

Geprüft: `git diff f9c672c^ 968499e -- lib ios test` (f9c672c, 9ca648f, 968499e) gegen `CLAUDE.md`, die Regeln der Nacht
und die Spec `2026-12-13-artikel-hinzufuegen.md`. Nur gelesen, nichts gebaut oder getestet. Zeilen beziehen sich auf
`origin/main` (die G4-Dateien sind seit 968499e unverändert).

## Kurzurteil

1. **Freigabe mit Auflagen.** Die drei Plus-Zustände, `addItem` mit Rückgabe der Zeile und die Glas-Chips sind richtig gebaut und gut getestet. Gegen die Regeln verstößt nichts (keine Sheets oder Slider, DE+EN, `debugPrint`, keine Lock-Dateien).
2. **0 kritisch, 3 wichtig:** (a) das Rennen beim Return auf einer Hardware-Tastatur (älter als G4, Ursache unten, kleine Korrektur), (b) Chips rücken nach jedem Tipp unter den Finger nach, sodass schnelles Antippen den falschen Artikel hinzufügt, (c) kein Regressionstest für schnelles Hinzufügen und späte Updates von der Plattform.
3. Der Rest ist klein: drei verwaiste Angebots-Übersetzungen, kopierte Chip-Maße im Screen, ein alter Doppel-Randfall vor dem ersten Laden, Leistung mit Platform Views auf dem Gerät nicht gemessen.

## Ursache „10 schnelle Artikel“

**Pfad bei einer Hardware-Tastatur** (Simulator-Typbefehl, iPad- oder Bluetooth-Tastatur, Mac):

1. Buchstaben: UIKit → `insertText` → Kanal `TextInput.updateEditingState` → `EditableText.updateEditingValue` →
   Controller. Diese Updates kommen erst, nachdem die Tastendrücke das Framework durchlaufen haben, und UIKit kann sie
   verzögern.
2. Return: wird **im Framework abgefangen und verbraucht**, `lib/presentation/widgets/design/add_item_accessory.dart:901–920`
   (`_onKey`, eingehängt über `Focus(onKeyEvent:)` in Zeile 952–956). In Zeile 918 ruft er `submit()` beim KeyDown auf, und
   Zeile 919 meldet `handled`. UIKit sieht das Return also nie. `submit()` (Zeile 890–895) liest `_controller.text` in
   genau diesem Moment.
3. Synchron im selben Aufruf: `ListDetailScreen._submit` → `_addOne` → `_controller.clear()`
   (`lib/presentation/screens/lists/list_detail_screen.dart:660`; bei mehreren Artikeln Zeile 617). Das Framework schickt
   `setEditingState("")` an die Plattform.
4. Flutter übernimmt jeden Wert, der von der Plattform kommt, ohne Prüfung (SDK 3.44.8,
   `packages/flutter/lib/src/widgets/editable_text.dart:3578–3600`). In Gegenrichtung schickt es nur Änderungen
   (`:3941–3951`). Kein Zähler, keine Quittung: wer zuletzt schreibt, gewinnt.

**Wahrscheinlichste Ursache:** Return läuft am Textstrom vorbei. Das Framework verarbeitet es auf dem Tasten-Kanal,
während die letzten Buchstaben noch auf dem Text-Kanal unterwegs sind. Daraus folgen beide Symptome:

- **Teilstücke („T1 Apfe“):** `submit()` liest den Text, bevor das „l“ angekommen ist.
- **Alter Text kehrt zurück („ApfelBirne“):** Das Leeren (`setEditingState("")`) kreuzt sich mit dem noch ausstehenden
  Update „Apfel…“ von UIKit. Weil UIKit das Return nicht gesehen hat, setzt es das Wort „Apfel“ mit dem nächsten
  Buchstaben fort. Der späte Plattformwert überschreibt das leere Feld.

Die genaue Reihenfolge in Engine und UIKit liegt nicht im Repo. Sie ist aus dem Code und den Symptomen erschlossen,
passt aber zu beiden Beobachtungen und zur Angabe „älter als G4“: `_onKey` kam mit 2cf551c am 28.11., das synchrone
Leeren gab es schon vorher. G4 verschlimmert nichts direkt. Der Fehler fiel nur erst beim Test mit 10 Artikeln auf.

**Kleine Korrektur:**

1. Return nicht mehr im Framework verbrauchen: `_onKey` und den `Focus`-Wrapper (`add_item_accessory.dart:901–920`,
   `952–956`) entfernen oder bei reinem Return `KeyEventResult.ignored` liefern. Dann verarbeitet UIKit das Return
   **nach** dem letzten Buchstaben in derselben Reihenfolge, macht daraus die Aktion `done` und ruft `onSubmitted`
   (`add_item_accessory.dart:976`) auf. Das ist der Standardweg, und UIKit schließt dabei sein Wort ab. F1 T4 (Return
   ging ins Leere) hatte eine andere Ursache: Das Feld wurde neu gebaut. Das ist über `_capsuleKey`/`_fieldKey` behoben,
   `_onKey` war nur eine zusätzliche Absicherung. Der Test `test/screens/lists/list_add_return_test.dart:189–207`
   stützt sich auf `_onKey` und muss auf `receiveAction(TextInputAction.done)` umgestellt werden. Danach im Simulator
   mit Hardware-Tastatur „Apfel⏎Birne⏎…“ tippen. Gilt auch für den Avo-Composer, der dasselbe `_GlassInput` nutzt.
2. Optionales Sicherheitsnetz im Baustein (nicht im Screen, wegen der Dauer): `_GlassInput` merkt sich nach einem
   Absenden, bei dem der Aufrufer das Feld geleert hat, den abgeschickten Text kurz (etwa bis zum nächsten Plattform-Update).
   Beginnt der Text danach mit genau diesem Wert, schneidet `_onText` den Anfang ab. Dazu ein Widget-Test: „Apfel“
   absenden, dann `tester.testTextInput.updateEditingValue('ApfelB')` → das Feld zeigt „B“, abgeschickt wurde nur „Apfel“.

**Echtes Gerät mit Bildschirmtastatur: wahrscheinlich nicht.** Die Bildschirmtastatur auf iOS erzeugt keine
Tasten-Events, also läuft `_onKey` dort nie. Return und Buchstaben gehen der Reihe nach durch UIKit, Teilstücke sind
deshalb nicht zu erwarten. Es bleibt ein kleines Fenster: Der nächste Buchstabe müsste getippt werden, bevor das Leeren
die Plattform erreicht. Das ist eine Runde im UI-Thread, wenige Millisekunden bis ein Frame, in Debug-Builds oder bei
Ruckeln länger. Für menschliches Tippen ist das zu kurz. **Betroffen sind iPad mit Magic oder Smart Keyboard,
Bluetooth-Tastaturen und der Simulator.** Die App unterstützt das iPad (`TARGETED_DEVICE_FAMILY = "1,2"`), also gehört
die Korrektur vor das Release.

## Funde

| Schwere | Datei:Zeile | Fund | Vorschlag |
|---|---|---|---|
| wichtig | `lib/presentation/widgets/design/add_item_accessory.dart:901–920`, `:952–956`; `lib/presentation/screens/lists/list_detail_screen.dart:617`, `:660` | Return auf einer Hardware-Tastatur wird im Framework verbraucht und am Textstrom vorbei abgeschickt, dazu kommt das synchrone `clear()`. Folgen: Teilstücke gespeichert, alter Text kehrt zurück (siehe oben). Älter als G4. Avo-Composer genauso betroffen (`:556`). | `_onKey` entfernen oder Return `ignored` lassen, damit es über `onSubmitted` (`:976`) läuft. Test `list_add_return_test.dart:189–207` auf `receiveAction(done)` umstellen. Optional das Sicherheitsnetz in `_GlassInput`. Danach Simulator mit Hardware-Tastatur und iPad-Gerätetest. |
| wichtig | `lib/presentation/widgets/design/suggestion_chips.dart:140–154`; `lib/presentation/widgets/design/app_button.dart:110`; `lib/presentation/screens/lists/widgets/add_suggestions.dart:313–323`; `lib/presentation/screens/lists/widgets/list_detail_composer.dart:349–364`, `:433–435` | Chips hängen an ihrem Platz (Index als Key), und ein hinzugefügter Artikel verschwindet sofort aus den Start-Chips, ohne Animation. Die übrigen rücken nach links nach. Nach einem getippten Chip oder einer Ergänzung zeigt Platz 0 sofort einen Start-Chip. `PressableScale` ruft beim Loslassen den **aktuellen** `onTap` des Platzes auf. Wer schnell hintereinander tippt (genau der gewollte Ablauf), fügt deshalb einen anderen Artikel hinzu als den, auf den er gezielt hat (z. B. „Eier“ statt „Brot“). | Generationszähler in `_SuggestionChipsState` (oder `SuggestionChipRow`): beim PointerDown die Generation merken. Ein Tipp zählt nur, wenn sich die Reihe seitdem nicht geändert hat und die letzte Änderung mindestens etwa eine Feder-Dauer (`AvoMotion`) her ist. Test: zwei Chips in kurzem Abstand antippen → der zweite Tipp fügt nichts Falsches hinzu. |
| wichtig | `test/screens/lists/list_add_return_test.dart`, `test/screens/lists/list_detail_screen_test.dart:1154`, `test/screens/lists/add_item_composer_test.dart` | Die Tests decken die drei Plus-Zustände ab (`test/presentation/widgets/design/add_item_accessory_test.dart:283–386`), ebenso die Chips (Menge, Angebot, Fokus bleibt, Ausblenden, Postleitzahl) und zwei Hinzufügungen mit Antworten in falscher Reihenfolge. **Es fehlen** Tests für 10 Artikel hintereinander über den Text-Kanal, für ein spätes `updateEditingValue` nach dem Leeren und für zwei schnelle Chip-Tipps. Der offene Fehler ist also nicht durch einen Test abgesichert. | Drei Tests: (1) 10× `updateEditingValue` + `receiveAction(done)` ohne Pumpen dazwischen → genau 10 Zeilen mit den richtigen Namen, Feld leer. (2) Spätes Plattform-Update, wie in der Ursache beschrieben. (3) Zwei Chip-Tipps im selben bzw. im nächsten Frame. |
| klein | `lib/core/localization/translations/offers.dart:106–109`, `:378–381` | `offer_suggest_row_sub`, `offer_suggest_row_a11y` und `offer_suggest_row_hint_a11y` sind seit dem Entfernen der Angebotszeilen (`OfferSuggestionsBar`) ungenutzt. In der Spec steht dazu unter „Offen“ nichts (dort stehen nur `list_detail_added_one` und `list_detail_maybe_also`, `lists_detail.dart:69/78/148/157`, beide nur noch in Tests). | Alle fünf Schlüssel entfernen. In `list_detail_screen_test.dart:1030/1438/1478` die Prüfung „findsNothing“ ohne diese Schlüssel schreiben. |
| klein | `lib/presentation/screens/lists/list_detail_screen.dart:1426–1444`, `:1458`, `:1479` | Der Screen kopiert Chip-Maße aus `suggestion_chips.dart:14–37` (`_chipTextInset`, `_chipChrome`, `_badgeTextInset = 3 // D2`, `_badgeMaxScale = 33 / 17`, die feste 17 in `scale(17)`). D2-Einzelwerte gehören laut `CLAUDE.md` in den Baustein. Ändert sich der Chip, stimmen Toast-Abstand und Ende der Liste nicht mehr. | Eine statische Funktion `SuggestionChipRow.restingHeight(context, width:, firstLabel:, badge:)` im Baustein, nach dem Muster von `AddItemAccessory.restingHeight`. Der Screen ruft nur sie auf. |
| klein | `lib/presentation/state/items_provider.dart:668`, `:746–763` | Älter als G4: Bevor die Liste zum ersten Mal geladen ist (`state.valueOrNull == null`), gibt es keine sichtbare Zeile und kein Ziel zum Zusammenführen. Zweimal schnell „Milch“ ergibt dann zwei Zeilen statt „2 Milch“. | Hinzufügen vor dem ersten Laden über die Warteschlange zusammenführen (gleicher Name und gleiche Einheit) oder `_mergeTarget` auf das Overlay der Warteschlange stützen. Nur ein Randfall. |
| klein | `lib/presentation/widgets/design/suggestion_chips.dart:277`; `lib/presentation/screens/lists/widgets/list_detail_composer.dart:239–266` | Jeder Chip ist eine eigene native Glas-View. Nach jedem Hinzufügen wechselt die Reihe zwischen Start-Chips und getippten Chips, oder sie verschwindet; dabei entstehen Platform Views neu oder werden abgebaut. Die Frame-Zeit beim schnellen Hinzufügen auf einem echten Gerät ist nicht gemessen. Ruckeln vergrößert auch das Fenster aus der Ursache oben. | Beim Gerätetest (OPEN-ISSUES §3) im Profile-Build die Frame-Zeit für 10 Artikel ansehen. Bei Ruckeln die Chips über den Wechsel hinweg stehen lassen (nur die Beschriftung tauschen). |

## Geprüft ohne Befund

- **Plus** (`add_item_accessory.dart:366–372`, `:1166–1268`): Ohne Fokus hat das Plus keinen eigenen Erkenner, der
  Tipp landet beim Kapsel-`GestureDetector` → Fokus und Tastatur. Bei Fokus und leerem Feld gewinnt der innere
  `_tick` in der Gesture-Arena, es gibt nur einen Auswahl-Tick und der Fokus bleibt. Mit Text übergibt `PressableScale`
  den getrimmten Text. Ein Doppel-Tipp fügt nichts doppelt hinzu: `clear()` dimmt das Plus vor dem nächsten Tipp.
  KeyRepeat schickt nicht ab. VoiceOver: das Plus ist nur mit Text ein Knopf.
- **`addItem`** (`items_provider.dart:785–990`): `onShown` läuft synchron nach dem optimistischen Commit, und ein Fehler
  darin bricht das Hinzufügen nicht ab (`_tellShown`). Online gibt es die Server-Zeile zurück, offline die wartende
  Zeile, bei einer Ablehnung wird zurückgerollt und der Fehler weitergeworfen. Eine Erhöhung, die in der Warteschlange
  mit einem älteren Hinzufügen zusammengelegt wurde, landet über `_row(write.itemId)` bei der richtigen Zeile. Das
  Realtime-Echo erzeugt kein Duplikat: die Client-UUID wird per Id ersetzt, die Server-Id über `_moveToServerId` und
  `_upsert`. `offer_actions._savedAdd` (`offer_actions.dart:419`) unterscheidet richtig zwischen zusammengeführt, neu
  und Server-Id.
- **Lebenszyklus:** Alle Controller, FocusNodes, AnimationController und Notifier werden freigegeben. Nach jedem `await`
  stehen `mounted`- bzw. `_alive`-Prüfungen (`_addBatch`, `_addFailed`, `_addOffer`, Post-Frame-Callbacks,
  `_noteComposerTop`). `_ListRow` trägt sich beim `dispose` aus der Tabelle aus.
- **Entfernte Widgets:** `AddSuggestionPanel`, `ListMaybeAlsoSection`, `listMaybeAlsoProvider`,
  `MaybeAlsoSuggestion` und `OfferSuggestionsBar` haben keine Aufrufer mehr. Nur `b_slots_export_test.dart:49`
  prüft, dass `OfferSuggestionsBar` fehlt. Was ausgeblendet ist, bleibt über den alten Speicherschlüssel erhalten.
- **Regeln:** keine Sheets, Slider oder Drawer. Keine Hex-Werte, Schriftgrößen oder Animationsdauern in Screens
  (`kTripCandidatesLinger` ist eine Cache-Dauer im Daten-Helfer). Touch-Ziele: Chips mindestens 44×44, Plus 44, das
  Preisschild nimmt keine Tipps an. Alle neuen Texte DE+EN über `context.tr` (das Preisschild über `AppTranslations.get`
  mit der Sprache, wie bei Angeboten üblich). Nur `debugPrint`. Reduce Motion: Chips nur Überblenden, das Plus blendet
  über, `_clearOfComposer` springt. Reduce Transparency und Kontrast: `GlassSurface` deckend, das Preisschild ist
  deckend. Keine `pubspec.lock`, `Podfile.lock` oder `Package.resolved` in f9c672c, 9ca648f oder 968499e. Schreiben nur
  über `ItemsNotifier` (Warteschlange) bzw. `itemRepositoryProvider`.
