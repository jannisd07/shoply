# A5 Listen – Detailplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Listen-Tab nach D2: Listen-Übersicht und Liste mit den neuen Komponenten, dann Artikel-Vollbild,
Einkaufsmodus, Teilen/Beitreten, Listen-Info, Reihenfolge im Markt, Zettel-Import, Tempo (lokal zuerst, optimistisch,
Warteschlange), Präsenz und zuletzt die B-Slots nach S4.

**Architecture:** Reine Logik in `lib/core/utils/` und `lib/data/repositories/` (A-Pfade, ohne I/O testbar), Zustand in
den bestehenden A-Providern (`items_provider.dart`, `lists_provider.dart`, `last_list_provider.dart`) und in
`lib/presentation/screens/lists/state/`, Screens unter `lib/presentation/screens/lists/` nur aus Komponenten von
`lib/presentation/widgets/design/` und Tokens aus `lib/core/design/design.dart`. Alle B-Slots laufen über eine
A-Datei `ListSlots`, damit der Tausch auf B's Widgets eine Ein-Datei-Änderung ist. Jede Änderung wirkt sofort lokal;
das Netz holt nach (Warteschlange, Geräte-UUIDs, Realtime-Patches statt Neuladen).

**Tech Stack:** Flutter (lokal 3.44.8), Riverpod 2 (`StateNotifier`), GoRouter 13, Supabase (Postgrest, Realtime
Presence, RPC), `intl`, `uuid`, `wakelock_plus`, `share_plus`, `image_picker`, `file_picker`, `shared_preferences`.

**Spec:** `docs/redesign/konzept/11-listen.md` (Funktionen, Abläufe, Zustände, Texte), D2-Artboards `D2-Home`
(= Listen-Übersicht), `D2-Liste`, `D2-Artikel`, `X-Einkaufsmodus` im Artifact (Optik, verbindlich),
`docs/redesign/status-A.md` „Festlegungen des Owners (07.11.2026)“ (verbindlich), `docs/redesign/arbeitsteilung.md`
3.3 und 3.5 (Slots, stabile APIs), `docs/superpowers/plans/2026-11-07-teil-a-a2-fundament.md` (Komponenten).
Schon erledigt und hier nur genutzt: Parser `parseItemInput`/`parseSingleItem`, A3-Leistenfix, Prüfgerüst
`layoutMatrix`, `ItemRepository.addItems`/`undoAddItems` mit `NewItem`/`AddItemsPlan`.

> **Integrator-Hinweis (08.11.):** Die B-Slots kommen laut `docs/redesign/prompt-b-vorrang.md` Stufe 1 als Hüllen
> mit endgültiger Signatur aus `lib/presentation/widgets/slots/b_slots.dart` (u. a. `OfferSuggestionsBar(listId:,
> query:, onAdded:)`, `ItemOfferBadge(compact:)`, `ItemOfferCard`, `ListOfferCountBadge`, `ArticleImage(size:,
> radius:)`, `openCheckoutFlow` → `Future<bool>`, `storeForListProvider`). `ListSlots` (A) importiert nur diese Datei.
> Wo dieser Plan eine abweichende Signatur nennt, gilt die aus `prompt-b-vorrang.md`.

## Global Constraints

- Gesamtplan-Constraints (`2026-11-07-teil-a.md`) gelten. Zusätzlich verbindlich (Owner, 07.11.2026):
  - „Einkaufsmodus startet über einen getönten Wagen-Knopf oben rechts in der Liste (nur mit offenen Artikeln) und
    über das Mehr-Menü.“
  - „Summe „≈ 23,80 €“ nur mit Modul Angebote und mindestens einem gespeicherten Preis: Summe der gespeicherten Preise
    der offenen Artikel, nie ein Marktvergleich.“
  - „Teilen-Code künftig 6 Ziffern (alte Codes bleiben gültig)“
  - „große Karte in der Listen-Übersicht = angeheftete bzw. zuletzt genutzte Liste mit Cover aus fester Fotoauswahl
    (sonst Farbquadrat)“
  - „Diktat erst mit B's Sprachdienst“: Diktat-Knopf bis dahin nicht sichtbar (`onDictate: null`).
  - Kosten teilen startet aus und „wird beim ersten Teilen einer Liste einmal vorgeschlagen“ (Task 12). App-Name in
    Texten: „Avo“.
- Keine Bottom-Sheets, halbhohen Modals, Drawer, Schieberegler. Bearbeiten = Vollbild-Push (`FullScreenEditor`).
  Auswahl = `showAvoMenu`, Rückfrage = `showAvoConfirm`, Hinweis mit Widerruf = `AvoToast.show`.
- Avo nur als `AvoFigure` (über `EmptyState(pose:)` oder `showSuccessMoment`), höchstens eine pro Bildschirmhöhe, nie
  bei Fehler, Offline, Löschen; Leerzustand der Liste ohne Avo; im Einkaufsmodus kein Avo (Tests in Tasks 7, 11). Kein
  Profil-Avatar im Kopf (Test in Task 6).
- Haptik nur über `AvoHaptics`: Abhaken `light`, letzter Artikel und „Einkauf gespeichert“ `success`, Fehler `error`
  (einmal), Einrasten/Stepper `selection`, Wisch-Schwelle `light`. Keine Haptik beim Hinzufügen, Öffnen, Einklappen.
- Dateibesitz (`bash docs/redesign/owner.sh <pfad>`, geprüft: alle Pfade dieses Plans sind A, TEST oder NEU-BEIDE):
  neue Dateien nur in `lib/core/{utils,design}/`, `lib/data/repositories/`, `lib/presentation/screens/lists/**`,
  `lib/presentation/widgets/design/`, `assets/list_covers/`, `database/migrations/`, Tests; `pubspec.yaml` nur als
  eigener Mini-Commit (GETEILT). **Nie** neue Dateien in `lib/data/services/` oder `lib/presentation/state/`
  (gehören dort B). Neue Provider nur in `items_provider.dart`, `lists_provider.dart`, `last_list_provider.dart` oder
  `lib/presentation/screens/lists/state/`.
- `ItemRepository`, `ListRepository`, `ListsNotifier`, `ItemsNotifier`, `itemsNotifierProvider`,
  `listsNotifierProvider`, `userListsProvider`: nur erweitern (neue Methoden, neue optionale Parameter). Nichts
  umbenennen oder entfernen; Totes bekommt `@Deprecated`.
