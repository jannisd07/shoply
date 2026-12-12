# Inventar G2: Einkaufen (Listen, Angebote, Verlauf, Deals)

Stand 13.12.2026, nur aus dem Code gelesen (kein Build, kein Simulator). Bereich: `screens/lists/**`,
`screens/offers/**`, `screens/history/**`, `widgets/deals/**`. Alle Pfade relativ zu `lib/presentation/`.

**Klassen:** 1 = System-Control, 2 = Systemglas (`UIGlassEffect` als Platform View) mit Flutter-Inhalt,
3 = nachgebaut (nur Flutter), 4 = Glas falsch (deckend, wo Inhalt durchscheinen sollte, oder Glas auf Glas/Inhalt).
„3 – Inhalt ok“ heißt: Flutter-Element im scrollenden Inhalt, wo laut Regel kein Glas hingehört.
**Prio hoch** = Dominiks Mutter sieht es bei jedem Einkauf (Liste, Hinzufügen, Abhaken, Einkaufsmodus, Speichern).
`(G3)` = Listen-Tab, `(G4)` = Artikel hinzufügen; beide werden gerade umgebaut.

## Was die Bausteine heute sind (Grundlage der Klassen)

| Baustein | Befund im Code | Klasse |
|---|---|---|
| `GlassSurface` | iOS: `LiquidGlassContainer` (UiKitView) hinter Flutter-Inhalt (`widgets/design/glass_surface.dart:104`); `interactive` Standard `false` (:55), im ganzen Repo nur die Tab-Bar setzt `true` (`app_tab_bar.dart:50`) | 2 |
| `GlassIconButton`, `GlassButtonGroup`, `AvoMenuButton` | je ein `GlassSurface` (`glass_icon_button.dart:64`, :118; `avo_menu.dart:257`); deaktiviert = `Opacity` 40 % über der Platform View (`glass_icon_button.dart:70`) | 2 |
| `AppButton` | `floating: true` → `GlassSurface` (`app_button.dart:418`), sonst `ContentGlass` = deckende Fläche (:424); `filledNeutral` kennt kein `floating` | 2 / 3 |
| `showAvoMenu` | Panel auf iOS `GlassSurface` (`avo_menu.dart:650`), Zeilen, Aufklappen und Vorschau in Flutter | 2 |
| `AvoToast` | deckende Kapsel `colors.glassFallback` (`undo_toast.dart:851`; Wert `0xFFF9F9FB` / `0xFF2C2C2E`, `core/design/avo_colors.dart:198`, :236), kein Glas | 3 |
| `showAvoConfirm`, `showModuleOffAlert` | Flutter-`CupertinoAlertDialog` (`confirm_dialog.dart:38`, `module_off_alert.dart:34`) | 3 |
| `AppSegmentedControl` | Flutter, Füllung `colors.fill`, Daumen `surfaceRaised` (`segmented_control.dart:365`, :395); Fallback eigener Flutter-Dialog (:515) | 3 |
| `AvoSearchField`, `AppFilterChip` | Flutter-Füllung `colors.fill` (`search_field.dart:193`, `filter_chip.dart:90`) | 3 |
| `ToggleRow` | Flutter-`CupertinoSwitch` (`settings_rows.dart:442`) | 3 |
| `ScrollEdgeFade` | Verlauf aus der Hintergrundfarbe, deckend bis zur Mitte der Toolbar (`glass_toolbar.dart:128, :141`) | 3 |
| `FullScreenEditor` | Schließen/Zurück = `GlassIconButton` (`full_screen_editor.dart:155`), „Fertig“ = `GlassSurface` getönt (:468), deaktiviert `Opacity` 40 % (:474); `bottom` liegt in einer `Column` unter dem Inhalt, nicht schwebend (:265) | 2 / 3 |
| `showSuccessMoment` | deckende Karte `colors.surface` im Root-Overlay (`success_moment.dart:199`) | 3 |

## Tabelle

