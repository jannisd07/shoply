# A4 Home („Für dich“) – Detailplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Der Home-Tab sieht aus wie das D2-Artboard „FuerDich“, in der Reihenfolge der Owner-Entscheidung vom 07.11.2026. A baut die Hülle, die Reihenfolge, den Modul-Filter, die Zustände und die A-Abschnitte. Teil B füllt seine Abschnitte über einen synchronen Slot-Vertrag; bis dahin stehen dort Platzhalter, aber nur im Debug-Build.

**Architecture:** Der Vertrag liegt in `lib/core/modules/home_slots.dart`: Riverpod-Provider mit leerem Standardwert, die B in `main.dart` per `overrideWith` belegt. Damit braucht es keine Stubs, A importiert keine B-Datei, und B meldet synchron aus dem Cache, ob ein Abschnitt Inhalt hat. Reine Funktionen in `home_nudge_card_order.dart` (Name aus Vertrag 3.3) bestimmen Abschnitte, Kacheln und Abstände. Ein Notifier hält die Auswahl beim Öffnen fest, damit beim Lesen nichts springt. `HomeScreen` ist ein `CustomScrollView` mit einem Sliver je Abschnitt. Die Avo-Figurenregel liest `SliverConstraints.precedingScrollExtent` im selben Layout-Durchlauf, ohne Nachmessung.

**Tech Stack:** Flutter (lokal 3.44.8), Riverpod 2.6 (`ProviderFamily.overrideWith`), GoRouter 13 (`StatefulShellRoute`), `intl` 0.20, `shared_preferences`.

**Spec:**
- `docs/redesign/status-A.md`, „Festlegungen des Owners (07.11.2026)“: Home = D2 „Für dich“ wie gezeichnet. Das ist **verbindlich** und ersetzt „Startseite = Liste von heute“.
- D2-Artboard `project/D2-FuerDich.dc.html` im Artifact FKDP5yDZnBeGzfn6HH19dU: Maße, Zeilennummern unten = „D2 Z.“.
- `docs/redesign/konzept/10-heute.md`: 10.3.3 (Tipp-Texte, Ränge), 10.3.4 (Stabilität), 10.9 und 10.11 (Zustände), E10-16 (Speicher je Konto). Die Optik dort ist überholt, die Home-Struktur aus 10.1 ebenfalls.
- `docs/redesign/arbeitsteilung.md` Vertrag 3.3; `docs/superpowers/plans/2026-11-07-teil-a-a2-fundament.md` (Bausteine).
- **Prompt A4 und Digest 1–3 nach der Owner-Entscheidung:** „1–2 Hinweise“ = Spar-Hinweis in der Avo-Karte + Tipp von Avo (Task 7, 10); Fortschritt = Ring in „Weiter einkaufen“ und `ListRow` (Task 8, 9); Listen-Umschalter = Top-Listen + „Alle“ (Task 9). **Nicht in A4:** Präsenz (A5 Task 20, erscheint über `ListRow`), Erste-Liste-Vorschläge, leere Liste, „Alles erledigt“, „n Änderungen warten“ (A5), Kosten-teilen-Vorschlag F-15 (A5 Teilen), Pro-Hinweis nach dem Aha-Moment (A9).

## Global Constraints

- Reihenfolge wie gezeichnet: Avo-Karte → Dein {Monat} → Ausgaben im Vergleich → Sparziel → Kalorien heute → Für dich (Weiter einkaufen, Nochmal kaufen, Angebote, Wasser heute) → Top-Listen → Letzte Einkäufe → Heute kochen → Tipp von Avo.
- Module blenden ihre Teile ohne Lücke aus:
  - `offers`: Spar-Hinweis, Sparziel, Angebote-Kachel, Chip „Was ist im Angebot?“
  - `calories`: Kalorien heute, Wasser-Kachel
  - `mealPlan`: Heute kochen (`released: false` zählt als aus)
  - `avo`: Frag-Feld, Chips, Avo-Überzeile, Tipp von Avo
- Keine Bottom-Sheets, halbhohen Modals, Drawer oder Schieberegler. „Anpassen“ ist ein Vollbild-Push. Erlaubt sind Pull-down-Menüs und zentrierte Dialoge.
- Avo erscheint nur als `AvoFigure`, höchstens eine pro Bildschirmhöhe. Ab AX1 gibt es auf Home keine Figur, und nie steht eine neben Geld-Problemen, Fehlern oder Offline-Hinweisen. Kein Profil-Avatar im Kopf.
- Nur A-Dateien ändern (`bash docs/redesign/owner.sh <pfad>`, vor jedem Commit `bash docs/redesign/check-ownership.sh A`). B-Inhalte kommen nur über `home_slots.dart`.
- D2-Einzelmaße stehen als private Konstante mit Kommentar `// D2`, sonst nur Tokens aus `lib/core/design/design.dart`. Text bekommt nie eine feste Höhe, nur `minHeight`.
- Jeder Baustein und jeder Abschnitt hat einen Widget-Test und `layoutMatrix` (320–440 pt, 1,0–3,1×, fett, dunkel, Kontrast).
- Neue Texte nur als `home_`-Schlüssel in `lib/core/localization/translations/home.dart` (DE und EN). Zahlen, Daten und Monate über `intl`. Spar-Texte im Pflicht-Wortlaut aus Plan 8 („in deiner Region“), kein Marktvergleich: Der D2-Chip „Wo ist es günstiger?“ entfällt.
- `dart analyze` 0/0, `pubspec.lock` nicht committen, Branch `feature/a-home`.

## Review Focus

1. **Frisches Konto** ohne Listen und ohne B-Daten: Home zeigt Kopf, Avo-Karte mit Standardtext, „Noch keine Liste“ mit Aktion und einen Tipp. Kein leerer Bildschirm, kein Spinner. → Task 12, Test `fresh account`.
2. **Modul wird in einem anderen Tab ausgeschaltet**, während Home offen ist: Der Abschnitt verschwindet sofort und ohne Lücke. Nach dem Wiedereinschalten erscheint er erst beim nächsten Öffnen. → Task 2 und Task 12.
3. **Zeitgrenzen bei offener App:** Der Gruß wechselt um 11:00 und 18:00. Am Monatsersten steht „Dein Dezember“, sofern kein Monat gewählt ist. → Task 1 (`homeMonthOf`) und Task 6.
4. **Lange Namen und Englisch bei 320 pt und AX5** (Name „Maximiliane-Josephine“, Liste „Wocheneinkauf für Oma und Opa“): Alles bricht um, nichts wird abgeschnitten. → `layoutMatrix` in Task 6, 8 und 9.
5. **Frag-Feld:** Leere Eingabe oder nur Leerzeichen bewirkt nichts. Doppeltes Senden oder ein Doppeltipp auf einen Chip navigiert nur einmal. Nach dem Senden ist das Feld leer. → Task 7.

---

## Voraussetzungen

- **A2 Task 3** (Komponenten Phase 2) ist gemergt. A4 ruft daraus nur auf:
  - `ListRow`: D2-Zeile mit Bild oder Farbfläche 44, Name, „n offen · mit Lena“, Avataren 24, Ring 28 und Chevron
  - `showAvoMenu`/`AvoMenuItem` (Pull-down)
  - `RecipeHeroCard` (für B)
- **A2 Task 5:** Home ist Branch 0, `/avo` ist der Avo-Tab.
- **A5 (optional):** `RoutePaths.listJoin`. Fehlt es beim Bau von Task 9, entfällt dort „Liste beitreten“, und A5 ergänzt es.
- **Schon vorhanden und genutzt:**
  - Design: `AppButton.primary/plain`, `GlassIconButton`, `GlassToolbar` (+`topOffset`), `ScrollEdgeFade`, `AvoFigure(pose:, size:)`, `AvoIcon`/`AvoIcons`, `EmptyState(title:, message:, actionLabel:, onAction:, icon:)`, `StatusRow(kind:, text:, actionLabel:, onAction:)`, `SkeletonSection(rows:, loadingLabel:)`, `InsetSection`, `ToggleRow(title:, value:, onChanged:)`, `ProgressRing(value:, size:, strokeWidth:, semanticLabel:, semanticValue:)`, `ProgressLine`, `ChipRow(chips:)`, `PressableScale`, `ShellInsets.bottom`
  - Daten und Zustand: `moduleEnabledProvider`, `appModulesProvider`, `listsNotifierProvider`, `lastAccessedListProvider`, `currentUserProvider`, `authUserIdProvider`, `isOfflineProvider` (B, nur lesen)
  - Routen und Tests: `RoutePaths`, `layoutMatrix`/`layoutHarness`/`LayoutCase`

## Anfrage-Liste an Teil B (Inhalts-Regeln; der Mechanismus steht in `prompt-b-vorrang.md` Stufe 2, siehe Task 1)

**Mechanik:**
- A definiert alle Provider unten in `lib/core/modules/home_slots.dart` mit leerem Standard.
- B belegt sie in einer eigenen Datei (Vorschlag `lib/presentation/state/home_slots_b.dart` mit `final List<Override> bHomeOverrides`) und hängt die Liste in `main.dart` an: `ProviderScope(overrides: bHomeOverrides)`.

**Regeln für jeden Slot:**
- Er liefert **synchron aus dem kontobezogenen Cache** ein `HomeSlotContent` oder `null`. `null` gilt bei Modul aus, Kill-Switch, fehlenden Daten oder unbekanntem Pro-Status.
- A prüft das Modul zusätzlich. A setzt 16 pt Seitenrand und den Abstand oben; `builder` füllt die Breite dazwischen und zeichnet seine Karte selbst mit A-Bausteinen (`HomeCard`, `HomeSectionHeader`, `ForYouTile`, `AppButton`, `ProgressRing/ProgressLine(color:)`, `RecipeHeroCard`).
- Jeder Builder besteht `layoutMatrix`.
- Ein zuvor leerer Slot erscheint erst beim nächsten Öffnen; das regelt A.

