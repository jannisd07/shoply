# Design-Status

Stand: 2026-11-07. Grundlage für den Redesign. Kurz gesagt: Die App mischt drei Designsprachen, und ein Teil des
Themes wirkt auf iOS gar nicht. Daher kommt das Gefühl "zusammengestückelt, KI-generiert".

## Feste Regel: Keine Slider

Vom Owner am 2026-11-07 festgelegt, gilt ohne Ausnahme (auch in Mockups):

- **Nie Panels, die hereingleiten**: keine Bottom-Sheets, keine halbhohen Modals, keine Drawer.
- **Bearbeiten (vor allem "Artikel bearbeiten") ist immer ein eigener Vollbild-Screen** mit Zurück-Button
  (`context.push`) oder passiert direkt an Ort und Stelle.
- **Keine Schieberegler.** Stattdessen Stepper, Segmented Control, Picker oder Zahlenfeld.
- Erlaubt bleiben zentrierte Bestätigungsdialoge und Kontext-/Pull-down-Menüs.

Stand im Code (2026-11-07), beim Redesign umbauen:

| Art | Dateien |
|---|---|
| Hereingleitende Panels (Rezeptdetail, Kochmodus und `select_list_bottom_sheet` seit F5 frei; `import_review_sheet` und `attachment_sheet` sind Vollbild bzw. Menü, geprüft G7 13.12.2026) | `lists/widgets/`: `zip_code_sheet`, `checkout_store_sheet`, `list_detail_menu`, `list_price_summary_bar`, `item_offer_sheet` · `lists/category_order_screen` · `home/weekly_deals_screen` · `history/widgets/split_cost_sheet` · `profile/profile_screen` · `core/widgets/design_system.dart` · `data/services/contextual_prompt_service.dart` |
| Schieberegler | keine mehr: `calories/goal_setup_screen.dart` (B6, 09.11.2026) und `onboarding/widgets/onboarding_goal_page.dart` (A7) sind entfernt |

## Gewählte Richtung: D2 "Glas"

Der Owner hat am 2026-11-07 die Richtung **D2 · Glas** gewählt: iOS 26 Liquid Glass, hell, echte Fotos.
Mockups: Design-Leinwand "Shoply Redesign", Seite "D2 · Glas" (Home, Liste, Rezepte, Artikel bearbeiten als
Vollbild, Komponenten-Blatt mit Tokens). Die Komponenten-Seite ist die Vorlage für die Flutter-Umsetzung.

- **Tab-Leiste:** eine Glas-Kapsel mit 5 Tabs: Home · Listen · Avo · Rezepte (Besteck-Icon wie bisher) · Profil.
  Kein separater Avo-Button, kein Profil-Avatar in der Kopfzeile.
  - **iOS 26 und neuer** (seit 13.12.2026, G1): die echte System-Tab-Bar (`NativeTabBar`, ein `UITabBar`). Glas,
    Auswahl-Linse, Maße, Large Content Viewer und Bedienungshilfen kommen vom System. SF Symbols (`house`, `cart`,
    `sparkles`, `fork.knife`, `person.crop.circle`; gewählt `.fill`, wo es das gibt), Auswahl in `colors.tint`, Hell/Dunkel nach
    App-Thema. Kein Minimieren beim Scrollen, keine eigene Haptik beim Tab-Wechsel.
  - **Android und iOS < 26:** die D2-Kapsel `AppTabBar`. Aktiver Tab: gefülltes grünes Icon auf sanftem grünem
    Schein, sonst Linien-Icons.
- **Home** ("Für dich"): Avo oben, "Dein November" (Ausgaben, Gespart, Einkäufe), Ausgaben im Monatsvergleich,
  Sparziel, **Kalorien heute** (Ring + Makros, "Mahlzeit hinzufügen" als Vollbild), Für-dich-Kacheln,
  Top-Listen, letzte Einkäufe, Rezeptempfehlung.