- B-Slots nur über `ListSlots` (Task 7), kein reservierter Platz. Bewusste Abweichung von Prompt A5 („bis S4 die
  heutigen B-Widgets aufrufen“): `ListPriceSummaryBar` und `OfferSuggestionsBar` öffnen Bottom-Sheets und zeigen einen
  Marktvergleich (Owner-Regeln), deshalb rendern die Slots bis zu B's P0.3-Stubs nichts. Einzige Übergangs-Ausnahme:
  `openCheckout` ruft `completeShoppingTrip` (öffnet B's `checkout_store_sheet`; entfällt mit Task 21).
- B-Dienste nur lesen/aufrufen, nie ändern (laut `owner.sh` B): `OfflineCacheService`, `UnreadService`,
  `PurchaseTrackingService`, `ProductClassifierService`, `GeminiCategorizationService`, `CategoryOrderService`,
  `ListImportService`, `WidgetService`, `NotificationService`, `isOfflineProvider`. Fehlt dort etwas → Anfrage an B.
- Anfragen an B trägt der Task ein, der sie braucht (die bekannten sammelt Task 0 Step 5), nie erst am Ende.
- Komponenten mit ihren echten Parameternamen (`NavRow(title:)`, `ToggleRow(title:, value:, onChanged:)`,
  `DestructiveRow(title:, onTap:)`, `AppButton.*(label:)`, `StatusRow(kind:, text:)`, `showAvoConfirm(context, title:,
  message:, confirmLabel:)`, `GlassIconButton(icon: AvoIcon(…), semanticLabel:)`, `CheckCircle(checked:, itemName:)`).
- Datenbank: nur neue Dateien `database/migrations/YYYYMMDDHHMMSS_a_<thema>.sql`. Anwenden nur nach Owner-Freigabe
  (Frage in `status-A.md`, solange an anderem weiterarbeiten). Ein Commit, der neue Spalten, Tabellen oder RPCs
  anspricht, geht erst nach `main`, wenn die Migration als angewendet in `status-A.md` steht.
- Texte: neue Schlüssel nur `list_*` in `lib/core/localization/translations/lists.dart` (`listsEn`, `listsDe`). DE
  wie im Plan, EN mit `design:ux-copy` + `humanizer`. Keine Emojis. Zahlen und Preise über `intl` mit Locale.
- Jeder neue Screen und jedes neue Widget: `layoutMatrix` grün (Screens mit `checkTapTargets: true`), Testdaten aus
  `KitData.long()` für lange Namen.
- Vor jedem Commit `bash docs/redesign/check-ownership.sh A` und `dart analyze` (0/0); `pubspec.lock` nicht
  committen. Nach jeder Aufgabe pushen (Zwei-Mac-Regeln), außer bei offener Migration (siehe oben).

## Review Focus

1. Doppeltippen auf den Kreis, während die Zeile ihre 0,6 s steht: genau ein Endzustand, kein Springen (Test Task 8).
2. Offline hinzufügen und vor dem Senden wieder löschen: beides verschwindet aus der Warteschlange, kein Serveraufruf,
   keine Dublette (Test Task 18).
3. Ein anderes Mitglied löscht die Liste, während Liste, Artikel oder Einkaufsmodus offen sind: Zustand „gibt es nicht
   mehr“ bzw. lokaler Stand bleibt, kein Absturz (Tests Tasks 7, 10, 11).
4. Sehr lange Listen- und Artikelnamen bei AX5 auf 320 pt in Karte, Metazeile, Zeile, Abschluss-Knopf: Umbruch statt
   Abschneiden (`KitData.long()` in den `layoutMatrix`-Tests der Tasks 6, 7, 10, 11).
5. Code-Eingabe mit Leerzeichen, Bindestrich, Kleinbuchstaben, altem alphanumerischem Code oder eingefügtem Link wird
   normalisiert (Tests Tasks 12, 13).

---

### Task 0: Testkit und Komponenten-Vertrag

**Voraussetzung:** A2 Task 3 und 5 erledigt (`item_row.dart`, `list_card.dart`, `quick_add_tile.dart`,
`full_screen_editor.dart`, `add_item_accessory.dart`, `avo_menu.dart` liegen in `lib/presentation/widgets/design/`;
`avatar.dart` liegt schon dort). A2 nennt zusätzlich `ItemRowState`, `ItemThumb`, `AvoMenuButton`: Step 2 gleicht ab.

**Files:**
- Create: `test/presentation/screens/lists/lists_test_kit.dart`
- Create: `test/presentation/widgets/design/a5_contract_test.dart`
- Modify (erst nach dem A2-Task-3-Commit): `lib/presentation/widgets/design/{item_row,list_card,full_screen_editor,
  add_item_accessory}.dart` und ihre Tests unter `test/presentation/widgets/design/`

**Interfaces:**
- Consumes (Stand im Code; heißt ein Parameter nach einer A2-Änderung anders, gilt der Code und alle Aufrufe dieses
  Plans folgen ihm):
  - `ItemRow({required String name, String? meta, required bool checked, ValueChanged<bool>? onCheckedChanged,
    VoidCallback? onTap, Widget? thumbnail, Widget? trailing, ItemRowState state = ItemRowState.normal,
    String? byName, bool shoppingMode = false, String? semanticExtra})`, `ItemRowState { normal, pending, failed,
    changedByOther }` (failed zeigt „Nicht gespeichert“ selbst; changedByOther zeigt `byName` 2 s am Kreis);
    `ItemThumb`. Erledigt-Zeile = `checked: true`; Einkaufsmodus = `shoppingMode: true` (ganze Zeile hakt ab).
  - `ListCard({required String title, String? meta, required int done, required int total, ImageProvider? cover,
    double coverHeight = 120, Widget? coverBadge, Widget? sharedChip, Widget? trailing, VoidCallback? onTap,
    String? progressLabel, String? semanticLabel})`; `ListRow({required String title, String? subtitle,
    Widget? leading, Widget? trailing, bool allDone = false, String? countLabel, VoidCallback? onTap,
    String? semanticLabel})`
  - vorhanden (`avatar.dart`): `AvatarStack({required List<String> names, double size = 24, int max = 3,
    List<Color?>? colors, Color? ringColor, String? semanticLabel})`, `Avatar({required String name, double size = 28,
    Color? color, ImageProvider? image, bool ring = false})`, `PresenceDot({double size = 9, Color? ringColor})`
  - `QuickAddTile({required String name, Widget? image, required VoidCallback onTap})`,
    `QuickAddStrip({required List<Widget> tiles})`
  - `FullScreenEditor({required String title, required Widget body, required VoidCallback onDone, String? doneLabel,
    bool dirty = false, bool closeIcon = false, VoidCallback? onCancel, bool doneEnabled = true})` (Rückfrage beim
    Verlassen mit `dirty`: „Änderungen verwerfen?“)
  - `AddItemAccessory({required TextEditingController controller, required FocusNode focusNode,
    required ValueChanged<String> onSubmit, VoidCallback? onAddTap, VoidCallback? onDictate, Widget? trailing,
    String? hint, Widget? leadingOverride, String? addTapLabel})` (`onDictate == null` → kein Mikro)
  - `AvoMenuItem({required String label, Widget? icon, VoidCallback? onSelected, bool destructive = false,
    bool checked = false, List<AvoMenuItem> children = const [], String? subtitle})` (deaktiviert =
    `onSelected: null`; Untermenü über `children`), `AvoMenuItem.divider()`, `Future<void> showAvoMenu(BuildContext
    context, {required Rect anchor, required List<AvoMenuItem> items})`, `AvoMenuButton({child, items,
    semanticLabel})`. Langdruck-Menüs berechnen `anchor` aus der `RenderBox` der Zeile.
- **Ergänzungen in Step 2** (alle optional, je eigener Widget-Test in der vorhandenen Komponenten-Testdatei,
  `layoutMatrix` der Komponente bleibt grün): `ItemRow` + `VoidCallback? onDelete` (Wischen links, ab 60 % löscht,
  `AvoHaptics.light()` an der Schwelle), `VoidCallback? onLongPress`, `Map<String, VoidCallback> actions` (weitere
  VoiceOver-Aktionen), `bool warning` (Diät-Symbol vor der Menge); `ListCard` + `VoidCallback? onLongPress`,
  `Widget? coverFallback` (Fläche in `coverHeight` statt Foto); `ListRow` + `VoidCallback? onLongPress`;
  `FullScreenEditor` + `String? discardTitle`, `onDone` optional (null = keine Fertig-Kapsel);
  `AddItemAccessory` + `Widget? status` (ersetzt Feld, Mikro und
  `trailing`; Höhe wie eine Zeile).
  - vorhanden (A2 Task 2), Signaturen wie im Code: `CheckCircle({checked, itemName, onChanged, size, state, byName})`,
    `CheckState { open, done, doneByOther, pending, failed }`, `StatusKind { offline, pending, sending, failed,
    sectionError, permission }`, `EmptyState({title, message, actionLabel, onAction, pose, icon})` (Figur ab AX1 aus),
    `AvoPose { waving, excited, thinking, celebrating }`, `DestructiveRow({title, onTap})` (Task 14 erweitert),
    `ValueStepper` (nur `int`, Task 10 ergänzt `.decimal`), `RollingNumber`, `ProgressLine`, `SkeletonSection(rows:)`,
    `InsetSection({header, headerTrailing, footer, children, plain})`, `SectionCaps`, `NavRow`, `ToggleRow`,
    `ValueRow`, `HintRow`, `AppSegmentedControl` (2–4 Segmente), `AppButton`, `GlassToolbar`, `GlassIconButton`,
    `GlassButtonGroup(items:)`, `GlassGroupItem`, `AvoToast.show`, `showAvoConfirm`, `showSuccessMoment`, `AvoIcons`
    (heute: `home, cart, sparkle, forkKnife, person, chevronBack, chevronRight, chevronDown, share, more, plus, minus,
    mic, check, tag, trash, clock, search, xmark, calendar, keyboard, people, heart, bookmark`)
- Produces (Testkit):
  - IDs `kMe='me'`, `kLena='lena'`, `kJannis='jannis'`, `kMia='mia'`, `kWeekly='l1'`, `kWg='l2'`, `kGrill='l3'`
  - `KitData.d2({DateTime? now})`: `l1` „Wocheneinkauf“ (Besitzer me, Mitglieder me+Lena, `color:'blue'`,
    `cover:'market'`, `updatedAt` now − 2 h; offen: Avocados 3 (Einheit `null`) Preis 0,99 · Bananen 1 `bunch` ·
    Cherrytomaten 500 g (alle drei `fruits_vegetables`) · Hafermilch 2 l `dairy` Preis 1,19; erledigt: Feta 200 g
    (`checkedBy: lena`), Vollkornbrot, Spülmittel, Nudeln, Olivenöl, Eier, Kaffee, Butter), `l2` „WG Küche“ (Besitzer
    Jannis, Mitglieder Jannis, Lena, Mia, me; `orange`, `house`; 7 offen, 0 erledigt; `updatedAt` now − 1 Tag),
    `l3` „Grillabend Samstag“ (Besitzer me, `green`, `cover:'grill'`, 9 von 9 erledigt, ohne Code, `updatedAt` now − 3
    Tage). `l1` und `l2` haben `shareCode:'123456'`. `KitData.long()` = gleiche Daten, `l1` heißt „Wocheneinkauf für
    die ganze Familie und Oma“, Hafermilch heißt `kLongItem` = „Laktosefreie Bio-Vollmilch 3,5 % aus der Region“.
    `KitData.empty()` = keine Listen. `KitData` hält `items` (`FakeItemRepository`) und `lists`
    (`FakeListRepository`); `itemsOf(listId)`, `openOf(listId)`, `clearItems(listId)`, `removeList(listId)`. Top-Level
    `String idOf(String itemName)` (feste IDs `item-<name>`, gleich in allen Kit-Varianten).
  - `FakeItemRepository implements ItemRepository` (in-memory je Liste; `calls` als Liste von Methodennamen;
    `Completer<void>? gate` hält Schreibzugriffe an; `Object? failNext` lässt den nächsten Schreibzugriff werfen;
    `List<List<NewItem>> batches`; `Map<String, dynamic> lastUpdate`; `ShoppingItemModel named(String name)`;
    `removeRemote(String itemId)` und `emitEcho(String itemId)` simulieren fremde Änderung bzw. eigenes Echo; Rest per
    `noSuchMethod`), `FakeListRepository implements ListRepository` (analog; `created`, `touch(listId)`,
    `removeRemote(listId)`, `InvitePreview? preview` (Standard: fremde Liste „Party Samstag“, von Tom, 6 Artikel,
    2 Mitglieder, `alreadyMember: false`), `JoinListException? joinError`)
  - Testlokale Helfer (`rowOrder`, `addViaField`, `longDrag`, `MemoryStore` …) stehen in der jeweiligen Testdatei;
    gemeinsam im Kit: `bool doneEnabled(WidgetTester t)` (`FullScreenEditor.doneEnabled`), `bool readModule(WidgetTester t,
    AppModule m)`
  - `Future<KitData> pumpLists(WidgetTester t, {String location = '/lists', KitData? data, bool offersModule = true,
    bool offline = false, List<Override> overrides = const []})`: `SharedPreferences.setMockInitialValues({})`,
    `ProviderScope` mit Overrides für `itemRepositoryProvider`, `listRepositoryProvider`, `authUserIdProvider`
    (`kMe`), `moduleStoreProvider` (Speicher im Speicher, Angebote nach `offersModule`, Kosten teilen aus), `isOfflineProvider`,
    `mlRecommendationsProvider` (leer) und den Kit-Providern späterer Tasks; `MaterialApp.router` mit
    `locale: Locale('de')`, den Delegates aus `lib/app.dart`, `AvoDesignScope`, `AvoToastHost`, GoRouter mit
    `navigatorKey: rootNavigatorKey`, `listsBranchRoutes` + `listsRoutes`; danach `pumpAndSettle`.
  - `Widget listsScope(Widget child, {KitData? data, bool offersModule = true, bool offline = false,
    List<Override> overrides = const []})` (gleiche Overrides ohne Router, für `layoutMatrix`),
    `({ProviderContainer container, KitData kit}) listsContainer({KitData? data, bool offline = false,
    List<Override> overrides = const []})` (für Provider-Tests ohne Widgets; Tests holen `notifier`/`state` daraus),
    `String currentLocation(WidgetTester t)`, `String nbsp(String s)`
    (ersetzt ` ` durch Leerzeichen).

- [ ] **Step 1: Vertragstest schreiben** – `a5_contract_test.dart` baut jede Consumes-Komponente einmal mit allen oben
  genannten Parametern in einem `testWidgets('A5-Vertrag', …)` und prüft `expect(tester.takeException(), isNull)`.
- [ ] **Step 2:** `flutter test test/presentation/widgets/design/a5_contract_test.dart` → FAIL; Ergänzungen mit je
  einem Test umsetzen (z. B. „Wischen über 60 % ruft onDelete“, „status ersetzt das Feld“) → PASS.
- [ ] **Step 3: Kit bauen**, Rauchtest im Kit: `pumpLists(t, location: '/lists')` wirft nicht;
  `listsContainer().container.read(itemsNotifierProvider(kWeekly)).value!.length == 12`.
- [ ] **Step 4:** `flutter test test/presentation/` → PASS; `dart analyze` 0/0.
- [ ] **Step 5: Anfragen an B** in `status-A.md` (nummeriert, mit Datei und Grund; blockieren nicht):
  (a) `storeForListProvider(listId)` (Kette, Name, Markenfarbe; Gang-Nummer, Reihenfolge, Präsenz-Text),
  (b) `ItemOfferCard(listId:, item:)` (Artikel-Screen), (c) `ListOfferCountBadge(listId:)` (große Karte),
  (d) `bool articleImageAvailable(item)` und `size:` an `ArticleImage`, (e) `WeeklyOffersRow()` und
  `OpenSplitsRow()` für die Übersicht, (f) `openCheckoutFlow` liefert ein Ergebnis mit `undo()` („Einkauf gespeichert ·
  Widerrufen“), (g) `beforeFirstShare(context)` (Mitteilungs-Vorab-Erklärung, Konzept 11 §9.3) und Schalter
  „Mitteilungen für diese Liste“ (Listen-Info), (h) gebündelte Mitteilungen statt Push pro Artikel/Häkchen,
  (i) `OfflineCacheService.getCachedListsSync()`/`warmLists()` (erster Frame der Übersicht), (j) alle PDF-Seiten im
  Import, (k) `categorizeLocal` (B1.5), (l) Diktat aus dem Sprachdienst, (m) `category_order_service.dart` nach
  Task 15 löschen.
- [ ] **Step 6: Commit** `test(a5): lists test kit and component contract`

---

### Task 1: Listenfarbe, Symbol, Cover, Mitglieder (Daten)

**Files:**
- Create: `lib/core/design/list_palette.dart` (Export in `lib/core/design/design.dart`)
- Create: `database/migrations/20261108090000_a_list_appearance.sql`
- Modify: `lib/data/models/shopping_list_model.dart`, `lib/data/repositories/list_repository.dart`
- Test: `test/core/design/list_palette_test.dart`, `test/data/models/shopping_list_model_test.dart`

**Interfaces:**
- Produces:
  - `enum ListColor { blue, red, orange, yellow, green, mint, indigo, purple, pink, brown, graphite }` mit
    `String get id` (= `name`), `Color resolve(BuildContext context)` (hell/dunkel/erhöhter Kontrast aus Konzept 00
    §4.3, z. B. blue `#007AFF`/`#0A84FF`/`#0040DD`/`#409CFF`), `static ListColor fromId(String? id)` (unbekannt → blue)
  - `ListColor nextUnusedListColor(Iterable<String?> usedIds)` (erste unbenutzte in Tabellenreihenfolge; alle benutzt
    → die am seltensten benutzte, bei Gleichstand Tabellenreihenfolge)
  - `enum ListSymbol { cart, basket, bag, house, building, people, forkKnife, carrot, leaf, cake, gift, partyPopper,
    pawprint, firstAid, drop, flame, sun, moon, star, heart }` mit `String get id` (gespeicherte SF-Namen `cart`,
    `basket`, `bag`, `house`, `building.2`, `person.2`, `fork.knife`, `carrot`, `leaf`, `birthday.cake`, `gift`,
    `party.popper`, `pawprint`, `cross.case`, `drop`, `flame`, `sun.max`, `moon`, `star`, `heart`),
    `static ListSymbol fromId(String? id)` (unbekannt → cart)
  - `enum ListCover { market, produce, bakery, grill, party, drugstore, drinks, picnic }` mit
    `String get assetPath => 'assets/list_covers/$name.webp'`, `static ListCover? fromId(String? id)`
  - `class ListMember { final String userId; final String? displayName; final String? avatarUrl; final bool isOwner;
    String get initial; }` (in `shopping_list_model.dart`)
  - `ShoppingListModel` + `String? color`, `String? symbol`, `String? cover`, `List<ListMember> members` (Standard
    `const []`), Getter `listColor`, `listSymbol`, `listCover`; `copyWith`/`toJson` erweitert (`members` in
    Embed-Form in `toJson`, damit `OfflineCacheService.cacheLists` (B, nutzt `toJson`) Mitglieder behält; Inserts
    bauen eigene Maps)
  - `ListRepository.getUserLists()` bettet zusätzlich
    `members:list_members(user_id, role, user:users(display_name, avatar_url))` ein
  - `ListRepository.createList(String name, {String? id, String? color, String? symbol, String? cover})`
- SQL: `shopping_lists.color text`, `shopping_lists.symbol text not null default 'cart'`, `shopping_lists.cover text`,
  `user_preferences.pinned_list_id uuid references shopping_lists(id) on delete set null`. Bestand: `image` → `blue`;
  `gradient`/`color` → nächstliegende Palettenfarbe zur ersten Farbe des Verlaufs (CASE über die IDs aus
  `lib/core/constants/list_background_gradients.dart`, per Skript erzeugt); ohne Hintergrund → Palettenfarbe nach
  Erstellreihenfolge je Besitzer (zyklisch). `background_*` bleibt unverändert.

- [ ] **Step 1: Tests**

```dart
test('11 Farben, 20 Symbole, 8 Cover', () {
  expect(ListColor.values.length, 11);
  expect(ListSymbol.values.length, 20);
  expect(ListCover.values.length, 8);
  expect(ListSymbol.fromId('building.2'), ListSymbol.building);
  expect(ListSymbol.fromId('xyz'), ListSymbol.cart);
  expect(ListColor.fromId(null), ListColor.blue);
  expect(ListCover.fromId(null), isNull);
});
test('nächste freie Farbe', () {
  expect(nextUnusedListColor(['blue', 'red']), ListColor.orange);
  expect(nextUnusedListColor([for (final c in ListColor.values) c.id, 'blue']), ListColor.red);
});
test('Mitglieder aus dem Embed', () {
  final m = ShoppingListModel.fromJson({...baseRow, 'color': 'orange', 'members': [
    {'user_id': 'jannis', 'role': 'owner', 'user': {'display_name': 'Jannis'}},
    {'user_id': 'lena', 'role': 'member', 'user': {'display_name': 'Lena'}},
  ]});
  expect(m.listColor, ListColor.orange);
  expect(m.members.map((e) => e.initial), ['J', 'L']);
  expect(m.members.first.isOwner, isTrue);
  expect(ShoppingListModel.fromJson(baseRow).listSymbol, ListSymbol.cart);
  expect(ShoppingListModel.fromJson(m.toJson()).members.map((e) => e.userId), ['jannis', 'lena']); // Cache
});
```

- [ ] **Step 2:** `flutter test test/core/design/list_palette_test.dart test/data/models/shopping_list_model_test.dart` → FAIL
- [ ] **Step 3:** Palette, Modell, Repository, SQL umsetzen.
- [ ] **Step 4:** Tests → PASS; `dart analyze` 0/0.
- [ ] **Step 5: Owner-Freigabe** für `20261108090000_a_list_appearance.sql` in `status-A.md` anfragen.
- [ ] **Step 6: Commit** `feat(a5): list colour, symbol, cover and members`

---

### Task 2: Listen-Symbole, Hilfssymbole, `ListGlyph`

**Files:**
- Modify: `lib/presentation/widgets/design/avo_icons.dart`, `lib/core/design/list_palette.dart`
- Create: `lib/presentation/widgets/design/list_glyph.dart`, `assets/list_covers/*.webp` (8 Fotos)
- Modify (GETEILT, eigener Mini-Commit, sofort pushen): `pubspec.yaml` (`- assets/list_covers/`)
- Test: `test/presentation/widgets/design/list_glyph_test.dart`, `test/presentation/widgets/design/avo_icons_test.dart`

**Cover-Fotos (Owner: „feste Fotoauswahl“):** 8 Motive nach `ListCover` (1170 × 360, WebP, < 80 KB, ohne Marken und
Personen), selbst erzeugt per Bild-Prompt wie A10; Auswahl in `status-A.md` vom Owner freigeben lassen. Bis dahin
greift der `errorBuilder` (Farbquadrat), der Task ist ohne Fotos fertig.

**Interfaces:**
- Produces: neue `AvoIcons.{basket, bag, house, building, carrot, leaf, cake, gift, partyPopper, pawprint, firstAid,
  drop, flame, sun, moon, star, checklist, exclamationCircle, pin, camera, photo, doc, copy, grip}` (24er-Raster, Strich
  1,8 wie die Tab-Icons); `AvoIconData get ListSymbol.icon` (vorhandene: `cart`, `people`, `forkKnife`, `heart`);
  `ListGlyph({required ListColor color, required ListSymbol symbol, ListCover? cover, double size = 44})`: Quadrat
  r12 (bei 64: r16) in Listenfarbe mit weißem Symbol `size/2`; mit Cover Foto r10 (`Image.asset`, `errorBuilder` →
  Farbquadrat); dekorativ (`ExcludeSemantics`); erhöhter Kontrast → dunkle Palettenvariante.

- [ ] **Step 1: Tests**

```dart
test('jedes Listensymbol hat einen Pfad im 24er-Raster', () {
  for (final s in ListSymbol.values) {
    expect(s.icon.shapes, isNotEmpty, reason: s.name);
  }
});
testWidgets('fehlendes Cover-Bild fällt auf das Farbquadrat zurück', (t) async {
  await t.pumpWidget(layoutHarness(const LayoutCase(width: 390, scale: 1), const ListGlyph(
      color: ListColor.orange, symbol: ListSymbol.house, cover: ListCover.party)));
  await t.pumpAndSettle();
  expect(find.byType(AvoIcon), findsOneWidget);
});
testWidgets('erhöhter Kontrast nimmt die dunkle Variante', (t) async {
  await t.pumpWidget(layoutHarness(const LayoutCase(width: 390, scale: 1, highContrast: true),
      const ListGlyph(color: ListColor.blue, symbol: ListSymbol.cart)));
  expect(glyphColor(t), const Color(0xFF0040DD)); // glyphColor: testlokal, liest die DecoratedBox
});
```
`layoutMatrix('ListGlyph', (_) => const ListGlyph(color: ListColor.mint, symbol: ListSymbol.leaf, size: 64))`.

- [ ] **Step 2:** Tests → FAIL
- [ ] **Step 3:** Icons (SVG-Pfade, Stil wie `AvoIcons.cart`), `ListSymbol.icon`, `ListGlyph`.
- [ ] **Step 4:** Tests → PASS; `dart analyze` 0/0.
- [ ] **Step 5: Commit** `feat(a5): list symbols and ListGlyph`

---

### Task 3: Angeheftete und zuletzt genutzte Liste

**Files:**
- Modify: `lib/presentation/state/last_list_provider.dart`, `lib/data/repositories/list_repository.dart`
- Test: `test/presentation/state/last_list_provider_test.dart`

**Interfaces:**
- Consumes: `user_preferences.pinned_list_id` (Task 1), `listsNotifierProvider`, `lastAccessedListProvider`
- Produces (auch für A4 „Weiter einkaufen“):
  - `ListRepository.getPinnedListId() → Future<String?>`, `setPinnedListId(String? listId) → Future<void>`
  - `pinnedListIdProvider` = `StateNotifierProvider<PinnedListNotifier, String?>`; `PinnedListNotifier.pin(String?
    listId)` setzt sofort, speichert lokal (`pinned_list_<userId>`) und im Konto; Konto gewinnt beim Laden
  - `featuredListIdProvider` = `Provider<String?>`: angeheftet (falls noch in den Listen) → zuletzt geöffnet (falls in
    den Listen) → Liste mit neuestem `updatedAt` → `null`

- [ ] **Step 1: Tests**

```dart
test('angeheftet gewinnt', () => expect(featured(pinned: 'l2', last: 'l1'), 'l2'));
test('gelöschte angeheftete Liste zählt nicht', () => expect(featured(pinned: 'gone', last: 'l1'), 'l1'));
test('ohne beides: zuletzt geändert', () => expect(featured(pinned: null, last: null), 'l1')); // l1 neuestes updatedAt
test('keine Listen', () => expect(featured(lists: const []), isNull));
test('pin(null) löst', () async { await pin('l2'); await pin(null); expect(read(pinnedListIdProvider), isNull); });
```

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): pinned and featured list`

---

### Task 4: Hinzufügen-Logik: Menge, lokale Kategorie, Geräte-IDs

**Files:**
- Create: `lib/core/utils/local_category.dart`
- Modify: `lib/data/repositories/item_batch.dart`, `lib/data/repositories/item_repository.dart`,
  `lib/data/services/user_category_preferences.dart` (A), `lib/presentation/state/items_provider.dart`
- Test: `test/core/utils/local_category_test.dart`, `test/presentation/state/items_add_test.dart`

**Interfaces:**
- Consumes: `parseItemInput`, `AddItemsPlan.of`, `ItemRepository.addItems/undoAddItems`,
  `ProductClassifierService.instance.classify` (B, stabile API)
- Produces:
  - `String categoryIdForProductCategory(ProductCategory c)`: fruitsVegetables→`fruits_vegetables`, meatFish→
    `meat_fish`, bakery→`bakery`, dairy→`dairy`, frozen→`frozen`, staples/canned/spices/condiments/breakfast→
    `staples`, sweets/snacks→`snacks`, beverages→`beverages`, household/cleaning/paper/drugstore/bodycare/cosmetics/
    hygiene/householdDrugstore/baby/petSupplies→`household`, Rest→`other`
  - `String localCategoryId(String name, {String? learned})`: `learned` → sonst Klassifikator bei Konfidenz ≥ 0,4 →
    sonst `other` (wird auf B's `categorizeLocal` umgestellt, sobald B1.5 da ist)
  - `UserCategoryPreferences.getPreferenceSync(String name) → String?`, `warm() → Future<void>`
  - `NewItem` + `final String? id` (Geräte-UUID); `ItemRepository.addItems` schreibt `id` mit, wenn gesetzt;
    `ItemRepository.addItem(..., String? id)`
  - `class AddOutcome { final List<ShoppingItemModel> added; final Map<String, double> merged; final String? token;
    bool get isEmpty; }` (in `item_batch.dart`; `merged` = Artikel-ID → neue Menge)
  - `ItemsNotifier.addFromInput(String raw, {String lang = 'de'}) → Future<AddOutcome>`,
    `addNewItems(List<NewItem> items) → Future<AddOutcome>` (vergibt fehlende IDs mit `Uuid().v4()`),
    `undoAdd(AddOutcome outcome) → Future<void>`. Optimistisch: Plan gegen die offenen Artikel sofort in den Zustand,
    dann `addItems`, dann Abgleich per ID. Kein KI-Aufruf im Hinzufügen-Pfad, kein `sendItemAddedNotification` pro
    Artikel.
  - Kategorie im Hintergrund (Prompt A5): `backgroundCategorizerProvider` = `Provider<Future<String?> Function(String
    name, String lang)>` (Standard: `GeminiCategorizationService.instance.categorizeItem`, B, stabile API; hält selbst
    1,1 s Abstand). Nach erfolgreichem `addItems` je neuem Artikel **ohne** gelernte Kategorie nacheinander aufrufen;
    weicht das Ergebnis ab und steht der Artikel noch auf der lokalen Vermutung (nicht vom Nutzer geändert), dann
    `updateItem(id, {category, category_id})` und Zustand patchen: die Zeile wandert ohne Meldung. Fehler still.

- [ ] **Step 1: Tests**

```dart
test('lokale Kategorie', () {
  expect(localCategoryId('Milch'), 'dairy');
  expect(localCategoryId('Bananen'), 'fruits_vegetables');
  expect(localCategoryId('xyzzy'), 'other');
  expect(localCategoryId('Milch', learned: 'staples'), 'staples');
});
test('"2 Milch" steht sofort mit Menge 2 und Kategorie da', () async {
  kit.items.gate = Completer();
  final f = notifier.addFromInput('2 Milch');
  final milk = state.firstWhere((i) => i.name == 'Milch');
  expect(milk.quantity, 2);
  expect(milk.categoryId, 'dairy');
  expect(milk.id, matches(RegExp(r'^[0-9a-f-]{36}$')));
  kit.items.gate!.complete(); await f;
  expect(kit.items.batches.single.single.id, milk.id);
  expect(kit.items.calls, isNot(contains('getListItems')));
});
test('gleicher Name, gleiche Einheit wird zusammengeführt', () async {
  final o = await notifier.addFromInput('Avocados'); // vorhanden: 3 St.
  expect(o.merged.values.single, 4);
});
test('Mehrfach-Eingabe', () async => expect((await notifier.addFromInput('Milch, Eier, Butter')).added.length, 3));
test('nur Menge: nichts', () async { expect((await notifier.addFromInput('2')).isEmpty, isTrue); expect(kit.items.batches, isEmpty); });
test('Fehler rollt zurück', () async {
  kit.items.failNext = StateError('denied');
  await expectLater(notifier.addFromInput('Senf'), throwsStateError);
  expect(state.any((i) => i.name == 'Senf'), isFalse);
});
test('undoAdd nimmt Neues weg und stellt Mengen her', () async {
  final o = await notifier.addFromInput('Avocados, Senf');
  await notifier.undoAdd(o);
  expect(state.firstWhere((i) => i.name == 'Avocados').quantity, 3);
  expect(state.any((i) => i.name == 'Senf'), isFalse);
});
test('KI im Hintergrund korrigiert nur die lokale Vermutung', () async {
  // setUp: listsContainer(overrides: [backgroundCategorizerProvider.overrideWithValue((n, _) async => 'staples')])
  await notifier.addFromInput('Senf'); await pumpEventQueue();
  expect(state.firstWhere((i) => i.name == 'Senf').categoryId, 'staples');
  expect(kit.items.lastUpdate, {'category': 'staples', 'category_id': 'staples'});
});
```

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): add from input with local category and device ids`