| Slot | D2 Z. | Modul | `null`, wenn | Inhalt und Regeln |
|---|---|---|---|---|
| `savingsHint` | 66–72 | offers + Kill-Switch | Liste ohne Markt, keine echte PLZ, weniger als 2 Angebote | ohne Karte (A zeichnet Karte, Figur, Überzeile): Titel `title3` 700, Satz `subhead`, `AppButton.primary(icon: tag)` „Angebote ansehen“ → `/offers/list/:listId`; Wortlaut nach Plan 8 |
| `month` | 90–114 | – | kein Einkauf mit Betrag in `homeMonthOf(ref.watch(homeMonthProvider), now)` | `HomeCard(tone: HomeCardTone.soft)`, „Dein {Monat}“, 3 Spalten, ab AX1 gestapelt; „Gespart“ nur mit offers |
| `spendingComparison` | 117–136 | – | weniger als 2 Monate mit Beträgen | `HomeCard`, Titel als 44-pt-Link → `/history`; 6 Balken, unter 350 pt 4, ab AX1 als Textliste; Diagramm ist ein VoiceOver-Element |
| `savingsGoal` | 139–153 | offers | kein Ziel gesetzt | `ProgressLine(color:)`; Titel ohne „mit Avo“, wenn Modul avo aus |
| `caloriesToday` | 156–196 | calories | kein Ziel | `ProgressRing(size: 112, strokeWidth: 12, color: colors.calorie)`, ab AX1 über den Makros; CTA „Mahlzeit hinzufügen“ |
| `restockTile` | 220–240 | – | weniger als 2 Einkäufe oder keine Vorschläge | `ForYouTile`; Plus fügt alle über `ItemRepository.addItems` hinzu, `AvoToast` mit `undoAddItems` |
| `offersTile` | 242–251 | offers + Kill-Switch | keine Angebote im Markt der Liste | `ForYouTile`; Titel nach Plan 8 („Im Angebot bei Lidl“, „in deiner Region“), nie „in der Nähe“ |
| `waterTile` | 253–271 | calories | Wasser nicht aktiv | `ForYouTile`; Tropfen als ein Element „5 von 8 Gläsern“ |
| `recentTrips` | 324–369 | – | kein Einkauf | `HomeSectionHeader('Letzte Einkäufe', 'Alle anzeigen' → /history)` + `HomeCard` mit höchstens 3 Zeilen |
| `cookToday` | 372–392 | mealPlan | kein Rezept für heute | `HomeSectionHeader('Heute kochen', 'Alle' → RoutePaths.recipesPlanSegment)` + `RecipeHeroCard`; „Fehlende n auf die Liste“ über `addItems` |

**Weitere Anfragen:**
1. `homeTipCandidatesProvider`: Kandidaten aus K10 10.3.3, Rang 2–8 (Markt am Standort, Plan, Kalorien 16–21 Uhr, Region fehlt, Beträge, Einkauf teilen, Prospekt). Der Text kommt fertig übersetzt; `onAction` führt aus, mit `AvoToast` und Rückgängig, wo das geht. Bei Geld gilt `allowFigure: false`. `kind` ist die Hinweis-Art (`'plan'`, `'calories'`, `'split_owed'` …); „Nicht mehr zeigen“ blendet die ganze Art aus.
2. `homeRefreshProvider` lädt alle Home-Caches von B neu (Ziehen zum Aktualisieren).
3. `homeOffersLiveProvider` = Modul offers **und** Kill-Switch.
4. `avoVoiceAvailableProvider` = `true`, sobald `RoutePaths.avoVoice` (`/avo/voice`) registriert ist.
5. `buildAvoRoot` liest `state.uri.queryParameters['q']` und schickt die Frage genau einmal als Nutzer-Nachricht; dieselbe URI wird nicht doppelt geschickt.
6. **Alte Home-Karten:** `avo_nudge_card`, `personal_flyer_card`, `calorie_recipe_nudge_card`, `pending_splits_banner`, `price_comparison_nudge_card` und `split_trip_nudge_card` zeigt A ab A4 nicht mehr. B überführt sie in Slots oder Kandidaten oder löscht sie. A löscht `home/widgets/nudge_card.dart`, sobald keine B-Datei sie mehr importiert; bitte dann melden.
7. `WidgetService.syncCredentialsFromSession()` bitte in den Auth-Listener in `main.dart` übernehmen. A entfernt danach den Aufruf aus Home.

## Texte (Entwurf; Task 13 prüft sie mit `design:ux-copy` und `humanizer`)

| Schlüssel | DE | EN |
|---|---|---|
| `home_greeting_morning` / `_day` / `_evening` | Guten Morgen/Tag/Abend, {name} | Good morning/afternoon/evening, {name} |
| (ohne Namen: vorhandene `greeting_morning/_day/_evening`) | | |
| `home_period_button` | Zeitraum wählen | Choose period |
| `home_avo_kicker` | Avo · Dein Einkaufshelfer | Avo · Your shopping helper |
| `home_savings_kicker` | Sparen | Savings |
| `home_avo_title_default` | Was brauchst du heute? | What do you need today? |
| `home_avo_body_default` | Frag mich nach Rezepten, Listen oder Ideen fürs Essen. | Ask me about recipes, lists or meal ideas. |
| `home_avo_ask_placeholder` / `_ask_label` | Frag Avo … / Frag Avo | Ask Avo … / Ask Avo |
| `home_avo_dictate` | Diktieren | Dictate |
| `home_avo_chip_cook` / `_list` / `_offers` | Was koche ich heute? / Liste für {weekday} / Was ist im Angebot? | What should I cook today? / List for {weekday} / What's on offer? |
| `home_for_you` / `home_customize` | Für dich / Anpassen | For you / Customize |
| `home_continue_shopping` | Weiter einkaufen | Keep shopping |
| `home_progress_done` | {done} von {total} erledigt | {done} of {total} done |
| `home_top_lists` / `home_all` | Top-Listen / Alle | Top lists / All |
| `home_first_list_title` / `_body` / `_action` / `_name` | Noch keine Liste / Leg eine Liste an und schreib auf, was du brauchst. / Liste anlegen / Einkaufsliste | No list yet / Create a list and add what you need. / Create list / Shopping list |
| `home_lists_loading` | Listen werden geladen | Loading lists |
| `home_lists_error` | Deine Listen konnten nicht geladen werden. | Your lists couldn't be loaded. |
| `home_lists_offline` | Offline. Deine Listen erscheinen, sobald du wieder online bist. | You're offline. Your lists appear once you're back online. |
| `home_offline` | Offline. Änderungen werden gespeichert, sobald du wieder online bist. | You're offline. Changes are saved once you're back online. |
| `home_tip_kicker` / `home_tip_got_it` | Tipp von Avo / Verstanden | Tip from Avo / Got it |
| `home_tip_quantity` | Schreib „2 Milch“, dann steht die Menge gleich dabei. | Type "2 milk" and the amount is added too. |
| `home_tip_share` | Teile die Liste, dann seht ihr, wer gerade einkauft. | Share the list to see who's shopping right now. |
| `home_tip_hide_today` / `_never` / `_hidden` | Heute ausblenden / Nicht mehr zeigen / Tipp ausgeblendet | Hide for today / Don't show again / Tip hidden |
| `home_customize_reset_tips` | Ausgeblendete Tipps wieder zeigen | Show hidden tips again |
| (Beitreten: `list_join` aus A5, Rückgängig: `common_undo`) | | |
| `home_customize_title` / `_sections` / `_footer` | Startseite anpassen / Abschnitte / Weitere Bereiche schaltest du in den Einstellungen unter „Module“ ein. | Customize Home / Sections / Turn on more areas in Settings under "Modules". |
| `home_section_<HomeSection.name>` | Avo-Karte (Modul avo aus: `home_section_savings_hint` „Spar-Hinweis“), Monatsüberblick, Ausgaben im Vergleich, Sparziel, Kalorien heute, Für dich, Top-Listen, Letzte Einkäufe, Heute kochen, Tipp von Avo | Avo card (Savings tip), Month overview, Spending compared, Savings goal, Calories today, For you, Top lists, Recent trips, Cook today, Tip from Avo |
| `home_tile_<ForYouTileKind.name>` | Weiter einkaufen, Nochmal kaufen, Angebote, Wasser heute | Keep shopping, Buy again, Offers, Water today |

---

### Task 1: Slot-Zuordnung zu den B-Abschnitten (Integrator-Entscheidung 08.11.)

> **Geändert gegenüber dem Entwurf:** Der Vertrag mit B steht bereits in `docs/redesign/prompt-b-vorrang.md` Stufe 2
> (gepusht, für B verbindlich): B liefert die Home-Abschnitte als **Widgets** plus **synchrone
> `…HasContentProvider`** in `lib/presentation/widgets/slots/b_slots.dart`. Es gibt deshalb keine Provider-Overrides
> und keine A-Datei `lib/core/modules/home_slots.dart`; A ordnet nur zu. Die „Anfrage-Liste an Teil B“ oben gilt nur
> noch für die Inhalte (D2-Zeilen, Bedingungen, AX-Regeln) und wird als Ergänzung zu Stufe 2 in `status-A.md`
> eingetragen.

