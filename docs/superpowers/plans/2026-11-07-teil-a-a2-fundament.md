# A2 Fundament (S2) – Detailplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** D2-Designsystem als Flutter-Bausteine, D2-Tab-Bar mit 5 Tabs, Prüfgerüst – damit A und B ihre Screens darauf
umbauen können (Meilenstein S2).

**Architecture:** Tokens in `lib/core/design/` (eine Import-Datei `design.dart`), Komponenten in
`lib/presentation/widgets/design/` (eine Datei je Komponente, jede mit Widget-Test und `layoutMatrix`), Shell in
`main_scaffold.dart` + `routes/`. Glas nativ nur auf der schwebenden Ebene (Tab-Bar, Toolbar, Eingabe), im Inhalt
günstiges Pseudo-Glas ohne Platform View und ohne `BackdropFilter`.

**Tech Stack:** Flutter, Riverpod 2, GoRouter 13, `adaptive_platform_ui`, `LiquidGlassViewFactory.swift`.

**Spec:** `docs/redesign/prompt-teil-A.md` A2, `docs/redesign/design-quelle.md`, D2-Artboard `D2-Komponenten`,
Konzept 00 Kap. 10–15, 01, 20 (Prüfmatrix, Tempo).

## Global Constraints

- Keine Hex-Werte, Schriftgrößen oder Dauern in Screens; D2-Einzelmaße einer Komponente als private Konstante mit
  Kommentar „D2“.
- Text nie in fester Höhe; nur Mindesthöhen. Jede Komponente besteht `layoutMatrix` (320–440 pt, 1,0–3,1×, fett, dunkel,
  Kontrast).
- Touch-Ziele ≥ 44 pt; Semantics (Rolle, Zustand, Label); Dekor aus VoiceOver ausgeblendet.
- Federn aus `AvoMotion`, unterbrechbar; Reduce Motion → Überblendung oder keine Bewegung.
- Haptik nur über `AvoHaptics`. Keine Sheets, Drawer oder Schieberegler.
- Texte über `common_*`-Schlüssel oder Parameter; Agenten ändern keine Übersetzungsdateien.

## Review Focus

1. AX5 auf 320 pt: Zeilen mit Bild, Badge und Stepper brechen um, nichts überlappt.
2. Reduce Transparency/Increase Contrast: Glas wird deckend, Text bleibt ≥ 4,5:1.
3. Schnelles Antippen während einer Animation (Haken, Segment, Stepper): Bewegung startet vom aktuellen Wert.
4. VoiceOver: jeder Knopf hat ein Label, Zustände (ausgewählt, erledigt) werden angesagt.
5. Dunkelmodus: keine hellen Restflächen, Schatten nicht schwarz auf schwarz.

---

### Task 1: Tokens, Theme auf iOS, Paletten, Prüfgerüst, gemeinsame Texte – erledigt

- [x] `lib/core/design/` (`AvoColors`, `AvoTypography`, `AvoSpacing`/`AvoRadii`/`AvoSizes`/`ShellInsets`, `AvoMotion`,
      `AvoHaptics`, `AvoDesignScope`, `design.dart`), Tests in `test/core/design/` (Kontraste in 4 Varianten,
      Dynamic-Type-Tabellen, Federn)
- [x] `app.dart`/`app_theme.dart`: Cupertino- und Material-Theme aus Tokens, kein Remount-Schlüssel
- [x] `AppColors`/`PaperColors`/`PaperTextStyles` zeigen D2-Werte, keine Serife, kein Satoshi
- [x] `test/layout/layout_matrix.dart` + Selbsttest; `common_*`-Texte

### Task 2: Komponenten Phase 1 (parallel, Workflow)