| Screen | Element | Datei:Zeile | schwebt | Baustein | Klasse | Empfehlung | Prio | Screenshot |
|---|---|---|---|---|---|---|---|---|
| Liste | Zurück (Toolbar links) | screens/lists/widgets/list_detail_parts.dart:71 | ja | GlassIconButton in GlassToolbar | 2 | `UIButton` mit `.glass()` als Platform View oder `GlassSurface` mit `interactive: true` | hoch | offen |
| Liste | Teilen + Mehr in einer Kapsel | screens/lists/widgets/list_detail_parts.dart:78 | ja | GlassButtonGroup | 2 | zwei Glas-Knöpfe in einem `UIGlassContainerEffect`; Mehr mit `UIMenu`-Pull-down | hoch | offen |
| Liste | Einkaufen (grüner Wagen) | screens/lists/widgets/list_detail_parts.dart:96 | ja | GlassIconButton tinted, eigene Platform View | 2 | `.prominentGlass()`; mit Teilen/Mehr in denselben Glas-Container | hoch | offen |
| Liste | Inline-Titel nach dem Scrollen | screens/lists/widgets/list_detail_parts.dart:76 | ja | Text in GlassToolbar (ohne Glas) | 3 | Text bleibt ohne Glas; Überblendung (F11) | mittel | offen |
| Liste | Scroll-Kante oben | screens/lists/list_detail_screen.dart:920 | ja | ScrollEdgeFade | 3 | weiche Kante, die Inhalt unter dem Glas sichtbar lässt (Auffälligkeit 3) | hoch | offen |
| Liste | Mehr-Menü | screens/lists/list_detail_screen.dart:662 (Einträge widgets/list_detail_menu.dart) | ja | showAvoMenu | 2 | `UIMenu` am Mehr-Knopf, klappt nativ aus dem Glas | mittel | offen |
| Liste | Eingabeleiste „Artikel hinzufügen“ (G4) | screens/lists/list_detail_screen.dart:938 → widgets/list_detail_composer.dart:173 | ja | AddItemAccessory auf GlassSurface (widgets/design/add_item_accessory.dart:989) | 2 | Glas bleibt, Textfeld bleibt Flutter; Plus bei leerem Feld nur Deko (add_item_accessory.dart:1105-1107) → G4 | hoch | offen |
| Liste | Startvorschläge über der Eingabe (G4) | screens/lists/widgets/add_suggestion_panel.dart:171 | ja | deckende Karte `colors.surface`, Panel bis 40 % Höhe (:24) | 4 | Glas-Chips über der Eingabe laut G4-Spec | hoch | offen |
| Liste | Angebote beim Tippen (G4) | screens/lists/widgets/offer_suggestions_bar.dart:111 | ja | deckende Karte `colors.surface` | 4 | ins selbe Glas-Chip-Muster (G4) | hoch | offen |
| Liste | Zeile „Postleitzahl festlegen“ in den Vorschlägen (G4) | screens/lists/widgets/offer_suggestions_bar.dart:290 | ja | deckende Karte mit Rand | 4 | wie oben (G4) | mittel | offen |
| Liste | „Vielleicht auch“ (G4) | screens/lists/widgets/list_maybe_also.dart:163 (eingebaut list_detail_screen.dart:1026) | nein | ItemRow(suggestion) im Inhalt | 3 – Inhalt ok | Inhalt lassen oder ins Chip-Muster (G4) | mittel | offen |
| Liste | Toast „… abgehakt · Widerrufen“ | screens/lists/list_detail_screen.dart:479 | ja | AvoToast | 3 | Toast auf `GlassSurface` statt deckender Kapsel | hoch | offen |
| Liste | weitere Toasts (gelöscht, Fehler, hinzugefügt) | screens/lists/list_detail_screen.dart:514, 522, 541, 585, 599, 634 | ja | AvoToast | 3 | wie oben | mittel | offen |
| Liste | Langdruck-Menü am Artikel | screens/lists/widgets/list_item_tile.dart:127 (ausgelöst :219) | ja | showAvoMenu | 2 | `UIMenu` möglich (ohne Vorschau); sonst lassen | mittel | offen |
| Liste | angehobene Zeile beim Ziehen | screens/lists/widgets/list_item_tile.dart:221 | ja (beim Ziehen) | LongPressDraggable-Feedback mit Schatten | 3 – Inhalt ok | lassen (Inhalt wird angehoben, kein Glas) | niedrig | offen |
| Liste | Markt-Chip im Kopf + Markt-Menü | screens/lists/widgets/list_detail_parts.dart:213 → widgets/store_chip.dart:141; Menü screens/offers/store_menu.dart:211; Toasts store_menu.dart:91, 108 | Chip nein, Menü ja | StoreChip (deckende Kapsel), showAvoMenu | Chip 3 – Inhalt ok, Menü 2 | Chip lassen; Menü `UIMenu` | mittel | offen |
| Liste | Hinweis „kein Markt“ + Menü | screens/lists/widgets/list_offer_summary.dart:222, Menü :270, Toasts :247, :259 | Karte nein, Menü ja | HintRow, showAvoMenu | 3 – Inhalt ok / 2 | Karte lassen; Menü `UIMenu` | mittel | offen |
| Liste | Pull-to-refresh | screens/lists/list_detail_screen.dart:857 | nein | CupertinoSliverRefreshControl | 3 | lassen (`UIRefreshControl` braucht eine `UIScrollView`) | niedrig | offen |
| Liste | Umbenennen (Alert mit Feld) | screens/lists/list_detail_screen.dart:748 → widgets/list_detail_parts.dart:425 | ja | CupertinoAlertDialog + CupertinoTextField | 3 | `UIAlertController` mit `addTextField` | niedrig | offen |
| Liste | Liste löschen / verlassen | screens/lists/list_detail_screen.dart:777, 795 | ja | showAvoConfirm | 3 | `UIAlertController` | niedrig | offen |
| Liste | Zettel importieren: Quellen-Menü | screens/lists/widgets/attachment_sheet.dart:235 | ja | showAvoMenu | 2 | `UIMenu` | niedrig | offen |
| Liste | Import-Kapsel „Zettel wird gelesen …“ | screens/lists/widgets/import_status_capsule.dart:217 (Platz :103) | ja | GlassSurface rounded im Root-Overlay | 2, evtl. 4 | liegt laut Code auf der Höhe der Eingabeleiste: Eingabeleiste ersetzen statt überlagern (Auffälligkeit 8) | niedrig | offen |
| Einkaufsmodus | Zurück | screens/lists/widgets/shopping_mode_bars.dart:65 | ja | GlassIconButton | 2 | `.glass()`-Knopf oder `interactive: true` | hoch | offen |
| Einkaufsmodus | „Bildschirm bleibt an“ (Info, kein Knopf) | screens/lists/widgets/shopping_mode_bars.dart:132 | ja | GlassSurface capsule/circle | 2 | prüfen, ob reine Info Glas braucht (Glas = Steuerung) | mittel | offen |
| Einkaufsmodus | Scroll-Kante oben | screens/lists/widgets/shopping_mode_view.dart:610 | ja | ScrollEdgeFade | 3 | wie Liste | hoch | offen |
| Einkaufsmodus | „+“ unten | screens/lists/widgets/shopping_mode_bars.dart:244 | ja | GlassIconButton, eigene Platform View | 2 | mit „Einkauf abschließen“ in einen `UIGlassContainerEffect` | hoch | offen |
| Einkaufsmodus | „Einkauf abschließen“ | screens/lists/widgets/shopping_mode_bars.dart:219 (ab AX3 :291) | ja | AppButton.primary floating → GlassSurface getönt | 2 | `.prominentGlass()`; grau→grün erzeugt neue Platform View (Auffälligkeit 7) | hoch | offen |
| Einkaufsmodus | Toasts beim Abhaken | screens/lists/widgets/shopping_mode_view.dart:233, 267 | ja | AvoToast | 3 | Toast auf `GlassSurface` | hoch | offen |
| Einkaufsmodus | Langdruck-Menü am Artikel | screens/lists/widgets/shopping_mode_view.dart:381 → widgets/design/item_row.dart:370 | ja | showAvoMenu | 2 | `UIMenu` | mittel | offen |
| Einkaufsmodus | Markt-Chip im Kopf | screens/lists/widgets/shopping_mode_header.dart:82 | nein | StoreChip | 3 – Inhalt ok | lassen | mittel | offen |
| Einkauf speichern | Zurück | screens/history/checkout/checkout_screen.dart:639 (Rahmen full_screen_editor.dart:155) | ja | FullScreenEditor → GlassIconButton | 2 | wie Zurück oben | hoch | offen |
| Einkauf speichern | „Einkauf speichern“ unten | screens/history/checkout/checkout_screen.dart:645 | nein (fest unter dem Inhalt) | AppButton.primary → ContentGlass deckend | 3 | als schwebendes `.prominentGlass()` wie „Einkauf abschließen“, Inhalt läuft drunter; oder Begründung in die Spec | hoch | offen |
| Einkauf speichern | „Wo warst du?“ Markt-Chips | screens/history/checkout/checkout_screen.dart:566 → widgets/store_choice_chips.dart:68, 84, 99 | nein | AppFilterChip, ChipRow | 3 – Inhalt ok | lassen | hoch | offen |
| Einkauf speichern | Schalter „Kosten teilen“ | screens/history/checkout/checkout_screen.dart:619 | nein | ToggleRow (CupertinoSwitch) | 3 | `UISwitch` als Platform View, falls Kosten tragbar; sonst lassen | mittel | offen |
| Einkauf speichern | Standort-Frage | screens/history/checkout/checkout_screen.dart:245 | ja | showAvoConfirm | 3 | `UIAlertController` | niedrig | offen |
| Einkauf speichern | Hinweis-Screens: Knopf + Text-Knopf unten | screens/history/checkout/checkout_screen.dart:738-749 | nein | FullScreenEditor.bottom mit AppButton.primary/plain | 3 | wie „Einkauf speichern“ | mittel | offen |
| nach dem Speichern | Erfolgsmoment „Einkauf gespeichert“ | screens/history/checkout/checkout_flow.dart:67 → widgets/design/success_moment.dart:199 | ja | deckende Karte im Overlay | 3 | Glas-Karte (`GlassSurface` rounded) oder bewusst deckend lassen | hoch | offen |
| nach dem Speichern | Toast „gespeichert · Widerrufen“, Fehler | screens/history/checkout/checkout_flow.dart:141, 151, 154, 237 | ja | AvoToast | 3 | Toast auf `GlassSurface` | hoch | offen |
| Artikel bearbeiten | Schließen/Zurück + „Fertig“ | screens/lists/item_editor_screen.dart:571 (full_screen_editor.dart:155, :468) | ja | GlassIconButton + GlassSurface getönt | 2 | „Fertig“ als `.prominentGlass()`; deaktiviert wie iOS statt 40 % Opacity (full_screen_editor.dart:474) | mittel | offen |
| Artikel bearbeiten | Einheit St. / g / kg / Mehr | screens/lists/widgets/item_editor_parts.dart:514 | nein | AppSegmentedControl (compact) | 3 | `UISegmentedControl` als Platform View | mittel | offen |
| Artikel bearbeiten | Einheit-Menü, Kategorie-Menü | screens/lists/item_editor_screen.dart:448, 477 | ja | showAvoMenu | 2 | `UIMenu` | mittel | offen |
| Artikel bearbeiten | Menge − / + | screens/lists/widgets/item_editor_parts.dart:454 | nein | ValueStepper | 3 | lassen oder `UIStepper` | niedrig | offen |
| Artikel bearbeiten | „Löschen“ | screens/lists/item_editor_screen.dart:670 | nein | AppButton.destructive (Text) | 3 – Inhalt ok | lassen | niedrig | offen |
| Artikel bearbeiten | Toasts gelöscht / Widerrufen / Fehler | screens/lists/item_editor_screen.dart:420, 425, 430, 437 | ja | AvoToast | 3 | Toast auf `GlassSurface` | mittel | offen |
| Listen (G3) | Mehr („Liste beitreten“) | screens/lists/all_lists_screen.dart:428 | ja | AvoMenuButton | 2 | `.glass()`-Knopf mit `UIMenu` | hoch | offen |
| Listen (G3) | Neue Liste „+“ (grün) | screens/lists/all_lists_screen.dart:441 | ja | GlassIconButton tinted | 2 | `.prominentGlass()`, mit Mehr in einen Glas-Container | hoch | offen |
| Listen (G3) | Scroll-Kante oben | screens/lists/all_lists_screen.dart:421 | ja | ScrollEdgeFade | 3 | wie Liste | hoch | offen |
| Listen (G3) | Langdruck-Menü je Liste | screens/lists/all_lists_screen.dart:206 (ausgelöst widgets/all_lists_body.dart:452, 536) | ja | showAvoMenu | 2 | `UIMenu` | mittel | offen |
| Listen (G3) | „Schnell wieder hinzufügen“ | screens/lists/widgets/all_lists_quick_add.dart:53 | nein | QuickAddTile | 3 – Inhalt ok | laut G3 ins Hinzufügen (G4) | mittel | offen |
| Listen (G3) | Suche (ab einigen Listen) | screens/lists/widgets/all_lists_body.dart:245 | nein | AvoSearchField | 3 | `UISearchTextField` oder lassen | niedrig | offen |
| Listen (G3) | „2 Angebote“ auf dem Cover | screens/lists/widgets/list_offer_count_badge.dart:54 | nein | ContentGlass auf Foto | 3 – Inhalt ok | lassen (so in CLAUDE.md vorgesehen) | niedrig | offen |
| Listen (G3) | Liste löschen / verlassen | screens/lists/all_lists_screen.dart:143, 169 | ja | showAvoConfirm | 3 | `UIAlertController` | niedrig | offen |
| Listen (G3) | Toasts | screens/lists/all_lists_screen.dart:122, 160, 184, 195, 271 | ja | AvoToast | 3 | Toast auf `GlassSurface` | mittel | offen |
| Listen (G3) | Pull-to-refresh | screens/lists/all_lists_screen.dart:408 | nein | CupertinoSliverRefreshControl | 3 | lassen | niedrig | offen |
| Neue Liste (G3) | Schließen + „Erstellen“ | screens/lists/widgets/all_lists_new_list.dart:135 | ja | FullScreenEditor | 2 | wie Artikel bearbeiten | mittel | offen |
| Listen-Info | Schließen | screens/lists/list_settings_screen.dart:420 | ja | FullScreenEditor | 2 | wie oben | niedrig | offen |
| Listen-Info | Schalter „Angebote“, „Anheften“ | screens/lists/list_settings_screen.dart:464, 496 | nein | ToggleRow (CupertinoSwitch) | 3 | `UISwitch` oder lassen | niedrig | offen |
| Listen-Info | Mitglied-Menü „Entfernen“ | screens/lists/list_settings_screen.dart:225 | ja | showAvoMenu | 2 | `UIMenu` | niedrig | offen |
| Listen-Info | Mitglied entfernen / löschen / verlassen | screens/lists/list_settings_screen.dart:186, 253, 277 | ja | showAvoConfirm | 3 | `UIAlertController` | niedrig | offen |
| Listen-Info | Toasts | screens/lists/list_settings_screen.dart:145, 208, 247 | ja | AvoToast | 3 | Toast auf `GlassSurface` | niedrig | offen |
| Kategorie bearbeiten | Schließen + Fertig | screens/lists/widgets/list_info_category_editor.dart:81 | ja | FullScreenEditor | 2 | wie oben | niedrig | offen |
| Alle Änderungen | Zurück | screens/lists/list_activities_screen.dart:47 | ja | FullScreenEditor | 2 | wie oben | niedrig | offen |
| Markt-Reihenfolge | Zurück/Schließen + Scroll-Kante | screens/lists/category_order_screen.dart:396, Kante :389 | ja | GlassToolbar + GlassIconButton, ScrollEdgeFade | 2 / 3 | wie oben | niedrig | offen |
| Markt-Reihenfolge | Kategorie löschen, Toast „zurückgesetzt“ | screens/lists/category_order_screen.dart:216, 155 | ja | showAvoConfirm, AvoToast | 3 | `UIAlertController`; Toast auf Glas | niedrig | offen |
| Markt-Reihenfolge | angehobene Zeile beim Ziehen | screens/lists/category_order_screen.dart:270 | ja (beim Ziehen) | proxyDecorator mit Schatten | 3 – Inhalt ok | lassen | niedrig | offen |
| Liste teilen | Schließen | screens/lists/widgets/share_list_screen.dart:240 (Laden :217) | ja | FullScreenEditor | 2 | wie oben | niedrig | offen |
| Liste teilen | „Einladen“ → Teilen-Blatt | screens/lists/widgets/share_list_screen.dart:292; Blatt :57 | Knopf nein, Blatt ja | AppButton.primary (ContentGlass); `Share.share` (share_plus) | 3 – Inhalt ok / 1 | Blatt bleibt nativ | niedrig | offen |
| Liste teilen | Toasts Einladungscode | screens/lists/widgets/share_list_screen.dart:167, 201, 207 | ja | AvoToast | 3 | Toast auf `GlassSurface` | niedrig | offen |
| Liste beitreten | „Beitreten“ unten | screens/lists/widgets/share_join_screen.dart:179 | nein | FullScreenEditor.bottom, AppButton.primary deckend | 3 | wie „Einkauf speichern“ | niedrig | offen |
| Import prüfen | Ziel-Liste-Menü | screens/lists/widgets/import_review_sheet.dart:178 | ja | showAvoMenu | 2 | `UIMenu` | niedrig | offen |
| Import prüfen | „N hinzufügen“ unten, Toast | screens/lists/widgets/import_review_sheet.dart:322, Toast :234 | nein / ja | FullScreenEditor.bottom deckend, AvoToast | 3 | wie „Einkauf speichern“ | niedrig | offen |
| Angebote (alle OffersPage-Screens) | Zurück/Schließen + Inline-Titel | screens/offers/widgets/offers_page.dart:199-200; genutzt von weekly_offers_screen.dart:168/181, list_offers_screen.dart:99, recipe_offers_screen.dart:90/109, favorite_markets_screen.dart:217, region_screen.dart:463, history_screen.dart:173, open_balances_screen.dart:135, trip_detail_screen.dart:115/297 | ja | GlassToolbar + GlassIconButton | 2 | `.glass()`-Knopf | mittel | offen |
| Angebote (alle OffersPage-Screens) | Scroll-Kante, Pull-to-refresh | screens/offers/widgets/offers_page.dart:191, :150 | Kante ja | ScrollEdgeFade, CupertinoSliverRefreshControl | 3 | Kante wie Liste; Refresh lassen | mittel | offen |
| Angebote der Woche | Suche | screens/offers/weekly_offers_screen.dart:199 | nein | AvoSearchField | 3 | `UISearchTextField` oder lassen | niedrig | offen |
| Angebote der Woche | „Auf Listen / Oft gekauft“ | screens/offers/weekly_offers_screen.dart:350 | nein | AppSegmentedControl | 3 | `UISegmentedControl` | niedrig | offen |
| Angebote der Woche | Markt-Filterchips | screens/offers/weekly_offers_screen.dart:372 | nein (scrollt mit) | SingleChoiceChipRow | 3 – Inhalt ok | lassen | niedrig | offen |
| Angebote der Woche | Wischen + Langdruck-Menü mit Vorschau | screens/offers/widgets/offer_swipe.dart:64 (Vorschau :99); genutzt weekly_offer_sections.dart:231, 450, 601 | Menü ja | RowActions → showAvoMenu mit Flutter-Vorschau | 2 | lassen (Vorschau ist Flutter-Inhalt) | niedrig | offen |
| Angebote der Woche | Hinweiskarte | screens/offers/widgets/weekly_offer_sections.dart:181 | nein | HintRow | 3 – Inhalt ok | lassen | niedrig | offen |
| Angebote (alle) | Toasts | screens/offers/weekly_offers_screen.dart:124, 138; widgets/weekly_offer_sections.dart:264; offer_actions.dart:90, 104, 172, 389, 520, 545, 584, 591, 705, 741; list_offers_screen.dart:458; favorite_markets_screen.dart:92; region_screen.dart:267, 316 | ja | AvoToast | 3 | Toast auf `GlassSurface` | mittel | offen |
| Angebote der Liste | Wischen + Langdruck-Menü mit Vorschau | screens/offers/list_offers_screen.dart:341, 387 | Menü ja | RowActions | 2 | lassen | niedrig | offen |
| Angebot | Zurück | screens/offers/offer_detail_screen.dart:237 | ja | GlassIconButton | 2 | `.glass()`-Knopf | mittel | offen |
| Angebot | Hauptaktion unten („Preis übernehmen“, „Auf die Liste“, „Preis entfernen“) | screens/offers/offer_detail_screen.dart:401 → widgets/offer_detail_parts.dart:459, 470, 493, 511 | ja | AppButton floating → GlassSurface | 2 | `.prominentGlass()` / `.glass()` | mittel | offen |
| Angebot | „Angebot abgelaufen“ unten | screens/offers/widgets/offer_detail_parts.dart:453 | ja | AppButton.filledNeutral ohne `floating` | 4 | deaktivierter Glas-Knopf wie „Einkauf abschließen“ | niedrig | offen |
| Angebot | „Auf welche Liste?“-Menü | screens/offers/list_target_menu.dart:116 (aus offer_detail_parts.dart:493) | ja | showAvoMenu | 2 | `UIMenu` | niedrig | offen |
| Markt wählen | Zurück + Scroll-Kante | screens/offers/store_picker_screen.dart:260, Kante :252 | ja | GlassToolbar, ScrollEdgeFade | 2 / 3 | wie oben | niedrig | offen |
| Markt wählen | Suche | screens/offers/store_picker_screen.dart:134 | nein | AvoSearchField | 3 | `UISearchTextField` oder lassen | niedrig | offen |
| Lieblingsmärkte | Suche | screens/offers/favorite_markets_screen.dart:178 | nein | AvoSearchField | 3 | `UISearchTextField` oder lassen | niedrig | offen |
| Region | „Fertig“ oben rechts | screens/offers/region_screen.dart:473 | ja | AppButton.primary floating | 2 | `.prominentGlass()` | niedrig | offen |
| Region | Änderungen verwerfen | screens/offers/region_screen.dart:333 | ja | showAvoConfirm | 3 | `UIAlertController` | niedrig | offen |
| PLZ-Hinweis | Hinweiskarte | screens/offers/widgets/postcode_hint.dart:54 | nein | HintRow | 3 – Inhalt ok | lassen | niedrig | offen |
| Onboarding Angebote | Markt-Chips + „Weiter“ | widgets/deals/offers_setup_step.dart:258, 357 | nein | AppFilterChip, AppButton.primary (ContentGlass) | 3 – Inhalt ok | lassen | niedrig | offen |
| Verlauf | Filter-Knopf | screens/history/history_screen.dart:161 | ja | GlassIconButton in OffersPage-Toolbar | 2 | `.glass()`-Knopf mit `UIMenu` | niedrig | offen |
| Verlauf | Filter-Menü | screens/history/history_screen.dart:366 | ja | showAvoMenu | 2 | `UIMenu` | niedrig | offen |
| Verlauf | Tipp-Karte | screens/history/history_screen.dart:253 | nein | HintRow | 3 – Inhalt ok | lassen | niedrig | offen |
| Verlauf | Einkaufszeile Wischen + Menü | screens/history/widgets/trip_row.dart:289 | Menü ja | RowActions | 2 | lassen | niedrig | offen |
| Verlauf | Einkauf löschen | screens/history/history_actions.dart:224 | ja | showAvoConfirm | 3 | `UIAlertController` | niedrig | offen |
| Verlauf | Modul „Kosten teilen“ aus | screens/history/history_actions.dart:332 | ja | showModuleOffAlert | 3 | `UIAlertController` | niedrig | offen |
| Verlauf | Toasts | screens/history/history_screen.dart:106; history_actions.dart:115, 138, 155, 170, 245, 306, 319 | ja | AvoToast | 3 | Toast auf `GlassSurface` | niedrig | offen |
| Einkauf (Detail) | Mehr | screens/history/trip_detail_screen.dart:306 | ja | AvoMenuButton | 2 | `.glass()`-Knopf mit `UIMenu` | niedrig | offen |
| Einkauf (Detail) | Ziel-Liste wählen | screens/history/trip_detail_screen.dart:698 (Auslöser ab :719, grauer Kreis `colors.fill`) | Auslöser nein, Menü ja | showAvoMenu | 2 | `UIMenu` | niedrig | offen |
| Einkauf (Detail) | Zeilen Wischen + Menü, Toasts | screens/history/trip_detail_screen.dart:1128, 1289; Toasts :83, 345, 373 | Menü/Toast ja | RowActions, AvoToast | 2 / 3 | Menü lassen; Toast auf Glas | niedrig | offen |
| Kosten teilen | Zurück + „Speichern“ | screens/history/split_editor_screen.dart:547 | ja | FullScreenEditor | 2 | wie Artikel bearbeiten | niedrig | offen |
| Kosten teilen | „Bezahlt von“ Pull-down | screens/history/split_editor_screen.dart:572 | Menü ja | MenuValueRow → showAvoMenu (widgets/design/picker_row.dart:988) | 2 | `UIMenu` | niedrig | offen |
| Kosten teilen | „Gleich / Eigene Beträge“ | screens/history/split_editor_screen.dart:589 | nein | AppSegmentedControl | 3 | `UISegmentedControl` | niedrig | offen |
| Kosten teilen | Personenzeile Wischen, Toasts | screens/history/split_editor_screen.dart:923; Toasts :354, 701, 713, 782 | Toast ja | RowActions, AvoToast | 2 / 3 | Toast auf Glas | niedrig | offen |
| Offene Beträge | Zeile Wischen + Menü, Toasts | screens/history/open_balances_screen.dart:529; Toasts :84, 116 | Menü/Toast ja | RowActions, AvoToast | 2 / 3 | Toast auf Glas | niedrig | offen |
| Betrag ändern | Zurück + „Speichern“, Toasts | screens/history/trip_amount_screen.dart:195 (Laden :170, :179); Toasts :67, 81, 149 | ja | FullScreenEditor, AvoToast | 2 / 3 | wie oben | niedrig | offen |

