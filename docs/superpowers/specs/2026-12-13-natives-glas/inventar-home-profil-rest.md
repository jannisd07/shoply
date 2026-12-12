# G2 Inventar: Home, Profil, Einstellungen, Onboarding, Anmeldung, Kalorien, Rahmen

Stand 13.12.2026, Code von `758cb79`, nur gelesen (kein Build, kein Simulator, keine Screenshots). Pfade relativ zu
`lib/presentation/`, außer `lib/app.dart` und `lib/routes/`. Bereich: `screens/{home,profile,onboarding,auth,calories,system}/**`,
`widgets/home_sections/**`, `widgets/common/confirm_dialog.dart`, `lib/app.dart`, `lib/routes/app_router.dart`
(Übergänge/Dialoge), `screens/main_scaffold.dart` (nur notiert, G1).

**Klassen:** 1 = System-Control · 2 = Systemglas mit Flutter-Inhalt (`GlassSurface` → `LiquidGlassContainer`/`UiKitView`
hinter Flutter-Inhalt) · 3 = nachgebaut, nur Flutter (Verlauf, deckende/halbtransparente Fläche, Flutter-Menü/-Dialog,
`CupertinoSwitch`, `CupertinoPicker`) · 4 = Glas falsch (Glas auf Inhalt, Glas auf Glas, deckende Fläche, wo Inhalt
durchscheinen sollte). „2 (+4)“ = Glas richtig, aber der Inhalt läuft nicht darunter. „–“ = Inhalt, kein Glas nötig.
**Prio:** hoch = häufig gesehen. Klasse 1 kommt im Bereich nicht vor.

## Inventar

