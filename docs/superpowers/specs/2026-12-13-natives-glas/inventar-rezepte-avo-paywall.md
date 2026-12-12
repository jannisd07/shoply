# G2 Inventar: Rezepte, Avo, Paywall, Tipps

Teil des Inventars für Paket G2 („Natives Glas für alles Schwebende“). Stand: Code von `758cb79`, nur gelesen
(kein Build, kein Simulator). Bereich: `screens/recipes/**`, `screens/avo/**`, `screens/subscription/**`,
`widgets/recipes/**`, `widgets/tips/**`. Pfade unten relativ zu `lib/presentation/`.

`screens/avo/**` ist nur fürs Aussehen erfasst. An der Funktion arbeitet Familie B (G7).

**Klassen:** 1 = System-Control (UIKit) · 2 = Systemglas (`UIGlassEffect` über `GlassSurface`/`LiquidGlassContainer`)
mit Flutter-Inhalt · 3 = nachgebaut (nur Flutter: Füllfläche, `CupertinoAlertDialog`, `CupertinoSwitch`, Flutter-Menü,
deckende Karte) · 4 = Glas falsch (Glas auf deckender Fläche, Pseudoglas auf Inhalt ohne Foto, deckend, wo Inhalt
durchscheinen sollte).

**Bausteine, wie sie heute zeichnen (für alle Zeilen):** `GlassIconButton`, `GlassButtonGroup`, `AppButton(floating:
true)`, `AvoMenu`-Panel (iOS) und `AvoComposerField` liegen auf `GlassSurface`, also echtem `UIGlassEffect` als
`UiKitView`, aber nicht interaktiv (`glass_surface.dart:55, 73–75`). `AvoToast` ist eine deckende Kapsel (`undo_toast.dart:849–851`,
`glassFallback` = `#F9F9FB`). `showAvoConfirm` zeigt einen Flutter-`CupertinoAlertDialog` (`confirm_dialog.dart:28–38`).
`AppSegmentedControl`, `AvoSearchField`, `ValueStepper`, `AppFilterChip` und `SwipeActions` sind reines Flutter. `ToggleRow`
nutzt `CupertinoSwitch` (`settings_rows.dart:400`). `AppButton` ohne `floating` zeichnet `ContentGlass` (`app_button.dart:424`).

## Tabelle