Keine schwebenden Filter-Chips gefunden: alle Chips im Bereich scrollen mit dem Inhalt. Einziges echtes System-Control
im Bereich ist das Teilen-Blatt (`share_list_screen.dart:57`).

## Auffälligkeiten

1. **Kein Glasknopf reagiert nativ auf Berührung.** `GlassSurface.interactive` ist standardmäßig `false`
   (`glass_surface.dart:55`); `true` setzt im ganzen Repo nur die Tab-Bar (`app_tab_bar.dart:50`). Das Drücken
   kommt überall aus Flutter (`PressableScale`, 0.97 und 90 %).
2. **Nachbarknöpfe verschmelzen nie.** Jede `GlassSurface` ist eine eigene Platform View, ein
   `UIGlassContainerEffect` wird nicht genutzt: Teilen/Mehr + Wagen (`list_detail_parts.dart:78`, :96), „+“ +
   „Einkauf abschließen“ (`shopping_mode_bars.dart:244`, :219), Mehr + „+“ im Listen-Tab (`all_lists_screen.dart:428`,
   :441). Liste und Einkaufsmodus haben je bis zu 4 Glas-Platform-Views (Toolbar 3 bzw. 2, der Wagen nur bei offenen Artikeln; unten 1 bzw. 2).
3. **Inhalt läuft oben nicht sichtbar unter dem Glas durch.** `ScrollEdgeFade` ist bis zur Mitte der Toolbar deckend in
   der Hintergrundfarbe (`glass_toolbar.dart:128, :141`); das betrifft jeden Screen dieses Bereichs mit Toolbar.