| Screen | Element | Datei:Zeile | schwebt | Baustein | Klasse | Empfehlung | Prio | Screenshot |
|---|---|---|---|---|---|---|---|---|
| Baustein (überall) | Glas-Rundknopf in Toolbars (Zurück, Schließen, Plus, Mehr) | `widgets/design/glass_icon_button.dart:19, 64, 70` | ja | `GlassIconButton` → `GlassSurface(circle)`, `interactive` aus (`glass_surface.dart:55`) | 2 | `isInteractive` an (Drücken/Flex vom System) oder `UIButton.Configuration.glass()`/`.prominentGlass()`; benachbarte Knöpfe über `UIGlassContainerEffect` | hoch | offen |
| Baustein (überall) | Scroll-Kante unter der Toolbar | `widgets/design/glass_toolbar.dart:101` | ja | `ScrollEdgeFade` (Verlauf aus der Hintergrundfarbe, oben deckend) | 3 | gegen iOS-26-Scroll-Kante vergleichen; deckt Inhalt unter dem Glas ab statt ihn durchscheinen zu lassen | mittel | offen |
| Baustein (überall) | Toast „… · Widerrufen“ über der Tab-Bar | `widgets/design/undo_toast.dart:765, 851`; Host `lib/app.dart:260` | ja | `AvoToast` (`_ToastCapsule`, Farbe `glassFallback` deckend) | 3 | auf `GlassSurface` (natives Glas) setzen; der Toast ist schwebende Ebene, nicht Inhalt | hoch | offen |
| Baustein (überall) | Bestätigungs-Alert | `widgets/design/confirm_dialog.dart:20–58` | ja | `showAvoConfirm` → `showCupertinoDialog` + `CupertinoAlertDialog` | 3 | `UIAlertController` (iOS-26-Glas-Alert); Weg liegt schon im Repo: `AdaptiveAlertDialog` in `widgets/common/confirm_dialog.dart:22` | hoch | offen |
| Baustein (überall) | Menü, Pull-down, Kontextmenü | `widgets/design/avo_menu.dart:200, 334, 641–653` | ja | `showAvoMenu` (Flutter-`PopupRoute`, Fläche `GlassSurface(rounded)`) | 2 | `UIMenu` nativ (Pull-down per `showsMenuAsPrimaryAction`, Kontext per `UIContextMenuInteraction`) oder Glas mindestens interaktiv mit Morph aus dem Auslöser | hoch | offen |
| Baustein (überall) | Schalter in Einstellungszeilen | `widgets/design/settings_rows.dart:405, 442` | nein | `ToggleRow` → `CupertinoSwitch` in `IgnorePointer` (Daumen nicht ziehbar) | 3 | `UISwitch` als Platform View (Glas-Daumen beim Ziehen); Kosten bei 13 Schaltern auf einer Seite messen | hoch | offen |
| Baustein (überall) | Segmentsteuerung | `widgets/design/segmented_control.dart:53`; Rückfall `:515` | nein | `AppSegmentedControl` (Flutter); Rückfall „Pull-down“ öffnet zentrierten `showCupertinoDialog` | 3 | `UISegmentedControl`; Rückfall als echtes Pull-down-Menü statt Dialog | mittel | offen |
| Baustein (überall) | Suchfeld | `widgets/design/search_field.dart:29` | nein | `AvoSearchField` (gefülltes Flutter-Feld) | 3 | `UISearchTextField` prüfen; sonst Flutter lassen | mittel | offen |
| Baustein (überall) | Aufklappende Räder (Zahl, Uhrzeit, Größe) | `widgets/design/picker_row.dart:188, 427, 634, 697` | nein | `PickerRow` + `CupertinoPicker` | 3 | `UIDatePicker`/`UIPickerView` nur, wenn die Kosten tragbar sind; Rad hat kein Glas | niedrig | offen |
| Shell | Tab-Bar (5 Tabs), bei offener Tastatur weg | `screens/main_scaffold.dart:122–131` (→ `widgets/design/app_tab_bar.dart:48`) | ja | `AppTabBar` auf `GlassSurface` | 2 | G1 baut die native Tab-Bar; hier nur notiert | hoch | offen |
| App | Globale Toast-Ebene + Material-Messenger | `lib/app.dart:257–260` | ja | `AvoToastHost` in `ScaffoldMessenger` + Material-`Theme` | 3 | Toast siehe Baustein; Messenger/Theme nur für Material-Reste | hoch | offen |
| Router | Einstieg in die Shell: Überblendung + Skalierung 0,98 → 1 | `lib/routes/app_router.dart:283–298` | – | `CustomTransitionPage` | 3 | in Ordnung; der Router zeigt keine Dialoge | niedrig | offen |
| Router | Avo-Tab ohne Übergang | `lib/routes/app_router.dart:355` | – | `NoTransitionPage` | – | in Ordnung (Tab-Wechsel) | niedrig | offen |
| Home | Keine Toolbar, nur Scroll-Kante oben | `screens/home/home_screen.dart:185` | ja | `ScrollEdgeFade` | 3 | Tab-Wurzel ohne Knöpfe braucht keine Toolbar; Kante wie Baustein | mittel | offen |
| Home | Pull-to-Refresh | `screens/home/home_screen.dart:171` | nein | `CupertinoSliverRefreshControl` | 3 | lassen (kein Glas-Thema) | niedrig | offen |
| Home, Avo-Karte | Eingabe „Frag Avo …“ + Diktier-Knopf | `screens/home/widgets/home_avo_card.dart:215, 257` | nein (in der Karte) | eigene weiße `DecoratedBox` + `CupertinoTextField.borderless` | – | bleibt Inhalt, kein Glas | mittel | offen |
| Home, Avo-Karte | Frage-Chips | `screens/home/widgets/home_avo_card.dart:131–160, 280` | nein | `_AskChip` (weiß, Schatten) | – | bleibt Inhalt | niedrig | offen |
| Home, Kalorien-Karte | „Essen eintragen“, „Ziel setzen“, „Erneut versuchen“ | `widgets/home_sections/home_calories.dart:113, 132, 183, 232` | nein | `AppButton.primary`/`.plain` (Primär im Inhalt = `ContentGlass` deckend grün) | 3 | bleibt Inhalt | mittel | offen |
| Home, Wasser-Kachel | Plus-Kreis; lange drücken → Menü | `screens/calories/widgets/calorie_water.dart:442` (Plus), `:435` → `:116` | Plus nein, Menü ja | eigener `tintFill`-Kreis; `showAvoMenu` | – / 2 | Plus bleibt; Menü wie Baustein | mittel | offen |
| Home | Hinweise mit Schließen-X (Pro, Kalorien-Ideen, Kosten teilen) | `screens/home/widgets/home_pro_hint.dart:28`; `widgets/home_sections/home_calories.dart:434`; `widgets/home_sections/home_history.dart:373, 393, 414` | nein | `HintRow` (weiße Karte) | – | bleibt Inhalt | niedrig | offen |
| Home, Verlauf | „Bezahlt“ → Toast mit Widerrufen; „Alle anzeigen“ | `widgets/home_sections/home_history.dart:358, 361, 283` | Toast ja | `AvoToast`; `AppButton.plain` | 3 / – | Toast wie Baustein | mittel | offen |
| Profil (Tab-Wurzel) | Großer Titel im Inhalt; Toolbar mit Zurück nur, wenn gepusht | `screens/profile/profile_root_screen.dart:190, 192–202` | ja | `ScrollEdgeFade`; `GlassToolbar` + `GlassIconButton` | 2 / 3 | Knopf wie Baustein; Titel wandert nicht in die Toolbar (G5) | hoch | offen |
| Profil (Tab-Wurzel) | Suchfeld „Einstellungen durchsuchen“ | `screens/profile/profile_root_screen.dart:267` | nein (scrollt mit) | `AvoSearchField` | 3 | wie Baustein; Maßstab Einstellungen-App | hoch | offen |
| Profil (Tab-Wurzel) | „Erneut versuchen“, wenn das Profil fehlt | `screens/profile/profile_root_screen.dart:468` | nein | `AppButton.plain` | – | in Ordnung | niedrig | offen |
| Alle Einstellungsseiten (Erscheinungsbild, Sprache, Rechtliches, Hilfe, Mitteilungen, Module, Ernährung, Listen, Persönliches, Konto, Siri, Widgets, Kalorien-Einstellungen) | Zurück-Knopf über Scroll-Kante | `screens/profile/settings/widgets/settings_page.dart:157, 163, 165` | ja | `GlassToolbar` (ohne `title`) + `GlassIconButton` | 2 | Knopf wie Baustein; Inline-Titel fehlt (F11/G5) | hoch | offen |
| Mitteilungen | 13 Schalter | `screens/profile/settings/notifications_settings_screen.dart:101` (Vorlage, Aufrufe 149–257), `:307` | nein | `ToggleRow` | 3 | wie Baustein Schalter | hoch | offen |
| Mitteilungen | Uhrzeit, aufklappendes Rad | `screens/profile/settings/notifications_settings_screen.dart:121, 126` | nein | `PickerRow` + `TimeOfDayPicker` | 3 | `UIDatePicker` (.compact öffnet Glas-Popover) prüfen | mittel | offen |
| Listen (Einstellungen) | 4 Schalter | `screens/profile/settings/lists_settings_screen.dart:77, 91, 132, 142` | nein | `ToggleRow` | 3 | wie Baustein | hoch | offen |
| Listen (Einstellungen) | „Liste beim Start“ als Pull-down | `screens/profile/settings/lists_settings_screen.dart:106` | ja (Menü) | `MenuValueRow` → `showAvoMenu` | 2 | wie Baustein Menü | mittel | offen |
| Persönliches | Alter (Rad), Größe (Rad, Einheit cm/ft als Segmente), Geschlecht (Pull-down) | `screens/profile/settings/personal_settings_screen.dart:85, 95, 108, 118, 192, 215` | Menü ja, sonst nein | `PickerRow`/`NumberPicker`/`PickerWheel`; `MenuValueRow`; `AppSegmentedControl` | 3 / 2 | Segmente und Menü wie Baustein | mittel | offen |
| Module | Schalter je Modul; „aus“-Toast mit Widerrufen | `screens/profile/settings/modules_settings_screen.dart:102, 53` | Toast ja | `ToggleRow`; `AvoToast` | 3 | wie Baustein | hoch | offen |
| Ernährung | Diät-/Allergie-Chips, Schalter, Toast | `screens/profile/settings/diet_settings_screen.dart:67, 75, 81, 88, 94, 106, 40` | Toast ja | `ChipSection`/`AppFilterChip`; `ToggleRow`; `AvoToast` | – / 3 | Chips bleiben Inhalt; Schalter und Toast wie Baustein | mittel | offen |
| Angebote (Einstellungen) | 3 Schalter, „Wieder zeigen“, Toast; Rahmen von Teil B | `screens/profile/settings/offers_settings_screen.dart:103, 135, 180, 506, 237, 226` | Toast ja | `ToggleRow`; `AppButton.plain`; `AvoToast`; `OffersPage` (`screens/offers/widgets/offers_page.dart:199`, `GlassToolbar`) | 3 | wie Baustein | mittel | offen |
| Erscheinungsbild, Sprache | Auswahlzeilen mit Haken; „iOS-Einstellungen öffnen“ | `screens/profile/settings/appearance_settings_screen.dart:41, 50, 58, 70`; `language_settings_screen.dart:90` | nein | `ChoiceRow`; `AppButton.plain` | – | in Ordnung (wie iOS) | niedrig | offen |
| Hilfe | Toasts (Tipps zurückgesetzt mit Widerrufen, Mail kopiert); Anleitung im In-App-Browser | `screens/profile/settings/help_settings_screen.dart:88, 111, 138, 195` | ja | `AvoToast`; `InAppBrowserPage` (`widgets/design/in_app_browser_page.dart:240`, `GlassToolbar`) | 3 / 2 | Toast wie Baustein | niedrig | offen |
| Rechtliches | Dokument im In-App-Browser | `screens/profile/settings/legal_settings_screen.dart:160, 187` | ja (Toolbar) | `InAppBrowserPage` | 2 | Toolbar-Knöpfe wie Baustein | niedrig | offen |
| Siri | Toast „Kurzbefehle fehlt“ | `screens/system/siri_settings_screen.dart:84` | ja | `AvoToast` | 3 | wie Baustein | niedrig | offen |
| Konto | Abmelden mit ungesendeten Änderungen → Alert; Toasts | `screens/profile/account/account_screen.dart:54, 90, 102` | ja | `showAvoConfirm`; `AvoToast` | 3 | Alert nativ | hoch | offen |
| Profil bearbeiten | Vollbild-Editor mit Glas-Zurück; Foto-Menü (Mediathek, Kamera, Entfernen); Toasts | `screens/profile/account/profile_edit_screen.dart:325, 179, 345, 562, 161, 219, 227, 241` | ja | `FullScreenEditor`; `showAvoMenu` (am Avatar); `AvoToast` | 2 / 3 | Menü und Toast wie Baustein | mittel | offen |
| Konto löschen | Vollbild-Editor; Bestätigungs-Alert; „Abo verwalten“ in einer Zeile; Abbrechen; Toasts | `screens/profile/account/delete_account_screen.dart:301, 110, 358, 390, 81, 137` | Alert ja | `FullScreenEditor`; `showAvoConfirm`; `AppButton.secondary` im Inhalt (`ContentGlass` 92 % weiß, kein Foto darunter) | 3 | Alert nativ; Sekundärknopf im Inhalt gefüllt statt Pseudo-Glas | niedrig | offen |
| Konto: Passwort, E-Mail, Code | Schrittseiten mit festem Hauptknopf | `screens/profile/account/account_auth_pages.dart:93, 101, 299, 303, 518, 522, 565` | Leiste ja | `OnboardingStepPage` | 4 | wie Onboarding-Leiste unten | niedrig | offen |
| Onboarding, Anmeldung, Konto-Schritte | Obere Leiste: Glas-Zurück, Fortschritt, Glas-Kapsel „Überspringen“ | `screens/onboarding/widgets/onboarding_step_scaffold.dart:225, 246, 257, 29` | ja | `GlassIconButton`; `AppButton.secondary(floating: true)`; `StepProgress` (Flutter) | 2 (+4) | Leiste steht über einer `Column` (`:353`), der Inhalt läuft nicht darunter; sie fährt mit der `CupertinoPageRoute` mit (`onboarding_flow.dart:269`). Stehende Leiste, Inhalt darunter scrollen | hoch | offen |
| Onboarding, Anmeldung, Konto-Schritte | Fester Hauptknopf unten (Weiter, Speichern, Anmelden …) | `screens/onboarding/widgets/onboarding_step_scaffold.dart:358, 374`; Knöpfe z. B. `steps/diet_step.dart:72`, `steps/goal_step.dart:151`, `steps/modules_step.dart:61`, `steps/first_list_step.dart:117`, `steps/join_step.dart:87, 118`, `steps/account_check_step.dart:67`, `screens/auth/steps/name_step.dart:73`, `steps/code_step.dart:338`, `reset_password_screen.dart:132`, `password_login_screen.dart:205` | ja (angeheftet) | `_PinnedActionBar`: deckende `ColoredBox` + Verlauf („no glass“, `:372`); `AppButton.primary` nicht schwebend (`ContentGlass` deckend grün) | 4 | Leiste weg, Inhalt läuft durch; Knopf als prominentes Glas (`AppButton(floating: true)` bzw. `UIButton .prominentGlass()`) | hoch | offen |
| Willkommen | „Los geht's“ + „Ich habe schon ein Konto“ | `screens/onboarding/steps/welcome_step.dart:58, 64` | nein (scrollt mit) | `AppButton.primary`/`.plain` | – | in Ordnung; einheitlich mit den Schritten entscheiden | mittel | offen |
| Onboarding Ziel | Geschlecht als Pull-down aus eigener Zeile; Zeitraum-Stepper; Zahlenfelder | `screens/onboarding/steps/goal_step.dart:581, 656, 467` | Menü ja | `showAvoMenu` (nicht `MenuValueRow`); `ValueStepper`; `CupertinoTextField` | 2 / 3 | `MenuValueRow` nutzen; Menü wie Baustein | niedrig | offen |
| Onboarding Module, Ernährung, Erste Liste | Modul-Karten zum An/Aus; Chips; Namensfeld + Auswahlzeilen | `screens/onboarding/steps/modules_step.dart:102`; `steps/diet_step.dart:83, 95`; `steps/first_list_step.dart:135, 175` | nein | eigene Karte mit Haken; `AppFilterChip`; `CupertinoTextField`, `ChoiceRow` | – | bleibt Inhalt | niedrig | offen |
| Neues Passwort | „Abbrechen“ (xmark) über der Schrittseite; Abmelde-Alert; Toast | `screens/auth/reset_password_screen.dart:198, 101, 93` | ja | `GlassIconButton` (Positioned über `OnboardingStepPage`); `showAvoConfirm`; `AvoToast` | 2 / 3 | Alert nativ | niedrig | offen |
| Anmeldung | Apple-, Google-, E-Mail-Knopf | `screens/auth/steps/account_step.dart:203, 213, 222`; `screens/auth/widgets/sign_in_buttons.dart:46, 82, 113` | nein | eigene Kapseln (`_SignInButtonShell`), Apple-Logo aus `sign_in_with_apple` | 3 | Apple-Knopf gegen Apples Vorgaben für „Sign in with Apple“ prüfen; kein Glas | mittel | offen |
| Anmeldung mit Passwort | Hauptknopf + „Stattdessen Code“, „Passwort vergessen“, Auge-Knopf im Feld | `screens/auth/password_login_screen.dart:201–218, 271`; `screens/auth/widgets/auth_field.dart:216` | Leiste ja | `OnboardingStepPage`; `FieldSymbolButton` | 4 / – | wie Onboarding-Leiste | niedrig | offen |
| Kalorien-Tagebuch | Toolbar: Zurück + grünes Plus | `screens/calories/calories_diary_screen.dart:298, 303, 304, 310` | ja | `GlassToolbar`; `GlassIconButton` (Plus `tinted`) | 2 | wie Baustein; Titel wandert nicht in die Toolbar | mittel | offen |
| Kalorien-Tagebuch | Pull-to-Refresh | `screens/calories/calories_diary_screen.dart:281` | nein | `CupertinoSliverRefreshControl` | 3 | lassen | niedrig | offen |
| Kalorien-Tagebuch | Datumszeile → Pull-down (7 Tage, „Datum wählen …“) → Datum-Rad im Alert; „Heute“ | `screens/calories/calories_diary_screen.dart:338`; `widgets/calorie_date_menu.dart:35, 71–106, 182` | ja | `showAvoMenu`; `CupertinoAlertDialog` mit `CupertinoDatePicker` | 2 / 3 | Menü wie Baustein; Datum als `UIDatePicker` (.inline/.compact) statt Rad im Alert | mittel | offen |
| Kalorien-Tagebuch | Eintrag lange drücken → Menü; „Verschieben“ öffnet ein zweites Menü | `screens/calories/widgets/calorie_meal_section.dart:263, 131, 152` | ja | `showAvoMenu` ohne `preview` | 2 | Kontextmenü mit Vorschau (`RowActions`) und `AvoSubmenu` statt zweitem Menü; nativ `UIContextMenuInteraction` | mittel | offen |
| Kalorien-Tagebuch | Wasser: Chip „+250 ml“; lange drücken → Menü; „Andere Menge“ → Alert mit Feld | `screens/calories/widgets/calorie_water.dart:326, 370, 116, 154, 200` | Menü/Alert ja | `AppFilterChip`; `showAvoMenu`; `CupertinoAlertDialog` + `CupertinoTextField` | 2 / 3 | Alert mit Textfeld als `UIAlertController` (`AdaptiveAlertDialog.inputShow` im Paket) | mittel | offen |
| Kalorien eintragen, Zuletzt | Zeile lange drücken → Menü | `screens/calories/widgets/calorie_recent_row.dart:95` | ja | `showAvoMenu` | 2 | wie Baustein | niedrig | offen |
| Kalorien eintragen (S3) | Kopf: Glas-Schließen + Titel als Menü (Mahlzeit, Datum) | `screens/calories/calories_add_screen.dart:159, 166` → `widgets/calorie_meal_title.dart:33` | ja | `GlassIconButton`; `showAvoMenu` | 2 (+4) | Kopf und Segmente stehen in einer `Column` über dem Inhalt (`:216–219`), nichts läuft unter dem Glas | mittel | offen |
| Kalorien eintragen (S3) | Segmente Foto / Barcode / Suche | `screens/calories/calories_add_screen.dart:184` | nein (fest unter dem Kopf) | `AppSegmentedControl` | 3 | `UISegmentedControl` | mittel | offen |
| Kalorien eintragen (S3) | Suchfeld | `screens/calories/widgets/calorie_add_search.dart:91` | nein | `AvoSearchField` | 3 | wie Baustein | mittel | offen |
| Kalorien eintragen (S3) | Knöpfe im Inhalt (Manuell, Foto aufnehmen/wählen, Scannen, Pro) | `screens/calories/widgets/calorie_add_photo.dart:39, 50, 56`; `calorie_add_barcode.dart:69, 104`; `calorie_add_search.dart:183`; `calorie_add_parts.dart:73` | nein | `AppButton` primary/secondary/plain | 3 | Sekundär im Inhalt = Pseudo-Glas ohne Foto darunter | niedrig | offen |
| Kalorien-Flussseiten (Menge, Manuell, Rezept, Schätzung, Ziel einrichten, Foto, Barcode, Eintrag) | Kopf: Glas-Zurück/-Schließen; „Verwerfen?“-Alert | `screens/calories/widgets/calorie_flow_scaffold.dart:188, 162` (Kopf „does not lie over the content“, `:76`) | ja | `GlassIconButton`; `showAvoConfirm` | 2 (+4) / 3 | Inhalt unter den Kopf laufen lassen; Alert nativ | mittel | offen |
| Kalorien-Flussseiten | „Eintragen“/„Übernehmen“ unten | `screens/calories/calories_amount_screen.dart:311`; `calories_manual_screen.dart:235`; `calories_recipe_screen.dart:271`; `calories_estimate_screen.dart:388`; `calories_goal_setup_screen.dart:185`; `calories_photo_screen.dart:192`; Leiste `widgets/calorie_flow_scaffold.dart:255` | ja | `AppButton.primary(floating: true)` → `GlassSurface` getönt | 2 (+4) | unter den Inhalt angeheftet, nichts läuft darunter; Tönung wechselt mit „aktiv“ (siehe Auffälligkeit 6) | mittel | offen |
| Kalorien-Eintrag (S14) | „Mehr“ → Menü (Nochmal, Als eigenes merken) | `screens/calories/calories_entry_screen.dart:357, 279` | ja | `GlassIconButton` + `showAvoMenu` | 2 | `UIMenu` am Glas-Knopf | niedrig | offen |
| Kalorien-Eintrag (S14) | Mahlzeit-/Datumszeile (Menü), Uhrzeit-Rad, Menge-Stepper | `screens/calories/calories_entry_screen.dart:455, 456, 465, 435`; `widgets/calorie_meal_date_rows.dart:27, 57` | Menü ja | `NavRow` + `showAvoMenu` (Chevron rechts statt ⌃⌄); `CupertinoDatePicker` inline; `CalorieStepper` | 2 / 3 | `MenuValueRow` nutzen; Uhrzeit wie Baustein Räder | niedrig | offen |
| Kalorien-Schätzung | „Wird geschätzt“-Pille auf dem Foto | `screens/calories/widgets/calorie_estimate_parts.dart:116` | ja (auf Foto) | `ContentGlass` | 3 | so gewollt (Pseudo-Glas auf Fotos im Inhalt) | niedrig | offen |
| Kalorien-Schätzung | Schalter „Foto behalten“; Knöpfe im Inhalt | `screens/calories/calories_estimate_screen.dart:357, 532, 542, 562, 565` | nein | `ToggleRow`; `AppButton` | 3 | Schalter wie Baustein | niedrig | offen |
| Kalorien Menge, Manuell | Einheit als Filter-Chips mit nur einer Wahl | `screens/calories/calories_amount_screen.dart:611`; `calories_manual_screen.dart:334` | nein | `AppFilterChip` in `ChipRow` | 3 | Einzelwahl als Segmente oder Pull-down | niedrig | offen |
| Kalorien-Ziele | Toolbar Zurück; Schalter „Training anrechnen“; aufklappende Felder mit Stepper | `screens/calories/calories_goals_screen.dart:217, 222, 223, 353, 525, 546` | Toolbar ja | `GlassToolbar`; `ToggleRow`; `CupertinoTextField`; `CalorieStepper` | 2 / 3 | wie Bausteine | niedrig | offen |
| Kalorien-Ziel einrichten | Pull-down; Segmente Tempo | `screens/calories/widgets/goal_form.dart:318, 369` | Menü ja | `showAvoMenu`; `AppSegmentedControl` | 2 / 3 | wie Bausteine | niedrig | offen |
| Gewicht | Toolbar Zurück + grünes Plus (bis der Verlauf geladen ist 40 % Deckkraft) | `screens/calories/weight_tracking_screen.dart:322, 327, 328, 334, 338` | ja | `GlassToolbar`; `GlassIconButton` getönt; `Opacity` (`glass_icon_button.dart:70`) | 2 | „deaktiviert“ wie iOS statt 40 % (F11) | niedrig | offen |
| Gewicht | Zeitraum-Segmente; Wischen zum Löschen; Formularknöpfe; Toasts | `screens/calories/weight_tracking_screen.dart:512, 580, 488, 493, 602, 204–236` | Toast ja | `AppSegmentedControl`; `SwipeActions`; `AppButton`; `AvoToast` | 3 | wie Bausteine | niedrig | offen |
| Was kann ich essen | Toolbar Zurück; Filter-Chips; Refresh | `screens/calories/what_can_i_eat_screen.dart:200, 205, 206, 321, 163` | Toolbar ja | `GlassToolbar`; `AppFilterChip`; `CupertinoSliverRefreshControl` | 2 / – / 3 | wie Bausteine | niedrig | offen |
| Kamera (Foto, Barcode) | Glas-Zurück auf schwarzem Grund (native Kamera davor); Kapsel „Code wird gesucht“ | `screens/calories/calories_photo_screen.dart:179`; `calories_scan_screen.dart:192, 202`; `widgets/calorie_camera_chrome.dart:26` | ja | `GlassIconButton`; `CameraHintCapsule` (Schwarz 60 %, `DecoratedBox`) | 2 / 3 | Kapsel: dunkles Systemglas prüfen | niedrig | offen |
| Kamera-Vorfrage | Alert „Kamera erlauben?“ | `screens/calories/calories_photo_screen.dart:32`; `calories_scan_screen.dart:89` | ja | `showAvoConfirm(destructive: false)` | 3 | Alert nativ | niedrig | offen |
| Kalorien-Einstellungen | Schalter + Uhrzeit-Rad | `screens/calories/calories_settings_screen.dart:160, 174, 180` | nein | `ToggleRow`; `PickerRow` + `TimeOfDayPicker` | 3 | wie Bausteine | niedrig | offen |
| Kalorien (verschiedene) | Toasts: Eintrag gelöscht/geändert mit Widerrufen, Schreibfehler, Ziel, Wasser | `screens/calories/calories_entry_screen.dart:210, 268, 304`; `widgets/calorie_entry_actions.dart:56, 86, 108, 154`; `calories_goals_screen.dart:97`; `widgets/calorie_no_goal.dart:46`; `widgets/calorie_water.dart:70, 91` | ja | `AvoToast` | 3 | wie Baustein | mittel | offen |