---

### Task 5: Neue Liste (Vollbild)

**Files:**
- Create: `lib/presentation/screens/lists/new_list_screen.dart`,
  `lib/presentation/screens/lists/widgets/list_appearance_picker.dart`
- Modify: `lib/routes/route_paths.dart`, `lib/routes/areas/lists_routes.dart`,
  `lib/presentation/state/lists_provider.dart`, `lists.dart` (Texte)
- Test: `test/presentation/screens/lists/new_list_screen_test.dart`, `test/routes/app_routes_test.dart`

**Interfaces:**
- Produces: `RoutePaths.listNew = '/lists/new'` (Route `list-new`, im Listen-Branch **vor** `:listId`);
  `ListsNotifier.createList(String name, {String? id, String? color, String? symbol, String? cover}) →
  Future<ShoppingListModel>` (erweitert; vergibt `id` per `Uuid().v4()`, wenn keine kommt);
  `ListAppearancePicker({required ListColor color, required ListSymbol symbol, ListCover? cover,
  required ValueChanged<ListColor> onColor, required ValueChanged<ListSymbol> onSymbol,
  required ValueChanged<ListCover?> onCover})` (Abschnitte „Farbe“: 11 Kreise 30 sichtbar/44 Ziel, `Wrap`, gewählt mit
  Ring 2 + Abstand 2; „Symbol“: 20 in 44-Raster, gewähltes auf `fill`-Kreis, ab AX3 hinter `NavRow` „Symbol“ mit
  `showAvoMenu`; „Titelbild“: 8 Cover + „Keins“)
- Aufbau: `FullScreenEditor(title: 'Neue Liste', onDone: _create, doneEnabled: name.trim().isNotEmpty,
  dirty: name.trim().isNotEmpty, discardTitle: 'Liste verwerfen?', body: Column(…))`; `ListGlyph` 64 live;
  Namensfeld zentriert (`AvoTextStyle.title2` fett, Autofokus, Platzhalter „Name der Liste“, Return = Fertig); Farbe
  vorausgewählt mit `nextUnusedListColor`, Symbol `cart`, Cover keins. Fertig → `createList` →
  `context.go(RoutePaths.list(id, name: name) + '&focus=add')`. Keine Haptik. Doppelte Namen erlaubt. Markt: erst
  nach dem Anlegen (`StoreChip` braucht eine bestehende Liste) in Metazeile bzw. Listen-Info; die Ketten-Erkennung
  aus dem Namen macht B.
- Texte (DE): `list_new` „Neue Liste“, `list_name_placeholder` „Name der Liste“, `list_discard_title` „Liste
  verwerfen?“, `list_color` „Farbe“, `list_symbol` „Symbol“, `list_cover` „Titelbild“, `list_cover_none` „Keins“

- [ ] **Step 1: Tests**