4. **Toasts sind deckend, nicht Glas.** `AvoToast` malt `glassFallback` (`undo_toast.dart:851`, opake Farbwerte in
   `avo_colors.dart:198`, :236). Er kommt bei jedem Abhaken in der Liste (`list_detail_screen.dart:479`) und im
   Einkaufsmodus (`shopping_mode_view.dart:233`).
5. **Vorschläge über dem Eingabefeld verdecken die Liste (G4).** `_StartBlock` (`add_suggestion_panel.dart:171`) und
   `OfferSuggestionsBar` (`offer_suggestions_bar.dart:111`, :290) sind deckende `colors.surface`-Karten; das Panel darf
   bis 40 % der Bildschirmhöhe einnehmen (:24). Das deckt sich mit dem Owner-Satz „man sieht die Liste im Hintergrund
   nicht“.
6. **Zwei Stile für denselben Hauptknopf hintereinander.** „Einkauf abschließen“ ist schwebendes Systemglas
   (`shopping_mode_bars.dart:219`), das direkt danach kommende „Einkauf speichern“ ist ein deckender `ContentGlass`-Knopf
   unter dem Inhalt (`checkout_screen.dart:645`, `FullScreenEditor.bottom` in einer `Column`,
   `full_screen_editor.dart:265`). Gleich bei Import (`import_review_sheet.dart:322`) und Beitreten
   (`share_join_screen.dart:179`).