## Auffälligkeiten

1. **Kein interaktives Glas im Bereich.** `GlassIconButton` baut `GlassSurface(shape: circle, tinted: …)` ohne
   `interactive` (`glass_icon_button.dart:64`), der Standard ist `false` (`glass_surface.dart:55`). Kein Screen im Bereich
   setzt `interactive: true` oder nutzt `GlassButtonGroup`; kein Glas-Container-Effekt.
2. **Inhalt läuft oft nicht unter dem Glas.** `CalorieFlowScaffold` (Kopf „does not lie over the content“, `:76`;
   Knopf „pinned under the content“, `:79`), der Kopf von „Eintragen“ (`calories_add_screen.dart:216–219`) und die
   Onboarding-Schritte (`onboarding_step_scaffold.dart:353`) stapeln Glas und Inhalt in einer `Column`. Das Glas liegt
   dort auf leerem Hintergrund; die NACHT-Datei verlangt, dass Inhalte sichtbar unter dem Glas durchlaufen.
3. **Onboarding-Hauptknopf auf deckender Leiste.** `_PinnedActionBar` ist laut Kommentar „no glass“ (`:372`):
   `ColoredBox` in Hintergrundfarbe plus Verlauf, darin ein nicht schwebender `AppButton.primary`. Jeder neue Nutzer sieht
   das auf jedem Schritt, auch in Anmeldung und Konto-Seiten (17 Aufrufe von `OnboardingStepPage`).