| Screen | Element | Datei:Zeile | schwebt | Baustein | Klasse | Empfehlung | Prio | Screenshot |
|---|---|---|---|---|---|---|---|---|
| Rezepte-Tab | Toolbar oben, Inline-Titel „Rezepte“ | `screens/recipes/recipes_screen.dart:513` | ja | `GlassToolbar` über `ScrollEdgeFade` (`:497`) | 2 | Träger bleibt; Titel überblenden statt in einem Frame (`:514`) | hoch | offen |
| Rezepte-Tab | „Gespeichert“ + „Mehr“ in einer Kapsel | `screens/recipes/recipes_screen.dart:558` | ja | `GlassButtonGroup` (eine `GlassSurface`) | 2 | `UIButton` `.glass()` je Knopf in `UIGlassContainerEffect` (Bar-Button-Gruppe), Glas interaktiv | hoch | offen |
| Rezepte-Tab | „Mehr“-Menü (Meine Rezepte, Entwürfe, Ersteller, Neues Rezept) | `screens/recipes/recipes_screen.dart:289` | ja | `showAvoMenu` (Panel `GlassSurface`, Zeilen Flutter) | 2 | `UIMenu`-Pull-down am Knopf (`showsMenuAsPrimaryAction`) | hoch | offen |
| Rezepte-Tab | Suchfeld unter dem großen Titel | `screens/recipes/widgets/recipes_browse_home.dart:371` | nein (scrollt mit) | `AvoSearchField` | 3 | `UISearchTextField`/`UISearchBar` (Platform View) oder iOS-26-Suche als Glaskapsel | hoch | offen |
| Rezepte-Tab | Suchfeld beim Suchen angeheftet | `screens/recipes/widgets/recipes_browse_home.dart:380–382` | ja | `PinnedHeaderSliver` + deckende `ColoredBox(backgroundPlain)` | 4 | Treffer sollen unter dem Feld sichtbar weiterlaufen: Feld auf Glas bzw. native Suchleiste, keine deckende Fläche | mittel | offen |
| Rezepte-Tab | Segment „Entdecken \| Wochenplan“ (nur mit Plan-Modul) | `screens/recipes/widgets/recipes_browse_home.dart:337` | nein | `AppSegmentedControl` | 3 | `UISegmentedControl` (iOS-26-Linse) als Platform View | mittel | offen |
| Rezepte-Tab | Schnellfilter-Chips | `screens/recipes/widgets/recipes_browse_home.dart:441` | nein | `ChipRow`/`AppFilterChip` | 3 | bleibt (Inhalt, kein Glas) | mittel | offen |
| Rezepte-Tab | Kategorie-Chips | `screens/recipes/widgets/recipes_browse_home.dart:605` | nein | `ChipRow`/`AppFilterChip` | 3 | bleibt | niedrig | offen |
| Rezepte-Tab | Ernährungs-Hinweis mit Aktion | `screens/recipes/widgets/recipes_browse_home.dart:466` | nein | `HintRow` | 3 | bleibt | niedrig | offen |
| Rezepte-Tab | Hero-Karte: Infopanel und „Zutaten auf die Liste“ auf dem Foto | `screens/recipes/widgets/recipes_browse_home.dart:637` | nein (Foto im Inhalt) | `RecipeHeroCard`: `ContentGlass`-Panel + `AppButton.primary` (`ContentGlass` getönt) | 3 | regelkonform (ContentGlass auf Foto), bleibt; getönter Knopf auf Pseudoglas-Panel prüfen | mittel | offen |
| Rezepte-Tab | Langdruck-Menü Rezeptkarte/Hero (Merken, Auf die Liste, Teilen) | `screens/recipes/widgets/recipes_browse_actions.dart:84`, Auslöser `recipes_browse_home.dart:658`, `recipes_browse_cards.dart:266` | ja | `showAvoMenu` mit Vorschau | 2 | `AvoMenu` lassen (`UIContextMenuInteraction` mit Flutter-Vorschau nur mit großem Aufwand) | mittel | offen |
| Rezepte-Tab (Suche) | „Zuletzt gesucht“ wischen zum Entfernen | `screens/recipes/widgets/recipes_browse_search.dart:117` | nein | `SwipeActions` | 3 | bleibt (iOS-Wischaktionen sind kein Glas) | niedrig | offen |
| Rezepte-Tab (Suche) | Ernährungs-, Zutaten-, Kategorie-Chips | `screens/recipes/widgets/recipes_browse_search.dart:157, 163, 259, 275` | nein | `AppFilterChip` | 3 | bleibt | niedrig | offen |
| Rezepte-Tab | Ziehen zum Aktualisieren | `screens/recipes/recipes_screen.dart:545` | nein | `CupertinoSliverRefreshControl` | 3 | bleibt | niedrig | offen |
| Rezepte-Tab | Wochenplan-Leiste und -Toolbarknöpfe | `screens/recipes/recipes_screen.dart:479, 520, 526` | – | `buildPlanFloatingBar`/`buildPlanToolbarActions` (`lib/routes/areas/plan_routes.dart:20, 26`: `null` bzw. `[]`) | – | heute leer, nichts zu tun | niedrig | offen |
| Kategorie, Alle, Beliebt | Toolbar mit Zurück | `screens/recipes/widgets/recipes_browse_page.dart:426–427` | ja | `GlassToolbar` + `GlassIconButton` | 2 | `UIButton` `.glass()` oder `GlassSurface` interaktiv; Inline-Titel überblenden (`:432`) | mittel | offen |
| Kategorie, Alle, Beliebt | Sortieren-Knopf und Menü | `screens/recipes/widgets/recipes_browse_page.dart:436, 441` | ja | `GlassIconButton` + `showAvoMenu` | 2 | `UIButton` `.glass()` mit `UIMenu` (Häkchen) | mittel | offen |
| Kategorie, Alle, Beliebt | Filter-Chips + „Zurücksetzen“ | `screens/recipes/widgets/recipes_browse_page.dart:294–303` | nein | `ChipRow`/`AppFilterChip`, `AppButton.plain` | 3 | bleibt | niedrig | offen |
| Bibliothek (Gespeichert, Meine, Entwürfe, Ersteller, Ersteller-Seite) | Toolbar Zurück, Inline-Titel mit Überblendung | `screens/recipes/widgets/recipes_library_scaffold.dart:244, 287–305` | ja | `GlassToolbar`/`GlassIconButton`; `_FadingTitleToolbar` legt eine zweite `GlassToolbar` mit unsichtbaren Platzhaltern der Glasknöpfe darüber | 2 | Überblendung in `GlassToolbar` selbst (G2 F11), dann entfällt die zweite Toolbar | mittel | offen |
| Meine Rezepte | „Neues Rezept“ (+, getönt) | `screens/recipes/my_recipes_screen.dart:180` | ja | `GlassIconButton(tinted)` | 2 | `UIButton` `.prominentGlass()` | mittel | offen |
| Gespeichert, Meine, Ersteller | Wischen „Entfernen“/„Löschen“ | `screens/recipes/widgets/recipes_library_scaffold.dart:452` (genutzt `recipes_library_saved.dart:148`, `recipes_library_mine.dart:181, 320`, `recipes_library_creators.dart:172`) | nein | `SwipeActions` | 3 | bleibt; neutraler Stil laut G2 F11 | niedrig | offen |
| Gespeichert, Meine | Langdruck-Kontextmenü mit Vorschau | `screens/recipes/widgets/recipes_library_scaffold.dart:493` (genutzt `recipes_library_saved.dart:201`, `recipes_library_mine.dart:190, 328`) | ja | `showAvoMenu`, Haptik beim Öffnen (`:491`) | 2 | `AvoMenu` lassen; Haptik beim Öffnen einheitlich mit `RowActions` (G2 F11) | mittel | offen |
| Gespeichert, Ersteller | Suchfeld | `screens/recipes/widgets/recipes_library_saved.dart:92`, `recipes_library_creators.dart:116` | nein | `AvoSearchField` | 3 | `UISearchTextField` | niedrig | offen |
| Ersteller-Seite | „Folgen“ / „Folge ich“ / „Profil bearbeiten“ | `screens/recipes/widgets/recipes_library_author.dart:116, 123, 131` | nein | `AppButton.secondary`/`.primary` ohne `floating` → `ContentGlass` auf normalem Grund | 4 | Inhaltsknopf ohne Glas (`filledNeutral` bzw. getönt deckend); ContentGlass nur auf Fotos | niedrig | offen |
| Ersteller-Seite | Sortieren „Neu ⌄“ | `screens/recipes/widgets/recipes_library_author.dart:313, 364` | Menü ja | Textknopf + `showAvoMenu` | 2 | `UIMenu`-Pull-down | niedrig | offen |
| Entwürfe, Meine Rezepte | Löschen/Verwerfen bestätigen | `screens/recipes/recipe_drafts_screen.dart:70`, `my_recipes_screen.dart:114` | ja | `showAvoConfirm` | 3 | `UIAlertController` | niedrig | offen |
| Bibliothek | Hinweise (gelöscht, entfernt, gefolgt, Fehler) | `screens/recipes/recipe_drafts_screen.dart:98, 108`, `my_recipes_screen.dart:143, 149`, `saved_recipes_screen.dart:103, 108, 116`, `creators_screen.dart:95`, `recipe_author_page.dart:142` | ja | `AvoToast` | 3 | `AvoToast` auf `GlassSurface` | mittel | offen |
| Rezeptdetail | Toolbar mit Zurück | `screens/recipes/widgets/recipe_detail_header.dart:222–223` (platziert `recipe_detail_screen.dart:871`, Fehlerzustand `:650`) | ja | `GlassToolbar` + `GlassIconButton` | 2 | `UIButton` `.glass()`; Inline-Titel springt (`recipe_detail_screen.dart:872`) | hoch | offen |
| Rezeptdetail | „Merken“ / „Teilen“ / „Mehr“ | `screens/recipes/widgets/recipe_detail_header.dart:237` | ja | `GlassButtonGroup` | 2 | Bar-Button-Gruppe in `UIGlassContainerEffect` | hoch | offen |
| Rezeptdetail (eigenes Rezept) | „Bearbeiten“ als Textkapsel | `screens/recipes/widgets/recipe_detail_header.dart:231` | ja | `AppButton.secondary(floating)` | 2 | `UIButton` `.glass()`, mit der Gruppe daneben verschmelzen | mittel | offen |
| Rezeptdetail | „Mehr“-Menü (Eintragen, Bearbeiten/Melden, Löschen) | `screens/recipes/recipe_detail_screen.dart:433` | ja | `showAvoMenu` | 2 | `UIMenu`-Pull-down | mittel | offen |
| Rezeptdetail | Aktionsleiste „Zutaten auf die Liste“ | `screens/recipes/widgets/recipe_detail_action_bar.dart:86` (platziert `recipe_detail_screen.dart:911–925`) | ja | `AppButton.primary(floating)` | 2 | `UIButton` `.prominentGlass()` | hoch | offen |
| Rezeptdetail | „Kochen“ / „Weiter: Schritt n“ (Kapsel, schmal als Kreis) | `screens/recipes/widgets/recipe_detail_action_bar.dart:105, 111` | ja | `AppButton.secondary(floating)` / `GlassIconButton` | 2 | `UIButton` `.glass()`; beide Knöpfe in einem `UIGlassContainerEffect` | hoch | offen |
| Rezeptdetail | Scroll-Kante unter der Aktionsleiste | `screens/recipes/recipe_detail_screen.dart:896–908` | ja | gedrehte `ScrollEdgeFade`, untere 30 % deckend | 4 | Inhalt soll unter Leiste und Tab-Bar sichtbar durchlaufen; weiche Kante statt deckend | mittel | offen |
| Rezeptdetail | Segment „Für dich angepasst \| Original“ | `screens/recipes/widgets/recipe_detail_sections.dart:353` | nein | `AppSegmentedControl` | 3 | `UISegmentedControl` | mittel | offen |
| Rezeptdetail | Portionen-Stepper | `screens/recipes/widgets/recipe_detail_sections.dart:390` (`servings_stepper.dart:25`) | nein | `ValueStepper` | 3 | bleibt (D2) | mittel | offen |
| Rezeptdetail | Zutaten- und Schrittzeile, Langdruck („Auf die Liste“, „Kopieren“) | `screens/recipes/widgets/recipe_detail_sections.dart:575, 718` | Menü ja | `RowActions` → `showAvoMenu` mit Vorschau, ohne eigene Haptik | 2 | `AvoMenu` lassen; Haptik gegen Bibliothek/Karten angleichen (G2 F11) | mittel | offen |
| Rezeptdetail | Rezept löschen bestätigen | `screens/recipes/recipe_detail_screen.dart:469` | ja | `showAvoConfirm` | 3 | `UIAlertController` | niedrig | offen |
| Rezeptdetail | Hinweise (gelöscht, gemeldet, kopiert, Fehler) | `screens/recipes/recipe_detail_screen.dart:492, 498, 535, 577`, `widgets/recipe_detail_sections.dart:35` | ja | `AvoToast` | 3 | `AvoToast` auf `GlassSurface` | mittel | offen |
| Rezeptdetail → Melden | Schließen und „Senden“ | `screens/recipes/widgets/recipe_detail_report.dart:48` (geöffnet `recipe_detail_screen.dart:514`) | ja | `FullScreenEditor` (`GlassIconButton` + `GlassSurface`-Kapsel) | 2 | `UIButton` `.glass()`/`.prominentGlass()` | niedrig | offen |
| Zutaten auf die Liste | Schließen und Titel | `screens/recipes/widgets/select_list_bottom_sheet.dart:383` | ja | `FullScreenEditor`-Kopf | 2 | `UIButton` `.glass()` | mittel | offen |
| Zutaten auf die Liste | „8 Zutaten hinzufügen“ unten | `screens/recipes/widgets/select_list_bottom_sheet.dart:385` | nein (eigene Zeile unter der Scrollfläche, `full_screen_editor.dart:265`) | `AppButton.primary` ohne `floating` → `ContentGlass` getönt, deckend | 3 | schwebend mit Inhalt darunter wie die Detail-Aktionsleiste, `.prominentGlass()` | mittel | offen |
| Zutaten auf die Liste | Listenauswahl-Menü (+ „Neue Liste“) | `screens/recipes/widgets/select_list_bottom_sheet.dart:275` | ja | `showAvoMenu` | 2 | `UIMenu` | mittel | offen |
| Zutaten auf die Liste | „Neue Liste“ mit Namensfeld | `screens/recipes/widgets/select_list_bottom_sheet.dart:305, 813` | ja | `showCupertinoDialog` + `CupertinoAlertDialog` + `CupertinoTextField` | 3 | `UIAlertController` mit `addTextField` | niedrig | offen |
| Zutaten auf die Liste | Segment angepasst/Original | `screens/recipes/widgets/select_list_bottom_sheet.dart:413` | nein | `AppSegmentedControl` | 3 | `UISegmentedControl` | niedrig | offen |
| Zutaten auf die Liste | Portionen-Stepper | `screens/recipes/widgets/select_list_bottom_sheet.dart:405` | nein | `ServingsStepper`/`ValueStepper` | 3 | bleibt | niedrig | offen |
| Zutaten auf die Liste | Hinweis „8 Zutaten auf … · Widerrufen“ | `screens/recipes/widgets/select_list_bottom_sheet.dart:135, 146, 156` | ja | `AvoToast` | 3 | `AvoToast` auf `GlassSurface` | mittel | offen |
| Kochmodus | Schließen (X) | `screens/recipes/widgets/cooking_mode_chrome.dart:139` | ja | `GlassIconButton` | 2 | `UIButton` `.glass()`; Kopfzeile in einem `UIGlassContainerEffect` | mittel | offen |
| Kochmodus | Portionen-Kapsel | `screens/recipes/widgets/cooking_mode_chrome.dart:177` (Kapsel `:72`) | ja | `_GlassCapsule` → `GlassSurface` | 2 | `UIButton` `.glass()` | mittel | offen |
| Kochmodus | Übersicht | `screens/recipes/widgets/cooking_mode_chrome.dart:206` | ja | `GlassIconButton` | 2 | `UIButton` `.glass()` | mittel | offen |
| Kochmodus | Zurück, auf Seite 1 deaktiviert | `screens/recipes/widgets/cooking_mode_chrome.dart:294` (`onBack` null: `cooking_mode_screen.dart:862`) | ja | `GlassIconButton`, deaktiviert = 40 % Deckkraft | 2 | iOS-Deaktiviert-Darstellung (G2 F11) | mittel | offen |
| Kochmodus | „Weiter“/„Fertig“ getönt (Kapsel mit Pro-Badge oder Kreis) | `screens/recipes/widgets/cooking_mode_chrome.dart:257, 263` | ja | `GlassIconButton(tinted)` / `_GlassCapsule(tinted)` | 2 | `UIButton` `.prominentGlass()` | mittel | offen |
| Kochmodus | Timer-Kapsel | `screens/recipes/widgets/cooking_mode_chrome.dart:444` | ja | `_GlassCapsule` | 2 | `UIButton` `.glass()` | mittel | offen |
| Kochmodus | Timer-Menü (Pause, Stopp) | `screens/recipes/cooking_mode_screen.dart:596` | ja | `showAvoMenu` | 2 | `UIMenu` | mittel | offen |
| Kochmodus | Band unter der Kopfzeile (Fortschritt, „Weiter bei Schritt 3 · Von vorn“) | `screens/recipes/cooking_mode_screen.dart:816`, `_Banner` `:958–970`, „Von vorn“ `:1040` | ja | deckende `ColoredBox` bis zum ersten Seitenwechsel, `AppButton.plain` | 3 | bleibt (kurz sichtbar) | niedrig | offen |
| Kochmodus | Scroll-Kanten oben und unten | `screens/recipes/cooking_mode_screen.dart:897–921` | ja | `ScrollEdgeFade`, deckend bis Toolbar-Mitte bzw. untere 30 % | 4 | weiche Kante, Seite unter dem Glas sichtbar | niedrig | offen |
| Kochmodus | Verlassen bestätigen | `screens/recipes/cooking_mode_screen.dart:452` | ja | `showAvoConfirm` | 3 | `UIAlertController` | mittel | offen |
| Kochmodus | „Timer 10 Min“ / zweite Zeit im Schritt | `screens/recipes/widgets/cooking_mode_pages.dart:430, 439` | nein | `AppButton.secondary` ohne `floating` → `ContentGlass` auf Hintergrund | 4 | Inhaltsknopf ohne Glas (z. B. `filledNeutral`); ContentGlass nur auf Fotos | mittel | offen |
| Kochmodus | „Alle abhaken“/„Zurücksetzen“ | `screens/recipes/widgets/cooking_mode_pages.dart:151` | nein | `AppButton.plain` | 3 | bleibt | niedrig | offen |
| Kochmodus | Schritttext Langdruck „Kopieren“ und Hinweis | `screens/recipes/widgets/cooking_mode_pages.dart:397, 412` | ja | `showAvoMenu`, `AvoToast` | 2 / 3 | `UIMenu`; Toast auf Glas | niedrig | offen |
| Kochmodus | Portionen-Stepper (Zutatenseite) | `screens/recipes/widgets/cooking_mode_pages.dart:190` | nein | `ServingsStepper` | 3 | bleibt | niedrig | offen |
| Kochmodus → Übersicht | Kopf mit Schließen | `screens/recipes/widgets/cooking_mode_overview.dart:58` | ja | `FullScreenEditor` | 2 | `UIButton` `.glass()` | niedrig | offen |
| Rezept-Editor | Kopf: Schließen, „Mehr“, „Weiter“/„Veröffentlichen“ | `screens/recipes/widgets/recipe_editor_frame.dart:102–116` | ja | `GlassToolbar`, `GlassIconButton`, `AvoMenuButton`, `AppButton.primary(floating)` | 2 | `UIButton` `.glass()`/`.prominentGlass()`, `UIMenu`; „Weiter“ wechselt aktiv/inaktiv (`multi_step_recipe_screen.dart:853`) und baut dabei das native Glas neu | mittel | offen |
| Rezept-Editor | deckendes Kopfband hinter der Glas-Toolbar | `screens/recipes/widgets/recipe_editor_frame.dart:92–93, 144` | ja | `ColoredBox(background)`, `ScrollEdgeFade` erst darunter | 4 | Glas sitzt auf deckender Fläche: Band weg, Inhalt unter der Toolbar durchlaufen lassen | mittel | offen |
| Rezept-Editor | Schritt-Menü (Titel antippen) | `screens/recipes/multi_step_recipe_screen.dart:448` (Auslöser `recipe_editor_frame.dart:335`) | ja | `showAvoMenu` | 2 | `UIMenu` | niedrig | offen |
| Rezept-Editor | Foto-Menü | `screens/recipes/multi_step_recipe_screen.dart:548` | ja | `showAvoMenu` | 2 | `UIMenu` | niedrig | offen |
| Rezept-Editor | Verwerfen bestätigen | `screens/recipes/multi_step_recipe_screen.dart:472, 494` | ja | `showAvoConfirm` | 3 | `UIAlertController` | niedrig | offen |
| Rezept-Editor | Hinweise | `screens/recipes/multi_step_recipe_screen.dart:488, 530, 540, 611, 675` | ja | `AvoToast` | 3 | `AvoToast` auf `GlassSurface` | niedrig | offen |
| Rezept-Editor | Schwierigkeit | `screens/recipes/widgets/recipe_editor_steps.dart:261` | nein | `AppSegmentedControl` | 3 | `UISegmentedControl` | niedrig | offen |
| Rezept-Editor | Zeiten (aufklappendes Rad) | `screens/recipes/widgets/recipe_editor_steps.dart:288, 345` | nein | `PickerRow`/`PickerWheel` | 3 | `UIDatePicker` (`.countDownTimer`) bzw. `UIPickerView` | niedrig | offen |
| Rezept-Editor | Portionen | `screens/recipes/widgets/recipe_editor_steps.dart:388` | nein | `ValueStepper` | 3 | bleibt | niedrig | offen |
| Rezept-Editor | Zeile wischen zum Löschen | `screens/recipes/widgets/recipe_editor_steps.dart:493` | nein | `SwipeActions` | 3 | bleibt | niedrig | offen |
| Avo-Tab | Toolbar mit „Neues Gespräch“ | `screens/avo/avo_tab_screen.dart:853, 858` | ja | `GlassToolbar` + `GlassIconButton`; leerer Chat: deaktiviert = 40 % Deckkraft (`:861`) | 2 | `UIButton` `.glass()`; iOS-Deaktiviert-Darstellung | hoch | offen |
| Avo-Tab | Eingabeleiste „Frag Avo …“ mit Kamera und Senden/Stimme | `screens/avo/avo_tab_screen.dart:874–910`, `widgets/avo_composer.dart:67` → `widgets/design/add_item_accessory.dart:989` | ja | `AvoComposerField`: `GlassSurface`-Kapsel + `CupertinoTextField` + Flutter-Knöpfe | 2 | Weg passt (Systemglas, Flutter-Text); Glas interaktiv, mit Kontext-Kapsel in `UIGlassContainerEffect` | hoch | offen |
| Avo-Tab | Kamera-Menü „Foto aufnehmen / auswählen“ | `widgets/design/add_item_accessory.dart:567` (Composer), `screens/avo/avo_tab_screen.dart:259` (aus einer Karte) | ja | `showAvoMenu` | 2 | `UIMenu`-Pull-down | mittel | offen |
| Avo-Tab | Kontext-Kapsel „Wocheneinkauf“ mit X | `screens/avo/widgets/avo_context_chip.dart:43` | ja | `GlassSurface` | 2 | passt; mit dem Composer verschmelzen | mittel | offen |
| Avo-Tab | angeheftetes Statusband (offline, langsam, Kamera aus) | `screens/avo/avo_tab_screen.dart:835` | ja | `GlassSurface` (rounded) + `StatusRow` | 2 | passt | mittel | offen |
| Avo-Tab | Kante unten unter Composer und Tab-Bar | `screens/avo/avo_tab_screen.dart:872`, `_BottomEdgeFade` `:1200–1240` | ja | Verlauf, ab der Composer-Mitte bis zur Unterkante deckend | 4 | Gespräch soll unter Composer und Tab-Bar durchscheinen; weiche Kante statt deckend | hoch | offen |
| Avo-Tab | Kante oben | `screens/avo/avo_tab_screen.dart:824` | ja | `ScrollEdgeFade`, deckend bis Toolbar-Mitte | 4 | weiche Systemkante | mittel | offen |
| Avo-Tab | Hinweise mit „Widerrufen“ (Aktion, Avo aus, neues Gespräch) | `screens/avo/avo_tab_screen.dart:347, 361, 376` | ja | `AvoToast` | 3 | `AvoToast` auf `GlassSurface` | hoch | offen |
| Avo-Tab | Kamera-Erklärung vor der Systemabfrage | `screens/avo/avo_tab_screen.dart:283` | ja | `showAvoConfirm` | 3 | `UIAlertController` | niedrig | offen |
| Avo-Tab | Nachricht lange drücken (Kopieren …) | `screens/avo/widgets/avo_message_text.dart:143` | ja | `showAvoMenu` mit Vorschau | 2 | `AvoMenu` lassen | mittel | offen |
| Avo-Tab | Folgefragen-Chips unter der Antwort | `screens/avo/widgets/avo_suggestion_views.dart:82–101` | nein | eigener Chip (`DecoratedBox` mit `fill`) | 3 | bleibt (Inhalt) | mittel | offen |
| Avo-Tab | „Antwort anhalten“ in der Statuszeile | `screens/avo/widgets/avo_status_line.dart:110` | nein | `AppButton.plain` | 3 | bleibt | mittel | offen |
| Avo-Tab | „Stattdessen Foto auswählen“ | `screens/avo/avo_tab_screen.dart:709` | nein | `AppButton.plain` | 3 | bleibt | niedrig | offen |
| Avo-Tab | Lösch-Karte „Löschen“ / „Abbrechen“ | `screens/avo/widgets/avo_confirm_card.dart:198, 206` (`_CardButton` `:305`) | nein | eigener Knopf (`DecoratedBox`) | 3 | `AppButton.destructiveFilled`/`.filledNeutral` (Aussehen; Funktion liegt bei G7) | niedrig | offen |
| Avo-Tab | Schätzungskarte: Mahlzeit-Menü, Portionen, „Eintragen“ | `screens/avo/widgets/avo_health_sections.dart:343, 473, 409` | Menü ja | `showAvoMenu`, `ValueStepper`, `AppButton.primary` (`ContentGlass` getönt) | 2 / 3 | `UIMenu`; Rest bleibt | niedrig | offen |
| Avo-Einstellungen | Schalter Ernährung/Gesundheit | `screens/avo/avo_settings_screen.dart:83, 93` | nein | `ToggleRow` → `CupertinoSwitch` | 3 | `UISwitch` als Platform View, falls die Kosten tragbar sind | niedrig | offen |
| Avo-Einstellungen | Gespräch löschen bestätigen | `screens/avo/avo_settings_screen.dart:46` | ja | `showAvoConfirm` | 3 | `UIAlertController` | niedrig | offen |
| Avo-Einstellungen | Toolbar mit Zurück | `screens/avo/avo_settings_screen.dart:73` (`SettingsPage`, `screens/profile/settings/widgets/settings_page.dart`) | ja | `SettingsPage` (außerhalb dieses Bereichs) | – | im Profil-Inventar | niedrig | offen |
| Paywall | Schließen (X), Inline-Titel | `screens/subscription/widgets/paywall_view.dart:300–307` | ja | `GlassToolbar` + `GlassIconButton` | 2 | `UIButton` `.glass()`; Titel überblenden | mittel | offen |
| Paywall | Kaufknopf „14 Tage gratis testen“ | `screens/subscription/widgets/paywall_view.dart:934` | ja (unter AX1) | `AppButton.primary(floating)` | 2 | `UIButton` `.prominentGlass()` | mittel | offen |
| Paywall | Kaufleiste: deckender Grund und Verlauf | `screens/subscription/widgets/paywall_view.dart:316–318`, `_FloatingBar` `:334–367` (`ColoredBox` `:364`) | ja | `ColoredBox(background)` | 4 | Glasknopf sitzt auf deckender Fläche: Inhalt darunter durchlaufen lassen, weiche Kante | mittel | offen |
| Paywall | „Abo verwalten“ (Pro aktiv) | `screens/subscription/widgets/paywall_view.dart:902` | ja | `AppButton.filledNeutral` (deckend grau) | 3 | `UIButton` `.glass()` | niedrig | offen |
| Paywall | Jahres-/Monatsplan wählen | `screens/subscription/widgets/paywall_view.dart:557, 606` | nein | eigene `_PlanRow` in `InsetSection` | 3 | bleibt (Inhalt) | mittel | offen |
| Paywall | Wiederherstellen, AGB, Datenschutz | `screens/subscription/widgets/paywall_view.dart:1006` | ja (in der Kaufleiste) | `_FootLink` | 3 | bleibt | niedrig | offen |
| Paywall | Erfolgsmoment „Pro ist aktiv“ | `screens/subscription/paywall_screen.dart:236` | ja | `showSuccessMoment` (deckende Karte, `widgets/design/success_moment.dart:199–201`) | 3 | bleibt oder Glas prüfen | niedrig | offen |
| Paywall | „Käufe wiederhergestellt“ | `screens/subscription/paywall_screen.dart:274` | ja | `AvoToast` | 3 | `AvoToast` auf `GlassSurface` | niedrig | offen |
| Liste/Home (Tipps) | Tippzeile, wischen zum Ausblenden, „Einstellen“ | `widgets/tips/tip_row.dart:44` | nein | eigene Zeile in `InsetSection` | 3 | bleibt | niedrig | offen |
| Liste (Tipps) | Status „Angemeldet als … Deine Listen sind da.“ | `widgets/tips/list_tips.dart:80` | ja | `AvoToast` | 3 | `AvoToast` auf `GlassSurface` | niedrig | offen |