| Paket | Dateien in `lib/presentation/widgets/design/` | Öffentliche API |
|---|---|---|
| Icons | `avo_icons.dart` | `AvoIconData`, `AvoIcons.{home, cart, sparkle, forkKnife, person, chevronBack, chevronRight, chevronDown, share, more, plus, minus, mic, check, tag, trash, clock, search, xmark, calendar, keyboard, people}`, `AvoIcon(icon, {size, color, filled, strokeWidth})` |
| Glas, Buttons, Toolbar | `glass_surface.dart`, `app_button.dart`, `glass_icon_button.dart`, `glass_toolbar.dart` | `GlassShape`, `GlassSurface`, `ContentGlass`, `AppButton.{primary, secondary, plain, destructive}`, `AppButtonSize`, `GlassIconButton`, `GlassButtonGroup`, `GlassGroupItem`, `GlassToolbar`, `ScrollEdgeFade` |
| Bedienelemente | `check_circle.dart`, `value_stepper.dart`, `rolling_number.dart`, `segmented_control.dart`, `filter_chip.dart`, `progress.dart`, `search_field.dart` | `CheckCircle`, `CheckCircleSize`, `CheckState`, `ValueStepper`, `RollingNumber`, `AppSegmentedControl<T>`, `SegmentItem<T>`, `AppFilterChip`, `ChipRow`, `ProgressLine`, `ProgressRing`, `AvoSearchField` |
| Zeilen und Zustände | `inset_section.dart`, `settings_rows.dart`, `hint_row.dart`, `status_row.dart`, `empty_state.dart`, `skeleton.dart`, `confirm_dialog.dart`, `undo_toast.dart`, `pro_badge.dart`, `avo_figure.dart`, `success_moment.dart`, `module_off_alert.dart` | `InsetSection`, `SectionCaps`, `NavRow`, `ToggleRow`, `ValueRow`, `DestructiveRow`, `HintRow`, `StatusRow`, `StatusKind`, `EmptyState`, `SkeletonSection`, `showAvoConfirm`, `AvoToast`, `AvoToastHost`, `ProBadge`, `AvoPose`, `AvoFigure`, `showSuccessMoment`, `showModuleOffAlert` |

### Task 3: Komponenten Phase 2 (parallel, nach Phase 1)

| Paket | Dateien | Öffentliche API |
|---|---|---|
| Liste, Rezept, Editor | `item_row.dart`, `list_card.dart`, `avatar.dart`, `quick_add_tile.dart`, `recipe_card.dart`, `full_screen_editor.dart` | `ItemRow`, `ItemRowState`, `ItemThumb`, `ListCard`, `ListRow`, `Avatar`, `AvatarStack`, `PresenceDot`, `QuickAddTile`, `RecipeCard`, `RecipeCardStyle`, `RecipeHeroCard`, `GlassInfoPanel`, `FullScreenEditor` |
| Eingabe und Menüs | `add_item_accessory.dart`, `avo_menu.dart` | `AddItemAccessory` (Regel L-04, A3-sicher), `AvoMenuItem`, `AvoMenuButton`, `showAvoMenu` |

### Task 4: Komponenten-Galerie (Debug-Route `/debug/components`)

- [ ] `lib/presentation/widgets/design/gallery/component_gallery.dart`: jede Komponente hell, dunkel, AX5;
      Route nur in Debug-Builds (`kDebugMode`)

### Task 5: Shell mit D2-Tab-Bar

**Files:** `lib/presentation/widgets/design/app_tab_bar.dart`, `lib/presentation/screens/main_scaffold.dart`,
`lib/app.dart`, `lib/routes/app_router.dart`, `lib/routes/areas/*_routes.dart` (A), Test `test/routes/`,
`test/presentation/widgets/design/app_tab_bar_test.dart`.

- [ ] Test: 5 Branches Home, Listen, Avo, Rezepte, Profil; `/lists` und `/lists/:listId` im Listen-Branch, `/avo` im
      Avo-Branch, `/calories` als Push im Home-Branch; alle alten Pfade lösen weiter auf; unbekannter Pfad →
      Fehlerseite; Avo-Modul aus → Tab weg, `/avo` zeigt Modul-Alert
- [ ] `AppTabBar` nach D2 (Glas-Kapsel 64, Items 56, aktiver Schein, Icons 26, Label 11/13), keine Haptik, erneutes
      Tippen → Wurzel; ab AX1 Large Content Viewer statt größerer Labels; Semantics „Tab, 1 von 5, ausgewählt“