```dart
testWidgets('Fertig erst mit Namen', (t) async {
  await pumpLists(t, location: '/lists/new');
  expect(doneEnabled(t), isFalse);
  await t.enterText(find.byType(TextField).first, '   '); await t.pump();
  expect(doneEnabled(t), isFalse);
});
testWidgets('legt mit nächster freier Farbe an und öffnet die Liste', (t) async {
  final kit = await pumpLists(t, location: '/lists/new');
  await t.enterText(find.byType(TextField).first, 'Lidl');
  await t.tap(find.text('Fertig')); await t.pumpAndSettle();
  final created = kit.lists.created.single;
  expect(created.name, 'Lidl');
  expect(created.color, 'red'); // Kit nutzt blue, orange, green
  expect(created.symbol, 'cart');
  expect(currentLocation(t), startsWith('/lists/${created.id}'));
});
testWidgets('Zurück mit Namen fragt nach', (t) async {
  await pumpLists(t, location: '/lists/new');
  await t.enterText(find.byType(TextField).first, 'Party');
  await t.tap(find.bySemanticsLabel('Zurück')); await t.pumpAndSettle();
  expect(find.text('Liste verwerfen?'), findsOneWidget);
});
```
`app_routes_test.dart`: `expect(routeNamed('list-new').path, 'new')`. `layoutMatrix('NewListScreen', (_) =>
listsScope(const NewListScreen()), checkTapTargets: true)`, `layoutMatrix('ListAppearancePicker', (_) =>
ListAppearancePicker(color: ListColor.blue, symbol: ListSymbol.cart, onColor: (_) {}, onSymbol: (_) {},
onCover: (_) {}), checkTapTargets: true)`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): new list full screen with colour, symbol and cover`

---

### Task 6: Listen-Übersicht (D2-Home)

**Files:**
- Modify: `lib/presentation/screens/lists/all_lists_screen.dart` (Version 0 ersetzen)
- Create: `lib/presentation/screens/lists/widgets/recently_bought_strip.dart`,
  `lib/presentation/screens/lists/widgets/price_sum.dart`, `lib/presentation/screens/lists/state/recently_bought.dart`,
  `lib/core/utils/list_summary.dart`,
  `lib/core/utils/relative_time.dart`
- Modify: `lib/core/localization/localization_helper.dart`, `lib/core/localization/translations/lists.dart`
- Test: `test/core/utils/list_summary_test.dart`, `test/core/utils/relative_time_test.dart`,
  `test/presentation/screens/lists/all_lists_screen_test.dart`

**Interfaces:**
- Consumes: Tasks 1–4, `ListCard`, `ListRow`, `ListGlyph`, `AvatarStack`, `QuickAddTile`, `showAvoMenu`,
  `showAvoConfirm`, `isOfflineProvider` (B, lesen), `PurchaseTrackingService().getAllStats()` (B, stabile API)
- Produces:
  - `class ItemCounts { final int open, done, total; }`, `ItemCounts countItems(Iterable<ShoppingItemModel> items)`
  - `class OpenTotal { final double amount; final int pricedCount, openCount; }`,
    `OpenTotal? estimateOpenTotal(Iterable<ShoppingItemModel> items)`: offene Artikel mit `price`; Beitrag
    `price × quantity` ohne Einheit oder bei `pcs`, sonst `price` einmal; `null`, wenn kein offener Artikel einen
    Preis hat (Owner: nur gespeicherte Preise, nie Marktvergleich)
  - `String formatEuro(double amount, String lang)` (`NumberFormat.currency(locale:, name:'EUR', symbol:'€')`)
  - `String relativeAge(DateTime time, {required DateTime now, required String lang})`: < 1 min „gerade eben“,
    < 60 min „vor {n} Min.“, < 24 h „vor {n} Std.“, gestern „gestern“, sonst „12. Okt.“
  - `extension … on BuildContext { String trCount(String base, int n, {Map<String, String>? params}) }` (wählt
    `<base>_one` bzw. `<base>_other`, setzt `{n}`)
  - `recentlyBoughtProvider` (`FutureProvider.autoDispose<List<ItemPurchaseStats>>`): neueste `lastPurchase` zuerst,
    höchstens 8, ohne Namen, die auf der Haupt-Liste offen sind; im Kit überschrieben
  - `String? priceSumText(WidgetRef ref, String listId, String lang)` (`price_sum.dart`): „≈ 4,16 €“ nur wenn
    `moduleEnabledProvider(AppModule.offers)` und `estimateOpenTotal != null`; VoiceOver `list_price_sum_a11y`
- Aufbau (D2-Home): `GlassToolbar(trailing: [AvoMenuButton(semanticLabel: 'Mehr', items: [„Liste beitreten“]),
  GlassIconButton(icon: AvoIcon(AvoIcons.plus), tinted: true, semanticLabel: 'Neue Liste') → RoutePaths.listNew])`,
  kein Profil-Avatar; Titel „Listen“ (`common_tab_lists`) + Zeile `list_overview_count`; ab 7 Listen `AvoSearchField`
  (filtert Namen); Abschnitt „Zuletzt gekauft“ (`AvoTextStyle.title3`, Link „Alle“ → `RoutePaths.history`,
  `QuickAddStrip` aus `QuickAddTile`, keine feste Höhe; Tippen → `addNewItems([NewItem(name:,
  quantity: preferredQuantity ?? 1, category: preferredCategory)])` auf die Haupt-Liste + Toast mit Widerruf; ohne
  Haupt-Liste oder ohne Daten ausgeblendet); Haupt-Liste (`featuredListIdProvider`) als `ListCard(title:, meta: „4
  offen · mit Lena · vor 2 Std.“, done:, total:, cover: AssetImage(listCover.assetPath)` bzw. ohne Cover
  `coverFallback:` Fläche in Listenfarbe mit Symbol (Owner: „sonst Farbquadrat“), `trailing: Avatar` 28 (erstes
  anderes Mitglied), `progressLabel:` „8/12“ plus „ · ≈ 4,16 €“ nach `priceSumText`,
  `coverBadge: ListSlots.listOfferCountBadge` ab Task 7, `onLongPress:` Menü); `InsetSection` „Meine Listen“ und
  „Geteilt mit mir“ (Besitzer ≠ ich, Unterzeile „7 offen · von Jannis“) aus `ListRow(leading: ListGlyph` 44,
  `allDone:` → Unterzeile „Alles erledigt“, `countLabel:` „9/9“, `trailing: AvatarStack(names:` ohne mich`)`);
  Abschnitt „Verlauf“: `NavRow(title: 'Einkäufe')` → `RoutePaths.history`, darunter `ListSlots.overviewSlots()`
  („Angebote der Woche“ nur Modul Angebote, „Offene Beträge“ nur Modul Kosten teilen; bis B: nichts).
  Reihenfolge nur beim Öffnen und bei neuen/entfernten Listen berechnet (neueste `updatedAt` zuerst), nie live.
  Langdruck → `showAvoMenu`: „Anheften“/„Nicht mehr anheften“, „Löschen“ (Besitzer) bzw. „Verlassen“ (Mitglied) mit
  `showAvoConfirm`; Tasks 12 und 14 ergänzen „Teilen“, „Listen-Info“ und „Umbenennen“.
- Zustände: lädt ohne Stand → `SkeletonSection(rows: 3)` (erster Frame aus Cache, sobald B
  `getCachedListsSync` liefert, Anfrage (i)); keine Listen → `EmptyState(icon: AvoIcon(AvoIcons.checklist),
  title: 'Noch keine Listen.', actionLabel: 'Neue Liste')` + `AppButton.plain(label: 'Liste beitreten')`; nur
  geteilte → „Meine Listen“ entfällt; offline → `StatusRow(kind: StatusKind.offline, text: 'Offline. Deine Änderungen
  werden gespeichert, sobald du wieder online bist.')` unter dem Titel, „Liste beitreten“ deaktiviert; Fehler mit
  Stand → `StatusRow(kind: StatusKind.sectionError, text: 'Die Listen konnten nicht aktualisiert werden.',
  actionLabel: 'Erneut versuchen')`.
- Texte (DE): `list_overview_count_one/_other` „{n} Liste · {open} offen“ / „{n} Listen · {open} offen“,
  `list_recent_title` „Zuletzt gekauft“, `list_recent_all` „Alle“, `list_recent_add` „{name} wieder hinzufügen“
  (VoiceOver), `list_added_toast` „{name} hinzugefügt“, `list_section_mine` „Meine Listen“, `list_section_shared`
  „Geteilt mit mir“, `list_open_count` „{n} offen“, `list_all_done` „Alles erledigt“, `list_with` „mit {names}“,
  `list_from` „von {name}“, `list_empty_lists` „Noch keine Listen.“, `list_join` „Liste beitreten“
  (`list_new` aus Task 5), `list_pin` „Anheften“, `list_unpin` „Nicht mehr anheften“, `list_delete` „Liste löschen“,
  `list_leave` „Liste verlassen“, `list_delete_confirm_title` „„{name}“ löschen?“, `list_delete_confirm_body` „Die
  Liste und {n} Artikel werden für alle Mitglieder gelöscht. Das lässt sich nicht rückgängig machen.“,
  `list_leave_confirm_title` „„{name}“ verlassen?“, `list_leave_confirm_body` „Du kannst nur mit einer neuen
  Einladung zurück.“, `list_shared_with` „Geteilt mit {names}.“, `list_section_history` „Verlauf“, `list_trips`
  „Einkäufe“, `list_overview_error` „Die Listen konnten nicht aktualisiert werden.“, `list_sync_offline` (Text oben;
  Task 18 nutzt ihn mit), `list_price_sum_a11y` „Geschätzt aus gespeicherten Preisen für {k} von {n} Artikeln:
  {sum}“

- [ ] **Step 1: Tests**

```dart
test('Summe gespeicherter Preise', () {
  final t = estimateOpenTotal(KitData.d2().itemsOf(kWeekly))!;
  expect(t.amount, closeTo(4.16, 1e-9)); // 3 × 0,99 + 1,19
  expect(t.pricedCount, 2);
  expect(estimateOpenTotal(KitData.d2().itemsOf(kGrill)), isNull);
});
test('relative Zeit', () {
  final now = DateTime(2026, 11, 7, 12);
  expect(relativeAge(now.subtract(const Duration(hours: 2)), now: now, lang: 'de'), 'vor 2 Std.');
  expect(relativeAge(DateTime(2026, 10, 12), now: now, lang: 'de'), '12. Okt.');
});
testWidgets('D2-Übersicht', (t) async {
  await pumpLists(t);
  expect(find.text('3 Listen · 11 offen'), findsOneWidget);
  expect(find.widgetWithText(ListCard, 'Wocheneinkauf'), findsOneWidget);
  expect(find.textContaining('4 offen · mit Lena'), findsOneWidget);
  expect(find.byWidgetPredicate((w) => w is Text && nbsp(w.data ?? '') == '8/12 · ≈ 4,16 €'), findsOneWidget);
  expect(find.widgetWithText(ListRow, 'WG Küche'), findsOneWidget);
  expect(find.text('7 offen · von Jannis'), findsOneWidget);
  expect(find.text('Alles erledigt'), findsOneWidget);
  expect(find.text('9/9'), findsOneWidget);
  expect(find.descendant(of: find.byType(GlassToolbar), matching: find.byType(Avatar)), findsNothing);
  expect(find.byType(AvoFigure), findsNothing);
});
testWidgets('ohne Modul Angebote keine Summe', (t) async {
  await pumpLists(t, offersModule: false);
  expect(find.textContaining('≈'), findsNothing);
});
testWidgets('leer', (t) async {
  await pumpLists(t, data: KitData.empty());
  expect(find.text('Noch keine Listen.'), findsOneWidget);
  await t.tap(find.text('Neue Liste').last); await t.pumpAndSettle();
  expect(currentLocation(t), '/lists/new');
});
testWidgets('Reihenfolge springt nicht live', (t) async {
  final kit = await pumpLists(t);
  final before = rowOrder(t);
  kit.lists.touch(kWg); await t.pumpAndSettle(); // updatedAt neu
  expect(rowOrder(t), before);
});
testWidgets('Langdruck: Anheften', (t) async {
  await pumpLists(t);
  await t.longPress(find.widgetWithText(ListRow, 'WG Küche')); await t.pumpAndSettle();
  await t.tap(find.text('Anheften')); await t.pumpAndSettle();
  expect(find.widgetWithText(ListCard, 'WG Küche'), findsOneWidget);
});
testWidgets('nur geteilte Listen: kein „Meine Listen“', (t) async {
  await pumpLists(t, data: KitData.d2()..removeList(kWeekly)..removeList(kGrill));
  expect(find.text('Meine Listen'), findsNothing);
  expect(find.widgetWithText(ListCard, 'WG Küche'), findsOneWidget);
});
```
`layoutMatrix('AllListsScreen', (_) => listsScope(const AllListsScreen(), data: KitData.long()), checkTapTargets: true)`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): list overview as in D2`

---

### Task 7: Liste – Aufbau, Zustände, Slots (D2-Liste)

**Files:**
- Create: `lib/presentation/screens/lists/list_screen.dart`,
  `lib/presentation/screens/lists/widgets/list_meta_row.dart`, `lib/presentation/screens/lists/widgets/list_slots.dart`,
  `lib/core/utils/aisle_grouping.dart`, `lib/core/utils/item_quantity.dart`
- Modify: `lib/routes/route_paths.dart`, `lib/routes/areas/lists_routes.dart` (`/lists/:listId` → `ListScreen`),
  `lib/presentation/state/lists_provider.dart`, `lists.dart`
- Test: `test/core/utils/aisle_grouping_test.dart`, `test/core/utils/item_quantity_test.dart`,
  `test/presentation/screens/lists/list_screen_test.dart`

**Interfaces:**
- Produces:
  - `class Aisle { final String categoryId; final List<ShoppingItemModel> items; }`,
    `List<Aisle> groupIntoAisles(Iterable<ShoppingItemModel> open, List<String> order)`: Reihenfolge nach `order`
    (Standard `Categories.allIds`), unbekannte IDs vor `other`, leere Gänge entfallen, Artikel nach `orderIndex`, dann
    `createdAt`
  - `String formatQuantity(double quantity, String? unit, String lang)`: DE `3 St.`, `500 g`, `1,5 l`, `2 Pck.`,
    `1 Bund`, `2 Fl.`, `1 Dose`, `1 Schachtel`; EN `3 pcs`, `500 g`, `1.5 l`, `2 pack`, `1 bunch`, `2 bottle`,
    `1 can`, `1 box`; höchstens 2 Nachkommastellen, ohne Nullen
  - `listByIdProvider` = `Provider.family<ShoppingListModel?, String>` (aus `listsNotifierProvider`)
  - `ListScreen({required String listId, String? initialName, bool focusAdd = false})`; Route `/lists/:listId`
    übergibt `?name=` als `initialName` und `?focus=add` als `focusAdd`
  - `abstract final class ListSlots` mit `static Widget storeChip(String listId)`, `offerSuggestions(String listId,
    String query)`, `itemOfferBadge(String listId, ShoppingItemModel item)`, `itemOfferCard(String listId,
    ShoppingItemModel item)`, `listOfferSummary(String listId)`, `listOfferCountBadge(String listId)`,
    `static Widget? articleImage(ShoppingItemModel item, {required double size})`, `static Future<void>
    openCheckout(BuildContext context, WidgetRef ref, String listId)`, `static String? storeName(WidgetRef ref,
    String listId)`, `static List<AvoMenuItem> offersMenuItems(BuildContext context, WidgetRef ref, String listId)`,
    `static Widget offersToggleRow(String listId)`, `static Widget overviewSlots()` (Task 6),
    `static Future<void> beforeFirstShare(BuildContext context)` (Task 12). Bis zu B's P0.3-Stubs: Widgets
    `SizedBox.shrink()`, `articleImage` → `null`, `storeName` → `null`, Menü leer, `beforeFirstShare` → nichts,
    `openCheckout` → `completeShoppingTrip(context, ref, listId:, listName:, items:)` (Übergang)
  - `ListMetaRow({required String listId})`: `Wrap` aus `ListSlots.storeChip`, `AvatarStack(names:` Mitglieder ohne
    mich, `semanticLabel: list_shared_with)`, Text „8 von 12“ + „ · ≈ 4,16 €“ (`priceSumText`)
- Aufbau: `GlassToolbar(leading: Zurück, trailing: [GlassButtonGroup(items: [GlassGroupItem(Teilen),
  GlassGroupItem(Mehr)]), if open > 0 GlassIconButton(icon: AvoIcon(AvoIcons.cart), tinted: true, semanticLabel:
  'Einkaufen')])` (Teilen/Mehr/Einkaufen ohne Ziel bis Tasks 8, 11, 12); großer Titel (max. 2 Zeilen, dann
  Ellipse); `ListMetaRow`; `ProgressLine(value: done/total)`; je Gang `InsetSection(key: ValueKey('aisle-$id'),
  header: Kategoriename, headerTrailing: Anzahl)` mit `ItemRow(name:, meta: formatQuantity(…), checked: false,
  thumbnail: ListSlots.articleImage(item, size: 44), trailing: ListSlots.itemOfferBadge(…), warning:
  item.isDietWarning)`; „Vielleicht auch“ (`mlRecommendationsProvider`, höchstens 3, `NavRow` mit Plus-Symbol →
  `addNewItems`); „Erledigt“-Kopf als Knopf (≥ 44, Anzahl, Chevron, `Semantics(expanded:)`), eingeklappt eine Zeile
  `CheckCircle(checked: true, itemName: …)` (ohne `onChanged`, dekorativ) + Namen mit Komma, einzeilig mit Ellipse,
  `secondaryLabel`; ausgeklappt `ItemRow(checked: true, …)`; `ListSlots.listOfferSummary`; unten Abstand
  `ShellInsets.bottom(context, withAccessory: true)`. Beim Öffnen (nach dem Push-Übergang, wie heute in
  `list_detail_screen.dart`): `setLastAccessedList(listId)`, `UnreadService().markAsRead(listId)` und zugestellte
  Mitteilungen dieser Liste entfernen (`NotificationService.instance.cancel` für Payloads mit `listId`, nur
  iOS/Android); `DynamicTutorialService`-Aufrufe entfallen (A7 entscheidet über das Tutorial).
- Zustände: lädt ohne Stand → Titel aus `initialName` + 2 × `SkeletonSection(rows: 3)`; leer →
  `EmptyState(icon: AvoIcon(AvoIcons.checklist), title: 'Noch nichts auf der Liste.', message: 'Schreib unten, was du
  brauchst, zum Beispiel „2 Milch“.')` (Task 17 ergänzt `actionLabel: 'Zettel importieren'`); alles erledigt →
  `EmptyState(pose: AvoPose.celebrating, title: 'Alles erledigt. Schön.', message: '{n} Artikel sind abgehakt.',
  actionLabel: 'Einkauf abschließen')` → `ListSlots.openCheckout`, darunter „Erledigt“; Fehler ohne Stand →
  `EmptyState(icon: AvoIcon(AvoIcons.exclamationCircle), title: 'Die Liste lässt sich gerade nicht laden.',
  actionLabel: 'Erneut versuchen')`; Fehler mit Stand → `StatusRow(kind: StatusKind.sectionError, text: 'Die Liste
  konnte nicht aktualisiert werden.', actionLabel: 'Erneut versuchen')`; Liste nicht mehr in den geladenen Listen →
  `EmptyState(icon: AvoIcon(AvoIcons.exclamationCircle), title: '„{name}“ gibt es nicht mehr.', actionLabel: 'Zu
  deinen Listen')` → `/lists` (ab Task 19 bei eigener entfernter Mitgliedschaft: „Du bist nicht mehr Mitglied von
  „{name}“.“).

- [ ] **Step 1: Tests**

```dart
test('Gänge in Marktreihenfolge', () {
  final a = groupIntoAisles(KitData.d2().openOf(kWeekly), Categories.allIds);
  expect(a.map((e) => e.categoryId), ['fruits_vegetables', 'dairy']);
  expect(a.first.items.map((i) => i.name), ['Avocados', 'Bananen', 'Cherrytomaten']);
  expect(groupIntoAisles([item('X', category: 'custom_1')], Categories.allIds).single.categoryId, 'custom_1');
});
test('Mengen', () {
  expect(formatQuantity(3, null, 'de'), '3 St.');
  expect(formatQuantity(1.5, 'l', 'de'), '1,5 l');
  expect(formatQuantity(1, 'bunch', 'de'), '1 Bund');
  expect(formatQuantity(500, 'g', 'en'), '500 g');
});
testWidgets('D2-Liste', (t) async {
  await pumpLists(t, location: '/lists/l1');
  expect(find.text('Wocheneinkauf'), findsOneWidget);
  expect(find.byWidgetPredicate((w) => w is Text && nbsp(w.data ?? '') == '8 von 12 · ≈ 4,16 €'), findsOneWidget);
  expect(find.descendant(of: find.byKey(const ValueKey('aisle-fruits_vegetables')), matching: find.text('3 St.')), findsOneWidget);
  expect(find.textContaining('Nudeln, Olivenöl'), findsOneWidget); // eingeklappt
  expect(find.bySemanticsLabel('Einkaufen'), findsOneWidget);
});
testWidgets('kein Wagen-Knopf ohne Offenes', (t) async {
  await pumpLists(t, location: '/lists/l3');
  expect(find.bySemanticsLabel('Einkaufen'), findsNothing);
  expect(find.text('Alles erledigt. Schön.'), findsOneWidget);
  expect(find.byType(AvoFigure), findsOneWidget); // höchstens eine Figur
});
testWidgets('leer ohne Avo', (t) async {
  await pumpLists(t, location: '/lists/l1', data: KitData.d2()..clearItems(kWeekly));
  expect(find.text('Noch nichts auf der Liste.'), findsOneWidget);
  expect(find.byType(AvoFigure), findsNothing);
});
testWidgets('gelöscht während offen', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1');
  kit.lists.removeRemote(kWeekly); await t.pumpAndSettle();
  expect(find.text('„Wocheneinkauf“ gibt es nicht mehr.'), findsOneWidget);
});
```
`layoutMatrix('ListScreen', (_) => listsScope(const ListScreen(listId: kWeekly), data: KitData.long()),
checkTapTargets: true)`; `app_routes_test.dart`: `/lists/l1` baut `ListScreen`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): list screen as in D2 with states and slots`

---

### Task 8: Liste – Abhaken, Löschen, Kontext- und Mehr-Menü

**Files:**
- Create: `lib/presentation/screens/lists/widgets/list_more_menu.dart`
- Modify: `list_screen.dart`, `lib/presentation/state/items_provider.dart`, `lists.dart`
- Test: `test/presentation/screens/lists/list_actions_test.dart`

**Interfaces:**
- Produces:
  - `ItemsNotifier.restoreItems(List<ShoppingItemModel> items) → Future<void>` (gleiche IDs über `addItems`),
    `removeChecked() → Future<List<ShoppingItemModel>>`, `moveItemToList(String itemId, String targetListId) →
    Future<void>`, `setCategory(String itemId, String categoryId) → Future<void>` (setzt `category` und
    `category_id`, lernt per `UserCategoryPreferences.learnPreference`)
  - `List<AvoMenuItem> listMoreMenuItems(BuildContext context, WidgetRef ref, String listId)`; spätere Tasks hängen ihre
    Einträge hier an. Hier: „Einkauf abschließen“ (nur mit Erledigtem) → `ListSlots.openCheckout`, „Anheften“/„Nicht
    mehr anheften“, „Erledigte entfernen“ (nur mit Erledigtem), dann `ListSlots.offersMenuItems`.
- Verhalten: Kreis antippen → sofort erledigt, `AvoHaptics.light()`, Zeile bleibt 0,6 s stehen (erneuter Tipp in der
  Zeit hebt auf und bricht das Wandern ab), dann nach „Erledigt“; Toast „Abgehakt: {name}“ + „Widerrufen“ nur beim
  Abhaken. Wischen links ganz (`ItemRow.onDelete`) → löschen + Toast „{name} gelöscht“ + „Widerrufen“
  (`restoreItems`). Name antippen (`ItemRow.onTap`) → `RoutePaths.listItem` (Task 10). `ItemRow.onLongPress` →
  `showAvoMenu(anchor: Zeile)` und dieselben Einträge als `ItemRow.actions` (VoiceOver): „Bearbeiten“, „Menge ändern“
  (beide → Artikel-Screen), „Kategorie ändern“ (Untermenü `children` mit den Kategorien → `setCategory`), „Auf andere
  Liste“ (Untermenü der anderen Listen → `moveItemToList`, Toast „Auf „{list}“ verschoben“), „Löschen“.
  „Erledigte entfernen“ → Toast „{n} erledigte Artikel entfernt“ + „Widerrufen“.

- [ ] **Step 1: Tests**

```dart
Finder inAisle(String id, String name) =>
    find.descendant(of: find.byKey(ValueKey('aisle-$id')), matching: find.text(name));
// ItemRow schließt den Kreis aus der Semantik aus (ein Satz pro Zeile) → Kreis über den Widget-Baum treffen.
Finder circleOf(String name) =>
    find.descendant(of: find.widgetWithText(ItemRow, name), matching: find.byType(CheckCircle));
testWidgets('bleibt 0,6 s, wandert dann', (t) async {
  await pumpLists(t, location: '/lists/l1');
  await t.tap(circleOf('Avocados'));
  await t.pump(const Duration(milliseconds: 300));
  expect(inAisle('fruits_vegetables', 'Avocados'), findsOneWidget);
  await t.pump(const Duration(milliseconds: 400));
  expect(inAisle('fruits_vegetables', 'Avocados'), findsNothing);
  expect(find.text('Abgehakt: Avocados'), findsOneWidget);
});
testWidgets('Doppeltipp in der Wartezeit: bleibt offen, kein Springen', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1');
  await t.tap(circleOf('Avocados'));
  await t.pump(const Duration(milliseconds: 200));
  await t.tap(circleOf('Avocados'));
  await t.pumpAndSettle();
  expect(inAisle('fruits_vegetables', 'Avocados'), findsOneWidget);
  expect(kit.items.named('Avocados').isChecked, isFalse);
});
testWidgets('Wischen löscht, Widerrufen stellt her', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1');
  await t.drag(find.text('Bananen'), const Offset(-400, 0)); await t.pumpAndSettle();
  expect(find.text('Bananen gelöscht'), findsOneWidget);
  await t.tap(find.text('Widerrufen')); await t.pumpAndSettle();
  expect(kit.items.named('Bananen').id, idOf('Bananen'));
});
testWidgets('Mehr-Menü ohne Erledigtes', (t) async {
  await pumpLists(t, location: '/lists/l2');
  await t.tap(find.bySemanticsLabel('Mehr')); await t.pumpAndSettle();
  expect(find.text('Einkauf abschließen'), findsNothing);
  expect(find.text('Erledigte entfernen'), findsNothing);
});
testWidgets('Erledigte entfernen und widerrufen', (t) async {
  await pumpLists(t, location: '/lists/l1');
  await t.tap(find.bySemanticsLabel('Mehr')); await t.pumpAndSettle();
  await t.tap(find.text('Erledigte entfernen')); await t.pumpAndSettle();
  expect(find.text('8 erledigte Artikel entfernt'), findsOneWidget);
  await t.tap(find.text('Widerrufen')); await t.pumpAndSettle();
  expect(find.textContaining('Nudeln'), findsOneWidget);
});
```

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): check off, delete with undo, item and more menus`

---

### Task 9: Liste – Eingabe-Accessory und Vorschlags-Panel

**Files:**
- Create: `lib/presentation/screens/lists/widgets/item_suggestion_panel.dart`
- Modify: `list_screen.dart`, `lib/presentation/screens/lists/state/recently_bought.dart`, `lists.dart`
- Test: `test/presentation/screens/lists/add_item_flow_test.dart`

**Interfaces:**
- Consumes: `AddItemAccessory`, `ItemsNotifier.addFromInput/undoAdd`, `parseItemInput`, `priceSumText`
- Produces:
  - `frequentItemsProvider` (`FutureProvider.autoDispose<List<ItemPurchaseStats>>`,
    `PurchaseTrackingService().getFrequentItems(limit: 20)`; im Kit überschrieben)
  - `ItemSuggestionPanel({required String listId, required String query, required ValueChanged<String> onPick,
    required ValueChanged<NewItem> onPickItem})`: weiße Fläche r26 (`ContentGlass`), Zeilen ≥ 52; (1) Vorschau, sobald
    `query` nicht leer: ein Artikel „Milch · Menge 2 · {Kategorie}“ (Kategorie nur, wenn `localCategoryId` ≠
    `other`; „Menge 2“ nur bei erkannter Menge), mehrere „{n} Artikel hinzufügen“ + Namen,
    vorhandener offener Artikel „Schon auf der Liste ({q}), Menge wird {neu}“; (2) „Oft gekauft“ bis 5 (Präfix-Treffer
    ohne Groß/klein, ohne Namen auf der Liste; vor dem ersten Buchstaben die ersten 5), Unterzeile „zuletzt am 31.
    Okt.“; (3) `ListSlots.offerSuggestions(listId, query)` ab 2 Zeichen; Vorschau steht immer oben (kein Springen);
    scrollt, wenn der Platz über der Tastatur nicht reicht.
- Verhalten: `AddItemAccessory(controller:, focusNode:, onSubmit:, hint: 'Artikel hinzufügen', trailing: priceSumText
  != null ? Text(…, footnote w600 tabular) : null, onDictate: null)` über der Tab-Bar (`ShellInsets.aboveTabBar`); mit
  Tastatur blendet `MainScaffold` die Tab-Bar aus (A2 Task 5), die Leiste sitzt 8 pt über der Tastatur; Panel nur
  bei Fokus. Plus oder Return (`onSubmit`) → `addFromInput(text, lang:)`, Feld
  leer, Fokus bleibt; danach 1,5 s Platzhalter „{name} → {Kategorie}“ und VoiceOver-Ansage „{name} hinzugefügt,
  {Kategorie}“; bei Zusammenführung Toast „{name}: Menge jetzt {q}“ + „Widerrufen“ (`undoAdd`). `focusAdd` fokussiert
  nach dem ersten Frame.

- [ ] **Step 1: Tests**