**Files:**
- Create: `lib/presentation/screens/home/home_slots.dart`
- Modify: `lib/routes/route_paths.dart`, `docs/redesign/status-A.md`
- Test: `test/presentation/screens/home/home_slots_test.dart`, `test/routes/app_routes_test.dart`

**Voraussetzung:** `b_slots.dart` ist in `main` (B, Stufe 2). Fehlt es noch, zuerst Task 2–4 bauen.

**Interfaces:**
- Consumes (B, `b_slots.dart`): `HomeSavingsHint`, `HomeMonthCard`, `HomeSpendingComparison`, `HomeSavingsGoal`,
  `HomeCaloriesToday`, `HomeRestockTile`, `HomeOffersTile`, `HomeWaterTile`, `HomeRecentTrips`, `HomeCookToday` und je
  `home…HasContentProvider` (`Provider<bool>`).
- Produces:
```dart
enum HomeSlot { savingsHint, month, spendingComparison, savingsGoal, caloriesToday,
  restockTile, offersTile, waterTile, recentTrips, cookToday;
  AppModule? get module;              // savingsHint/savingsGoal/offersTile → offers; caloriesToday/waterTile → calories; cookToday → mealPlan; sonst null
  Widget get widget;                  // das B-Widget
  ProviderListenable<bool> get hasContent; } // der B-Provider
bool homeSlotVisible(WidgetRef ref, HomeSlot slot); // Modul an (offers zusätzlich offersAvailableProvider) && hasContent
// Tipps von A (Konzept-Tipps, Pro nach Aha, Kosten-teilen-Vorschlag):
@immutable class HomeTipCandidate { … wie im Entwurf, inkl. kind … }
final homeTipCandidatesProvider = Provider<List<HomeTipCandidate>>((ref) => const []);
final homeMonthProvider = StateProvider<DateTime?>((ref) => null);
DateTime homeMonthOf(DateTime? chosen, DateTime now);
// RoutePaths:
static String avoAsk(String question); // Uri(path: avo, queryParameters: {'q': question})
static const avoVoice = '/avo/voice';
static const homeCustomize = '/home/customize';
```

- [ ] **Step 1: Write the failing tests**
```dart
test('slot modules', () {
  expect(HomeSlot.offersTile.module, AppModule.offers);
  expect(HomeSlot.waterTile.module, AppModule.calories);
  expect(HomeSlot.cookToday.module, AppModule.mealPlan);
  expect(HomeSlot.month.module, isNull);
});
testWidgets('a slot shows only with module on and content', (tester) async {
  // ProviderScope overrides: moduleStoreProvider (offers off), homeMonthHasContentProvider true,
  // homeOffersTileHasContentProvider true → month visible, offersTile hidden.
});
test('homeMonthOf follows the calendar unless a month is chosen', () {
  expect(homeMonthOf(null, DateTime(2026, 12, 1, 0, 5)), DateTime(2026, 12));
  expect(homeMonthOf(DateTime(2026, 10), DateTime(2026, 11, 7)), DateTime(2026, 10));
});
test('avoAsk carries the question', () {
  final uri = Uri.parse(RoutePaths.avoAsk('Was koche ich heute?'));
  expect(uri.path, RoutePaths.avo);
  expect(uri.queryParameters['q'], 'Was koche ich heute?');
});
```
- [ ] **Step 2:** Tests ausführen → FAIL (Datei fehlt).
- [ ] **Step 3:** `home_slots.dart` und die drei `RoutePaths`-Einträge anlegen.
- [ ] **Step 4:** Tests wiederholen → PASS.
- [ ] **Step 5:** `status-A.md`: Inhalts-Regeln aus „Anfrage-Liste an Teil B“ als Ergänzung zu Stufe 2 eintragen.
- [ ] **Step 6: Commit**
```bash
bash docs/redesign/check-ownership.sh A && dart analyze
git commit -m "feat(a4): map Home sections to Teil B slots (home_slots.dart, avoAsk route)"
```

---

### Task 2: Abschnitte, Kacheln, Abstände, stabile Auswahl (reine Funktionen)

**Files:**
- Rewrite: `lib/presentation/screens/home/home_nudge_card_order.dart`
- Modify: `lib/presentation/screens/home/home_screen.dart` (Kartenschleife und `_homeNudgeCard` raus)
- Modify (nur Kommentare, die auf die alte Kartenreihenfolge verweisen; Onboarding-Prioritäten ordnen Home nicht mehr, K-22): `lib/core/constants/app_priorities.dart`, `lib/presentation/screens/onboarding/widgets/onboarding_priorities_page.dart`, `lib/presentation/screens/recipes/recipe_personalization.dart`
- Test: `test/home_nudge_card_order_test.dart` (ersetzt)

**Interfaces:**
- Consumes: `HomeSlot`, `HomeSlot.module` (Task 1).
- Produces:
```dart
enum HomeSection { avoCard, month, spendingComparison, savingsGoal, caloriesToday,
  forYou, topLists, recentTrips, cookToday, tip; HomeSlot? get slot; } // month..caloriesToday, recentTrips, cookToday → gleichnamiger Slot
enum ForYouTileKind { continueShopping, restock, offers, water; HomeSlot? get slot; }
class HomeLayoutInput { const HomeLayoutInput({required this.moduleOn, required this.filledSlots,
  this.hidden = const {}, this.hiddenTiles = const {}, required this.hasContinueShopping, required this.hasTip});
  final bool Function(AppModule) moduleOn; final Set<HomeSlot> filledSlots;
  final Set<HomeSection> hidden; final Set<ForYouTileKind> hiddenTiles;
  final bool hasContinueShopping; final bool hasTip; }
List<HomeSection> homeSections(HomeLayoutInput input);
List<ForYouTileKind> forYouTiles(HomeLayoutInput input);
double homeGapBefore(HomeSection? previous, HomeSection next, {required bool avoFigure});
List<HomeSection> stableHomeSections({required List<HomeSection> live, required Set<HomeSection> openedWith});
```
**Regeln:**
- Ein Slot zählt, wenn er in `filledSlots` ist und (`slot.module == null` oder `moduleOn(module)`).
- `avoCard` erscheint bei `moduleOn(avo)` oder wenn `savingsHint` zählt.
- `forYouTiles`: `continueShopping` bei `hasContinueShopping`, die anderen, wenn ihr Slot zählt; Reihenfolge wie `ForYouTileKind.values`.
- `forYou` erscheint, wenn mindestens eine Kachel da ist.
- `topLists` erscheint immer (Zustände im Abschnitt).
- `tip` erscheint bei `moduleOn(avo) && hasTip`.
- Danach `hidden` bzw. `hiddenTiles` abziehen.
- **Abstände:** erster Abschnitt `avoCard` mit Figur 40 (`// D2`: Avo ragt 34 hinaus); innerhalb der Gruppen {month, spendingComparison, savingsGoal} und {cookToday, tip} `AvoSpacing.m`; sonst `AvoSpacing.section`.
- **`stableHomeSections`** gibt `live` ohne die Abschnitte zurück, die nicht in `openedWith` sind. Wegfallendes verschwindet also sofort, Neues wartet auf das nächste Öffnen.

- [ ] **Step 1: Write the failing tests** (Hilfsfunktion `_input({...})` mit allen Slots gefüllt und allen Modulen an)
```dart
test('order as drawn when everything has content', () => expect(homeSections(_input()), HomeSection.values));
test('calories off removes calories and water without gaps', () {
  final i = _input(moduleOn: (m) => m != AppModule.calories);
  expect(homeSections(i), isNot(contains(HomeSection.caloriesToday)));
  expect(forYouTiles(i), [ForYouTileKind.continueShopping, ForYouTileKind.restock, ForYouTileKind.offers]);
});
test('avo off: no tip; avo card only with a savings hint', () {
  expect(homeSections(_input(moduleOn: (m) => m != AppModule.avo)), allOf(contains(HomeSection.avoCard), isNot(contains(HomeSection.tip))));
  expect(homeSections(_input(moduleOn: (m) => m != AppModule.avo && m != AppModule.offers)), isNot(contains(HomeSection.avoCard)));
});
test('unreleased meal plan counts as off', () {
  final modules = AppModulesState(choices: AppModulesState.onboardingDefaults);
  expect(homeSections(_input(moduleOn: modules.isEnabled)), isNot(contains(HomeSection.cookToday)));
});
test('core slots ignore module switches', () => expect(homeSections(_input(moduleOn: (_) => false)), containsAll([HomeSection.month, HomeSection.recentTrips, HomeSection.topLists])));
test('user-hidden sections and tiles go', () {
  final i = _input(hidden: {HomeSection.month}, hiddenTiles: {ForYouTileKind.water});
  expect(homeSections(i), isNot(contains(HomeSection.month)));
  expect(forYouTiles(i), isNot(contains(ForYouTileKind.water)));
});
test('no tiles, no Für dich', () => expect(homeSections(_input(filledSlots: {}, hasContinueShopping: false)), isNot(contains(HomeSection.forYou))));
test('D2 rhythm', () {
  expect(homeGapBefore(null, HomeSection.avoCard, avoFigure: true), 40);
  expect(homeGapBefore(null, HomeSection.month, avoFigure: false), AvoSpacing.section);
  expect(homeGapBefore(HomeSection.month, HomeSection.spendingComparison, avoFigure: true), AvoSpacing.m);
  expect(homeGapBefore(HomeSection.savingsGoal, HomeSection.caloriesToday, avoFigure: true), AvoSpacing.section);
  expect(homeGapBefore(HomeSection.cookToday, HomeSection.tip, avoFigure: true), AvoSpacing.m);
  expect(homeGapBefore(HomeSection.recentTrips, HomeSection.tip, avoFigure: true), AvoSpacing.section);
});
test('new content waits for the next open, removed content goes at once', () {
  expect(stableHomeSections(live: [HomeSection.avoCard, HomeSection.month, HomeSection.topLists], openedWith: {HomeSection.avoCard, HomeSection.topLists}), [HomeSection.avoCard, HomeSection.topLists]);
  expect(stableHomeSections(live: [HomeSection.topLists], openedWith: {HomeSection.avoCard, HomeSection.topLists}), [HomeSection.topLists]);
});
```
- [ ] **Step 2:** `flutter test test/home_nudge_card_order_test.dart` → FAIL.
- [ ] **Step 3:** Datei neu schreiben: die alten `HomeNudgeCardKind`/`orderedHomeNudgeCards` entfallen. In `home_screen.dart` die Kartenschleife und `_homeNudgeCard` entfernen; die alten Karten zeigt Home ab A4 ohnehin nicht mehr (Anfrage 6.6). Danach die drei Kommentare anpassen.
- [ ] **Step 4:** Test → PASS; `dart analyze` 0/0.
- [ ] **Step 5: Commit** `feat(a4): Home section order, module filter, D2 gaps (home_nudge_card_order)`