4. **Toast deckend.** `_ToastCapsule` füllt mit `glassFallback` (`undo_toast.dart:851`, z. B. `#F9F9FB` hell), obwohl der
   Toast schwebt; er ist der häufigste Hinweis (Widerrufen nach Löschen, Modul aus, Kalorien).
5. **Alerts nur in Flutter.** Alle 8 Bestätigungen im Bereich sind `CupertinoAlertDialog` (6 × `showAvoConfirm`, dazu
   Datum-Rad `calorie_date_menu.dart:71` und Wasser-Menge `calorie_water.dart:154`). Ein nativer Weg liegt ungenutzt im
   Repo: `confirmDestructive` (`widgets/common/confirm_dialog.dart:22`) ruft `AdaptiveAlertDialog`, das auf iOS 26
   `IOS26AlertDialog` zeigt (`UIAlertController`-Unterklasse in `iOS26AlertDialogView.swift:5`); die Funktion hat keine
   Aufrufer.
6. **Native Bausteine schon als Abhängigkeit.** `adaptive_platform_ui` 0.1.100 (`pubspec.lock`) enthält
   `UIButton.Configuration.glass()`/`.prominentGlass()` (`iOS26ButtonView.swift:170, 178`), `UIMenu`-Pull-down
   (`iOS26PopupMenuButtonView.swift:94, 184`), `UISwitch` (`iOS26SwitchView.swift:82`), `UISegmentedControl`
   (`iOS26SegmentedControlView.swift:73`) und `UIToolbar` (`iOS26ToolbarPlatformView.swift:45`). Vor eigenem Swift
   prüfen (Pflege, Kosten pro Platform View). Das Paket hat auch `iOS26SliderView.swift`: nie verwenden (Slider-Verbot).