```dart
testWidgets('Vorschau beim Tippen', (t) async {
  await pumpLists(t, location: '/lists/l1');
  await t.tap(find.byType(AddItemAccessory));
  await t.enterText(find.byType(TextField).last, '2 Mi'); await t.pump();
  expect(find.text('Mi · Menge 2'), findsOneWidget);
  await t.enterText(find.byType(TextField).last, '2 Milch'); await t.pump();
  expect(find.text('Milch · Menge 2 · Milchprodukte'), findsOneWidget);
});
testWidgets('Return fügt hinzu, Fokus bleibt, Feld leer', (t) async {
  await pumpLists(t, location: '/lists/l1');
  await t.tap(find.byType(AddItemAccessory));
  await t.enterText(find.byType(TextField).last, '2 Milch');
  await t.testTextInput.receiveAction(TextInputAction.done); await t.pump();
  expect(find.descendant(of: find.byKey(const ValueKey('aisle-dairy')), matching: find.text('Milch')), findsOneWidget);
  expect(t.widget<TextField>(find.byType(TextField).last).controller!.text, isEmpty);
  expect(t.widget<TextField>(find.byType(TextField).last).focusNode!.hasFocus, isTrue);
});
testWidgets('Zusammenführen mit Widerruf', (t) async {
  await pumpLists(t, location: '/lists/l1');
  await addViaField(t, 'Avocados');
  expect(find.text('Avocados: Menge jetzt 4'), findsOneWidget);
});
testWidgets('kein Diktat bis B liefert', (t) async {
  await pumpLists(t, location: '/lists/l1');
  expect(find.bySemanticsLabel(RegExp('Diktieren|Per Sprache')), findsNothing);
});
testWidgets('Summe in der Leiste nur mit Modul', (t) async {
  await pumpLists(t, location: '/lists/l1', offersModule: false);
  expect(find.descendant(of: find.byType(AddItemAccessory), matching: find.textContaining('≈')), findsNothing);
});
testWidgets('Panel vor dem ersten Buchstaben: Oft gekauft', (t) async {
  await pumpLists(t, location: '/lists/l1', overrides: [frequentItemsProvider.overrideWith((_) async => [stats('Eier')])]);
  await t.tap(find.byType(AddItemAccessory)); await t.pumpAndSettle();
  expect(find.text('Oft gekauft'), findsOneWidget);
  expect(find.text('Eier'), findsWidgets);
});
```
`layoutMatrix('ItemSuggestionPanel', (_) => listsScope(ItemSuggestionPanel(listId: kWeekly, query: '2 Milch',
onPick: (_) {}, onPickItem: (_) {})))`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): add-item accessory and suggestion panel on the list`

---

### Task 10: Artikel-Vollbild (D2-Artikel)

**Files:**
- Create: `lib/presentation/screens/lists/item_screen.dart`
- Modify: `lib/core/utils/item_quantity.dart`, `lib/presentation/widgets/design/value_stepper.dart`,
  `lib/routes/route_paths.dart`, `lib/routes/areas/lists_routes.dart`, `items_provider.dart`, `lists.dart`
- Test: `test/core/utils/item_quantity_test.dart`, `test/presentation/widgets/design/value_stepper_test.dart`,
  `test/presentation/screens/lists/item_screen_test.dart`

**Interfaces:**
- Produces:
  - `class QuantityStep { final double step, min; }`, `QuantityStep stepFor(String? unit)` (Stück/pack/bottle/can/box/
    bunch 1/1; g/ml 50/50; kg/l 0,5/0,5), `double stepQuantity(double q, String? unit, int direction)` (rastet aufs
    nächste Vielfache; nie unter `min`, außer `q < min`, dann bleibt `q` die Untergrenze),
    `double convertQuantity(double q, String? from, String? to)` (g↔kg, ml↔l ×/÷ 1000, sonst unverändert)
  - `ValueStepper.decimal({required double value, required ValueChanged<double> onChanged, required double step,
    double min = 0, double max = 9999, int fractionDigits = 0, String? semanticLabel, bool compact = false,
    String? unit})` (bestehender `int`-Konstruktor unverändert)
  - `itemProvider` = `Provider.family<ShoppingItemModel?, ({String listId, String itemId})>`
  - `RoutePaths.listItem(String listId, String itemId)` → `/lists/$listId/item/$itemId` (Route `list-item`, Push im
    Listen-Branch, Tab-Bar sichtbar)
- Aufbau: `FullScreenEditor(title: 'Artikel', onDone: _save, dirty: hasChanges, body: Column(…))` (Rückfrage
  „Änderungen verwerfen?“ ist Standard). Kopf: `ListSlots.articleImage(item, size: 88)` (Foto-Quelle liefert B im
  Bild), Namensfeld (`AvoTextStyle.title1` fett), Unterzeile
  „{Kategorie} · in {Liste}“. `InsetSection` 1: „Menge“ mit `ValueStepper.decimal(compact: true, step:
  stepFor(unit).step, fractionDigits:` 0, bei kg/l bzw. Nachkommastellen bis 2`)`; „Einheit“
  `AppSegmentedControl<String?>` [St., g, kg, l] + `NavRow` „Andere Einheit“ (Menü: ml, Packung, Flasche, Dose,
  Schachtel, Bund), Wechsel rechnet mit `convertQuantity`; „Kategorie“ `NavRow` → Menü der Kategorien;
  „Liste“ `NavRow` → Menü der anderen Listen; „Gespeicherter Preis“ `ValueRow` nur mit Modul Angebote und `price`.
  `ListSlots.itemOfferCard`. `InsetSection` 2: „Notiz“ (Feld rechtsbündig, Platzhalter „z. B. reif, für
  Guacamole“), „Hinzugefügt von“ `ValueRow` „{Name} · {Wochentag}“ (ich → „Du“). Diät: `HintRow(text: 'Passt nicht zu
  deiner Ernährung.', leading: AvoIcon(AvoIcons.exclamationCircle))`. `DestructiveRow(title: 'Artikel löschen')` → Pop,
  löschen, Toast mit Widerruf. Fertig → `updateItem(itemId, nur geänderte Spalten)` → Pop. Nicht selbst geänderte
  Felder folgen dem Live-Stand. Artikel verschwindet von außen → Unterzeile „Dieser Artikel wurde gelöscht.“ und
  Fertig heißt „Wieder hinzufügen“ (`restoreItems` mit den Änderungen).

- [ ] **Step 1: Tests**

```dart
test('Schritte', () {
  expect(stepQuantity(200, 'g', 1), 250);
  expect(stepQuantity(230, 'g', 1), 250);
  expect(stepQuantity(1.5, 'kg', -1), 1.0);
  expect(stepQuantity(0.25, null, -1), 0.25);
  expect(convertQuantity(500, 'g', 'kg'), 0.5);
});
testWidgets('ValueStepper.decimal behält 1,5', (t) async {
  double? got;
  await t.pumpWidget(layoutHarness(const LayoutCase(width: 390, scale: 1), ValueStepper.decimal(value: 1.5,
      step: 0.5, fractionDigits: 1, onChanged: (v) => got = v)));
  expect(find.text('1,5'), findsOneWidget); // de
  await t.tap(find.bySemanticsLabel('Mehr')); await t.pump();
  expect(got, 2.0);
});
testWidgets('D2-Artikel', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1/item/${idOf('Avocados')}');
  expect(find.text('Obst & Gemüse · in Wocheneinkauf'), findsOneWidget);
  await t.tap(find.descendant(of: find.byType(ValueStepper), matching: find.bySemanticsLabel('Mehr')));
  await t.pump();
  await t.tap(find.text('Fertig')); await t.pumpAndSettle();
  expect(kit.items.lastUpdate, {'quantity': 4.0});
});
testWidgets('Zurück mit Änderungen fragt', (t) async {
  await pumpLists(t, location: '/lists/l1/item/${idOf('Avocados')}');
  await t.enterText(find.byType(TextField).first, 'Hass-Avocados');
  await t.tap(find.bySemanticsLabel('Zurück')); await t.pumpAndSettle();
  expect(find.text('Änderungen verwerfen?'), findsOneWidget);
});
testWidgets('von außen gelöscht', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1/item/${idOf('Avocados')}');
  kit.items.removeRemote(idOf('Avocados')); await t.pumpAndSettle();
  expect(find.text('Dieser Artikel wurde gelöscht.'), findsOneWidget);
  expect(find.text('Wieder hinzufügen'), findsOneWidget);
});
```
`layoutMatrix('ItemScreen', (_) => listsScope(ItemScreen(listId: kWeekly, itemId: idOf(kLongItem)), data:
KitData.long()), checkTapTargets: true)`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): item full screen as in D2`

---

### Task 11: Einkaufsmodus (X-Einkaufsmodus)

**Files:**
- Create: `lib/presentation/screens/lists/shopping_mode_screen.dart`,
  `lib/presentation/screens/lists/state/wakelock.dart`
- Modify: `route_paths.dart`, `lists_routes.dart`, `list_screen.dart` (Wagen-Knopf), `list_more_menu.dart`
  („Einkaufen“), `lists.dart`
- Test: `test/presentation/screens/lists/shopping_mode_screen_test.dart`, `test/routes/app_routes_test.dart`

**Interfaces:**
- Produces: `RoutePaths.listShopping(String listId)` → `/lists/$listId/shopping` (Route `list-shopping`,
  `parentNavigatorKey: rootNavigatorKey`, ohne Tab-Bar; `shoply://shopping?list=` zeigt schon dorthin);
  `wakelockProvider` = `Provider<Future<void> Function(bool on)>` (Standard `WakelockPlus.toggle(enable:)`);
  `ShoppingModeScreen({required String listId})`
- Aufbau (X): Hintergrund gruppiert; Toolbar Zurück + Glas-Kapsel „Bildschirm bleibt an“ (32 hoch, Uhr 14,
  `AvoTextStyle.footnote` w600, nicht tippbar); Titel = Listenname; Meta-`Wrap`: `ListSlots.storeChip`,
  „{done} von {total} erledigt“ (`RollingNumber` in `Semantics(label: '{done} von {total} erledigt', liveRegion:
  true)`); Präsenz-Platz (Task 20); `ListSlots.listOfferSummary`; Gänge wie in der Liste (gleiche Keys `aisle-<id>`),
  Kopf „{Kategorie}“ (+ „ · Gang {n}“ nur mit `ListSlots.storeName`), `ItemRow(shoppingMode: true, thumbnail:
  articleImage(size: 52))`; „Im Wagen ({n})“ mit allen erledigten Artikeln (Tippen holt zurück);
  unten `AppButton.primary(size: large, floating: true, expand: true, icon: check, label: 'Einkauf abschließen')`,
  ab AX1 Beschriftung „Abschließen“ (VoiceOver voll), deaktiviert ohne Erledigtes. Kein „+“, kein Avo.
- Verhalten: Öffnen → Wakelock an; Verlassen (Zurück, ohne Dialog) → sofort aus. Abhaken → `light`, Zahl rollt,
  Toast „Abgehakt: {name}“ + „Widerrufen“, nach 0,6 s nach „Im Wagen“; Reduce Motion: bleibt durchgestrichen stehen
  und wandert erst nach 1 s ohne Scrollen/Tippen. Nie Auto-Scroll. Letzter offener → `success`, Kopfzeile „Alles im
  Wagen.“. Keine offenen beim Start → `EmptyState(title: 'Nichts mehr offen.', message: 'Füg etwas hinzu oder beende
  den Einkauf.')`. Abschließen → `ListSlots.openCheckout`; danach keine erledigten mehr → Pop (Modus endet), dann
  auf der Liste `showSuccessMoment(context, title: 'Einkauf gespeichert.')` + `AvoHaptics.success()`, Toast „Einkauf
  gespeichert“ („Widerrufen“ erst mit B's Rückgabe, Anfrage (f)), danach `AppReviewService.instance
  .trackPositiveAction('completed_list')` und `maybeRequestReview()` (wie heute, nie im Modus). Offline →
  `StatusRow(kind: StatusKind.offline, text: 'Offline. Abhaken wird gespeichert und später gesendet.')`. Liste von
  außen gelöscht → Stand bleibt, Abschluss möglich, `StatusRow(kind: StatusKind.sectionError, text: '„{name}“ wurde
  gelöscht. Dein Stand ist noch hier.')`.
- Einstieg: getönter Wagen-Knopf in der Liste (nur mit Offenem) und Mehr-Menü „Einkaufen“ (nur mit Offenem).

- [ ] **Step 1: Tests**

```dart
testWidgets('Wagen-Knopf öffnet den Modus ohne Tab-Bar', (t) async {
  await pumpLists(t, location: '/lists/l1');
  await t.tap(find.bySemanticsLabel('Einkaufen')); await t.pumpAndSettle();
  expect(currentLocation(t), '/lists/l1/shopping');
  expect(find.text('Bildschirm bleibt an'), findsOneWidget);
});
testWidgets('Abhaken zählt und wandert in den Wagen, kein Avo', (t) async {
  await pumpLists(t, location: '/lists/l1/shopping');
  expect(find.bySemanticsLabel('8 von 12 erledigt'), findsOneWidget); // RollingNumber: Text ist zerlegt
  await t.tap(find.text('Avocados'));
  await t.pump(const Duration(milliseconds: 700)); await t.pumpAndSettle();
  expect(find.bySemanticsLabel('9 von 12 erledigt'), findsOneWidget);
  expect(find.text('Im Wagen (9)'), findsOneWidget);
  expect(find.byType(AvoFigure), findsNothing);
});
testWidgets('Wakelock an und aus', (t) async {
  final calls = <bool>[];
  await pumpLists(t, location: '/lists/l1/shopping', overrides: [wakelockProvider.overrideWithValue((on) async => calls.add(on))]);
  await t.tap(find.bySemanticsLabel('Zurück')); await t.pumpAndSettle();
  expect(calls, [true, false]);
});
testWidgets('Abschließen deaktiviert ohne Erledigtes', (t) async {
  await pumpLists(t, location: '/lists/l2/shopping');
  expect(t.widget<AppButton>(find.widgetWithText(AppButton, 'Einkauf abschließen')).onPressed, isNull);
});
testWidgets('Liste gelöscht: Stand bleibt', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1/shopping');
  kit.lists.removeRemote(kWeekly); await t.pumpAndSettle();
  expect(find.text('Avocados'), findsOneWidget);
  expect(find.text('„Wocheneinkauf“ wurde gelöscht. Dein Stand ist noch hier.'), findsOneWidget);
});
```
`layoutMatrix('ShoppingModeScreen', (_) => listsScope(const ShoppingModeScreen(listId: kWeekly), data:
KitData.long()), checkTapTargets: true)` (prüft auch „Abschließen“ ab AX1).

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): shopping mode with tinted cart entry`

---

### Task 12: Teilen mit stabilem 6-Ziffern-Code

**Files:**
- Create: `database/migrations/20261108100000_a_list_sharing.sql`, `lib/core/utils/share_code.dart`,
  `lib/data/repositories/list_sharing.dart`, `lib/presentation/screens/lists/share_list_screen.dart`
- Modify: `list_repository.dart`, `lists_provider.dart`, `lib/core/constants/app_config.dart`, `route_paths.dart`,
  `lists_routes.dart`, `list_screen.dart` (Teilen-Knopf), `all_lists_screen.dart` (Menü „Teilen“), `lists.dart`
- Test: `test/core/utils/share_code_test.dart`, `test/presentation/screens/lists/share_list_screen_test.dart`

**Interfaces:**
- SQL (security definer, `search_path` fest): `rotate_share_code(p_list_id uuid) returns text` (nur Besitzer; 6
  zufällige Ziffern, eindeutig über `shopping_lists.share_code`; setzt `share_link = 'https://shoplyai.app/join/' ||
  code`); `ensure_share_code(p_list_id uuid) returns text` (Mitglieder; vorhandener Code, sonst wie rotate);
  `get_invite_preview(p_code text) returns table(list_id uuid, name text, color text, symbol text, owner_name text,
  item_count int, member_count int, already_member boolean)`; `join_list(p_code text) returns uuid` (legt
  `list_members` mit Rolle `member` an); beide prüfen Codes ohne Groß/klein und werfen `rate_limited` ab 10 Versuchen
  pro Minute und Person (Tabelle `share_code_attempts(user_id uuid, attempted_at timestamptz)`, RLS ohne Zugriff),
  `not_found` ohne Treffer. Alte alphanumerische Codes bleiben gültig. Die alte RLS-Ausnahme bleibt bis zur Abschaltung
  alter App-Versionen.
- Produces:
  - `String? normalizeShareCode(String input)`: Leerzeichen, `-`, Groß/klein, Links `…/join/<code>` und
    `shoply://join/<code>` → 6 Zeichen `[A-Z0-9]`, sonst `null`; `String formatShareCode(String code)` („123 456“ bei
    6 Ziffern, sonst unverändert)
  - `class InvitePreview { listId, name, color, symbol, ownerName, itemCount, memberCount, alreadyMember }`,
    `class JoinListException implements Exception { final String code; }` (`not_found`, `rate_limited`, `offline`)
  - `ListRepository.ensureShareCode(String listId) → Future<String>`, `rotateShareCode(String listId) →
    Future<String>`, `getInvitePreview(String code) → Future<InvitePreview?>`, `joinList(String code) →
    Future<String>`; `generateShareCode` ruft künftig `ensureShareCode` (stabil), `joinListWithCode` ruft `joinList`
    + `getListById` (Signaturen unverändert)
  - `ListsNotifier.ensureShareCode`, `rotateShareCode`, `getInvitePreview`, `joinList` (gleiche Signaturen)
  - `AppConfig.joinLink(String code) → '$shareDomain/join/$code'`
  - `RoutePaths.listShare(String listId)` → `/lists/$listId/share` (Route `list-share`)
- Screen: Toolbar Zurück, Titel „Liste teilen“; `InsetSection` „Mitglieder ({n})“ (Avatar, Name, „Ersteller“/„Du“,
  ohne Antippen-Ziel); `AppButton.primary(label: 'Personen einladen', expand: true)` → `Share.share('Komm auf meine
  Liste „{name}“ in Avo: {link}')`; `NavRow(title: 'Code anzeigen')` klappt inline auf: Code groß (`largeTitle`,
  `tabular`) „123 456“, „Tippen zum Kopieren“ → Zwischenablage + Toast „Code kopiert“; Fußnote „Der Code bleibt
  gültig, bis du einen neuen erzeugst.“; nur Besitzer `AppButton.plain(label: 'Neuen Code erzeugen')` →
  `showAvoConfirm(context, title: 'Neuen Code erzeugen?', message: 'Der alte Code und Link gelten dann nicht mehr.',
  confirmLabel: 'Erzeugen', destructive: false)` → `rotateShareCode`. Der Screen öffnet sofort (Code lädt im
  Hintergrund). Offline: Einladen nutzt gespeicherten `shareLink`; ohne Code deaktiviert mit „Braucht eine
  Verbindung“. Beim allerersten Teilen vor dem Screen `ListSlots.beforeFirstShare(context)` (B, Anfrage (g); Merker
  `list_first_share_done`).