`widgets/recipes/**`: `star_rating_widget.dart` (Sterne im Rezeptdetail, Inhalt) und `nutrition_info_widget.dart` haben
keine schwebenden Elemente. Keine Sheets, keine Slider, kein `BackdropFilter` im Bereich (Suche nach
`showModalBottomSheet`, `showCupertinoModalPopup`, `Slider`, `BackdropFilter`, `ImageFilter`: keine Treffer).

## Auffälligkeiten

1. **Kein System-Control im Bereich.** Alle Alerts (`CupertinoAlertDialog`), Menüs (`AvoMenu`), Segmente, Schalter
   (`CupertinoSwitch`), Suchfelder und Stepper sind Flutter. Echtes Glas gibt es nur über `GlassSurface` (Klasse 2).
2. **`AvoToast` ist kein Glas:** eine deckende Kapsel in `glassFallback` (`undo_toast.dart:849–851`, hell `#F9F9FB`,
   `lib/core/design/avo_colors.dart:198`). Mit 28 Aufrufen im Bereich ist er das häufigste schwebende Element ohne Glas.
3. **Deckende Flächen unter schwebendem Glas:** `ScrollEdgeFade` ist bis zur Toolbar-Mitte deckend
   (`glass_toolbar.dart:105–108, 128`), die obere Hälfte jedes Toolbar-Knopfs liegt also auf Hintergrundfarbe. Dazu
   Avo `_BottomEdgeFade` (deckend bis unter die Tab-Bar, `avo_tab_screen.dart:1200ff`), die Paywall-Kaufleiste
   (`paywall_view.dart:364`), der Editor-Kopf (`recipe_editor_frame.dart:92`) und die angeheftete Rezeptsuche
   (`recipes_browse_home.dart:382`). An diesen Stellen zeigt das Glas nur Farbe, keinen Inhalt.