7. **Tönungswechsel baut die native Ansicht neu.** `LiquidGlassContainer` hängt alle Parameter an einen `ValueKey`
   (`liquid_glass_container.dart:62–71`); ein schwebender Hauptknopf ist deaktiviert ungetönt (`app_button.dart:398`),
   also entsteht bei jedem Wechsel aktiv/inaktiv eine neue Platform View, z. B. `calories_manual_screen.dart:241`.
   Das ist der G2-Punkt 3 (Parameter per Kanal).
8. **Deaktiviert = 40 % Deckkraft über nativem Glas** (`glass_icon_button.dart:70`, `full_screen_editor.dart:474`),
   sichtbar am Gewicht-Plus (`weight_tracking_screen.dart:338`). F11-Punkt.
9. **Keine `GlassToolbar` im Bereich hat einen Titel.** Große Titel (Profil, alle Einstellungsseiten, Tagebuch, Gewicht)
   scrollen unter die Scroll-Kante weg, statt in die Toolbar zu wandern (`settings_page.dart:163`,
   `profile_root_screen.dart:196`, `calories_diary_screen.dart:303`). Menüs sind uneinheitlich: Pull-downs mal über
   `MenuValueRow` (⌃⌄), mal `NavRow` + Menü mit Chevron rechts (`calorie_meal_date_rows.dart:27, 57`) oder eigene Zeile
   (`goal_step.dart:581`); Kalorien-Kontextmenüs ohne Vorschau (`calorie_meal_section.dart:263`); der Rückfall von
   `AppSegmentedControl` öffnet einen zentrierten Dialog statt eines Pull-downs (`segmented_control.dart:515`).
10. **Material und verbotene Muster: keine Funde im Bereich.** Kein Sheet (`showModalBottomSheet`,
    `showCupertinoModalPopup`, `BottomSheet`, `DraggableScrollableSheet`), kein `Slider`, kein Material-Dialog, keine
    `SnackBar`, kein `PopupMenuButton`, kein Material-`Switch`, kein `Scaffold`/`AppBar`. Material-Reste nur als Rahmen:
    `ScaffoldMessenger` und Material-`Theme` in `lib/app.dart:257–260`, `Icons.delete` als Android-Rückfall in
    `widgets/common/confirm_dialog.dart`.