7. **Zustandswechsel baut die Glas-View neu.** Der Key von `LiquidGlassContainer` enthält Tönung und Form
   (`liquid_glass_container.dart:65`); „Einkauf abschließen“ wechselt beim ersten Abhaken von grau auf grün, also neue
   Platform View: im Simulator auf Flackern prüfen. Deaktiviert wird per `Opacity` 40 % über der Platform View
   (`glass_icon_button.dart:70`, `full_screen_editor.dart:474`), nicht wie iOS.
8. **Mögliches Glas auf Glas beim Zettel-Import.** Die Import-Kapsel sitzt bei `ShellInsets.aboveTabBar`
   (`import_status_capsule.dart:103-106`), die Eingabeleiste auch (`add_item_accessory.dart:644`); ein Ausblenden der
   Eingabeleiste während des Imports habe ich im Code nicht gefunden. Im Simulator prüfen.
9. **Kein Alert ist nativ.** Alle Bestätigungen und das Umbenennen sind Flutter-`CupertinoAlertDialog`
   (`confirm_dialog.dart:38`, `module_off_alert.dart:34`, `list_detail_parts.dart:425`); der Fallback des Segmented
   Controls öffnet einen eigenen Flutter-Dialog (`segmented_control.dart:515`).
10. **Deckende Fläche schwebt im Angebot.** „Angebot abgelaufen“ ist `AppButton.filledNeutral` ohne `floating`
    (`offer_detail_parts.dart:453`), sitzt aber in derselben schwebenden Position wie die Glas-Knöpfe
    (`offer_detail_screen.dart:401`). Sonst ist `ContentGlass` im Bereich nur auf Fotos im Einsatz
    (`list_offer_count_badge.dart:54`), wie die Regel es will.