4. **Das Glas reagiert nicht auf Berührung:** `GlassSurface.interactive` ist standardmäßig aus
   (`glass_surface.dart:55, 73–75`), und keine Stelle im Bereich schaltet es ein. Das Drücken kommt nur aus Flutter
   (`PressableScale`).
5. **Benachbarte Glasknöpfe verschmelzen nicht.** Das betrifft die Kochmodus-Kopfzeile (`cooking_mode_chrome.dart:139, 177, 206`),
   die Detail-Aktionsleiste (`recipe_detail_action_bar.dart:86, 105`) und „Bearbeiten“ neben der Gruppe
   (`recipe_detail_header.dart:231, 237`). `GlassButtonGroup` ist eine einzige Kapsel, kein `UIGlassContainerEffect`.
6. **Inline-Titel erscheinen in einem Frame** (`GlassToolbar` animiert den Titel nicht): `recipes_screen.dart:514`,
   `recipes_browse_page.dart:432`, `recipe_detail_screen.dart:872`, `paywall_view.dart:307`. Nur die Bibliothek blendet
   über, und zwar mit einer zweiten `GlassToolbar` voller unsichtbarer Glas-Platzhalter (`recipes_library_scaffold.dart:287–305`).
   `Visibility(maintainState: true)` baut deren `UiKitView`s mit.