- **Widgets:** Startbildschirm (Gespart, Liste, Wocheneinkauf, Für dich, Kalorien) und Sperrbildschirm.
- **Avo** ist immer die echte 3D-Figur aus `assets/avo/` (`avo_waving`, `avo_excited`, `avo_thinking`,
  `avo_celebrating`), nie eine gezeichnete Avocado. Pose nach Anlass: winken = Begrüßung, freuen = gute
  Nachricht/Ersparnis, nachdenken = Tipp, feiern = Ziel erreicht. Ausnahme: Avo-Tab-Icon (Funkeln).
  **Höchstens eine Avo-Figur pro Bildschirmhöhe**, nie zwei Karten mit Avo direkt untereinander.

## Artikel hinzufügen (G4, 13.12.2026)

- **Eingabefeld:** Glas-Kapsel über der Tab-Bar, seitlich bündig mit deren Kapsel (`ShellInsets.tabBarSide`); mit
  Tastatur 16 pt Rand. Das Plus hat drei Zustände: ohne Fokus voll (holt Fokus), fokussiert und leer 40 % (nur
  Haptik, VoiceOver ignoriert es), mit Text der Knopf „Hinzufügen“.
- **Vorschläge:** genau eine Reihe Glas-Chips (`SuggestionChipRow`) 8 pt über der Kapsel, nur bei Fokus. Jeder Chip
  ist eine eigene Glas-Kapsel (mind. 44 pt hoch, Plus + Name, Textstil `body`), es zeigen sich nur Chips, die ganz in
  die Zeile passen, kein Scrollen. Der Chip mit dem getippten Text ist getönt; ein Angebot hängt als kleines
  Preisschild oben an seiner Ecke (schiebt nichts). Nichts Deckendes über der Liste, keine Sheets. Transparenz
  reduzieren macht die Chips deckend, Bewegung reduzieren macht das Erscheinen zur Überblendung.
- **Nach einem Tipp** (Nacharbeit): der Chip zeigt einen Haken und nimmt keinen zweiten Tipp an; die Reihe rückt erst
  nach 0,7 s ohne Tipp oder beim nächsten Buchstaben nach und nimmt während des Rückens keine Tipps an. Das Feld nimmt
  höchstens 200 Zeichen (Zähler ab 190). In einer leeren Liste rückt der Leerzustand bei Fokus über Feld und Chips,
  damit „Zettel importieren“ treffbar bleibt.

## Hinweis-Toast (`AvoToast`)

Stand 27.11.2026 (F1), `lib/presentation/widgets/design/undo_toast.dart`:

- **Lage:** 12 pt über der Tab-Bar, oder 8 pt über einem schwebenden Element, das der Screen mit
  `AvoToastClearance(top: …, child: …)` markiert (Eingabeleiste, Bodenleiste des Einkaufsmodus); immer über der
  Tastatur. `top` ist die Oberkante als Abstand vom unteren Rand, berechnet, nie gemessen. Sie zählt nur, solange
  der Screen sichtbar ist (`TickerMode`, also nicht unter einer deckenden Route oder in einem anderen Tab).
- **Späte Aktion:** Läuft ein Hinweis mit Aktion („Widerrufen“) von selbst ab, bleibt die frühere Fläche der Aktion
  (mit 8 pt Rand) noch 0,8 s lang aktiv. Ein Tipp dort führt die Aktion noch genau einmal aus, statt die Zeile
  darunter abzuhaken; danach ist die Fläche weg. Neben der Aktion (Text, Leisten unter dem Hinweis), beim Scrollen
  und Ziehen erreicht jeder Tipp sofort den Screen. Nach Tippen auf die Aktion, Wischen oder bei Hinweisen ohne
  Aktion bleibt nichts zurück. `onDismissed` kommt vorher; die späte Aktion muss also auch Festgeschriebenes
  zurücknehmen (Löschen: `undoDelete`).

## Schwebende Flächen nehmen jeden Tipp (F1, 27.11.2026)

- **`GlassSurface`:** Das native Liquid Glass ist eine Platform View, die Berührungen durchlässt. Deshalb liegt
  unter dem Glas eine eigene Trefferform in der Form der Fläche (Kapsel, Kreis, Rechteck mit Radius). Ein Tipp auf
  eine schwebende Fläche erreicht nie den Inhalt dahinter, auch wo kein Text oder Symbol liegt.