- [ ] `MainScaffold` ohne Slide-Animation (IndexedStack/Offstage), `ShellInsets` statt Messung,
      `getNavbarClearance` als veraltete Weiterleitung für B, Tastatur blendet Leiste aus
- [ ] Listen-Übersicht als Wurzel des Listen-Tabs (bis A5 der vorhandene Listen-Teil von Home)

### Task 6: Abschluss S2

- [ ] Konzepttreue-Review (Apple-Treue, Barrierefreiheit, Tempo, Regressionen), Funde beheben
- [ ] Palette hell/dunkel/Kontrast dem Owner zeigen (Abhak-Ring-Frage)
- [ ] Designsystem-Abschnitt in `CLAUDE.md` (eigener Commit, sofort pushen)
- [ ] `status-A.md` S2, pushen, „Jannis kann pullen“

## Niedrige Review-Funde aus S2 (ungeprüft, Abarbeitung in A11)

- [ ] `lib/presentation/widgets/design/settings_rows.dart:410` (apple-d2): Der Schalter in ToggleRow nutzt activeTrackColor colors.tintFill (#1F7A3A). Das Artboard X-Profil zeichnet die Spur in #34C759 (iOS-Grün), aus in rgba(120,120,128,.16); laut design-quelle gewinnt D2 bei der Optik. → Spurfarbe als Token führen (z. B. switchOn: hell #34C759, dunkel #30D158, Kontrast erhöht passend) oder den Owner kurz entscheiden lassen, ob Akzent oder iOS…
- [ ] `lib/presentation/widgets/design/full_screen_editor.dart:131` (apple-d2): Der Zurück-Knopf heißt für VoiceOver immer nur „Zurück“ (tr('back')). D2-Artikel nutzt aria-label „Zurück zu Wocheneinkauf“, Konzept 12.2 „Zurück zu Rezepte“. Einen Parameter für das Ziel gibt es nicht. → Einen optionalen backTitle-Parameter ergänzen und als common_back_to (gibt es bereits, siehe avo_menu.dart:578) mit {title} vorlesen.
- [ ] `lib/routes/route_error_screen.dart:44` (apple-d2): Die einzige Aktion („Zur Startseite“) ist ein nackter GestureDetector ohne Feedback beim Drücken: kein Skalieren, kein Abblenden beim Herunterdrücken. Alle anderen Knöpfe nutzen PressableScale oder AppButton.plain. → Durch AppButton.plain(label: tr('common_route_error_action'), onPressed: () => context.go(RoutePaths.home)) ersetzen.
- [ ] `lib/routes/deep_links.dart:37` (apple-d2): Der Suchbegriff wird decodiert (uri.queryParameters['q']) und ungeschützt in den Pfad gesetzt: '${RoutePaths.recipes}?q=$q'. Leerzeichen, &, # oder + gehen dabei verloren oder zerlegen die Query. → Uri(path: RoutePaths.recipes, queryParameters: {'q': q}).toString() verwenden.
- [ ] `lib/presentation/widgets/design/app_tab_bar.dart:187` (a11y): Tabs sind als button: true mit Hint 'Tab 2 von 5' ausgezeichnet. Der Container trägt ein eigenes Label 'Hauptnavigation' (:47) und wird dadurch selbst ein VoiceOver-Element. Flutter 3.44 bietet dafür SemanticsRole.tab… → Auf den Items role: SemanticsRole.tab statt button setzen, auf dem Container role: SemanticsRole.tabBar ohne Label. Die Position über die Rolle oder im Label…
- [ ] `lib/presentation/widgets/design/confirm_dialog.dart:38` (a11y): showAvoConfirm und showModuleOffAlert (module_off_alert.dart:29) nutzen CupertinoAlertDialog, der immer halbtransparent mit Blur zeichnet. context.reduceTransparency wird nicht beachtet, anders als beim opaken _Choice… → Bei context.reduceTransparency einen opaken eigenen Dialog verwenden (surfaceRaised, wie _ChoiceDialog), sonst den CupertinoAlertDialog.
- [ ] `lib/presentation/widgets/design/glass_surface.dart:191` (a11y): Bei 'Kontrast erhöhen' bekommt opakes Glas nur eine 0,5-pt-Kontur (AvoSizes.hairline). Konzept §14 verlangt 1 pt. → In _border bzw. _opaqueOutline bei highContrast die Breite 1 statt hairline verwenden.
- [ ] `lib/presentation/widgets/design/recipe_card.dart:226` (a11y): RecipeCard und RecipeHeroCard (:495) sprechen meta wörtlich ('15 Min · ★ 4,5 (126)') und haben keinen semanticLabel-Override, anders als ListCard. → Einen Parameter semanticLabel ergänzen, z. B. '15 Minuten, 4,5 Sterne aus 126 Bewertungen', und meta nur als Fallback nutzen.
- [ ] `lib/presentation/widgets/design/list_card.dart:167` (a11y): progressLabel ('8/12 · ≈ 23,80 €') steht in ExcludeSemantics, der Standardsatz nennt nur common_progress ('8 von 12'). → Einen eigenen Parameter für den gesprochenen Fortschritt ergänzen oder progressLabel in sprechbarer Form in den Standardsatz übernehmen.
- [ ] `lib/presentation/widgets/design/progress.dart:252` (a11y): ProgressRing skaliert center per FittedBox(scaleDown) in die feste Ringgröße. → Ab AX1 den Wert unter oder neben den Ring stellen, statt ihn in den Ring zu skalieren.
- [ ] `lib/presentation/widgets/design/list_card.dart:533` (perf): Gleiches Muster wie T-01 in ListRow: `if (t == 0) return child!;`, sonst ColoredBox. Beim Finger-Down und am Ende der Loslass-Feder (snapToEnd) wird die ganze Zeile neu eingehängt: leading-Foto, trailing-AvatarStack u… → Immer `ColoredBox(color: fill.withValues(alpha: fill.a * t), child: child)` zurückgeben, auch bei t == 0.
- [ ] `lib/presentation/widgets/design/list_card.dart:246` (perf): Das ListCard-Cover (volle Breite × 72/120 pt) und Avatar-Fotos (avatar.dart:90; `width`/`height` begrenzen nur das Layout, nicht die Dekodierung) werden ohne cacheWidth bzw. ResizeImage in Originalgröße dekodiert. → Cover mit `ResizeImage.resizeIfNeeded((MediaQuery.sizeOf(context).width * dpr).round(), null, photo)` und Avatar mit `(size * dpr).round()` verpacken.
- [ ] `lib/presentation/widgets/design/quick_add_tile.dart:171` (perf): QuickAddStrip nutzt `SingleChildScrollView` mit `IntrinsicHeight(Row(...))`. Alle Kacheln werden sofort gebaut und zweimal gelayoutet (Intrinsic-Pass plus echtes Layout). Alle Thumbnails werden gleichzeitig angeforder… → `ListView.separated(scrollDirection: Axis.horizontal, ...)` mit einer aus der Typografie berechneten festen Höhe verwenden (10 + 52 + 7 + 2 × lineHeightOf(ca…
- [ ] `lib/presentation/widgets/design/progress.dart:118` (perf): ProgressLine (Z. 118) und ProgressRing (Z. 240) malen pro Federframe ohne RepaintBoundary. RollingNumber (rolling_number.dart:138) ruft in jedem Ticker-Frame setState auf und baut die ganze Spaltenreihe samt Text-Widg… → Die CustomPaints in progress.dart und das `visual` in RollingNumber in eine RepaintBoundary legen. In ValueStepper die IntrinsicHeight durch eine aus der Zei…
- [ ] `lib/presentation/widgets/design/segmented_control.dart:278` (perf): `_segmentWidthFor` erzeugt und layoutet bei jedem Build im LayoutBuilder für jedes Segment einen TextPainter. Gebaut wird bei jedem Tap-Down und Tap-Up (beides setState), bei jedem Segmentwechsel während des Ziehens u… → Das Ergebnis cachen, mit Schlüssel aus Labels, textScaler, boldText und maxWidth, und nur neu messen, wenn sich einer davon ändert.
- [ ] `lib/presentation/widgets/design/filter_chip.dart:217` (perf): Die `_Pressable`-Varianten geben bei p == 0 `child!` zurück und sonst `Opacity(Transform.scale(child))`: filter_chip.dart:217, check_circle.dart:532, search_field.dart:446, value_stepper.dart:432, segmented_control.da… → Immer dieselbe Struktur liefern: `Opacity(opacity: 1 - 0.1 * p, child: Transform.scale(scale: ..., child: child))`. Opacity 1.0 und Identitäts-Transform erze…
- [ ] `lib/presentation/widgets/design/glass_icon_button.dart:65` (perf): Jeder GlassIconButton (Standard `floating: true`) und jede GlassButtonGroup erzeugt eine eigene UiKitView. GlassToolbar kann Führungs- und End-Knöpfe nicht in einer nativen View bündeln. D2-Liste hat 4 `.glass`-Fläche… → GlassToolbar so erweitern, dass alle Glasformen einer Zeile über ein `LiquidGlassGroup` (gibt es schon in liquid_glass_container.dart) als eine native View g…
- [ ] `lib/presentation/widgets/design/glass_surface.dart:95` (perf): `tint`, `cornerRadius`, `isCircle` und `interactive` gehen nur als creationParams an die UiKitView. LiquidGlassViewFactory.swift hat keinen Update-Kanal, und GlassSurface hängt die View bei geänderten Werten nicht per… → Die LiquidGlassContainer-Instanz in GlassSurface mit `ValueKey(Object.hash(tint, radius, shape, interactive))` versehen oder auf der nativen Seite eine Updat…
- [ ] `lib/routes/deep_links.dart:37` (perf): Der Suchbegriff wird unkodiert in den Pfad gesetzt: `'${RoutePaths.recipes}?q=$q'`. `uri.queryParameters` liefert ihn bereits dekodiert. (Liegt außerhalb des Tempo-Blickwinkels, ist aber ein konkreter Fehler.) → `Uri(path: RoutePaths.recipes, queryParameters: {'q': q}).toString()` verwenden.
- [ ] `lib/core/design/avo_design_scope.dart:44` (regress): AvoDesignScope liest „Transparenz reduzieren“ über den MethodChannel `shoply/accessibility`, AvoHaptics nutzt `shoply/haptics`. Keiner der beiden Kanäle ist in ios/Runner/*.swift registriert (grep leer). `reduceTransp… → In LiquidGlassViewFactory.swift oder AppDelegate beide Kanäle registrieren: `isReduceTransparencyEnabled` plus `UIAccessibility.reduceTransparencyStatusDidCh…
- [ ] `lib/routes/app_router.dart:96` (regress): Der `_LazyAnalyticsObserver` hängt nur am Root-Navigator. Liste, Listen-Aktivitäten, Avo, Angebote und Verlauf lagen bisher außerhalb der Shell und laufen jetzt in Zweig-Navigatoren ohne Observer. → Jedem `StatefulShellBranch` `observers: [if (Platform.isIOS || Platform.isAndroid) _LazyAnalyticsObserver()]` mitgeben, je Zweig eine eigene Instanz, weil ei…
- [ ] `lib/routes/deep_links.dart:37` (regress): `'${RoutePaths.recipes}?q=$q'` setzt den bereits dekodierten Suchbegriff unkodiert in die URL. Ein Test mit Uri.parse ergibt: „Mac & Cheese“ wird zu q='Mac ', „C#“ zu q='C' mit Fragment. → `Uri(path: RoutePaths.recipes, queryParameters: {'q': q}).toString()` verwenden.
- [ ] `lib/presentation/screens/main_scaffold.dart:126` (regress): Die Tab-Leiste wird bei Tastatur hart aus dem Baum genommen (`if (!keyboardUp)`) und beim Schließen hart wieder eingesetzt. Gleichzeitig springt das angehobene `padding.bottom` der alten Screens zwischen clearance und 0. → Die Leiste im Baum lassen und per AnimationController mit `AvoMotion.standard` nach unten schieben und ausblenden (Reduce Motion: Überblendung). Dabei `Ignor…