- **Kosten teilen (Owner-Festlegung, Konzept F-15):** Ist `moduleEnabledProvider(AppModule.costSplit)` aus und der
  Merker `list_cost_split_hint_seen` nicht gesetzt, steht unter den Knöpfen einmal `HintRow(text: 'Kosten teilen
  einschalten? Praktisch für gemeinsame Einkäufe.', actionLabel: 'Einschalten', onTap: () =>
  appModulesProvider.notifier.setEnabled(AppModule.costSplit, true), onDismiss: …)`; Einschalten oder Schließen setzt
  den Merker. Texte `list_cost_split_hint`, `list_cost_split_enable`.

- [ ] **Step 1: Tests**

```dart
test('Code normalisieren', () {
  expect(normalizeShareCode(' 123 456 '), '123456');
  expect(normalizeShareCode('123-456'), '123456');
  expect(normalizeShareCode('ab12cd'), 'AB12CD');
  expect(normalizeShareCode('https://shoplyai.app/join/654321'), '654321');
  expect(normalizeShareCode('shoply://join/654321'), '654321');
  expect(normalizeShareCode('12345'), isNull);
  expect(formatShareCode('123456'), '123 456');
  expect(formatShareCode('AB12CD'), 'AB12CD');
});
testWidgets('Code bleibt beim erneuten Öffnen gleich', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1/share');
  await t.tap(find.text('Code anzeigen')); await t.pumpAndSettle();
  expect(find.text('123 456'), findsOneWidget);
  await t.tap(find.bySemanticsLabel('Zurück')); await t.pumpAndSettle();
  GoRouter.of(t.element(find.byType(ListScreen))).push('/lists/l1/share'); await t.pumpAndSettle();
  await t.tap(find.text('Code anzeigen')); await t.pumpAndSettle();
  expect(find.text('123 456'), findsOneWidget);
  expect(kit.lists.calls.where((c) => c == 'rotateShareCode'), isEmpty);
});
testWidgets('Kosten-teilen-Hinweis einmal, schaltet das Modul ein', (t) async {
  await pumpLists(t, location: '/lists/l1/share'); // Kit: costSplit aus
  await t.tap(find.text('Einschalten')); await t.pumpAndSettle();
  expect(readModule(t, AppModule.costSplit), isTrue); // readModule: Kit-Helfer über ProviderScope
  expect(find.textContaining('Kosten teilen einschalten?'), findsNothing);
});
testWidgets('Neuer Code nur für Besitzer', (t) async {
  await pumpLists(t, location: '/lists/l2/share'); // Besitzer Jannis
  await t.tap(find.text('Code anzeigen')); await t.pumpAndSettle();
  expect(find.text('Neuen Code erzeugen'), findsNothing);
});
testWidgets('offline ohne Code', (t) async {
  await pumpLists(t, location: '/lists/l3/share', offline: true); // l3 ohne Code
  expect(t.widget<AppButton>(find.widgetWithText(AppButton, 'Personen einladen')).onPressed, isNull);
  expect(find.text('Braucht eine Verbindung'), findsOneWidget);
});
```
`layoutMatrix('ShareListScreen', (_) => listsScope(const ShareListScreen(listId: kWg), data: KitData.long()),
checkTapTargets: true)`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Owner-Freigabe** für die Migration anfragen · **Step 6: Commit** `feat(a5): stable 6-digit share code and share screen`

---

### Task 13: Beitreten per Code und Link

**Files:**
- Create: `lib/presentation/screens/lists/join_list_screen.dart`
- Modify: `route_paths.dart`, `lists_routes.dart`, `lib/routes/deep_links.dart`, `all_lists_screen.dart`, `lists.dart`
- Test: `test/presentation/screens/lists/join_list_screen_test.dart`, `test/routes/deep_links_test.dart`

**Interfaces:**
- Consumes: Task 12 (`normalizeShareCode`, `getInvitePreview`, `joinList`, `JoinListException`)
- Produces: `RoutePaths.listJoin({String? code})` → `/lists/join[?code=]` (Route `list-join`, vor `:listId`),
  `RoutePaths.join(String code)` → `/join/$code` (Route `join-code`, Redirect auf `listJoin(code:)`, abgemeldet wie
  `/list/:id` erst zur Anmeldung, danach weiter); `mapCustomSchemeLink`: Host `join` → `/join/<code>`
- Screen: Titel „Liste beitreten“, Text „Gib den 6-stelligen Code ein, den du bekommen hast.“, Codefeld (Großschreibung,
  ohne Autokorrektur, Einfügen erlaubt). Bei gültigem Code einmal Vorschau (kleiner Indikator im Feld) → Zeile
  `ListGlyph` + Name + „von {owner} · {n} Artikel · {m} Mitglieder“ → `AppButton.primary(label: 'Beitreten')` → `joinList`
  → `context.go(RoutePaths.list(id))` + Toast „Du bist jetzt auf „{name}“.“. Mit `?code=` (Link) vorausgefüllt, Titel
  „„{name}“ beitreten?“. Fehler: `not_found` „Keine Liste mit diesem Code gefunden. Prüfe die Ziffern.“ +
  `AvoHaptics.error()`; schon Mitglied „Du bist schon auf dieser Liste.“ + `AppButton.plain(label: 'Öffnen')`;
  `rate_limited` „Zu viele Versuche. Versuch es in einer Minute wieder.“; offline `StatusRow(kind: StatusKind.offline,
  text: 'Beitreten braucht eine Verbindung.', actionLabel: 'Erneut versuchen')`, Knopf aus; Link-Code ungültig „Diese
  Einladung gilt nicht mehr. Bitte um einen neuen Link.“ + „OK“ → `/lists`.
- Einstieg: Übersicht Mehr-Menü und Leerzustand.

- [ ] **Step 1: Tests**