- **`AppButton` deaktiviert:** Im Inhalt bleibt es bei 40 % Deckkraft. Schwebend (`floating`) ist er ungetöntes Glas
  mit Beschriftung und Symbol in `tertiaryLabel`, ohne halbe Deckkraft (Konzept 00 §12.20); 40 % würden den Inhalt
  durchscheinen lassen. `AppButton.heightOf` berechnet die Höhe für schwebende Elemente darüber (Hinweis-Toast).

## Die drei Stile im Code

> **Stand 09.11.2026 (A12):** In A-Dateien ist Paper bis auf die Paywall (`subscription_screen.dart`, kommt mit A9)
> weg; `paper_widgets.dart`, `liquid_glass_button.dart`, `common/empty_state.dart` und `app_text_styles.dart` sind
> gelöscht. `AppColors`/`PaperColors`/`design_system.dart` bleiben, solange B-Screens (Kalorien, Verlauf, alte
> Home-Hinweise) sie nutzen. Die Tabelle unten ist der Stand vom 07.11.

| Stil | Merkmale | Wo |
|---|---|---|
| **Paper** (Juli 2026) | warmes Papier-Beige, Serif (Georgia) über `PaperTextStyles`, Terrakotta `#C0502A`, Haarlinien | Profil, Einstellungen, Avo-Chat (teilweise), Listen-Detail (teilweise), Home-Streifen |
| **Liquid Glass** | `AdaptiveGlass`, native Glas-Views, iOS-Blau | Navbar, Rezept-Buttons, Kategorie-Reihenfolge, `liquid_glass_button.dart` |
| **Altes Material / dunkles iOS** | `design_system.dart`, `AppColors`, harte Hex-Werte `0xFF1C1C1E` | Kalorien-Modul komplett, Auth/Onboarding, Leerzustände (`empty_state.dart`) |

## Strukturelle Ursachen

- **Auf iOS wird `AppTheme` ignoriert.** `AdaptiveApp.router` baut eine `CupertinoApp`, die nur `primaryColor`
  übernimmt. Die 400 Zeilen Material-Theme greifen dort nicht. Deshalb setzen die Screens Farben und Schriften
  einzeln von Hand, und genau dabei entsteht der Wildwuchs.
- **Zwei Farbpaletten mit doppelten Werten**: `AppColors` und `PaperColors`. Screens wählen zufällig. `PaperColors`
  ist nur hell, also brechen solche Stellen im Dark Mode.
- **Die Schrift "Satoshi"** steht in `AppTextStyles` überall, ist aber nie eingebunden. iOS fällt still auf die
  Systemschrift zurück.
- CLAUDE.md beschreibt noch "dark-first, AppColors, liquid glass", die App selbst ist inzwischen eher Paper.

## Screens mit dem größten Mix

1. Rezepte-Tab und Rezept-Detail: vier Stile. Für die Scroll-Performance sind die Glas-Karten jetzt schon durch
   undurchsichtige Flächen ersetzt.
2. Listen-Detail: Paper, Glas und Standard-iOS gemischt.
3. Home: Paper-Streifen mit harten Hellwerten, im Dark Mode kaputt.
4. Kalorien: komplett alter Stil.
5. Auth, Onboarding, Passwort-Reset: eigener, nur heller Stil.

## Vorschlag für den Redesign

1. **Ein** Token-Set (Farben hell/dunkel, Typo-Skala, Abstände 4/8/12/16/24/32, Radien) in `lib/core/theme/`, das
   auch auf iOS wirkt: über `CupertinoThemeData` und ein `InheritedWidget`/`ThemeExtension`, nicht über `AppTheme`.
2. Entscheiden: Paper **oder** iOS-native mit Liquid Glass. Nicht beides.
3. Geteilte Bausteine (Karte, Listenzeile, Section-Header, Button, Leerzustand, Sheet) einmal bauen und alle
   Screens darauf umstellen. Danach `PaperColors`/`design_system.dart`/`liquid_glass_button.dart` löschen.
4. Skills dafür: `apple-design`, `design-taste-frontend`, `ui-ux-pro-max` (siehe CLAUDE.md).