---

### Task 3: Farben und Fortschrittsfarbe für die Home-Karten

**Files:**
- Modify: `lib/core/design/avo_colors.dart`, `lib/presentation/widgets/design/progress.dart`
- Test: `test/core/design/avo_colors_test.dart`, `test/presentation/widgets/design/progress_test.dart` (neu)

**Interfaces:**
- Produces:
  - neue `AvoColors`-Felder in allen 4 Paletten:
    - `avoWashStrong` (#E4F4E7), `avoWash` (#F4FAF5), `softWash` (#EEF7EF): Verläufe der Avo- und Monatskarte
    - `calorie` (#E8833A), `calorieText` (#A8521A), `protein` (#3B82F6), `fat` (#A855F7), `water` (#3B82F6), `waterSoft` (#E8F0FE), `chartCurrent` (#34A853)
    - Hell = D2-Werte; dunkel und Kontrast leitest du so ab, dass die Tests unten grün sind.
  - `ProgressRing({…, Color? color})` und `ProgressLine({…, Color? color})`, Standard `colors.tint`.

- [ ] **Step 1: Failing tests**
```dart
test('D2 light values', () { expect(AvoColors.light.calorie, const Color(0xFFE8833A)); expect(AvoColors.light.avoWashStrong, const Color(0xFFE4F4E7)); });
test('calorie kicker is readable everywhere', () {
  for (final p in [AvoColors.light, AvoColors.dark, AvoColors.lightHighContrast, AvoColors.darkHighContrast]) {
    expect(contrast(p.calorieText, p.surface), greaterThanOrEqualTo(4.5));
  }
});
test('chart colours reach 3:1 with Increase Contrast', () {
  for (final p in [AvoColors.lightHighContrast, AvoColors.darkHighContrast]) {
    for (final g in [p.calorie, p.protein, p.fat, p.water, p.chartCurrent]) expect(contrast(g, p.surface), greaterThanOrEqualTo(3));
  }
});
testWidgets('ProgressRing paints the given colour', ...); // CustomPaint-Painter-Feld color == Colors.orange
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen. Die Grafikfarben tragen nie allein Information, weil der Wert immer als Text daneben steht; deshalb gibt es 3:1 nur mit erhöhtem Kontrast. → **Step 4:** PASS.
- [ ] **Step 5: Commit** `feat(a4): colour tokens for Home cards, colour on ProgressRing/Line`

---

### Task 4: Bausteine `HomeCard`, `HomeSectionHeader`, `ForYouTile`, `SuggestionChip`

**Files:**
- Create in `lib/presentation/widgets/design/`: `home_card.dart`, `home_section_header.dart`, `for_you_tile.dart`, `suggestion_chip.dart`
- Test: je `test/presentation/widgets/design/<name>_test.dart`

**Interfaces:**
- Consumes: Farben aus Task 3, `PressableScale` (`app_button.dart`).
- Produces:
```dart
enum HomeCardTone { plain, avo, soft }
const HomeCard({Key? key, required Widget child, EdgeInsetsGeometry padding = const EdgeInsets.all(AvoSpacing.l),
  HomeCardTone tone = HomeCardTone.plain, VoidCallback? onTap, String? semanticLabel});
const HomeSectionHeader({Key? key, required String title, String? actionLabel, VoidCallback? onAction});
const ForYouTile({Key? key, required String title, required Widget body, AvoIconData? icon,
  Color? iconColor, Color? iconBackground, Widget? trailing, VoidCallback? onTap, String? semanticLabel});
const SuggestionChip({Key? key, required String label, required VoidCallback onPressed});
```
**D2-Werte:**

| Baustein | D2 Z. | Maße und Verhalten |
|---|---|---|
| `HomeCard` | 21, 60, 90 | `surface`, `AvoRadii.group`, Schatten 0 1 2 α .04 (`colors.shadow`) |
| `HomeCard` Töne | 60, 90 | `avo` = Verlauf 160° `avoWashStrong` → `avoWash` 55 % → `surface`; `soft` = 135° `softWash` → `surface` 70 %; bei Reduce Transparency/Kontrast nur `surface` |
| `HomeSectionHeader` | 32–34 | Titel `title3` w600 als Überschrift (Semantics header); Link `subhead` `tint`; Zeile mindestens 44 hoch, Titel mittig. Abstand Kopf → Inhalt 0, weil die 44-pt-Zeile die 8 pt aus D2 schon enthält. Ab AX1 `Wrap`, Link unter dem Titel. |
| `ForYouTile` | 29–31 | `minHeight` 148, Innenabstand 14, Radius 22 (`// D2`), `surface`; oben Symbolfläche 32 (Radius 9, Symbol 18) und `trailing`, darunter flexibler Abstand, `title` (`footnote` w600 `secondaryLabel`), dann `body`. Höhe = max(148, Inhalt) über `ConstrainedBox(minHeight)` + `IntrinsicHeight` + `Spacer`. Ganze Kachel tippbar (`PressableScale`), VoiceOver: ein Knopf mit `semanticLabel ?? title`. |
| `SuggestionChip` | 23–25 | sichtbare Kapsel 34 in 44 Trefferfläche, `surface`, Schatten 0 1 2 α .07, `footnote` `label`, Innenabstand 0 14; Semantics Knopf |

- [ ] **Step 1: Failing tests** je Baustein, dazu die gemeinsamen Fälle:
```dart
layoutMatrix('HomeCard', (_) => const HomeCard(tone: HomeCardTone.avo, child: Text('Hey Maximiliane-Josephine! 4 von 11 Artikeln im Angebot')));
layoutMatrix('HomeSectionHeader', (_) => HomeSectionHeader(title: 'Letzte Einkäufe', actionLabel: 'Alle anzeigen', onAction: () {}), checkTapTargets: true);
layoutMatrix('ForYouTile', (_) => Row(children: [Expanded(child: ForYouTile(title: 'Weiter einkaufen', icon: AvoIcons.cart, body: const Text('Wocheneinkauf für Oma und Opa'), onTap: () {}))]));
layoutMatrix('SuggestionChip', (_) => SuggestionChip(label: 'Was koche ich heute?', onPressed: () {}), checkTapTargets: true);
testWidgets('ForYouTile is at least 148 tall', (t) async { ...; expect(t.getSize(find.byType(ForYouTile)).height, greaterThanOrEqualTo(148)); });
testWidgets('HomeCard tone falls back to surface with Increase Contrast', ...); // DecoratedBox.gradient == null bei LayoutCase(highContrast: true)
testWidgets('HomeSectionHeader link: header semantics and tap', ...); // tester.getSemantics(find.text('Letzte Einkäufe')) hasFlag isHeader; Tipp ruft onAction
testWidgets('SuggestionChip is a button', ...); // SemanticsFlag.isButton, Tipp ruft onPressed
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen → **Step 4:** PASS.
- [ ] **Step 5: Commit** `feat(a4): HomeCard, HomeSectionHeader, ForYouTile, SuggestionChip`

---

### Task 5: Slot-Anzeige mit Debug-Platzhaltern

**Files:**
- Create: `lib/presentation/screens/home/widgets/home_slot_view.dart`
- Test: `test/presentation/screens/home/home_slot_view_test.dart`

**Interfaces:**
- Consumes: `homeSlotProvider` (Task 1), `HomeCard`, `ForYouTile` (Task 4).
- Produces:
```dart
final homeSlotPlaceholdersProvider = Provider<bool>((ref) => kDebugMode);
final homeSlotFilledProvider = Provider.family<bool, HomeSlot>((ref, slot) =>
    ref.watch(homeSlotProvider(slot)) != null || ref.watch(homeSlotPlaceholdersProvider));
class HomeSlotView extends ConsumerWidget { const HomeSlotView(this.slot, {super.key}); final HomeSlot slot; }
```
- **Verhalten:**
  - Mit Inhalt ruft die Ansicht `content.builder(context)` auf.
  - Sonst, mit eingeschalteten Platzhaltern, zeigt sie eine `HomeCard` als Platzhalter mit `minHeight` aus D2: savingsHint 120, month 150, spendingComparison 230, savingsGoal 80, caloriesToday 330, Kacheln als `ForYouTile`, recentTrips 270, cookToday 253. Text `Teil B · ${slot.name}` in `secondaryLabel`, bewusst unübersetzt, weil der Platzhalter nur im Debug-Build erscheint.
  - Sonst `SizedBox.shrink()`.

- [ ] **Step 1: Failing tests**
```dart
testWidgets('content wins over placeholder', ...); // override month → Text('B'); find.text('B') findsOneWidget, find.textContaining('Teil B') findsNothing
testWidgets('placeholder only when switched on', ...); // placeholders true → find.text('Teil B · month'); false → find.byType(HomeCard) findsNothing
test('filled = content or placeholder', ...); // container: placeholders false, kein Override → homeSlotFilledProvider(HomeSlot.month) == false
layoutMatrix('HomeSlotView placeholder', (_) => ProviderScope(overrides: [homeSlotPlaceholdersProvider.overrideWithValue(true)],
    child: const HomeSlotView(HomeSlot.spendingComparison)));
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen → **Step 4:** PASS → **Step 5: Commit** `feat(a4): HomeSlotView with debug placeholders until Teil B delivers`

---

### Task 6: Kopf und Zeitraum-Knopf

**Files:**
- Create: `lib/presentation/screens/home/widgets/home_header.dart`
- Delete: `lib/presentation/screens/home/widgets/greeting_header.dart` (nur `home_screen.dart` importiert sie; den Import dort gleich durch `HomeHeader()` ersetzen)
- Modify: `lib/core/localization/translations/home.dart` (Schlüssel dieser Aufgabe)
- Test: `test/presentation/screens/home/home_header_test.dart`

**Interfaces:**
- Consumes: `homeMonthProvider`, `homeMonthOf` (Task 1), `showAvoMenu`/`AvoMenuItem` (A2 Task 3), `GlassIconButton`, `currentUserProvider`.
- Produces:
```dart
final homeClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
String homeGreetingKey(DateTime now, {required bool hasName}); // <11 morning, <18 day, sonst evening; ohne Namen 'greeting_*'
String? homeFirstName(String? displayName); // erstes Wort; null bei leer oder E-Mail
class HomeHeader extends ConsumerStatefulWidget { const HomeHeader({super.key}); }
class HomePeriodButton extends ConsumerWidget { const HomePeriodButton({super.key}); }
```
- **D2 Z. 54–57:**
  - Datum: `DateFormat.MMMMEEEEd(locale)` in Versalien, `caption2` w600, Laufweite 0,4 (`// D2`), `secondaryLabel`.
  - Gruß: `title1` w700, Überschrift.
  - Ein `Timer` bis zur nächsten Grenze (11:00, 18:00, 0:00) baut neu.
- **Zeitraum-Knopf (D2 Z. 416–419):** `GlassIconButton(icon: AvoIcon(AvoIcons.calendar), semanticLabel: tr('home_period_button'))` öffnet `showAvoMenu` mit den letzten 6 Monaten (`DateFormat.yMMMM`, gewählter Monat markiert); die Wahl setzt `homeMonthProvider`, der laufende Monat setzt ihn auf `null`. Kein Profil-Avatar daneben.

- [ ] **Step 1: Failing tests**
```dart
test('greeting boundaries', () {
  expect(homeGreetingKey(DateTime(2026, 11, 7, 10, 59), hasName: true), 'home_greeting_morning');
  expect(homeGreetingKey(DateTime(2026, 11, 7, 11), hasName: true), 'home_greeting_day');
  expect(homeGreetingKey(DateTime(2026, 11, 7, 17, 59), hasName: true), 'home_greeting_day');
  expect(homeGreetingKey(DateTime(2026, 11, 7, 18), hasName: false), 'greeting_evening');
});
test('first name', () { expect(homeFirstName('Jannis Doe'), 'Jannis'); expect(homeFirstName('a@b.de'), isNull); expect(homeFirstName('  '), isNull); });
testWidgets('localised date and no "User" without a name', ...); // setUpAll: initializeDateFormatting('de'), ('en'); de: find.text('SAMSTAG, 7. NOVEMBER'), find.text('Guten Abend'); en: 'SATURDAY, NOVEMBER 7'; find.textContaining('User') findsNothing
testWidgets('no profile avatar in the header', ...); // Nutzer mit avatarUrl: find.byType(Avatar) findsNothing, find.byType(Image) findsNothing
testWidgets('greeting switches at 18:00 while open', ...); // var now = 17:59; override homeClockProvider(() => now); now = 18:00; await t.pump(const Duration(minutes: 1)); find.text('Guten Abend, Jannis')
testWidgets('period menu sets the month', ...); // Tipp → 6 Einträge; 'Oktober 2026' wählen → container.read(homeMonthProvider) == DateTime(2026, 10)
layoutMatrix('HomeHeader', (_) => ProviderScope(overrides: [
  currentUserProvider.overrideWith((ref) async => UserModel(id: 'u1', email: 'm@x.de', displayName: 'Maximiliane-Josephine',
      createdAt: DateTime(2026), updatedAt: DateTime(2026))),
  homeClockProvider.overrideWithValue(() => DateTime(2026, 11, 7, 18))], child: const HomeHeader()));
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen → **Step 4:** PASS → **Step 5: Commit** `feat(a4): Home header with localised date, greeting boundaries, period menu`

---

### Task 7: Avo-Karte mit Frag-Feld und Chips

**Files:**
- Create: `lib/presentation/screens/home/widgets/home_avo_card.dart`, `lib/presentation/screens/home/widgets/avo_ask_field.dart`
- Test: `test/presentation/screens/home/home_avo_card_test.dart`

**Interfaces:**
- Consumes: `HomeCard(tone: avo)`, `SuggestionChip`, `ChipRow`, `HomeSlotView(HomeSlot.savingsHint)`, `homeSlotFilledProvider`, `homeOffersLiveProvider`, `avoVoiceAvailableProvider`, `RoutePaths.avoAsk/avoVoice`, `AvoFigure`, `isOfflineProvider`, `listsNotifierProvider`.
- Produces:
```dart
bool homeAvoFigureVisible(BuildContext context); // !context.isAccessibilityText
bool homeAvoCardHasFigure(BuildContext context, WidgetRef ref); // homeAvoFigureVisible && !isOffline && Listen nicht im Fehler ohne Wert (Owner-Regel: nie neben Offline/Fehler)
void openAvoWith(BuildContext context, String question); // trim; leer → nichts; dieselbe Frage innerhalb 1 s → nichts; sonst context.go(RoutePaths.avoAsk(q))
class AvoAskField extends StatefulWidget { const AvoAskField({super.key, required this.onSubmit, this.onDictate}); final ValueChanged<String> onSubmit; final VoidCallback? onDictate; }
class HomeAvoCard extends ConsumerWidget { const HomeAvoCard({super.key}); }
```
**D2 Z. 60–87:**
- **Karte:** Innenabstand 18/16/16/16. Figur `AvoFigure(pose: AvoPose.waving, size: s)` mit `s` = 137, unter 350 pt Breite 96; `Positioned(top: -34, right: -6)` (`// D2`: right 6 abzüglich des transparenten Bildrands). Textspalte mit Abstand rechts `s * 0.825 + 3` (Bildseitenverhältnis 454/550, D2 116). Ohne `homeAvoCardHasFigure` (ab AX1, offline, Listenfehler) keine Figur und kein Abstand rechts.
- **Überzeile:** `caption2` w600, Laufweite 0,6 (`// D2`), `tint`, Versalien. Modul avo an: `home_avo_kicker`, sonst `home_savings_kicker`.
- **Inhalt:** Hat `savingsHint` Inhalt, steht dort `HomeSlotView(HomeSlot.savingsHint)`. Sonst, bei Modul avo an, der Standard: `home_avo_title_default` (`title3` w700) und `home_avo_body_default` (`subhead`).
- **Nur mit Modul avo:**
  - nach 16 pt `AvoAskField`: `minHeight` 48, Radius 24, `surface`, Schatten 0 1 3 α .08 und 0 6 16 α .06, Funkeln 18 `tint`, Eingabe `body`, Platzhalter `placeholder`, `TextInputAction.send`, eine Zeile, keine feste Höhe
  - Mic-Knopf 44 (`AvoIcons.mic` 19 `secondaryLabel`, Label `home_avo_dictate`) nur bei `avoVoiceAvailableProvider` → `context.go(RoutePaths.avoVoice)`
  - nach 8 pt `ChipRow(padding: EdgeInsets.zero)` (die Karte hat schon Innenabstand) mit `home_avo_chip_cook`, `home_avo_chip_list(weekday: DateFormat.EEEE(locale).format(now))` und, nur bei `homeOffersLiveProvider`, `home_avo_chip_offers`
  - Senden und Chips rufen `openAvoWith`; das Feld wird geleert und verliert den Fokus

- [ ] **Step 1: Failing tests** (Harness: `MaterialApp.router` mit Test-`GoRouter` aus `/home`, `/avo`, `/avo/voice`, Zähler über `router.routerDelegate.addListener`; `listsNotifierProvider` und `isOfflineProvider` überschrieben)
```dart
testWidgets('avo on, no savings: default copy, field, two chips', ...); // find.text('Was brauchst du heute?'), find.byType(AvoAskField), find.byType(SuggestionChip) findsNWidgets(2)
testWidgets('offers live adds the offers chip', ...); // findsNWidgets(3)
testWidgets('savings content replaces the default copy', ...); // override savingsHint → Text('SPAR'); find.text('Was brauchst du heute?') findsNothing
testWidgets('avo off with savings: no field, no chips, no "Avo"', ...); // find.byType(AvoAskField) findsNothing; find.textContaining('Avo') findsNothing; find.text('SPAREN')
testWidgets('figure: 137 at 390, 96 at 320, none at AX1', ...); // tester.widget<AvoFigure>(..).size
testWidgets('no figure while offline or when lists failed', ...); // isOfflineProvider true → AvoFigure findsNothing; Listen-Fake AsyncError ohne Wert → findsNothing
testWidgets('send opens the Avo tab with the question and clears', ...); // enterText('  Was ist mit Feta?  '), testTextInput.receiveAction(send) → location == RoutePaths.avoAsk('Was ist mit Feta?'); field text == ''
testWidgets('empty or blank input does nothing', ...); // location bleibt '/home'
testWidgets('double tap on a chip navigates once', ...); // 2 × tap → notifications == 1
testWidgets('mic only when voice is available', ...); // false → find.bySemanticsLabel('Diktieren') findsNothing; true → Tipp → location == RoutePaths.avoVoice
layoutMatrix('HomeAvoCard', (_) => ProviderScope(overrides: [homeOffersLiveProvider.overrideWithValue(true)], child: const HomeAvoCard()), scrollable: true);
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen (Texte in `home.dart`) → **Step 4:** PASS → **Step 5: Commit** `feat(a4): Avo card with savings slot, ask field and chips into the Avo tab`

---

### Task 8: „Für dich“ mit „Weiter einkaufen“ und B-Kacheln

**Files:**
- Create: `lib/presentation/screens/home/widgets/home_for_you_section.dart`
- Test: `test/presentation/screens/home/home_for_you_section_test.dart`, `test/presentation/screens/home/home_fakes.dart` (`ShoppingListModel fakeList(String id, String name, {int items, int open, bool shared})`, Listen-Fake, Test-Router; Task 9 und 12 nutzen sie mit)

**Interfaces:**
- Consumes: `ForYouTileKind`, `forYouTiles` (Task 2), `ForYouTile`, `HomeSectionHeader`, `HomeSlotView`, `ProgressRing`, `RoutePaths.list/homeCustomize`, `listsNotifierProvider`, `lastAccessedListProvider`.
- Produces:
```dart
ShoppingListModel? continueShoppingList(List<ShoppingListModel> lists, String? lastAccessedId);
class ContinueShoppingTile extends StatelessWidget { const ContinueShoppingTile({super.key, required this.list}); final ShoppingListModel list; }
class HomeForYouSection extends ConsumerWidget { const HomeForYouSection({super.key, required this.tiles}); final List<ForYouTileKind> tiles; }
```
- **`continueShoppingList`:** Gesucht wird die Liste mit `lastAccessedId`, wenn `uncheckedCount > 0`. Sonst die Liste mit dem jüngsten `lastAccessedAt` und offenen Artikeln, sonst `null`. Sind `itemCount` oder `uncheckedCount` null, gilt die Liste als ungeeignet.
- **Abschnitt (D2 Z. 199–274):**
  - Kopf `HomeSectionHeader(home_for_you, home_customize → context.push(RoutePaths.homeCustomize))`.
  - Raster mit Lücke 12: 2 Spalten, ab AX1 oder unter 350 pt eine. Bei ungerader Anzahl in 2 Spalten nimmt die letzte Kachel die volle Breite.
  - Zeilen sind gleich hoch (`IntrinsicHeight` + `Row(crossAxisAlignment: stretch)`).
- **`ContinueShoppingTile` (D2 Z. 206–218):**
  - Symbol `cart` auf `tintSoft`
  - `trailing` = `ProgressRing(value: done/total, size: 32, strokeWidth: 4, semanticValue: tr('home_progress_done'))`
  - `body`: Listenname `headline`, darunter `home_progress_done` `footnote` `secondaryLabel`
  - Tipp → `context.go(RoutePaths.list(id, name: name))`

- [ ] **Step 1: Failing tests**
```dart
test('continueShoppingList prefers the last list with open items', ...); // last = fertig → nimmt jüngste offene; counts null → null
testWidgets('three tiles: third spans the width', ...); // t.getSize(3. Kachel).width == t.getSize(find.byType(HomeForYouSection)).width
testWidgets('one column at 320 pt and from AX1', ...); // getTopLeft(Kachel 1).dx == getTopLeft(Kachel 2).dx
testWidgets('Anpassen pushes the customize screen', ...); // location == RoutePaths.homeCustomize (der Test-Router kennt den Pfad; in der App registriert ihn Task 11)
testWidgets('tile opens the list in the Listen tab', ...); // location == RoutePaths.list('l1', name: 'Wocheneinkauf')
layoutMatrix('HomeForYouSection', (_) => _forYou(tiles: ForYouTileKind.values, placeholders: true,
    list: fakeList('l1', 'Wocheneinkauf für Oma und Opa', items: 12, open: 4)), scrollable: true); // _forYou: ProviderScope mit Listen-Fake + Platzhalter-Override
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen → **Step 4:** PASS → **Step 5: Commit** `feat(a4): Für dich grid with Weiter einkaufen and Teil-B tiles`

---

### Task 9: Top-Listen und Listen-Zustände

**Files:**
- Create: `lib/presentation/screens/home/widgets/home_top_lists_section.dart`
- Test: `test/presentation/screens/home/home_top_lists_section_test.dart`

**Interfaces:**
- Consumes: `ListRow` (A2 Task 3), `HomeCard`, `HomeSectionHeader`, `EmptyState`, `SkeletonSection`, `StatusRow`, `isOfflineProvider`, `listsNotifierProvider` (`loadLists`, `createList`).
- Produces:
```dart
List<ShoppingListModel> topLists(List<ShoppingListModel> lists, {int max = 3}); // nach lastAccessedAt ?? updatedAt absteigend
class HomeTopListsSection extends ConsumerWidget { const HomeTopListsSection({super.key}); }
```
**Zustände** (K10 10.9 und 10.11):

| Zustand der Listen | Anzeige |
|---|---|
| Daten, nicht leer | Kopf `home_top_lists` + `home_all` → `context.go(RoutePaths.lists)`; `HomeCard(padding: EdgeInsets.zero)` mit `ListRow` je Liste; Tipp → `context.go(RoutePaths.list(id, name:))` |
| Daten, leer | `HomeCard` mit `EmptyState(icon: AvoIcon(AvoIcons.cart, size: 48), title, message, actionLabel)`, ohne Pose (die Avo-Karte trägt die Figur), darunter `AppButton.plain(label: tr('list_join'))` → `RoutePaths.listJoin` (nur wenn A5 es geliefert hat; offline deaktiviert). Die Aktion legt `home_first_list_name` per `createList` an und geht zu `RoutePaths.list`; bei Fehler `StatusRow(kind: StatusKind.failed, text: tr('common_section_error'))` darunter. |
| Laden ohne Wert | Kopf + `SkeletonSection(rows: 3, loadingLabel: tr('home_lists_loading'))`; nach 10 s ohne Antwort (`Timer`) wie „Fehler ohne Wert“ (K10 10.11) |
| Fehler ohne Wert, online | `StatusRow(kind: StatusKind.sectionError, text: home_lists_error, actionLabel: tr('common_try_again'), onAction: loadLists)` |
| Fehler ohne Wert, offline | `StatusRow(kind: StatusKind.offline, text: home_lists_offline)`; `ref.listen(isOfflineProvider)` lädt beim Wechsel auf online neu |

- [ ] **Step 1: Failing tests** (Listen-Fake über `listsNotifierProvider.overrideWith`)
```dart
test('topLists orders by last use and keeps 3', ...);
testWidgets('no lists: first-list card without Avo figure', ...); // find.byType(EmptyState) findsOneWidget; find.byType(AvoFigure) findsNothing
testWidgets('create first list opens it', ...); // fake.createdName == 'Einkaufsliste'; location == RoutePaths.list('new', name: 'Einkaufsliste')
testWidgets('loading shows a skeleton, never a spinner', ...); // SkeletonSection findsOneWidget; CupertinoActivityIndicator findsNothing
testWidgets('loading over 10 s turns into the error row', ...); // Fake bleibt AsyncLoading; pump(9 s) → SkeletonSection; pump(1 s) → find.text('Deine Listen konnten nicht geladen werden.')
testWidgets('error online: retry reloads; no raw exception text', ...); // tap 'Erneut versuchen' → fake.loads == 2; find.textContaining('Exception') findsNothing
testWidgets('error offline: offline text, reload when back online', ...); // offline: find.text(home_lists_offline DE); isOffline → false, pump → fake.loads == 2
layoutMatrix('HomeTopListsSection', (_) => _topLists([fakeList('l1', 'Wocheneinkauf für Oma und Opa', items: 12, open: 4),
    fakeList('l2', 'Grillabend', items: 7, open: 7, shared: true), fakeList('l3', 'Drogerie', items: 3, open: 0)]), scrollable: true);
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen → **Step 4:** PASS → **Step 5: Commit** `feat(a4): Top-Listen with first-list, loading, error and offline states`

---

### Task 10: Tipp von Avo mit Figurenregel

**Files:**
- Create: `lib/presentation/screens/home/home_tips.dart`, `lib/presentation/screens/home/widgets/home_tip_card.dart`
- Test: `test/presentation/screens/home/home_tips_test.dart`, `test/presentation/screens/home/home_tip_card_test.dart`

**Interfaces:**
- Consumes: `HomeTipCandidate`, `homeTipCandidatesProvider` (Task 1), `HomeCard`, `AvoFigure`, `homeAvoFigureVisible` (Task 7), `showAvoMenu`/`AvoMenuItem` (A2), `AvoToast.show`, `authUserIdProvider`.
- Produces:
```dart
class HomeATip { const HomeATip(this.id, this.textKey); final String id; final String textKey; } // id ist zugleich kind
const List<HomeATip> kHomeATips = [HomeATip('tip_quantity', 'home_tip_quantity'), HomeATip('tip_share', 'home_tip_share')];
class HomeTipMemory { const HomeTipMemory({this.day, this.tipId, this.touched = false, this.hiddenDay,
  this.dismissed = const {}, this.ignoredDays = const {}, this.pausedUntil = const {}});
  final String? day; final String? tipId; final bool touched; final String? hiddenDay; // Tage als 'yyyy-MM-dd'
  final Set<String> dismissed; final Map<String, int> ignoredDays; final Map<String, String> pausedUntil; } // Schlüssel = kind
HomeTipMemory rollHomeTipDay(HomeTipMemory m, String today); // neuer Tag: unberührter Tipp von gestern → ignoredDays[kind] + 1; bei 3 → pausedUntil[kind] = today + 2 Tage, Zähler 0
String? pickHomeTipId({required List<HomeTipCandidate> fromB, required List<HomeATip> fromA, required HomeTipMemory memory, required DateTime now});
final homeTipProvider = StateNotifierProvider<HomeTipNotifier, HomeTipMemory>(...); // SharedPreferences 'home_tip_v1_<uid>', neu je Konto
// HomeTipNotifier: void pick(); void touch(); Future<void> hideToday(); Future<void> dismiss(String kind); Future<void> restore(HomeTipMemory before); Future<void> resetDismissed();
class HomeTipCard extends ConsumerWidget { const HomeTipCard({super.key, required this.allowFigure}); final bool allowFigure; }
class HomeTipSliver extends ConsumerWidget { const HomeTipSliver({super.key, required this.avoCardHasFigure}); final bool avoCardHasFigure; }
```
- **Auswahl** (K10 10.3.4):
  - Gilt für heute schon eine Wahl, die noch verfügbar ist, bleibt sie: höchstens ein Tipp pro Tag. Bei `hiddenDay == heute` gibt es keinen.
  - Sonst gewinnt der kleinste Rang: B 1–8 vor A-Tipps mit Rang 9. Bei Gleichstand gewinnt der neuere `createdAt`, bei A-Tipps die Listenreihenfolge.
  - Ausgeschlossen ist jede Art in `dismissed` und jede mit `pausedUntil[kind]` nach heute (Regel 6: 3 Tage gezeigt, nie angetippt → 2 Tage Pause).
  - `pick()` läuft beim Öffnen (Task 12) und ruft vorher `rollHomeTipDay`. `touch()` läuft bei jedem Tipp auf Link oder Menü und setzt den Zähler der Art auf 0.
- **Karte (D2 Z. 395–408):**
  - `HomeCard(padding: fromLTRB(16, 12, 16, 6))`, Zeile mit Lücke 12.
  - Figur `AvoFigure(pose: AvoPose.thinking, size: 54)` mit 2 pt Abstand oben, nur bei `allowFigure`.
  - Überzeile `home_tip_kicker` (`caption2` w600, Laufweite 0,6, `tint`, Versalien), Text `subhead` mit 3 pt Abstand.
  - Link mindestens 44 hoch, `subhead` w600 `tint`: bei B `actionLabel` + Chevron 12 → `onAction(context)`, bei A `home_tip_got_it` ohne Chevron → `dismiss(id)`.
  - Langdruck → `showAvoMenu` (Pull-down, kein Sheet): `home_tip_hide_today` → `hideToday()`, `home_tip_never` → `dismiss(kind)`; danach `AvoToast.show(message: home_tip_hidden, actionLabel: common_undo, onAction: restore(before))`. VoiceOver bekommt beide als `customSemanticsActions`.
- **Figurenregel im `SliverLayoutBuilder`:**
```dart
allowFigure = candidate.allowFigure && homeAvoFigureVisible(context) &&
    (!avoCardHasFigure || constraints.precedingScrollExtent >= 2 * constraints.viewportMainAxisExtent);
```
  Die Figur der Avo-Karte liegt immer im ersten Bildschirm; ab zwei Bildschirmhöhen Abstand liegen beide Figuren mehr als eine Bildschirmhöhe auseinander (D2: ca. 2600 pt bei 844 pt).

- [ ] **Step 1: Failing tests**
```dart
test('B rank 6 beats A tips', ...); // pickHomeTipId(...) == 'b_amount'
test('choice is stable for the day, new day re-picks', ...); // memory(day: '2026-11-07', tipId: 'tip_share') + neuer B-Kandidat → 'tip_share'; am 08.11. → 'b_amount'
test('dismissed A tip never returns; nothing left → null', ...); // dismissed {tip_quantity, tip_share}, fromB leer → null
test('Nicht mehr zeigen hides the whole kind', ...); // dismissed {'plan'} + Kandidat (id: 'b9', kind: 'plan') → nicht gewählt
test('three ignored days pause a kind for two days', ...); // rollHomeTipDay(memory(day: '2026-11-07', tipId: 'tip_share', touched: false, ignoredDays: {'tip_share': 2}), '2026-11-08').pausedUntil['tip_share'] == '2026-11-10'; pick am 09.11. != 'tip_share', am 10.11. == 'tip_share'
test('memory is per account', ...); // SharedPreferences.setMockInitialValues({}); dismiss unter uid a; uid b sieht tip_quantity
testWidgets('Verstanden hides the tip', ...); // find.byType(HomeTipCard) findsNothing nach Tipp
testWidgets('long press: hide for today, undo brings it back', ...); // Langdruck → 'Heute ausblenden' → HomeTipCard findsNothing; Toast 'Widerrufen' → findsOneWidget
testWidgets('figure only two screens below the Avo card', ...); // CustomScrollView[SliverToBoxAdapter(SizedBox(height: h)), HomeTipSliver(avoCardHasFigure: true)]: h = 1700 → AvoFigure findsOneWidget (nach scrollUntilVisible); h = 300 → findsNothing
testWidgets('figure when the Avo card has none; never for money or at AX1', ...); // avoCardHasFigure: false, h = 0 → findsOneWidget; Kandidat allowFigure: false → findsNothing; Textgröße AX1 → findsNothing
layoutMatrix('HomeTipCard', (_) => ProviderScope(overrides: [homeTipCandidatesProvider.overrideWithValue([HomeTipCandidate(id: 'b1', kind: 'plan', rank: 3,
    text: 'Heute im Plan: Ofengemüse mit Feta. Feta und Paprika fehlen noch.', actionLabel: 'Hinzufügen', createdAt: DateTime(2026, 11, 7))])],
    child: const HomeTipCard(allowFigure: true)), scrollable: true);
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen → **Step 4:** PASS → **Step 5: Commit** `feat(a4): Tipp von Avo with daily pick and one-figure-per-screen rule`

---

### Task 11: Startseite anpassen (Vollbild)

**Files:**
- Create: `lib/presentation/screens/home/home_preferences.dart`, `lib/presentation/screens/home/home_customize_screen.dart`
- Modify: `lib/routes/areas/home_routes.dart` (Kind `customize`, Name `home-customize`)
- Test: `test/presentation/screens/home/home_customize_screen_test.dart`, `test/routes/app_routes_test.dart`

**Interfaces:**
- Consumes: `HomeSection`, `ForYouTileKind` (Task 2), `homeTipProvider` (Task 10), `ToggleRow`, `InsetSection`, `AppButton`, `GlassToolbar`, `GlassIconButton`, `moduleEnabledProvider`.
- Produces:
```dart
class HomeHidden { const HomeHidden({this.sections = const {}, this.tiles = const {}}); final Set<HomeSection> sections; final Set<ForYouTileKind> tiles; }
final homeHiddenProvider = StateNotifierProvider<HomeHiddenNotifier, HomeHidden>(...); // SharedPreferences 'home_hidden_v1_<uid>', unbekannte Namen ignorieren
// HomeHiddenNotifier: Future<void> setSectionHidden(HomeSection s, bool hidden); Future<void> setTileHidden(ForYouTileKind t, bool hidden);
class HomeCustomizeScreen extends ConsumerWidget { const HomeCustomizeScreen({super.key}); }
```
- **Aufbau:**
  - `GlassToolbar(leading: Zurück, title: home_customize_title)`
  - `InsetSection(header: home_customize_sections)` mit `ToggleRow(value: !hidden)` je Abschnitt, dessen Modul an ist; `avoCard` heißt bei Modul avo aus `home_section_savings_hint`
  - `InsetSection(header: home_for_you, footer: home_customize_footer)` mit den Kacheln
  - nur wenn `homeTipProvider.dismissed` nicht leer: `AppButton.plain(label: home_customize_reset_tips)` → `resetDismissed()` (Weg zurück für „Nicht mehr zeigen“, E10-14)
- Schalter wirken sofort, ohne Speichern-Knopf (wie Einstellungen). Push im Home-Tab, also kein Sheet.

- [ ] **Step 1: Failing tests**
```dart
testWidgets('switch hides a section and survives a restart', ...); // ToggleRow 'Sparziel' aus → neuer Container liest sections == {HomeSection.savingsGoal}
testWidgets('modules off: their switches are not listed', ...); // calories aus → find.text('Kalorien heute') findsNothing
test('hidden sections are per account', ...); // setSectionHidden(month) unter uid a; Container mit uid b → sections isEmpty
testWidgets('reset brings hidden tips back', ...); // dismissed {'plan'} → Knopf sichtbar, Tipp → dismissed isEmpty, Knopf findsNothing
// app_routes_test: 'home-customize': '/home/customize'
layoutMatrix('HomeCustomizeScreen', (_) => const ProviderScope(child: HomeCustomizeScreen()));
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen → **Step 4:** PASS → **Step 5: Commit** `feat(a4): Startseite anpassen as a full-screen push`

---

### Task 12: Home zusammensetzen, Lebenszyklus, Altlasten raus

**Files:**
- Rewrite: `lib/presentation/screens/home/home_screen.dart`
- Create: `lib/presentation/screens/home/home_sections_provider.dart`
- Modify: `lib/routes/app_branch.dart`, `lib/presentation/screens/main_scaffold.dart`, `lib/core/localization/translations/home.dart`
- Test: `test/presentation/screens/home/home_screen_test.dart`

**Interfaces:**
- Consumes: alle vorigen Tasks.
- Produces:
```dart
final activeBranchProvider = StateProvider<AppBranch>((ref) => AppBranch.home); // in app_branch.dart; main_scaffold.dart setzt ihn nach dem Frame aus navigationShell.currentIndex, sobald er sich ändert (auch bei context.go aus Home)
final homeLayoutInputProvider = Provider<HomeLayoutInput>(...); // Module, homeSlotFilledProvider je Slot, homeHiddenProvider, continueShoppingList != null, Tipp verfügbar
final homeSectionsProvider = StateNotifierProvider<HomeSectionsNotifier, List<HomeSection>>(...);
// HomeSectionsNotifier: void reopen(); // openedWith = live; sonst state = stableHomeSections(live, openedWith)
```
- **Aufbau:** `Stack` aus drei Teilen:
  1. `CustomScrollView` mit diesen Slivers:
     - oben `SizedBox(GlassToolbar.topOffset(context) + AvoSizes.toolbarButton + AvoSpacing.s)` (D2: Inhalt bei 106)
     - `CupertinoSliverRefreshControl`; `onRefresh` wartet auf `loadLists()` und `ref.read(homeRefreshProvider)()`, danach `reopen()` und `pick()`
     - `HomeHeader`
     - bei `isOfflineProvider` und vorhandenen Listen `StatusRow(kind: StatusKind.offline, text: home_offline)`
     - je Abschnitt `SliverPadding(top: homeGapBefore(...), horizontal: AvoSpacing.screen)` mit `ValueKey('home-${s.name}')`. Zuordnung: `avoCard` → `HomeAvoCard`; `month`, `spendingComparison`, `savingsGoal`, `caloriesToday`, `recentTrips`, `cookToday` → `HomeSlotView(s.slot!)`; `forYou` → `HomeForYouSection(tiles)`; `topLists` → `HomeTopListsSection`; `tip` → `HomeTipSliver(avoCardHasFigure:)`. `avoFigure` in `homeGapBefore` und `avoCardHasFigure` = `sections.contains(HomeSection.avoCard) && homeAvoCardHasFigure(context, ref)` (Task 7).
     - unten `ShellInsets.bottom(context)`
  2. `ScrollEdgeFade` oben.
  3. `GlassToolbar(trailing: [if (sections enthält month) HomePeriodButton()])` bei `GlassToolbar.topOffset(context)`.
- **Öffnen = `reopen()` + `pick()`:** in `initState`, bei `activeBranchProvider` → `home`, bei `AppLifecycleState.resumed` nach mindestens 60 s Pause (Uhr aus `homeClockProvider`) und nach dem Aktualisieren.
- **Scrollen** nimmt den Fokus (behalten).
- **Bleibt bis zur Antwort von B** (Anfragen 6.6 und 6.7): `WidgetService.syncCredentialsFromSession()` beim Start und beim Kontowechsel sowie `DynamicTutorialService.instance.updateListsData(...)` beim Listenwechsel, ohne automatisch eine Liste anzulegen.
- **Raus aus `home_screen.dart`:**
  - automatisch angelegte Tutorial-Liste, Avo-Streifen
  - alle alten Karten (auch `PendingSplitsBanner`), Listen-Index, Angebote-Streifen, Verlaufszeile
  - Dialoge Neue Liste, Beitreten, Löschen; Preisvergleich; 200 pt Leerraum
  - Paper- und `AppColors`-Importe
- **Schlüssel in `home.dart` löschen**, wenn `grep -rn "'<key>'" lib` danach keinen Nutzer mehr findet: `avo_hint_home`, `show_label`, `new_list_plus`, `deals_kicker`, `deals_teaser`, `deals_teaser_matching`, `last_shopped_prefix`, `your_lists`, `create_new_list`, `enter_list_name`, `enter_list_name_prompt`, `enter_share_code`, `invalid_share_code`, `join_error`, `join_list`, `joined_successfully`, `my_first_list`, `list_created`, `joined_list_message`, `items_left`, `all_done_label`, `list_empty_label`, `shared_label`, `create`.

- [ ] **Step 1: Failing tests** (Harness: `ProviderScope` mit Fakes, Platzhalter an oder aus je Test, Router wie in Task 7)
```dart
testWidgets('order as drawn with every module and placeholders', ...); // scrollUntilVisible je Key; dy steigt in HomeSection.values-Reihenfolge
testWidgets('fresh account', ...); // keine Listen, keine Slots, Platzhalter aus: HomeHeader, 'Was brauchst du heute?', EmptyState, HomeTipCard ('tip_quantity'); CupertinoActivityIndicator findsNothing; AvoFigure findsOneWidget
testWidgets('module off goes at once, on waits for the next open', ...); // setEnabled(calories,false) → pump → Key home-caloriesToday findsNothing; setEnabled(true) → findsNothing; activeBranchProvider = lists, dann home → findsOneWidget
testWidgets('resume after 60 s reopens, after 30 s not', ...); // homeClockProvider + handleAppLifecycleStateChanged(paused/resumed); neuer Slot erst nach 61 s sichtbar
testWidgets('D2 case: tip keeps its figure far below the Avo card', ...); // Platzhalter an, 390×844: nach scrollUntilVisible(home-tip) findet find.descendant(of: home-tip, matching: AvoFigure) eins; mit Platzhaltern aus (dünnes Home) keins
testWidgets('period button only with month content', ...); // month-Slot null, Platzhalter aus → find.bySemanticsLabel('Zeitraum wählen') findsNothing; Override → findsOneWidget
testWidgets('offline row under the header, Avo card without figure', ...); // offline + Listen: StatusRow(kind: offline) liegt unter HomeHeader (dy größer); AvoFigure findsNothing
layoutMatrix('HomeScreen filled', (_) => _home(placeholders: true), afterPump: (t) => t.scrollUntilVisible(find.byKey(const ValueKey('home-tip')), 400)); // _home: ProviderScope mit allen Modulen an, 3 Listen, Fake-Router
layoutMatrix('HomeScreen fresh', (_) => _home(placeholders: false, lists: const []));
```
- [ ] **Step 2:** FAIL → **Step 3:** umsetzen; danach `grep -rn "PaperColors\|paper_\|Georgia\|AppColors\." lib/presentation/screens/home/home_screen.dart lib/presentation/screens/home/widgets/home_*` → keine Ausgabe.
- [ ] **Step 4:** `flutter test` (alles) → PASS; `dart analyze` 0/0.
- [ ] **Step 5: Commit** `feat(a4): Home assembled as D2 Für dich with stable sections and B slots`

---

### Task 13: Abschluss A4

**Files:** Modify `lib/core/localization/translations/home.dart`, `docs/redesign/status-A.md`.

- [ ] **Step 1:** Alle neuen `home_`-Texte mit `design:ux-copy` und danach `humanizer` prüfen (DE und EN), in `home.dart` übernehmen; `flutter test test/translations_test.dart` → PASS.
- [ ] **Step 2: Simulator** (vorher `df -h /System/Volumes/Data`, unter 10 GB kein Build): `flutter build ios --simulator --debug`. Screenshots hell und dunkel, iPhone SE, 13 Pro mit Anzeigezoom (320 pt), AX5-Stichprobe, Reduce Motion und Reduce Transparency, jeweils neben D2-FuerDich gelegt.
- [ ] **Step 3:** `design:accessibility-review`. Prüfpunkte:
  - VoiceOver-Reihenfolge: Datum, Gruß, Avo-Überzeile, Titel, Feld, Chips, dann die Abschnitts-Überschriften
  - Touch-Ziele ≥ 44 pt
  - keine Figur neben Geld oder Offline
- [ ] **Step 4:** Profile-Modus: Home von oben nach unten scrollen, keine Frames über 16 ms (iPhone-13-Pro-Budget).
- [ ] **Step 5:** `status-A.md`: A4 erledigt mit Commit-Hash; offene B-Anfragen bleiben stehen; Fragen an den Owner aus „Offene Punkte“ unten.
- [ ] **Step 6: Commit und Push:** `bash docs/redesign/check-ownership.sh A`, `dart analyze`, `git fetch` + `origin/main` mergen, erneut analysieren, `main` vorspulen, `git push origin main`, Branch löschen. Dem Owner in einem Satz sagen, dass Jannis pullen kann.

---

## Offene Punkte (an den Owner, in `status-A.md`)

1. **Chip „Wo ist es günstiger?“:** Er widerspricht Plan 8 (kein Marktvergleich). Der Plan ersetzt ihn durch „Was ist im Angebot?“ (nur mit Modul Angebote). Freigabe?
2. **Modul Avo aus:** Die Avo-Karte bleibt als Spar-Karte mit Figur, aber ohne den Namen Avo, und „Tipp von Avo“ entfällt. Passt das?
3. **Zeitraum-Knopf:** wählt einen der letzten 6 Monate für „Dein Monat“, „Ausgaben“ und „Letzte Einkäufe“. Reicht das, oder ist ein freier Zeitraum gewünscht?
4. **Sparziel:** Wer setzt das Ziel und wo? Das ist B-Inhalt, aber ohne Konzept. Bis zur Entscheidung zeigt der Slot nichts.