```dart
test('shoply://join', () => expect(mapCustomSchemeLink(Uri.parse('shoply://join/123456')), '/join/123456'));
testWidgets('/join/:code leitet um', (t) async {
  await pumpLists(t, location: '/join/123456');
  expect(currentLocation(t), '/lists/join?code=123456');
});
testWidgets('Eingabe normalisiert, Vorschau einmal', (t) async {
  final kit = await pumpLists(t, location: '/lists/join');
  await t.enterText(find.byType(TextField), ' 123 456 '); await t.pumpAndSettle();
  expect(kit.lists.calls.where((c) => c == 'getInvitePreview').length, 1);
  expect(find.text('Beitreten'), findsOneWidget);
});
testWidgets('falscher Code', (t) async {
  final kit = KitData.d2()..lists.preview = null;
  await pumpLists(t, location: '/lists/join', data: kit);
  await t.enterText(find.byType(TextField), '999999'); await t.pumpAndSettle();
  expect(find.text('Keine Liste mit diesem Code gefunden. Prüfe die Ziffern.'), findsOneWidget);
});
testWidgets('schon Mitglied → Öffnen', (t) async {
  final kit = KitData.d2()..lists.preview = InvitePreview.test(listId: kWg, name: 'WG Küche', alreadyMember: true);
  await pumpLists(t, location: '/lists/join', data: kit);
  await t.enterText(find.byType(TextField), '123456'); await t.pumpAndSettle();
  expect(find.text('Du bist schon auf dieser Liste.'), findsOneWidget);
  await t.tap(find.text('Öffnen')); await t.pumpAndSettle();
  expect(currentLocation(t), startsWith('/lists/l2'));
});
testWidgets('offline', (t) async {
  await pumpLists(t, location: '/lists/join?code=123456', offline: true);
  expect(find.text('Beitreten braucht eine Verbindung.'), findsOneWidget);
  expect(t.widget<AppButton>(find.widgetWithText(AppButton, 'Beitreten')).onPressed, isNull);
});
```
`layoutMatrix('JoinListScreen', (_) => listsScope(const JoinListScreen(code: '123456')), checkTapTargets: true)`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): join a list by code or link`

---

### Task 14: Listen-Info und „Zuletzt geändert“

**Files:**
- Create: `database/migrations/20261108110000_a_list_events.sql`, `lib/data/repositories/list_events_repository.dart`,
  `lib/presentation/screens/lists/state/list_events.dart`, `lib/presentation/screens/lists/list_info_screen.dart`,
  `lib/presentation/screens/lists/list_events_screen.dart`
- Modify: `list_repository.dart`, `lists_provider.dart`, `route_paths.dart`, `lists_routes.dart`
  (`activities` → `ListEventsScreen`), `list_more_menu.dart`, `all_lists_screen.dart`, `lists.dart`,
  `lib/presentation/widgets/design/settings_rows.dart` (`DestructiveRow`: `onTap` nullable = deaktiviert,
  + `String? subtitle`; bestehende Aufrufe kompilieren weiter)
- Test: `test/presentation/screens/lists/list_info_screen_test.dart`, `test/presentation/widgets/design/settings_rows_test.dart`
  (`DestructiveRow` ohne `onTap` ist deaktiviert und zeigt die Unterzeile)

**Interfaces:**
- SQL: `list_events(id uuid pk default gen_random_uuid(), list_id uuid references shopping_lists on delete cascade,
  actor_id uuid, kind text check (kind in ('item_added','items_checked','item_deleted','list_renamed',
  'member_joined','member_left','trip_completed')), item_name text, count int not null default 1, created_at
  timestamptz default now())`, RLS lesen für Mitglieder; Trigger auf `shopping_items` (insert, delete, `is_checked`
  false→true; gleiche Person und Art innerhalb 10 min → `count + 1` statt neuer Zeile), `shopping_lists` (Name),
  `list_members` (insert/delete); jeder Insert löscht Ereignisse der Liste älter als 30 Tage.
- Produces:
  - `enum ListEventKind { itemAdded, itemsChecked, itemDeleted, listRenamed, memberJoined, memberLeft, tripCompleted }`,
    `class ListEvent { id, listId, actorId, kind, itemName, count, createdAt }`,
    `ListEventsRepository.instance.recent(String listId, {int limit = 5}) → Future<List<ListEvent>>` (30 Tage)
  - `listEventsProvider` = `FutureProvider.autoDispose.family<List<ListEvent>, ({String listId, int limit})>`
  - `ListRepository.removeMember(String listId, String userId) → Future<void>`; `ListsNotifier.removeMember`,
    `ListsNotifier.leaveList(String listId)`
  - `RoutePaths.listInfo(String listId)` → `/lists/$listId/info` (`list-info`), `RoutePaths.listActivities(String
    listId)` → `/lists/$listId/activities` (`list-activities`, vorhanden)
- Screen `ListInfoScreen({required String listId, bool focusName = false})`: `FullScreenEditor(title: 'Listen-Info',
  onDone: _save, dirty: hasChanges, body: …)`; Kopf `ListGlyph` 64 + Namensfeld; `ListAppearancePicker`; Zeile Markt
  `ListSlots.storeChip`; `ListSlots.offersToggleRow`; `ToggleRow(title: 'Anheften', value:, onChanged:)`;
  `InsetSection` Mitglieder (Avatar + Name + „Ersteller“/„Du“; Besitzer: Langdruck und VoiceOver-Aktion „Entfernen“ →
  `showAvoConfirm(context, title: '{name} entfernen?', message: '{name} kann „{list}“ dann nicht mehr sehen.',
  confirmLabel: 'Entfernen')`; Fehler beim Laden: letzter Stand + `StatusRow(kind: StatusKind.sectionError, text:
  'Mitglieder konnten nicht aktualisiert werden.', actionLabel: 'Erneut versuchen')`), `NavRow(title: 'Personen
  einladen')` → Teilen; „Zuletzt geändert“ bis 5 Ereignisse + `NavRow(title: 'Alle anzeigen')` → `ListEventsScreen`
  (30 Tage, nach Tag gruppiert), leer „Noch keine Änderungen.“; Besitzer `DestructiveRow(title: 'Liste löschen')` +
  Fußnote „Die Liste wird für alle Mitglieder gelöscht.“, Mitglied `DestructiveRow(title: 'Liste verlassen')`;
  Bestätigungen mit den Texten aus Task 6; nach Löschen `/lists` + Toast „„{name}“ gelöscht.“. Offline: Entfernen,
  Verlassen, Löschen mit `onTap: null` und `subtitle: 'Braucht eine Verbindung'`. Fertig speichert Name, Farbe,
  Symbol, Cover über `updateList`.
- Ereignistexte (DE; ich: „Du hast …“): `list_event_item_added` „{name} hat {item} hinzugefügt“,
  `list_event_items_checked_one` „{name} hat {item} abgehakt“, `_other` „{name} hat {n} Artikel abgehakt“,
  `list_event_item_deleted` „{name} hat {item} gelöscht“, `list_event_renamed` „{name} hat die Liste umbenannt“,
  `list_event_joined` „{name} ist beigetreten“, `list_event_left` „{name} hat die Liste verlassen“,
  `list_event_trip` „{name} hat den Einkauf abgeschlossen“; Zeit über `relativeAge`.
- Menüs: Mehr-Menü und Übersicht-Langdruck bekommen „Listen-Info“ und „Umbenennen“ (Listen-Info mit
  `focusName: true`); „Teilen“ kommt mit Task 12.

- [ ] **Step 1: Tests**

```dart
testWidgets('Besitzer löscht, Mitglied verlässt', (t) async {
  await pumpLists(t, location: '/lists/l1/info');
  expect(find.text('Liste löschen'), findsOneWidget);
  await pumpLists(t, location: '/lists/l2/info');
  expect(find.text('Liste verlassen'), findsOneWidget);
  expect(find.text('Liste löschen'), findsNothing);
});
testWidgets('löschen bestätigt und kehrt zurück', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1/info');
  await t.tap(find.text('Liste löschen')); await t.pumpAndSettle();
  expect(find.text('„Wocheneinkauf“ löschen?'), findsOneWidget);
  await t.tap(find.text('Löschen').last); await t.pumpAndSettle();
  expect(kit.lists.calls, contains('deleteList'));
  expect(currentLocation(t), '/lists');
});
testWidgets('Ereignisse', (t) async {
  await pumpLists(t, location: '/lists/l1/info', overrides: [eventsOverride([
    ListEvent.test(actorId: kLena, kind: ListEventKind.itemAdded, itemName: 'Butter')])]);
  expect(find.text('Lena hat Butter hinzugefügt'), findsOneWidget);
});
testWidgets('offline: Löschen aus', (t) async {
  await pumpLists(t, location: '/lists/l1/info', offline: true);
  expect(t.widget<DestructiveRow>(find.widgetWithText(DestructiveRow, 'Liste löschen')).onTap, isNull);
  expect(find.text('Braucht eine Verbindung'), findsWidgets);
});
```
`layoutMatrix('ListInfoScreen', (_) => listsScope(const ListInfoScreen(listId: kWg), data: KitData.long()),
checkTapTargets: true)`; `layoutMatrix('ListEventsScreen', (_) => listsScope(const ListEventsScreen(listId: kWeekly),
overrides: [eventsOverride([for (var i = 0; i < 12; i++) ListEvent.test(actorId: kLena, kind:
ListEventKind.itemAdded, itemName: kLongItem)])]), checkTapTargets: true)`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Owner-Freigabe** anfragen · **Step 6: Commit** `feat(a5): list info and recent changes`

---

### Task 15: Reihenfolge im Markt und eigene Kategorien

**Files:**
- Create: `database/migrations/20261108120000_a_list_category_order.sql`,
  `lib/data/repositories/store_order_repository.dart`, `lib/presentation/screens/lists/state/store_order.dart`,
  `lib/presentation/screens/lists/store_order_screen.dart`, `lib/presentation/screens/lists/custom_category_screen.dart`
- Modify: `lib/data/models/custom_category.dart` (`color` optional), `list_screen.dart`, `shopping_mode_screen.dart`,
  `item_screen.dart`, `list_info_screen.dart`, `list_more_menu.dart`, `route_paths.dart`, `lists_routes.dart`,
  `lists.dart`
- Test: `test/presentation/screens/lists/store_order_test.dart`

**Interfaces:**
- SQL: `list_category_order(list_id uuid, category_id text, position int, primary key (list_id, category_id))`,
  `list_custom_categories(id text primary key, list_id uuid references shopping_lists on delete cascade, name text
  not null, created_at timestamptz default now())`, `user_item_categories(user_id uuid default auth.uid(), name_key
  text, category_id text, updated_at timestamptz default now(), primary key (user_id, name_key))`; RLS: Mitglieder
  der Liste lesen/schreiben, `user_item_categories` nur eigene Zeilen.
- Produces:
  - `class StoreOrder { final List<String> categoryIds; final List<CustomCategory> custom; }`;
    `StoreOrderRepository.instance.load(String listId)`, `save(String listId, List<String> order)`,
    `reset(String listId)`, `addCustom(String listId, String name) → Future<CustomCategory>` (ID `custom_<uuid>`),
    `renameCustom(String id, String name)`, `deleteCustom(String listId, String id)` (Artikel der Kategorie →
    `other`). Erster Frame aus `SharedPreferences` (`store_order_v1_<listId>`); einmalige Übernahme der alten
    Geräte-Reihenfolge aus `CategoryOrderService` (B, nur lesen), wenn auf dem Server nichts liegt.
  - `storeOrderProvider` = `StateNotifierProvider.family<StoreOrderNotifier, StoreOrder, String>` mit `move(int from,
    int to)`, `moveUp(String categoryId, {List<String> visible = const []})`, `moveDown(…)` (mit `visible`: vor bzw.
    hinter den nächsten **sichtbaren** Gang, sonst eine Stelle), `reset()`, `addCustom(String name)`,
    `renameCustom(String id, String name)`, `deleteCustom(String id)`; lädt beim Öffnen von Liste/Modus und bei
    App-Rückkehr neu (nie während eines Ziehens); `groupIntoAisles` in Liste und Modus nutzt `categoryIds`
  - `RoutePaths.listOrder(String listId)` (`list-order`), `RoutePaths.listCategory(String listId, {String?
    categoryId})` → `/lists/$listId/category[?id=]` (`list-category`)
- Screens: `StoreOrderScreen`: Titel „Reihenfolge im Markt“, Kopftext „Für {store}. Gilt für alle auf „{list}“.“ bzw.
  „Für diese Liste. Gilt für alle auf „{list}“.“ (ohne `ListSlots.storeName`); `ReorderableListView`
  (`buildDefaultDragHandles: false`) im `InsetSection`-Stil mit Griff `AvoIcon(AvoIcons.grip)` in
  `ReorderableDragStartListener`, VoiceOver-Aktionen „Nach oben“/„Nach unten“, `selection`-Haptik beim Einrasten;
  `NavRow(title: 'Kategorie hinzufügen')`; `AppButton.plain(label: 'Standard-Reihenfolge')` → Toast mit Widerruf;
  Fußnote „Tipp: Halte im Einkaufsmodus einen Gang gedrückt, um ihn zu verschieben.“ `CustomCategoryScreen`:
  `FullScreenEditor(title: 'Neue Kategorie' | 'Kategorie bearbeiten', onDone:, doneEnabled: gültig, dirty:, body:)`,
  Platzhalter „z. B. Getränkemarkt“, Fußnote „Eigene Kategorien sehen alle auf dieser Liste.“, Dublette (ohne
  Groß/klein, gegen alle Namen) → Zeile mit `exclamationCircle` in `destructive` „Diese Kategorie gibt es schon.“ und
  Fertig aus; Bearbeiten: `DestructiveRow(title: 'Kategorie löschen')` → `showAvoConfirm(context, title: '„{name}“
  löschen?', message: '{n} Artikel kommen nach „Sonstiges“.', confirmLabel: 'Löschen')`.
- Einkaufsmodus: Langdruck auf Gang-Kopf → Menü „Gang nach oben“, „Gang nach unten“, „Reihenfolge im Markt …“.
  Kategorie-Menüs (Artikel, Kontextmenü) zeigen eigene Kategorien. Listen-Info und Mehr-Menü bekommen „Reihenfolge im
  Markt“.

- [ ] **Step 1: Tests**

```dart
test('nach oben, nach unten, Standard', () async {
  final container = listsContainer().container;
  final n = container.read(storeOrderProvider(kWeekly).notifier);
  List<String> ids() => container.read(storeOrderProvider(kWeekly)).categoryIds;
  n.moveUp('dairy');
  expect(ids().indexOf('dairy'), Categories.allIds.indexOf('dairy') - 1);
  n.reset();
  n.moveUp('dairy', visible: ['fruits_vegetables', 'dairy']); // springt über ausgeblendete Gänge
  expect(ids().indexOf('dairy'), lessThan(ids().indexOf('fruits_vegetables')));
  n.reset();
  expect(ids(), Categories.allIds);
});
testWidgets('Dublette', (t) async {
  await pumpLists(t, location: '/lists/l1/category');
  await t.enterText(find.byType(TextField), 'getränke'); await t.pump();
  expect(find.text('Diese Kategorie gibt es schon.'), findsOneWidget);
  expect(doneEnabled(t), isFalse);
});
testWidgets('Gang im Einkaufsmodus verschieben', (t) async {
  await pumpLists(t, location: '/lists/l1/shopping');
  await t.longPress(find.descendant(of: find.byKey(const ValueKey('aisle-dairy')), matching: find.byType(SectionCaps)));
  await t.pumpAndSettle();
  await t.tap(find.text('Gang nach oben')); await t.pumpAndSettle();
  expect(t.getTopLeft(find.byKey(const ValueKey('aisle-dairy'))).dy,
      lessThan(t.getTopLeft(find.byKey(const ValueKey('aisle-fruits_vegetables'))).dy));
});
```

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Owner-Freigabe** anfragen · **Step 6: Commit** `feat(a5): store order and custom categories per list`

---

### Task 16: Ziehen zum Umsortieren, Kategorie lernen

**Files:**
- Create: `lib/presentation/screens/lists/widgets/item_drag.dart`
- Modify: `lib/core/utils/aisle_grouping.dart`, `list_screen.dart`, `lib/data/services/user_category_preferences.dart`
- Test: `test/core/utils/aisle_grouping_test.dart`, `test/presentation/screens/lists/item_drag_test.dart`

**Interfaces:**
- Produces:
  - `({String categoryId, String? afterItemId}) dropTarget(List<Aisle> aisles, int flatIndex)` (flache Folge
    [Kopf, Artikel …, Kopf, …]; Ziel-Gang = nächster Kopf darüber; `afterItemId == null` = an den Anfang)
  - `ItemDragList` (eine `SliverReorderableList` über die flache Folge, Köpfe nicht ziehbar): Halten → Zeile hebt sich
    (1,03, Schatten), Nachbarn weichen (`AvoMotion.move`), Einrasten `selection`, Auto-Scroll per `Ticker` am Rand;
    Loslassen ohne Bewegung (< 8 pt) öffnet das Kontextmenü aus Task 8 (ersetzt in der Liste
    `ItemRow.onLongPress`; im Einkaufsmodus kein Ziehen). Ablage im selben Gang →
    `reorderItemAfter`/`reorderItemToPosition`; in anderem Gang → `setCategory` + Position.
  - `UserCategoryPreferences.learnPreference` schreibt zusätzlich nach `user_item_categories`; `warm()` übernimmt
    Kontowerte (Konto gewinnt).

- [ ] **Step 1: Tests**

```dart
test('Ziel aus flacher Position', () {
  final a = groupIntoAisles(KitData.d2().openOf(kWeekly), Categories.allIds);
  expect(dropTarget(a, 0), (categoryId: 'fruits_vegetables', afterItemId: null));
  expect(dropTarget(a, 2).afterItemId, idOf('Avocados'));
  expect(dropTarget(a, 5).categoryId, 'dairy');
});
testWidgets('in anderen Gang ziehen setzt und lernt die Kategorie', (t) async {
  final kit = await pumpLists(t, location: '/lists/l1');
  await longDrag(t, find.text('Hafermilch'), to: find.text('Bananen'));
  expect(kit.items.lastUpdate['category_id'], 'fruits_vegetables');
  expect(learned('Hafermilch'), 'fruits_vegetables');
});
testWidgets('Halten ohne Bewegung öffnet das Menü', (t) async {
  await pumpLists(t, location: '/lists/l1');
  await t.longPress(find.text('Bananen')); await t.pumpAndSettle();
  expect(find.text('Kategorie ändern'), findsOneWidget);
});
```

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): drag to reorder and learn categories`

---

### Task 17: Zettel importieren

**Files:**
- Create: `lib/presentation/screens/lists/state/import_controller.dart`,
  `lib/presentation/screens/lists/import_review_screen.dart`, `lib/presentation/screens/lists/import_intro_screen.dart`
- Modify: `list_screen.dart`, `item_suggestion_panel.dart`, `list_more_menu.dart`, `route_paths.dart`,
  `lists_routes.dart`, `lists.dart`
- Test: `test/presentation/screens/lists/import_test.dart`

**Interfaces:**
- Consumes: `ListImportService.instance.importFromBytes(Uint8List, {required bool isPdf, required CancelToken
  cancelToken}) → Future<ListImportResult>` (B), `ListImportException.code`, `ItemsNotifier.addNewItems/undoAdd`
- Produces:
  - `sealed class ImportState` (`ImportIdle`, `ImportReading(slow: bool)`, `ImportFailed(code)`,
    `ImportDone(ListImportResult)`); `importControllerProvider` = `StateNotifierProvider.family<ImportController,
    ImportState, String>` mit `start(Future<ListImportResult> Function(CancelToken) run)`, `cancel()`, `reset()`;
    `slow` nach 8 s; `failed` setzt sich nach 6 s auf `idle` zurück
  - `String importErrorKey(String code)`: `no_items_found` → `list_import_no_list`, `unreadable_image` →
    `list_import_unreadable`, `rate_limited` → `list_import_limit`, `cancelled` → `null`, alles andere →
    `list_import_failed`
  - `RoutePaths.listImport(String listId)` (`list-import`, `extra: ListImportResult`, ohne `extra` → Pop),
    `RoutePaths.listImportIntro(String listId)` (`list-import-intro`)
- Ablauf: Mehr-Menü „Zettel importieren“ und Panel-Zeile → `showAvoMenu` [Kamera, Fotos, Dateien] (offline aus mit
  „Braucht eine Verbindung“). Erste Kamera-Nutzung → `ImportIntroScreen` („Zettel fotografieren“ / „Die Kamera wird nur
  für dieses Foto benutzt. Das Bild wird nach dem Auslesen gelöscht.“ / „Weiter“ / „Nicht jetzt“, Merker
  `import_camera_intro_seen`). Jeder Fehler aus Picker, PDF und Upload wird gefangen; Kamera verweigert →
  `StatusRow(kind: StatusKind.permission, text: 'Kamera ist aus.', actionLabel: 'In Einstellungen erlauben',
  onAction: openAppSettings)`. Während des Lesens: `AddItemAccessory(status: …)` (Ergänzung aus Task 0) „Zettel wird
  gelesen …“ (nach 8 s „Dauert etwas länger …“) + „Abbrechen“; Liste bleibt bedienbar. Fehler im selben Platz mit
  Text aus `importErrorKey` und „Anderes Bild“ bzw. „Erneut versuchen“, `AvoHaptics.error()` einmal. Der Leerzustand
  der Liste bekommt `actionLabel: 'Zettel importieren'` (öffnet dasselbe Menü).
- `ImportReviewScreen`: `FullScreenEditor(title: '{n} Artikel erkannt', closeIcon: true, onDone: null (keine Kapsel,
  die Aktion ist der Knopf unten), dirty: true, discardTitle: 'Erkannte Artikel verwerfen?', body: …)`; Zeile „Auf Liste: {list}“ (Menü der Listen); Abschnitte „Erkannt“ und „Bitte prüfen“
  (`ListImportItem.isLowConfidence`, B), je Zeile `CheckCircle` (ausgewählt) + Name + Menge + Einheit ohne feste Breiten, Hinweis „Schon auf der
  Liste, Menge wird addiert“; „Nicht erkannt ({n})“ mit „Tippen, um als Artikel zu übernehmen“ (→ `parseSingleItem`,
  nach „Bitte prüfen“); Fußnote „Das Bild wurde nach dem Auslesen gelöscht.“; unten `AppButton.primary(size: large,
  label: '{k} Artikel hinzufügen')`, bei 0 aus. IDs werden beim Öffnen einmal vergeben (Wiederholung idempotent).
  Hinzufügen → Pop + Toast „{k} Artikel hinzugefügt“ + „Widerrufen“.

- [ ] **Step 1: Tests**

```dart
test('Fehlercodes', () {
  expect(importErrorKey('no_items_found'), 'list_import_no_list');
  expect(importErrorKey('network_error'), 'list_import_failed');
  expect(importErrorKey('cancelled'), isNull);
});
testWidgets('langsam nach 8 s, Fehler nach 6 s weg', (t) async { // testWidgets = Fake-Zeit, kein fake_async nötig
  final c = ImportController();
  c.start((_) => Completer<ListImportResult>().future);
  await t.pump(const Duration(seconds: 8));
  expect(c.state, isA<ImportReading>().having((s) => s.slow, 'slow', isTrue));
  final f = ImportController()..start((_) async => throw const ListImportException('no_items_found'));
  await t.pump();
  expect(f.state, isA<ImportFailed>());
  await t.pump(const Duration(seconds: 6));
  expect(f.state, isA<ImportIdle>());
  c.dispose(); f.dispose();
});
testWidgets('Prüfung: Auswahl und idempotentes Hinzufügen', (t) async {
  final kit = await pumpReview(t, result: sampleImport); // 14 erkannt, 2 nicht erkannt
  expect(find.text('14 Artikel erkannt'), findsOneWidget);
  await t.tap(find.bySemanticsLabel('Brot abwählen')); await t.pump();
  expect(find.text('13 Artikel hinzufügen'), findsOneWidget);
  await t.tap(find.text('13 Artikel hinzufügen')); await t.pumpAndSettle();
  expect(kit.items.batches.single.map((i) => i.id).toSet().length, 13);
});
testWidgets('nicht erkannte Zeile übernehmen', (t) async {
  await pumpReview(t, result: sampleImport); // unparsedLines: ['2 Pck Hefe', 'xx']
  await t.tap(find.text('2 Pck Hefe')); await t.pumpAndSettle();
  expect(find.descendant(of: find.byKey(const ValueKey('import-check')), matching: find.text('Hefe')), findsOneWidget);
  expect(find.text('Nicht erkannt (1)'), findsOneWidget);
  expect(find.text('15 Artikel hinzufügen'), findsOneWidget);
});
```
`pumpReview`/`sampleImport` testlokal (14 Artikel, davon 3 `confidence: 0.5`). `layoutMatrix('ImportReviewScreen', (_)
=> listsScope(ImportReviewScreen(listId: kWeekly, result: sampleImport)), checkTapTargets: true)`,
`layoutMatrix('ImportIntroScreen', (_) => listsScope(const ImportIntroScreen(listId: kWeekly)), checkTapTargets:
true)`; Abschnitt „Bitte prüfen“ hat `ValueKey('import-check')`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): photo list import without sheets`

---

### Task 18: Tempo 1 – dauerhafte Warteschlange und Sync-Zustand

**Files:**
- Create: `lib/data/repositories/pending_writes.dart`, `lib/presentation/screens/lists/widgets/sync_status_row.dart`
- Modify: `items_provider.dart`, `list_screen.dart`, `shopping_mode_screen.dart`, `lists.dart`
- Test: `test/data/repositories/pending_writes_test.dart`, `test/presentation/state/items_offline_test.dart`

**Interfaces:**
- Produces:
  - `enum PendingWriteKind { addItems, updateItem, toggleItem, deleteItem, reorderItems, createList, updateList,
    deleteList }`; `class PendingWrite { final String id; final PendingWriteKind kind; final String listId; final
    String? itemId; final Map<String, Object?> payload; final DateTime createdAt; final int attempts; final bool
    failed; toJson/fromJson }`
  - `abstract interface class PendingWritesStore { Future<List<PendingWrite>> read(); Future<void>
    write(List<PendingWrite> all); }`, `PrefsPendingWritesStore(String userId)` (Schlüssel
    `pending_writes_v1_<userId>`)
  - `bool isNetworkError(Object error)` (`SocketException`, `TimeoutException`, `http.ClientException`,
    `AuthRetryableFetchException`)
  - `class PendingWritesQueue { PendingWritesQueue({required PendingWritesStore store, required Future<void>
    Function(PendingWrite) send}); Future<void> load(); Future<void> enqueue(PendingWrite w); Future<void> flush();
    Future<void> retryFailed(); void discard(String writeId); List<PendingWrite> get pending; bool get sending;
    Stream<List<PendingWrite>> get changes; }`: speichert vor der Rückkehr; sendet in Reihenfolge; Netzfehler →
    Stopp, alles bleibt; anderer Fehler → `failed`, weiter mit dem Rest; Zusammenfassen: mehrere `toggleItem` eines
    Artikels → letzter gewinnt; `deleteItem` nach ungesendetem `addItems` desselben Artikels → beide weg
  - `List<ShoppingItemModel> applyPending(List<ShoppingItemModel> items, List<PendingWrite> pending, String listId)`
  - in `items_provider.dart`: `pendingWritesQueueProvider` (sendet je Art an `ItemRepository`/`ListRepository`;
    `flush` bei Rückkehr ins Netz über `isOfflineProvider`, beim App-Fortsetzen und nach `enqueue`, wenn online),
    `enum ItemSyncState { synced, pending, failed }`, `itemSyncStateProvider` (`Provider.family<ItemSyncState,
    String>` je Artikel-ID), `class ListSyncStatus { final bool offline; final int pending; final bool sendingSlow;
    final int failed; }`, `listSyncStatusProvider` (`Provider.family<ListSyncStatus, String>`); `ItemsNotifier`:
    offline oder Netzfehler → kein Rollback, sondern `enqueue`; Seed = Cache + `applyPending`
  - `({String key, Map<String, String> params})? syncStatusMessage(ListSyncStatus s, {required bool shoppingMode})`,
    `ListSyncStatusRow({required String listId, bool shoppingMode = false})`
- Texte (DE): `list_sync_offline` (schon aus Task 6, nicht neu anlegen), `list_sync_waiting_one/_other` „Offline. 1 Änderung wartet.“ / „Offline. {n} Änderungen warten.“,
  `list_sync_sending_one/_other` „1 Änderung wird gesendet.“ / „{n} Änderungen werden gesendet.“ (erst nach 3 s),
  `list_sync_failed_one/_other` „1 Änderung konnte nicht gespeichert werden.“ / „{n} Änderungen konnten nicht
  gespeichert werden.“ + „Erneut versuchen“, `list_sync_shopping_offline` „Offline. Abhaken wird gespeichert und
  später gesendet.“
- Zeile: `pending` → `ItemRow(state: ItemRowState.pending)`, `failed` → `ItemRowState.failed` (zeigt „Nicht
  gespeichert“ selbst); `onTap` einer fehlgeschlagenen Zeile → `retryFailed`; Wischen löscht lokal (`discard`).
  Steigt `failed`, einmal `AvoHaptics.error()`. Neue Liste offline (Task 19) bekommt dasselbe Sync-Zeichen.

- [ ] **Step 1: Tests**