7. **Deaktivierte Glasknöpfe zeigen 40 % Deckkraft auf dem ganzen Glas** (`glass_icon_button.dart:70`). Oft zu sehen
   bei Avo „Neues Gespräch“ im leeren Chat (`avo_tab_screen.dart:861`) und bei Kochmodus „Zurück“ auf Seite 1
   (`cooking_mode_screen.dart:862`).
8. **Wechsel aktiv/inaktiv baut das native Glas neu:** `AppButton(floating)` nimmt die Tönung weg, wenn der Knopf
   deaktiviert ist (`app_button.dart:301, 398`). Dabei entsteht eine neue native View, weil die Tönung im `ValueKey`
   steckt (`widgets/common/liquid_glass_container.dart:63–71`). Das passiert bei Editor „Weiter“
   (`multi_step_recipe_screen.dart:853`) und beim Paywall-Kauf (`paywall_view.dart:943`). Die Neuanlage verdeckt den
   G2-Fehler „Parameter erst bei neuer Ansicht“, kostet aber je Wechsel eine Platform View.
9. **`ContentGlass` ohne Foto darunter:** `AppButton.secondary` ohne `floating` zeichnet `ContentGlass`
   (`app_button.dart:424`) auf normalem Grund. Das betrifft die Ersteller-Seite (`recipes_library_author.dart:116, 123`)
   und die Timer-Knöpfe im Kochmodus (`cooking_mode_pages.dart:430, 439`). Laut CLAUDE.md gehört `ContentGlass` nur auf Fotos.
10. **Langdruck-Haptik ist uneinheitlich.** `LibraryPressMenu` (`recipes_library_scaffold.dart:491`) und die
    Rezeptkarten (`recipes_browse_home.dart:659`, `recipes_browse_cards.dart:267`) lösen `AvoHaptics.light` aus,
    `RowActions` im Rezeptdetail nicht (`row_actions.dart` ruft keine Haptik auf). Dazu baut die Avo-Lösch-Karte eigene
    Knöpfe (`avo_confirm_card.dart:305`), obwohl es `AppButton.filledNeutral`/`.destructiveFilled` gibt. Das ist ein
    Fund für G7 (Familie B).