```dart
test('übersteht Neustart, Reihenfolge bleibt', () async {
  final store = MemoryStore();
  final q1 = PendingWritesQueue(store: store, send: (_) async => throw const SocketException('x'));
  await q1.enqueue(w('a')); await q1.enqueue(w('b')); await q1.flush();
  final q2 = PendingWritesQueue(store: store, send: (_) async {}); await q2.load();
  expect(q2.pending.map((e) => e.id), ['a', 'b']);
});
test('dauerhafter Fehler markiert und sendet weiter', () async {
  final sent = <String>[];
  final q = PendingWritesQueue(store: MemoryStore(), send: (p) async { if (p.id == 'a') throw StateError('42501'); sent.add(p.id); });
  await q.enqueue(w('a')); await q.enqueue(w('b')); await q.flush();
  expect(sent, ['b']); expect(q.pending.single.failed, isTrue);
});
test('offline hinzugefügt und gelöscht: nichts bleibt, kein Senden', () async {
  var calls = 0;
  final q = PendingWritesQueue(store: MemoryStore(), send: (_) async => calls++);
  await q.enqueue(addW('x')); await q.enqueue(deleteW('x')); await q.flush();
  expect(q.pending, isEmpty); expect(calls, 0);
});
test('Abhaken offline: kein Rollback, Zeile wartet', () async {
  kit.items.failNext = const SocketException('offline');
  await notifier.toggleItemChecked(idOf('Avocados'), true);
  expect(state.firstWhere((i) => i.id == idOf('Avocados')).isChecked, isTrue);
  expect(container.read(itemSyncStateProvider(idOf('Avocados'))), ItemSyncState.pending);
});
test('Texte', () {
  expect(syncStatusMessage(const ListSyncStatus(offline: true, pending: 3, sendingSlow: false, failed: 0),
      shoppingMode: false)!.key, 'list_sync_waiting_other');
});
```

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): durable write queue and sync state`

---

### Task 19: Tempo 2 – Realtime pro Liste, Listen optimistisch, Live-Ansagen

**Files:**
- Create: `database/migrations/20261108130000_a_items_live.sql`, `lib/data/repositories/item_changes.dart`,
  `lib/presentation/screens/lists/state/remote_announcer.dart`
- Modify: `item_repository.dart`, `list_repository.dart`, `items_provider.dart`, `lists_provider.dart`,
  `lib/data/models/shopping_item_model.dart`, `list_screen.dart`, `lists.dart`
- Test: `test/data/repositories/item_changes_test.dart`, `test/presentation/state/realtime_test.dart`

**Interfaces:**
- SQL: `shopping_items.checked_by uuid`; Trigger `touch_list_on_item_change` (setzt `shopping_lists.updated_at`,
  höchstens einmal pro Minute und Liste).
- Produces:
  - `ShoppingItemModel.checkedBy` (`String?`); `toggleItemChecked` schreibt `checked_by`
  - `sealed class ItemChange` (`ItemInserted(row)`, `ItemUpdated(row)`, `ItemDeleted(id)`),
    `List<ShoppingItemModel> applyRemoteChange(List<ShoppingItemModel> items, ItemChange c)` (Insert unbekannt →
    anhängen, bekannt → ersetzen; Delete unbekannt → nichts)
  - `ItemRepository.subscribeToItemPayloads(String listId, void Function(ItemChange) onChange)` (Filter `list_id`;
    `subscribeToItemChanges` bleibt); `ItemsNotifier` patcht per Payload statt neu zu laden, ignoriert das eigene Echo
    (IDs mit laufendem oder gerade bestätigtem Schreibzugriff), lädt nur nach Rückkehr aus dem Hintergrund > 2 s;
    `OfflineCacheService.cacheListItems` und `WidgetService.updateShoppingListWidget` (B) laufen nach jedem Patch
    weiter wie heute in `_commit`
  - `_touchList`-Aufrufe und die Push-Mitteilung pro Häkchen (`_notifyListMembers` in `toggleItemChecked`) entfallen
    (gebündelte Mitteilungen: Anfrage an B); `sendItemAddedNotification` bleibt als Methode
  - `ListRepository.subscribeToListChanges(void Function(ShoppingListModel? row, String id) onChange)`;
    `ListsNotifier` ohne globalen Artikel-Kanal, patcht Name/Farbe/`updatedAt` aus der Payload,
    `applyCounts(String listId, ItemCounts counts)` (von `ItemsNotifier._commit`); `createList`, `updateList`,
    `deleteList`, `leaveList` optimistisch mit Geräte-ID und Warteschlange (Task 18)
  - `itemProvider` (Task 10) wird in den Zeilen per `Consumer` genutzt (eine Zeile baut nur bei eigener Änderung neu)
  - `class RemoteChangeAnnouncer { RemoteChangeAnnouncer({required void Function(String) announce, DateTime
    Function() now}); void add(String actorName, ItemChange c, String itemName); @visibleForTesting void flush(); }`
    (Timer ruft `flush`): höchstens eine höfliche Ansage pro 3 s; die erste sofort; was in den 3 s auflief: ein
    Ereignis → Einzeltext, mehrere → „Lena hat {n} Artikel geändert“
  - Zeile: von anderen hinzugefügt und jünger als 10 min → `meta` „{Menge} · von {name}“ (+ `semanticExtra`); von
    anderen abgehakt/geändert → `ItemRow(state: ItemRowState.changedByOther, byName:)`
  - eigene Mitgliedschaft entfernt (Payload `list_members` delete für mich) → Liste zeigt „Du bist nicht mehr Mitglied
    von „{name}“.“ (Task 7)
- Texte (DE): `list_live_checked` „{name} hat {item} abgehakt“, `list_live_added` „{name} hat {item} hinzugefügt“,
  `list_live_bundle` „{name} hat {n} Artikel geändert“, `list_from` (Task 6)

- [ ] **Step 1: Tests**

```dart
test('Patches', () {
  final items = KitData.d2().itemsOf(kWeekly);
  expect(applyRemoteChange(items, ItemDeleted('unknown')).length, 12);
  expect(applyRemoteChange(items, ItemInserted(newRow('Kaffee'))).length, 13);
});
test('ein Abhaken = ein Aufruf, kein Neuladen', () async {
  kit.items.calls.clear();
  await notifier.toggleItemChecked(idOf('Avocados'), true);
  kit.items.emitEcho(idOf('Avocados')); await pumpEventQueue();
  expect(kit.items.calls, ['toggleItemChecked']);
});
test('Zähler der Übersicht ohne Listen-Neuladen', () async {
  final before = kit.lists.calls.where((c) => c == 'getUserLists').length;
  await notifier.toggleItemChecked(idOf('Avocados'), true);
  expect(container.read(listByIdProvider(kWeekly))!.uncheckedCount, 3);
  expect(kit.lists.calls.where((c) => c == 'getUserLists').length, before);
});
test('Ansagen gebündelt', () {
  final said = <String>[]; var t0 = DateTime(2026);
  final a = RemoteChangeAnnouncer(announce: said.add, now: () => t0);
  a.add('Lena', ItemUpdated(checkedRow('Butter')), 'Butter'); // sofort
  a.add('Lena', ItemInserted(newRow('Kaffee')), 'Kaffee');    // wartet
  t0 = t0.add(const Duration(seconds: 3)); a.flush();
  expect(said, ['Lena hat Butter abgehakt', 'Lena hat Kaffee hinzugefügt']);
  a.add('Lena', ItemInserted(newRow('Tee')), 'Tee'); a.add('Lena', ItemInserted(newRow('Reis')), 'Reis');
  t0 = t0.add(const Duration(seconds: 3)); a.flush();
  expect(said.last, 'Lena hat 2 Artikel geändert');
});
```

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Owner-Freigabe** anfragen · **Step 6: Commit** `perf(a5): per-list realtime patches and optimistic lists`

---

### Task 20: Präsenz

**Files:**
- Create: `lib/data/repositories/list_presence_repository.dart`, `lib/presentation/screens/lists/state/presence.dart`,
  `lib/presentation/screens/lists/widgets/presence_row.dart`
- Modify: `list_screen.dart`, `shopping_mode_screen.dart`, `share_list_screen.dart`, `all_lists_screen.dart`,
  `lists.dart`
- Test: `test/presentation/screens/lists/presence_test.dart`

**Interfaces:**
- Produces:
  - `enum PresenceMode { viewing, shopping }`, `class PresenceEntry { userId, displayName, avatarUrl, mode, store,
    since }`, `abstract class ListPresenceSession { Stream<List<PresenceEntry>> get others; Future<void>
    track(PresenceMode mode, {String? store}); Future<void> leave(); }`,
    `ListPresenceRepository.instance.open(String listId, PresenceEntry me) → ListPresenceSession` (Supabase Realtime
    Presence, Kanal `presence:list:<id>`)
  - `listPresenceRepositoryProvider` (im Kit überschrieben), `listShoppersProvider` =
    `StreamProvider.autoDispose.family<List<PresenceEntry>, String>` (nur `shopping`, ohne mich),
    `ShoppingPresenceController` (Einkaufsmodus: Betreten → `track(shopping)`, Verlassen und Abschluss → `leave`,
    App > 5 min im Hintergrund → `leave`, Rückkehr im Modus → wieder `track`; `setOffline(bool)` aus
    `isOfflineProvider`: offline pausiert, online wieder `track`)
  - `String? presenceText(List<PresenceEntry> shoppers, {String? store, required bool inShoppingMode,
    required String Function(String key, {Map<String, String>? params}) tr})`
  - `PresenceRow({required String listId, bool inShoppingMode = false})`: `Avatar` 24 + `PresenceDot` (pulsiert
    einmal, Reduce Motion statisch) + Text; nichts, wenn keiner einkauft
- Texte (DE): `list_presence_one` „{name} kauft gerade ein“, `list_presence_one_store` „{name} kauft gerade bei
  {store} ein“, `list_presence_two` „{a} und {b} kaufen gerade ein“, `list_presence_many` „{a} und {n} weitere kaufen
  gerade ein“, `list_presence_mode` „{name} kauft gerade mit ein“, `list_presence_member` „kauft gerade ein“
- Orte: Liste unter der Metazeile; Einkaufsmodus (X) unter der Metazeile; Übersicht: Unterzeile geteilter Listen
  wechselt zu „{name} kauft gerade ein“ (Kanäle nur für `isShared`-Listen); Teilen-Screen bei Mitgliedern.

- [ ] **Step 1: Tests**

```dart
test('Präsenz-Text', () {
  String tr(String k, {Map<String, String>? params}) => AppTranslations.get(k, 'de', params: params);
  expect(presenceText([lena], store: 'Lidl', inShoppingMode: false, tr: tr), 'Lena kauft gerade bei Lidl ein');
  expect(presenceText([lena], inShoppingMode: true, tr: tr), 'Lena kauft gerade mit ein');
  expect(presenceText([lena, max], inShoppingMode: false, tr: tr), 'Lena und Max kaufen gerade ein');
  expect(presenceText([], inShoppingMode: false, tr: tr), isNull);
});
testWidgets('Lebenszyklus im Einkaufsmodus', (t) async { // Fake-Zeit von testWidgets
  final s = FakePresenceSession(); final c = ShoppingPresenceController(session: s);
  c.enter(); expect(s.mode, PresenceMode.shopping);
  c.didChangeAppLifecycleState(AppLifecycleState.paused); await t.pump(const Duration(minutes: 5));
  expect(s.left, isTrue);
  c.didChangeAppLifecycleState(AppLifecycleState.resumed); expect(s.mode, PresenceMode.shopping);
  c.setOffline(true); expect(s.left, isTrue); // offline pausiert
  c.setOffline(false); expect(s.mode, PresenceMode.shopping);
  c.dispose();
});
testWidgets('Zeile in der Liste', (t) async {
  await pumpLists(t, location: '/lists/l1', overrides: [shoppersOverride(kWeekly, [lena])]);
  expect(find.text('Lena kauft gerade ein'), findsOneWidget);
});
```
`layoutMatrix('PresenceRow', (_) => listsScope(const PresenceRow(listId: kWeekly), overrides:
[shoppersOverride(kWeekly, [lena, max, mia])]))`.

- [ ] **Step 2:** → FAIL · **Step 3:** umsetzen · **Step 4:** → PASS, `dart analyze` 0/0
- [ ] **Step 5: Commit** `feat(a5): presence on shared lists`

---

### Task 21: Slots nach S4

**Voraussetzung:** Step 1–4 sobald B's P0.3-Stubs auf `main` liegen
(`git cat-file -e origin/main:lib/presentation/widgets/article_image.dart`); Step 5 nach S4 in `status-B.md`.

**Files:**
- Modify: `lib/presentation/screens/lists/widgets/list_slots.dart`, `shopping_trip_completion.dart`,
  `docs/redesign/status-A.md`
- Test: `test/presentation/screens/lists/slots_test.dart`

**Interfaces:**
- Consumes (B, Vertrag 3.3 und `status-A.md` Anfragen 2/4 sowie Task 0 Step 5): `StoreChip(listId:)`,
  `OfferSuggestionsBar(listId:, query:)`, `ItemOfferBadge(listId:, item:)`, `ListOfferSummary(listId:)`,
  `ArticleImage(item:)` (A umhüllt mit `SizedBox.square(size)` + `ClipRRect`, bis B `size:` liefert),
  `openCheckoutFlow(context, listId)`, `offersHiddenForListProvider(listId)`, `setOffersHiddenForList(listId,
  hidden)`, `offersRemoteEnabledProvider`, `storeForListProvider(listId)`; je nach Lieferung `ItemOfferCard`,
  `ListOfferCountBadge`, `WeeklyOffersRow`, `OpenSplitsRow`, `beforeFirstShare` (fehlt eines, bleibt der Slot leer)
- `ListSlots` ruft nur noch B; `offersMenuItems` → „Angebote für diese Liste ausblenden“/„… einblenden“ nur mit Modul;
  `offersToggleRow` → `ToggleRow(title: 'Angebote in dieser Liste', value:, onChanged:)`; `storeName` aus
  `storeForListProvider`; `openCheckout` → `openCheckoutFlow` (liefert B `undo()`, bekommt der Toast „Einkauf
  gespeichert“ „Widerrufen“); `completeShoppingTrip` entfällt (Datei bleibt bis Task 22).

- [ ] **Step 1: Tests**

```dart
testWidgets('Modul aus: keine Lücke', (t) async {
  await pumpLists(t, location: '/lists/l1', offersModule: false);
  final off = t.getTopLeft(find.byKey(const ValueKey('aisle-fruits_vegetables'))).dy;
  await pumpLists(t, location: '/lists/l1', overrides: [offersRemoteEnabledProvider.overrideWithValue(true),
      emptyOfferDataOverride]); // emptyOfferDataOverride: testlokal, B-Provider ohne Daten
  expect(t.getTopLeft(find.byKey(const ValueKey('aisle-fruits_vegetables'))).dy, off);
});
testWidgets('Mehr-Menü ohne Angebots-Eintrag bei Modul aus', (t) async {
  await pumpLists(t, location: '/lists/l1', offersModule: false);
  await t.tap(find.bySemanticsLabel('Mehr')); await t.pumpAndSettle();
  expect(find.textContaining('Angebote für diese Liste'), findsNothing);
});
```

- [ ] **Step 2:** → FAIL · **Step 3:** `ListSlots` umstellen · **Step 4:** → PASS, `layoutMatrix` der Screens aus
  Tasks 6, 7, 10, 11 mit Slots, `dart analyze` 0/0, Commit `feat(a5): B slots in lists`
- [ ] **Step 5 (nach S4):** Simulator mit echten Angebotsdaten: Liste, Artikel, Einkaufsmodus, Übersicht; Screenshots
  in `status-A.md`; Funde als Anfrage an B.

---

### Task 22: Aufräumen und Abschluss

**Files:**
- Delete (nach `grep`, dass niemand mehr importiert): `lib/presentation/screens/lists/list_detail_screen.dart`,
  `list_settings_screen.dart`, `category_order_screen.dart`, `list_activities_screen.dart`,
  `widgets/{list_item_tile,list_category_section,list_drag_controller,list_detail_parts,list_detail_menu,share_list_dialog,attachment_sheet,import_review_sheet,add_item_composer}.dart`,
  `lib/data/services/list_activity_service.dart`, `lib/data/models/list_activity.dart`,
  `lib/core/constants/list_background_gradients.dart`, `test/attachment_sheet_test.dart`,
  `test/screens/lists/add_item_composer_test.dart` (nur wenn `AddItemAccessory` die A3-Matrix selbst prüft)
- Move: `PaperPrimaryButton` aus `widgets/item_form_dialog.dart` unverändert nach
  `lib/presentation/widgets/common/paper_primary_button.dart`, solange Login/Onboarding ihn nutzen; dann
  `item_form_dialog.dart` löschen
- Modify: `list_repository.dart`, `lists_provider.dart` (`@Deprecated` an `saveBackground`, `reorderLists`),
  `shopping_trip_completion.dart` (löschen, wenn Task 21 fertig), `lists.dart` (verwaiste `list_*`-Schlüssel nur
  entfernen, wenn kein B-Code sie liest), `docs/redesign/status-A.md`

- [ ] **Step 1:** `grep -rn "Paper\|showModalBottomSheet\|showAppBottomSheet\|Icons\." lib/presentation/screens/lists`
  → nur B-Dateien (`offer_*`, `item_offer_*`, `zip_code_sheet`, `checkout_store_sheet`, `list_price_summary_bar`)
- [ ] **Step 2:** Löschen/Verschieben, `dart analyze` 0/0, `flutter test` grün
- [ ] **Step 3:** Texte: alle neuen `list_*` (DE/EN) mit `design:ux-copy`, dann `humanizer`
- [ ] **Step 4:** `superpowers:verification-before-completion`: `flutter test`, `df -h /System/Volumes/Data`,
  `flutter build ios --simulator --debug`, Simulator-Screenshots (390 hell/dunkel, 320 AX5) von Übersicht, Liste,
  Artikel, Einkaufsmodus, Teilen, Beitreten, Listen-Info, Reihenfolge, Import-Prüfung; `idiotensicher-testen` für
  Hinzufügen und Teilen; `superpowers:requesting-code-review`
- [ ] **Step 5:** `status-A.md`: A5 erledigt mit Belegen (Testläufe, Screenshots); Stand der Anfragen (a)–(m) aus
  Task 0 Step 5 nachtragen, offene bleiben als Anfrage stehen.
- [ ] **Step 6: Commit** `chore(a5): remove replaced list screens`, pushen, „Jannis kann pullen“
