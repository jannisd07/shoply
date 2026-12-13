# Architektur

Stand: 2026-11-07, nach dem großen Aufräumen (siehe [CHANGELOG](CHANGELOG.md)). Wer etwas Grundlegendes ändert,
passt diese Datei im selben Commit an.

## Schichten

```
lib/
├── main.dart            Start: Supabase vor runApp, alles andere parallel im Hintergrund
├── app.dart             AvoApp (AdaptiveApp.router), Theme/Sprache, ScaffoldMessenger
├── routes/app_router.dart   GoRouter, Auth-Redirect (ohne Netzwerk), Deep Links
├── core/                config (env.dart), constants (Farben, Kategorien, Links), localization,
│                        theme, design (D2-Tokens), utils (normalizeProductName, request_throttle, number_parsing)
├── data/
│   ├── models/          Datenklassen (Recipe+Ingredient in recipe.dart, ShoppingItemModel, ShoppingListModel …)
│   ├── repositories/    ListRepository, ItemRepository – alle Listen-/Artikel-Zugriffe auf Supabase
│   └── services/        ~60 Singletons (ServiceName.instance): Avo, Claude, Rezepte, Push, Angebote, Kalorien …
└── presentation/
    ├── state/           Riverpod: auth, lists, items, recipes, theme, language
    ├── providers/       Riverpod: subscription, Preise/Angebote
    ├── screens/<feature>/          ein Ordner pro Bereich, Teil-Widgets in screens/<feature>/widgets/
    └── widgets/         geteilte Widgets (design/ = D2-Komponenten, common/, recipes/, slots/, tips/)
```

Es gibt **keinen** Service-Locator mehr (`Services.x` ist gelöscht). Zugriff: `ServiceName.instance` oder ein
Riverpod-Provider. `ItemRepository.instance` / `ListRepository.instance` sind auch über `itemRepositoryProvider` /
`listRepositoryProvider` erreichbar (dieselbe Instanz).

## Start (main.dart)

1. Supabase wird vor `runApp` initialisiert, damit der Router die Session kennt.
2. Danach startet `_initializeServicesInBackground()` alles **gleichzeitig**: Firebase → Analytics,
   Subscriptions, App-Review, Notifications → FCM. Ein Fehler in einem Teil stoppt die anderen nicht (`_guarded`).
3. Der Auth-Listener wird zuerst registriert. Bei `signedOut` werden Offline-Cache, gelernte Kategorien und
   Widget-Daten geleert. Der FCM-Token wird nur bei `signedIn` gespeichert.
4. Ist `lib/firebase_options.dart` der Platzhalter, loggt die App laut `❌ [FIREBASE]` und läuft ohne Push.

## Navigation

- GoRouter mit `StatefulShellRoute` für die fünf Tabs (Home, Listen, Avo, Rezepte, Profil; `AppBranch`), jeder Tab
  behält seinen Zustand. Routen auf dem Root-Navigator (`rootNavigatorKey`: Einkaufsmodus, Editoren, Paywall …) öffnen
  als Vollbild über der Tab-Leiste. Unterseiten immer mit `context.push` öffnen, nicht `go`.
- Tab-Leiste (`MainScaffold`): Ab iOS 26 die echte System-Tab-Bar, ein eigenständiger `UITabBar` als Platform View
  `shoply/tab_bar` (`ios/Runner/NativeTabBar.swift`, in `AppDelegate.swift` registriert, Gesten „eager“; Dart:
  `widgets/design/native_tab_bar.dart`). UIKit zeichnet Glas-Kapsel, Auswahl-Linse (folgt auch dem Finger beim Ziehen),
  SF Symbols, Large Content Viewer, VoiceOver, Dark Mode, Kontrast und reduzierte Transparenz. Flutter gibt Tabs,
  Auswahl, Tönung (`context.colors.tint`) und Hell/Dunkel aus dem App-Thema vor. Kanal pro View `shoply/tab_bar/<id>`:
  `update`, `metrics` hin, `didSelect`, `metrics` zurück. Die View liegt randlos ganz unten, mit 14 pt Luft
  über der Kapsel für die angehobene Linse; Treffer außerhalb der Kapsel gehen an Flutter. Android und iOS < 26 zeigen
  weiter die D2-Kapsel `AppTabBar` (Weiche `MainScaffold.useSystemTabBar`). Rückfälle: Ist das gefundene
  Kapsel-Rechteck unplausibel (unter 44 pt hoch, schmaler als 44 pt pro Tab, nicht in der Bar), gilt die ganze Bar als
  Kapsel (nativ `platterFallback`, Dart `NativeTabBarMetrics.isFallback`). Entsteht die View nicht binnen 4 s oder
  antwortet ihr Kanal nicht, zeigt `MainScaffold` für die Sitzung die `AppTabBar`; `TabBarGeometry` bleibt im Baum.
  Flutters Touch-Verzögerung (`FlutterDelayingGestureRecognizer`) ist für die Bar abgeschaltet, sonst verliert iOS 27
  kurze Tipps. Liegt Flutter-Inhalt über der Kapsel (Route, Dialog, Overlay wie der Erfolgs-Moment; Dart prüft das nach
  jedem Frame mit Flutters Hit-Test), meldet Dart `covered`, und nativ entscheidet wieder Flutter über jede Berührung.
  Eine nicht gezeichnete Bar (offstage unter einer deckenden Route oder der Tastatur) gilt als frei.
- Erneuter Tipp auf den aktiven Tab: auf einer Unterseite zurück zur Wurzel, an der Wurzel nach oben scrollen
  (`scrollTabToTop`). Bei offener Tastatur ist die Leiste unsichtbar (`Offstage`). Kein Minimieren beim Scrollen und
  kein runder Avo-Knopf, beides gibt es nur im `UITabBarController` (Gründe in
  `docs/superpowers/specs/2026-12-13-native-tab-bar.md`, „Entscheidungen der Nacht“).
- Die Paywall `/pro` ist eine `ZoomPage` (`widgets/design/zoom_page.dart`): Sie wächst aus dem Element, das sie
  geöffnet hat, und schrumpft dorthin zurück (Zurück-Wischen 1:1, Reduce Motion: Überblendung). Öffnen über
  `ProGate.run`/`ProGate.openPaywall(origin:)`; ein schlichtes `context.push` wächst aus dem letzten Tipp
  (`ZoomOrigin`, in `app.dart` gestartet).
- Der Redirect macht keine Netzwerkabfrage mehr. Das Onboarding-Flag wird gecacht, sobald es `true` ist.
- Abstand zur Tab-Leiste nur über `ShellInsets` (`core/design/avo_metrics.dart`): `bottom` (enthält schon 16 pt),
  `aboveTabBar`, `tabBarBottom`, `tabBarHeight`, `tabBarTop`, `tabBarSide`. Mit System-Bar liest es UIKits Messung aus
  `TabBarGeometry`, das die Shell über die Tabs legt (iPhone 17 Pro, iOS 26.0: Kapsel 21 pt über dem Rand, 62 pt hoch,
  21 pt seitlich; D2 war 20/64/12). Außerhalb der Shell (Root-Navigator-Routen, Root-Overlay, `AvoToastHost`) gelten
  die D2-Werte. Ältere Screens nutzen das von der Shell erhöhte `MediaQuery.padding.bottom`.
- Rezept-Listen geben das angetippte `Recipe` als GoRouter-`extra` mit. Die Detailseite zeigt es sofort und lädt
  im Hintergrund nach.
- Deep Links (`shoply://`, Universal Links) kommen nur über `uriLinkStream` (app_links 6 liefert auch den
  Start-Link dort). Dieselbe URI innerhalb von 2 s wird ignoriert. Jeder `shoply://`-Link wird nur an einer Stelle
  übersetzt (`mapCustomSchemeLink` in `routes/deep_links.dart`); der Router und `DeepLinkService` nutzen beide sie. Notification-Taps (lokal und FCM) laufen alle
  über `NavigationService.handleNotificationData`; `shopping_complete`, `expense_split` und `split_reminder` mit
  `history_id` öffnen den Einkauf (`/history/<id>`, `push`: Zurück führt dorthin, wo man herkam).
- Web-Domain der App ist `joinavo.app` (AGB, Hilfe, Rezept-, Listen- und Teilen-Links, AASA). `shoplyai.app` ist seit
  2026 geparkt; eingehende Links von dort nimmt die App weiter an. Die erlaubten Hosts stehen nur in
  `AppConfig.acceptedHosts` (`core/constants/app_config.dart`), rechtliche Adressen nur in `LegalLinks`. Aktionslinks
  von außen (`shoply://add-item`, `create-list`) werden vor dem Schreiben gekürzt und geprüft.
- Teilen und Beitreten: Teilen-Links sind `https://joinavo.app/join/<CODE>`. Universal Links kommen auf iOS doppelt an
  (Flutters Deep Linking direkt an GoRouter und `DeepLinkService`); beide Wege landen auf `/join/<CODE>`
  (`joinPathFor` in `routes/deep_links.dart`, Code groß geschrieben). `/invite/<id>?code=` und `/list/<id>?code=`
  leiten auf `/join/<CODE>`. Beitreten per Code im Mehr-Menü der Listen-Übersicht (`JoinListScreen`), Beitreten
  per Link über `JoinLinkScreen` (fragt `joinListWithCodeResult`: wer schon Mitglied war, öffnet die Liste ohne
  „beigetreten“); beide schreiben über `ListRepository.joinListWithCode`, Mitglied entfernen über
  `ListRepository.removeMember` (nur die Besitzerin).
- Server-Rechte (G8, `docs/superpowers/specs/2026-12-13-server-rechte.md`): Beitreten läuft über die RPC
  `join_list_with_code` (setzt `role` und `joined_at` selbst, höchstens 20 Fehlversuche je Stunde), Namen und Bilder
  anderer Personen nur über `PublicProfileService` (RPC `get_public_profiles`: `id`, `display_name`, `avatar_url`;
  E-Mail-Adressen als Name nur für Listenpartner). `getListMembers` liest `list_members` und holt die Namen dazu.
  Solange die Migrationen nicht angewendet sind (`PGRST202`/`42883`, `isMissingServerFunction` in
  `core/utils/server_features.dart`), nimmt die App bis zum Neustart den alten Weg. Stufe 1
  (`20261213000000_g8_server_rights.sql`) schützt `owner_id`, `role` und `joined_at` per Trigger; Stufe 2
  (`20261213000100_g8_close_open_reads.sql`) schließt das Lesen fremder Listen und Profile und das Selbst-Eintragen.

## Listen und Artikel (wichtigster Datenfluss)

- `ListRepository.getUserLists()` holt alle Listen **in einer Abfrage** samt Artikelzahl und offenen Artikeln
  (PostgREST-Count-Embeds). Früher war das 1+1+N.
- `ListsNotifier` hört per Realtime auf Änderungen, **entprellt mit 400 ms**, eine Tabelle je Kanal
  (`ListRepository.overviewRealtimeTables`: eine Tabelle außerhalb der Publikation `supabase_realtime` legt sonst den
  ganzen Kanal still; `shopping_lists` ist nicht darin, G11). Artikel nur INSERT/UPDATE (`overviewRealtimeEvents`):
  DELETE-Ereignisse filtert weder RLS noch ein Filter, jede Löschung aller Nutzer hätte jede Übersicht neu geladen
  (W4). Gelöschte Artikel zeigt die Übersicht beim nächsten Laden. Laden mit 10 s Frist, neu laden nach
  dem Wiederverbinden (`ConnectivityService.onStatusChanged`); eine gleiche Liste setzt keinen neuen Zustand. Das
  Home-Widget bekommt die Listenauswahl nur bei geänderten Namen, die Häufig-gekauft-Vorschläge höchstens alle 10 min
  (G10).
- `ItemsNotifier` (pro Liste) ändert den Zustand **optimistisch**; Hinzufügen, Abhaken, Bearbeiten und Löschen
  gehen **alle** über die `ItemWriteQueue` (`data/services/item_write_queue.dart`, `itemWriteQueueProvider`):
  erst in SharedPreferences gespeichert (ein Schlüssel je Konto, Speichern gebündelt), dann sofort gesendet
  (Zeitlimit 15 s, höchstens 4 gleichzeitig), Zeilen nebeneinander, je Zeile und Konto in Tipp-Reihenfolge. Ohne Netz
  oder ohne gültige Anmeldung bleibt die Änderung stehen; Backoff 2–60 s, gesendet beim Wieder-online
  (`ConnectivityService`), auf dem Timer und nach einem Neustart (`AvoApp` hört auf `itemWriteQueueStarterProvider`:
  angemeldet liest die Queue die Einträge dieses Kontos und sendet sie, auch nach einem Wechsel A→B, dessen
  Einträge im Schlüssel von A bleiben; abgemeldet vergisst sie ihren Speicherstand und schreibt nichts mehr,
  Konzept 18 §7.2). Abgemeldet wird nichts gezeigt, gesendet oder verworfen. Jeder Server-Stand (Laden, Realtime,
  Aktualisieren) wird mit den wartenden Änderungen darüber gezeigt; Offline-Cache und Home-Widget folgen 300 ms
  später gebündelt. Zurückgerollt wird nur, was der Server ablehnt (nur diese Zeile; beim ersten Versuch wirft der
  Aufruf, später meldet es `ItemsNotifier.rejectedWrites`). Neue Artikel bekommen ihre `id` auf dem Gerät
  (`ItemRepository.insertItem`, nie zusammengeführt; 23505 für diese `id` gilt als „schon da“). Gleicher Name und
  Einheit wie ein offener Artikel wird zu einer **Erhöhung** dieser Zeile (`ItemWriteKind.increase`): beim Senden
  wird die aktuelle Menge gelesen und um die eigene erhöht; ist die Zeile weg oder erledigt, wird der Artikel als
  eigene Zeile angelegt. Pushes schickt die Queue nach dem Erfolg ihres Versuchs (`onSent`), nur solange die Änderung
  frisch ist (2 min). Gespeichert unter `item_write_queue_v1_<uid>` (geht beim bewussten Abmelden mit
  `clearAccountBoundPreferences`). **Nicht** über die Queue (ohne Netz scheitern sie wie früher): Preise,
  Umsortieren, Mehrfach-Hinzufügen („Milch, Eier“), Zettel-Import und die Wege von Avo und
  Rezepten über `ItemRepository.addItems`/`toggleItemChecked`. Vor solchen `addItems` gibt die Liste gehaltene
  Löschungen gleichen Namens frei und wartet darauf (`ItemsNotifier.releaseHeldDeletes`), sonst führte der Server
  den neuen Artikel in die gleich gelöschte Zeile zusammen. „Einkauf abschließen“ sendet vorher, was wartet
  (`flushWrites`, höchstens 2 s, `checkout_flow.dart`); ein ausstehender Einkauf, der erneut gesendet wird, ebenso
  (`TripHistoryController.beforeResend` → `ItemWriteQueue.flush`, höchstens 3 s).
- **Zettel lesen** (Listen-Menü Kamera/Foto/Datei, `attachment_sheet.dart` → `ListImportService` → Task `list_import`):
  Scheitert das Lesen, behält `listImportRetryProvider` das Bild 15 min im Speicher (nie auf der Platte, nur fürs
  angemeldete Konto, beim Abmelden sofort weg); das Menü bietet dann „Letzten Zettel erneut lesen“.
- **Löschen mit Widerrufen** (Liste, Artikel-Vollbild): `deleteItemLater` blendet die Zeile sofort aus und hält das
  Löschen in der Queue, bis der Toast weg ist (`releaseDelete` über `onDismissed`, spätestens nach 1 min, auch nach
  einem Neustart). Es trifft genau die Zeile mit der gesehenen `id` und geht nach deren früheren Schreibvorgängen
  raus; ein nie gesendetes Hinzufügen fällt mit ihm weg. `undoDelete` bringt dieselbe Zeile (gleiche ID, alle Felder)
  zurück, auch nach dem Verlassen der Liste. Kommt das Widerrufen zu spät, schreibt `ItemRepository.restoreItem` die
  Zeile mit ihrer ID zurück (Rückfall: neu anlegen, ohne Push).
- `ItemsNotifier.addItem` liefert die Zeile, die daraus wurde (`Future<ShoppingItemModel?>`, G4): die neue Zeile,
  bei gleichem Namen und gleicher Einheit die erhöhte bestehende, nach dem Senden die Zeile des Servers (auch mit
  dessen eigener `id`), ohne Netz die wartende. Den Event dafür nimmt `_queuedAdd` aus `ItemWriteQueue.events`
  (`ItemWriteSent`). Wer sofort reagieren will (Liste scrollt und hebt hervor), nutzt `onShown`, das direkt nach dem
  optimistischen Zustand kommt; das Ergebnis des Futures kann danach noch die `id` wechseln.
- Der Realtime-Kanal einer Liste ist nur offen, solange jemand `itemsNotifierProvider(listId)` beobachtet.
  Wer den Notifier nur liest (Avo, Scanner), prüft vorher `ref.exists`. Laden mit 10 s Frist; mit offenem Kanal lädt
  die Liste nach dem Wiederverbinden neu (G10).
- **Echo eigener Schreibvorgänge** (G10): `ItemRepository` merkt sich 30 s lang die Zeilen, die es für die
  Warteschlange, Preise und `restoreItem` geschrieben bzw. gelöscht hat (`RealtimeEchoFilter`); deren Realtime-Echo
  meldet es nicht weiter, denn die Liste zeigt die Serverzeile schon. Direktaufrufer (`addItems`,
  `toggleItemChecked`, `updateItemKeepingEcho`) und ein Umzug in eine andere Liste (`list_id`) behalten das Echo, im
  Zweifel wird wie bisher neu geladen. **Darum verlässt sich nichts auf das eigene Echo** (G10-Fixrunde): ein Laden,
  das ein eigener Write verwirft, lädt erneut, solange es das neueste ist (`_loadsStarted`); jedes `subscribed` des
  Kanals (erster Join, Rejoin nach Hintergrund) lädt; ein gescheitertes oder hängendes neuestes Laden wird bei offener
  Liste mit Pausen 2/5/15/60 s wiederholt (`_behind`). Eine späte Antwort nach der Frist gilt, solange kein neueres
  Laden lief (auch in `ListsNotifier`, wo nur die Antwort des neuesten Ladens gilt).
- Push an Mitglieder läuft im Hintergrund (`unawaited`) und blockiert keine Eingabe mehr.
- Neuer Artikel: Menge und Einheit liest `parseIngredient` auf dem Gerät, nur wenn der Text eine Ziffer enthält
  ("2 Liter Milch"). Die Kategorie kommt sofort aus `AiCategorizationService.categorizeLocal` (gelernt, Claude-Cache,
  Stichwörter); Claude (`categorize`) verfeinert danach im Hintergrund, das Hinzufügen wartet nie darauf. Nach einem
  Fehler fragt der Dienst eine Weile nicht: Kontingent bis `retry_after_s` bzw. Mitternacht, `ai_disabled` 15 min,
  `rate_limited` laut Server (sonst 1 min), `provider_error`/Netz/Zeitüberschreitung/Anmeldung 30 s, 1, 2, dann alle
  5 min; ein Erfolg setzt zurück. Artikel aus einer Pause behalten die lokale Kategorie.
- Zusammenführen gleicher Artikel nur bei gleicher Einheit.
- Kategorien sind sprachneutrale IDs (`dairy`, `fruits_vegetables`); die UI liest `item.categoryId ?? item.category`.
  Eigene Kategorien und Kategorie-Reihenfolge sind derzeit **nur lokal pro Gerät** (siehe OPEN-ISSUES).

### Listen-Detail-Screen

`screens/lists/list_detail_screen.dart` (~770 Zeilen, vorher 3.457) delegiert an `screens/lists/widgets/`:
`item_form_dialog.dart` (ein Dialog für Neu und Bearbeiten), `list_item_tile.dart`, `list_category_section.dart`
(`groupItemsByCategory()`, gecacht), `list_drag_controller.dart` (Drag ohne `setState`), `list_detail_menu.dart`,
`share_list_dialog.dart` und `list_detail_parts.dart`. „Einkauf abschließen“ gehört Teil B: `openCheckoutFlow`
(`b_slots.dart`) pusht `/checkout/:listId` (`screens/history/checkout/`), speichert über
`tripHistoryProvider` (`presentation/state/trip_history_provider.dart`: lokaler Verlauf pro Konto, optimistisch,
Widerrufen) und `ShoppingHistoryService.completeTrip` (Server-Funktion `complete_shopping_trip`, Rückfall auf
Einzel-Inserts, solange die Migration fehlt oder die Funktion zur Laufzeit scheitert). Den Erfolgsmoment V3 zeigt nur
B's Ablauf, Listen und Einkaufsmodus schließen danach nur. Offline bleibt der Abschluss sicher: eine dauerhafte
Warteschlange pro Konto (`data/services/trip_outbox.dart`, SharedPreferences `trip_outbox_v1_<uid>`) bekommt den
Einkauf vor dem ersten Senden, sendet bei Fehlern mit Wartezeit neu (2, 4, 8, 16, 30, dann 60 s) und stellt ihn beim
Start als „Nicht gespeichert“ wieder her. Gestrichen wird er bei einer Serverantwort (gespeichert oder abgelehnt),
bei „Widerrufen“ oder beim Löschen. Abmelden löscht die ganze Warteschlange und die Gerätewahl „Markt ändern“
(`trip_store_override_v1_<uid>`) mit den übrigen kontogebundenen Schlüsseln (`clearAccountBoundPreferences`); vorher
zählt die Warnung „{n} Änderungen sind noch nicht gesendet“ die wartenden Einkäufe mit (`countPendingChanges`). Das
erneute Senden ist idempotent: die App vergibt die Einkaufs-ID selbst
(`shopping_history.id`, die Artikelzeilen bekommen feste IDs daraus), ein Duplikat (`23505`) findet den schon
gespeicherten Einkauf und ergänzt nur fehlende Artikel. Solange ein Einkauf wartet, bleiben seine Artikel abgehakt.
Damit sie nicht zweimal gespeichert werden, sendet `TripHistoryController` die Einkäufe einer Liste nacheinander (der
zweite findet die Artikel dann nicht mehr abgehakt), und ein neuer Abschluss derselben Liste schließt den wartenden
Einkauf ab, statt einen zweiten anzulegen: V1 zeigt dann „Ein früherer Einkauf dieser Liste ist noch nicht
gespeichert“, übernimmt Markt, Betrag und Aufteilung und sendet ihn unter seiner ID (`waitingTripOf`, `retry`), Avos
`complete_list` nutzt `checkoutOrResume`. Die App läuft gegen den Server ohne die Migrationen
`b_trip_checkout*` (Einzel-Inserts nur mit vorhandenen Spalten) und mit ihnen (erst die Funktion, bei fehlender Funktion
oder Spalte der Rückfall). „Markt ändern“ im Einkauf-Detail speichert ohne `set_trip_store` nur auf diesem Gerät
(`data/services/trip_store_overrides.dart`, pro Konto); die Lesewege legen die Wahl über die Einkäufe, andere Mitglieder
sehen sie nicht. Das Widerrufen-Toast gibt die 2-minütige Zurückhaltung der Mitteilungen über
`AvoToast.show(onDismissed:)` frei (nach Ablauf, beim Ersetzen durch ein neues Toast), nicht über einen eigenen Timer.
Der gelernte Markt einer Liste kommt aus `shopping_history.store_chain` (Rückfall: Händler der Artikel). Ohne
Migration können zwei gleichzeitige Abschlüsse zwei Einträge ergeben (bekannte Grenze der Einzel-Inserts). Der Verlauf (`screens/history/`, W11) liest nur aus diesen
lokalen Providern: `/history` (V4, Monatsrückblick), `/history/:tripId` (V5), `/history/:tripId/amount` und
`/split` (V6, V7, Vollbild), `/splits` (V8); Ableitungen und der Home-Schnappschuss in
`presentation/state/history_view_provider.dart`, die Home-Abschnitte in `widgets/home_sections/home_history.dart`.

**Artikel hinzufügen (G4, Spec `docs/superpowers/specs/2026-12-13-artikel-hinzufuegen.md`):** Das Eingabefeld ist
`AddItemAccessory` (Glas-Kapsel, bündig mit der Tab-Bar-Kapsel über `ShellInsets.tabBarSide`) mit dem Composer
`widgets/list_detail_composer.dart`. Solange das Feld Fokus hat, liegt darüber genau eine Reihe Glas-Chips
(`SuggestionChipRow`, `widgets/design/suggestion_chips.dart`), nichts Deckendes über der Liste. Die Daten kommen
synchron aus `widgets/add_suggestions.dart`: vor dem ersten Buchstaben Rhythmus-Artikel (`addRestockNamesProvider`,
nur mit der Einstellung „Vorschläge“), meist gekaufte (`addFrequentItemNamesProvider`), unter fünf eigenen die festen
Vorschläge, ohne offene und ohne ausgeblendete (`maybeAlsoHiddenProvider`, 30 Tage, langer Druck „Nicht mehr
vorschlagen“); beim Tippen Chip 1 = der getippte Text, dahinter höchstens zwei lokale Ergänzungen (meist gekauft,
erledigt auf dieser Liste, letzte Einkäufe aus `TripHistoryCache`, Kategorie-Stichwörter), Menge bleibt. Chips mit
bekanntem Namen werden nicht neu zerlegt (nur die getippte Menge wird gelesen). Ein Angebot des Listen-Markts zum
getippten Text hängt als Preisschild am ersten Chip (`typedOfferFor`/`addTypedOffer` in
`offer_suggestions_bar.dart`), fehlt die PLZ, kommt einmal pro Sitzung der Chip „PLZ für Angebote“. Nach einem
einzelnen Hinzufügen scrollt die Liste die Zeile über das Eingabefeld und hebt sie kurz hervor (`HighlightableRow`),
VoiceOver sagt „{Name} hinzugefügt“; Fokus und Tastatur bleiben. Das Plus hat drei Zustände: ohne Fokus fokussiert es,
mit Fokus und leerem Feld ist es gedimmt (nur Haptik), mit Text fügt es hinzu.

Return in `AddItemAccessory` und im Avo-Composer: Auf iOS liest die App die Taste nicht selbst, UIKit schickt nach dem
letzten Buchstaben die Aktion des Felds (`done`/`send`, nie `newline`). Abgeschickt wird in `onEditingComplete`, nicht
in `onSubmitted`: mit `onSubmitted` baut Flutter nach jeder Aktion die Tastatur-Verbindung neu auf, und Tasten in
dieser Lücke gehen verloren. Auf Android schickt ein Tasten-Handler Return ab (dort würde es im mehrzeiligen Feld
einen Zeilenumbruch einfügen). Leert der Aufrufer das Feld beim Absenden, kürzt ein Formatter ein spätes
Tastatur-Update „alter Text + 1 bis 3 Zeichen“ auf die neuen Zeichen und schneidet danach weiter, solange die Tastatur
hinterherhängt (Fenster 1 s, beginnt bei jedem Schnitt neu; endet bei Text ohne den alten Anfang, Code-Änderung oder
Fokusverlust). Das Hinzufügen-Feld nimmt höchstens 200 Zeichen an (`maxLength`, Zähler ab 190); die Grenze sitzt
hinter diesem Formatter. Die Chip-Reihe hält nach einem Tipp still
(Haken, Chip gesperrt) und rückt erst nach 0,7 s ohne Tipp oder beim nächsten Tippen nach; während sie rückt, nimmt sie
keine Tipps an.

## Rezepte

- `RecipeService.getRecipes()` ist die eine Quelle für alle Rezeptansichten. Es cached 30 s pro Nutzer, teilt
  laufende Anfragen und schreibt den Offline-Cache.
- Der Rezepte-Tab lädt die Liste **einmal** über `recipesProvider`. Neu, Top-Autoren, Kategorien, "Für dich" und
  Suche werden im Speicher berechnet (`screens/recipes/recipes_home_data.dart`). Suche: lokaler Filter, 250 ms Debounce.
- `refreshRecipeData(ref)` invalidiert alles Rezept-bezogene.
- Die Ersteller-Seite liegt im Rezepte-Tab (`/recipes/author/:authorId`, Pfad über `creatorPath()`), damit die
  Tab-Leiste bleibt; `/author/:id` aus Links leitet dorthin weiter.
- Aufrufe zählt nur `RecipeService.trackRecipeView` (einmal pro Öffnen). Keyword-Labels: `recipe_auto_labeler.dart`.
- Karten in Scroll-Listen benutzen **kein** `AdaptiveGlass` mehr (jedes war eine native UiKitView). Glas nur noch
  auf fester Chrome (Suchkopf, Buttons).

## Avo (KI-Assistent)

- `avo_assistant_service.dart` ist der Ablauf (Werkzeug-Schleife über `ClaudeService.streamAvo`, Edge Function `ai`),
  dazu `avo_assistant_models.dart` (Antwortkarten als `AvoWidgetPayload`) und `avo_conversation.dart` (Verlauf,
  Einmal-Schlüssel fürs Löschen).
- Der Avo-Tab liegt in `lib/presentation/screens/avo/`: `AvoTabScreen` (Wurzel `/avo`; `?prompt=` und `?q=` aus
  einer URL füllen nur vor und senden nie; sofort senden nur über `openAvoWithQuestion`, das die Frage als
  `extra`/`AvoAsk` übergibt), `avoChatProvider` (`AvoChat`, ein Gespräch pro Konto, lebt über Tab-Wechsel hinweg,
  hält den Zustand jeder Karte und arbeitet nur mit dem `WidgetRef` der Tab-Wurzel) und `AvoBackend`
  (Schnittstelle zum Dienst, in Tests ein Fake). Schreibende Listen-Werkzeuge liefern über `AvoListChanges`
  (`lib/data/services/avo_list_changes.dart`, testbar über `AvoListWriter`) ein `AvoListChange` mit Gegen-Aktion
  für „Widerrufen“: Sie prüft vorher, ob die Daten unverändert sind; ein zusammengeführtes Hinzufügen bekommt nur
  die alte Menge zurück.
- Alle anderen Werkzeuge liefern ihre Karte als `AvoWidgetPayload.card(AvoCardData)` (Lesen und Rückfragen:
  Verlauf, Nachkauf, Rezepte, Wochenplan, Angebote, Kalorien, Schätzung, Allergie-Rückfrage) oder als
  `AvoWidgetPayload.record(AvoRecord)` (Schreiben mit Gegen-Aktion: mehrere Artikel auf einer Liste, Plan, Wasser,
  Gewicht, Training, Essen, Ziel, Einstellung, Modul, Kosten teilen), beide in
  `lib/data/services/avo_card_data.dart`. Mehrere Artikel auf einmal (Rezept, früherer Einkauf, Zettel) gehen über
  `AvoListChanges.addBatch` (`ItemRepository.addItems`, gleiche Zusammenführung wie „Zutaten auf die Liste“).
  Was erst ein Tipp der Person schreibt, schreibt der Dienst nie selbst: `log_food` zeigt nur die Schätzung
  („Eintragen“), `setup_nutrition_goal` immer die Vorschau („Übernehmen“, nennt jedes Feld, das sich ändert, auch
  einen Gewichtseintrag für heute), `allergies_remove` und `diet_remove` die Rückfrage (ohne Einwilligung „Ernährung
  und Allergien“ nur die Einwilligungskarte und ein neutrales Ergebnis), `add_to_plan` auf belegtem Tag „Dazulegen /
  Ersetzen“, `split_trip_cost` die Aufteilung zum „Teilen“ (Betrag und Zahler kommen aus dem Einkauf). Diese
  Entscheidungen sind reine Funktionen in `avo_tool_gates.dart` (getestet). Was Ziel- und Teilen-Tipp lesen und
  schreiben, liegt hinter `avoGoalStoreProvider` / `avoSplitStoreProvider` (`avo_stores.dart`): Der Tipp liest
  Ziel, Gewicht, Einkauf, Zahler und Aufteilung neu und schreibt nur, wenn alles noch wie auf der Karte ist; das
  übernommene Ziel behält Felder, die die Karte nicht zeigt (Wasser, Training, Tempo). Der Anteil des Zahlers
  bekommt dessen Konto-ID, damit `createSplits` ihn wieder als bezahlt anlegt; die Fußnote rechnet mit derselben
  Regel (`avoIsPayersShare`). Der Tipp auf „Entfernen“ (Allergie, Ernährung) schreibt über
  `avoSettingUpdateProvider`. Avo schaltet sich selbst
  erst nach dem Ende der Antwort aus. Die Karten liegen
  nach Bereich in `screens/avo/widgets/avo_*_sections.dart`, die Werkzeuge nach Bereich in den Teil-Dateien
  `lib/data/services/avo_tools_*.dart` (Erweiterungen des Dienstes).
- Jedes Werkzeug-Ergebnis geht durch `avoConsentFilter` (`avo_consent_filter.dart`): ohne „Kalorien, Gewicht und
  Ziele“ keine Summen, Ziele, Gewichte, Alter oder Größe, ohne „Ernährung und Allergien“ keine Allergien und keine
  Ernährung; die Postleitzahl nie (nur, ob eine gesetzt ist). Ein Werkzeug-Fehler geht nur als `tool_failed` an
  das Modell, nie mit dem Fehlertext. Tests rufen den Weg über `debugRunToolCall` auf.
- Foto an Avo (`AvoChat.sendPhoto`, `avo_chat_photo.dart`): Das Foto bleibt auf dem Gerät im Gespräch und geht nie
  in den `avo_chat`-Verlauf. Kontext Kalorien = Essen (`meal_photo`), Liste/Einkaufsmodus = Zettel (`list_import`),
  sonst fragt die Runde. Kamera und Fotoauswahl über `avoPhotoSourceProvider` (`image_picker`; „Kamera ist aus“
  kommt aus dessen Fehler `camera_access_denied`, nicht aus permission_handler, dessen Kamera-Prüfung im Podfile
  nicht einkompiliert ist); Dialog 11.3 erklärt einmal pro Installation vor der ersten Systemabfrage. Erst „Eintragen“ lädt ein Essensfoto in den
  privaten Bucket `meal-photos` (`MealPhotoStorageService`, Pfad `<uid>/…`).
- Die Sitzung setzt sich bei Account-Wechsel selbst zurück, der Verlauf wird auf die letzten 10 Nutzerzüge gekürzt.
- Fehler (G7, Vertrag in `docs/superpowers/specs/2026-12-13-ki-fertig.md`): Die Frage bleibt stehen, eine gescheiterte
  Runde fällt ganz aus dem Verlauf, „Erneut versuchen“ schickt sie genau einmal neu. Jedes Werkzeug hat 60 s, der
  Kontext-Abruf je Liste 4 s; „Stopp“ wirkt auch dabei. Listen-Karten folgen der `ItemWriteQueue`: wartet ein Artikel
  offline, zeigt die Karte „Wird gesendet“ ohne Widerrufen, danach erledigt oder „Nicht gespeichert“.
- Schreibende Tools (Artikel hinzufügen, abhaken, Rezept auf Liste) gehen über `ItemRepository` und schicken
  **eine** Push-Nachricht statt einer pro Artikel.

## Kalorien (Modul `AppModule.calories`, Teil B)

- **Routen** (`routes/areas/calories_routes.dart`): Tagebuch `/calories` ist ein Push im Home-Tab (`?date=YYYY-MM-DD`,
  nie nach heute; `?focus=water`). Kinder im Home-Tab: `goals` (Ziele, S13), dazu `week`, `weight`, `challenges`,
  `ideas` (vorerst die alten Screens), `water` leitet auf `/calories?focus=water` um. Dasselbe Ziele-Widget hängt als
  `/settings/health/goals` im Profil-Tab. Vollbild über dem Tab, aus dem man kommt, alle mit `ModuleGate`:
  `/calories/add` (S3), `/calories/add/photo` (S4), `/calories/add/estimate` (S5, das Foto nur als `extra`; ohne
  Foto zurück zur Kamera), `/calories/scan` (S6), `/calories/add/food/:foodId` (S7), `/calories/add/manual` (S8),
  `/calories/entry/:entryId?date=` (S9), `/calories/add/recipe/:recipeId` (S10, `openLogRecipe` in `b_slots.dart`
  pusht sie mit dem Rezept als `extra`) und `/calories/goals/setup` (S14). Alle Vollbild-Routen von Teil B
  (`bRootRoutes()` in `app_router.dart`: Avo, Kalorien, Plan, Angebote, Verlauf) stehen **vor** der Shell, damit sie
  über dem aktuellen Tab öffnen (AB2, A-R1). Einstellungsseiten von B für Siri und Widgets: `systemSettingsRoutes` in
  `lib/routes/areas/system_routes.dart` (B), unter `/settings` eingehängt.
- **Eintrage-Ablauf:** Die Seiten von S3 bis S8 tragen den Namen `kCalorieFlowPageName`. Nach „Eintragen“ schließt
  `popCalorieFlow` den ganzen Ablauf, die Person landet dort, wo S3 geöffnet wurde (Home, Rezept, Avo); der
  Rückgängig-Hinweis steht dort. Kamera → Schätzung und Kamera → Menge ersetzen die Kamera-Seite (`pushReplacement`).
  Alle Eintrage-Screens bauen auf `CalorieFlowScaffold` (Kopf, Inhalt, untere Kapsel über der Tastatur,
  „verwerfen?“-Dialog mit eigenen Texten). S9 speichert beim Verlassen.
- **Kameras sind nativ:** Barcode über `shoply/scanner` (VisionKit), Essensfoto und Fotoauswahl über `shoply/camera`
  (`ios/Runner/NativeChannels/MealCameraChannel.swift`: eigene `AVCaptureSession`, `PHPickerViewController`, beide
  Vollbild mit Überblendung, nie von unten; JPEG 1024 px, 80 %, nur im Speicher). Die Kamera-Erlaubnis fragt Dart
  über `shoply/scanner` erst nach dem eigenen Alert. Screens sprechen nur mit `calorieCameraProvider`
  (`CalorieCamera`), in Tests ein Fake.
- **Produkte und eigene Lebensmittel** (`state/calorie_food_provider.dart`): `lookupCalorieBarcode` fragt erst die
  eigenen Lebensmittel (`userFoodsProvider`, Tabelle `user_food`, lokal gespeichert, Schreiben über die
  Warteschlange), dann den Produkt-Cache auf dem Gerät (`calorieProductCacheProvider`, auch „Zuletzt gescannt“), dann
  Open Food Facts. `OpenFoodFactsService.search` und `lookupBarcode` werfen `OffRequestFailed` bei Netz- oder
  Serverfehlern; leer bzw. `null` heißt wirklich „nichts gefunden“. Fehlende Nährwerte (S7) werden als eigenes
  Lebensmittel mit Strichcode gemerkt.
- **KI-Schätzungen:** Foto über `mealPhotoAnalyzerProvider` (Task `meal_photo`), Text über
  `calorieNutritionEstimatorProvider` (Task `nutrition_estimate`, S8 und S10). Nichts wird ohne Prüfung gespeichert;
  Einträge behalten `estimated` und `confidence`. `quota_exceeded` merkt sich den Tag (`caloriePhotoLimitReachedProvider`),
  S3 zeigt dann das Tageslimit (für `nutrition_estimate` ebenso, `calorieTextEstimateLimitReachedProvider`). Das Foto
  lädt `CalorieDiary.attachPhoto` nach dem Eintragen im Hintergrund in `meal-photos` hoch und trägt den Pfad nach; das
  läuft im Provider, nicht im Screen, der da schon geschlossen ist. Es sucht den Eintrag per id (auch wenn S9 ihn auf
  einen anderen Tag gelegt hat); ist er inzwischen gelöscht (Rückgängig), wartet das Foto mit ihm auf „Widerrufen“
  und wird sonst nach dem Rückgängig-Fenster gelöscht.
- **Fotos löschen:** `CalorieDiary.deleteFood` nimmt den Eintrag, wie das Tagebuch ihn gerade hat (per id, mit einem
  später nachgetragenen Foto), und plant das Löschen des Fotos nach dem Rückgängig-Fenster (10 s, `MealPhotoCleanup`,
  auf dem Gerät gemerkt); „Widerrufen“ stellt die ganze Zeile wieder her und hebt das Löschen auf. `updateFood` behält
  ein später nachgetragenes Foto, wenn der Aufrufer das Foto nicht selbst ändert. Liegengebliebene Löschungen (offline,
  App im Fenster geschlossen) laufen, sobald `calorieBackendProvider` startet (er hört auf `mealPhotoCleanupProvider`,
  pro Konto), also mit der ersten Kalorien-Ansicht nach dem Start. Avo löscht nach seiner Bestätigungskarte über
  `FoodLogService.deleteEntryWithPhoto`, Zeile und Foto sofort. Gelöscht wird nur im eigenen Ordner `<uid>/`. Ein
  „Alle Essensfotos löschen“ gibt es erst mit S23.
- **Eigene Lebensmittel und die DB-Prüfungen:** `UserFood.fitsServer` spiegelt die Checks von `user_food` (Name 1–200,
  kcal 0–900 und Makros 0–100 pro 100 g, Portion/Packung > 0, Strichcode 6–14 Ziffern). `UserFood.fromEntry` und
  `UserFoodsNotifier.save` legen nichts an, was der Server dauerhaft ablehnen würde; S8 sagt es vorher. Lokal gemerkte
  Lebensmittel, die der Server nicht mehr kennt, verschwinden beim Abgleich (außer sie warten noch in der
  Warteschlange).
- **Dateien:** `state/calorie_entry_provider.dart` exportiert `calorie_camera_provider.dart`,
  `calorie_food_provider.dart`, `calorie_ai_provider.dart` und `calorie_person_provider.dart`; S3 besteht aus
  `calories_add_screen.dart` und den Segmenten `widgets/calorie_add_search|photo|barcode.dart`.
- **Lokal zuerst:** Jeder Tag ist ein `calorieDayProvider(dateKey)` (`state/nutrition_provider.dart`). Er startet mit
  dem Tag aus `CalorieDayStore` (SharedPreferences, heute und 14 Tage davor), fragt danach den Server und führt die
  Antwort mit der Schreib-Warteschlange zusammen (`mergeServerDay`). Der Server kann den Tag lesen, bevor ein
  Schreiben ankommt, das schon bestätigt ist, wenn die Antwort eintrifft (zum Beispiel beim Zurückkommen ins Netz,
  wenn Warteschlange und Neuladen gleichzeitig starten). Deshalb gilt für die eigenen Schreibvorgänge dieses Geräts:
  Was beim Start des Abrufs in der Warteschlange stand, und was während des Abrufs lokal geändert wurde
  (`applyLocalChanges`), liegt über der Antwort, nach ID, also weder verloren noch doppelt. Abrufe eines Tages laufen
  nie gleichzeitig (ein weiterer Aufruf läuft danach). Ändert ein anderes Gerät dieselbe Zeile gleichzeitig, gilt bis
  zum nächsten Abruf die Fassung dieses Geräts.
- **Schreiben** nur über `calorieDiaryProvider` (`CalorieDiary`): sofort im lokalen Tag, dann
  `CalorieWriteQueue` (dauerhaft, Wiederholung mit Backoff, „Nicht gespeichert“ bei Ablehnung), dann Apple Health.
  Rückgängig legt die Zeile an ihren alten Platz zurück (Reihenfolge nach `created_at`). Neue Spalten nur mit
  `app_flags.calories_schema_v2` (prüfen die Services).
- **Heute** ist `calorieTodayKeyProvider`: er rechnet sich um Mitternacht neu, sobald die App aus dem Hintergrund
  zurückkommt, und zur Sicherheit jede Minute (Timer stehen still, solange iOS die App pausiert). Alles, was
  „für heute“ schreibt (Home-Wasser,
  „Essen eintragen“ ohne Datum, „Heute nochmal eintragen“), liest die Uhr erst beim Tippen
  (`calorieTodayKeyNow`), damit ein über Nacht offener Screen nie in gestern schreibt.
- **Ziel:** `calorieGoalStateProvider` unterscheidet lädt / kein Ziel / gesetzt / Fehler und nimmt bis zur Antwort das
  gespeicherte Ziel. Ein Ladefehler sieht nie wie „kein Ziel“ aus (S1a nur bei `none`). S13 ändert einzelne Werte an
  Ort und Stelle (Feld und Stepper, kein Slider) und speichert beim Zuklappen als „Eigene Werte“ (`goalType custom`).
  S14 rechnet mit `GoalForm`/`GoalDraft` (Teil A kann das Formular im Onboarding zeigen) und
  `NutritionGoalCalculator` mit Tempo statt Zeitraum.
- **Abruf mit Zeitlimit:** Ein Tages-Abruf, der nach 20 s nicht antwortet (`calorieFetchTimeoutProvider`), zählt als
  Netzfehler; spätere Abrufe desselben Tages warten nicht mehr auf ihn.
- **Nachbartage:** Das Tagebuch lädt den Tag davor und danach mit. ±7 Tage wie im Konzept wären 42 Abfragen beim
  Öffnen; die 14 gespeicherten Tage öffnen ohnehin sofort mit Zahlen.
- **Wieder online:** Tagebuch und Home-Karte laden von selbst neu, sobald `isOfflineProvider` wieder `false` ist.
- **Home:** `widgets/home_sections/home_calories.dart` (`HomeCaloriesToday`, `HomeWaterTile`, Abend-Hinweis), in
  `home_sections.dart` re-exportiert. Die `…HasContentProvider` sind synchron und lesen zuerst das Modul.

## Benachrichtigungen

- Lokal: `flutter_local_notifications` (`NotificationService`, `MascotNotificationService`).
- Push: FCM. Der Token liegt in `users.fcm_token` (nur ein Gerät pro Nutzer). Versand über die Edge Function
  `send-push-notification`, Aufruf über `PushNotificationService.sendToUsers` / `sendToListMembers`. Die App schickt
  User-IDs (`user_ids`); die Function prüft je Empfänger „selbst oder gemeinsame Liste“, liest die Tokens mit dem
  Service-Key und löscht von FCM als `UNREGISTERED` gemeldete Tokens selbst. Antwortet noch die alte Function
  (`400 FCM token required`), schickt die App bis zum Neustart wie früher je Token (G8). Mehr als 100 Empfänger gehen
  in Blöcken zu 100. Die Bewertungs-Push (`type: recipe_rating`) baut die Function selbst in der Sprache der
  Empfängerin und nur einmal je Rezept und Person (`recipe_rating_pushes`); Texte, die die App selbst baut
  (Beitritt, Kostenteilung, für die alte Function auch die Bewertung), stehen in `translations/notifications.dart`
  und gehen in der App-Sprache des Absenders (`pushLanguageCode()`).
  Ein Token, das in mehr als einer `users`-Zeile steht, beliefert die Function nie (Doppel-Token-Sperre, G8-Folge);
  darum leert jedes Abmelden vorher das eigene Token (`SupabaseService.signOut` → `signOutReleasingPushToken`), und
  das Anmelden setzt es neu (`main.dart`, `signedIn`).

## Offline und Cache

- `OfflineCacheService`: Schlüssel mit Präfix `offline_cache_v2_`, wird bei Account-Wechsel und Logout geleert.
  Darin liegt auch die ganze Profilzeile (`getCachedUserModel`): scheitert der Abruf, liefert `currentUserProvider`
  sie, damit Allergien und Ernährung offline warnen. Solange nur diese Kopie da ist, lehnt
  `UserService.updateUserProfile` das Schreiben ab (`profileIsFresh`), damit sie nichts Neueres überschreibt (G10).
- **Fehler im Build** (G10, `core/utils/app_error_handling.dart`, in `main()`): Release zeigt statt Flutters grauer Box
  eine leere Fläche; `FlutterError.onError` und `PlatformDispatcher.onError` loggen nur den Typ und rufen die
  vorherigen Handler. Ein Crash-Reporter fehlt.
- **Controller in `initState`:** `AnimationController` und `Ticker` werden nie als `late final … = …` angelegt
  (`test/core/no_lazy_ticker_controllers_test.dart`).
- `UserCategoryPreferences`: pro Nutzer unter `user_category_prefs_v1_<uid>`.
- Externe Preis-/Angebotsdienste teilen sich `core/utils/request_throttle.dart` und cachen keine Fehler.
- Angebote einer Liste: 6-h-Schnappschuss pro Liste und Markt (`ListOfferSync`, SharedPreferences
  `offers_list_snapshot_v1:<listId>`). Listenkarten und das Angebots-Vollbild lesen nur diesen Cache, nie die Quelle.
  Was die Person an Angebotsflächen ein- und ausschaltet und welche Listen sie ausblendet, liegt pro Konto auf dem
  Gerät (`offers_display_prefs_v1:<uid>`, `offers_hidden_lists_v1:<uid>`); ein anderes Konto sieht nichts davon.
- Markt pro Liste: Tabelle `list_store_assignments_b` plus Gerätecache `list_store_guess_v1` (`ListStoreRepository`).
  Angebots- und Markt-Screens von Teil B, geöffnet mit den Helfern in `screens/offers/offer_paths.dart`:
  „Angebote der Woche“ `/offers` und „Angebote bei {Markt}“ `/offers/list/:listId` im Listen-Tab; als Vollbild über
  der Tab-Leiste (`offersRootRoutes`) `/offers/offer/:offerId`, `/offers/recipe/:recipeId`, `/stores/pick`,
  `/stores/region`; im Profil-Tab `/settings/offers`, `/settings/offers/region`, `/settings/offers/markets`.
  `/offers*` laufen durch `_OffersGate` (Kill-Switch: Fehlerseite, Modul aus: Dialog, Wechsel im offenen Screen:
  still schließen); `/stores/*` und `/settings/offers*` sind Kern und ohne Wächter.
- Lieblingsmärkte (Reihenfolge), „Markt automatisch erkennen“, „Nicht interessiert“ und die Pause des Hinweises
  „Postleitzahl festlegen“ liegen in denselben Konto-Einstellungen (`offers_display_prefs_v1:<uid>`). Im Onboarding
  (noch ohne Konto) gewählte Märkte warten unter `offers_pending_favorites_v1` und gehen an das erste Konto, das
  keine eigenen hat.
- Region: `RegionController` (`region_provider.dart`). „Standort verwenden“ (`locate()`) fragt einmal nach der
  Erlaubnis, ortet mit 3 s Zeitlimit und speichert nichts; gespeichert wird erst mit „Fertig“ (`saveRegion`).
  „Region entfernen“ (`remove()`) setzt `offers_region_removed_v1`, damit der Hintergrund keine Region nachlädt.
  Die Region liegt pro Gerät, nicht pro Konto (Owner-Frage in OPEN-ISSUES). Koordinaten werden nie gespeichert,
  nur die Postleitzahl (und der Ort); die letzte Ortung bleibt höchstens 30 min im Speicher (Märkte in der Nähe).

## Backend (Supabase)

- Tabellen siehe [CLAUDE.md](../CLAUDE.md) ("Supabase Schema"). RLS überall über `auth.uid()`.
- Edge Functions in `supabase/functions/`: `send-push-notification`, `extract-shopping-list`, `expire-subscriptions`, `delete-account` (siehe unten).
  Änderungen dort werden erst mit `supabase functions deploy <name>` live.
- SQL-Migrationen liegen in `database/migrations/` (historisch) und `supabase/migrations/`. Sie werden von Hand im
  Supabase-SQL-Editor ausgeführt.
- `upsert` auf `user_preferences` braucht `onConflict: 'user_id'`.

### Konto löschen

Die App bestätigt zuerst die Anmeldung (Apple: Identity Token mit Nonce, Google: erneute Anmeldung, E-Mail: Code,
`account_backend_supabase.dart`) und ruft dann die Edge Function `delete-account` auf. Sie prüft das JWT und dass die
Sitzung aus einer frischen Anmeldung stammt, höchstens 10 Minuten alt (bei Google und E-Mail aus dem `amr`-Eintrag im
JWT; `supabase/functions/delete-account/handler.ts`, Apple-Prüfung in `apple.ts`). Danach löscht die SQL-Funktion
`public.delete_account(uuid)` alles in einer Transaktion, auch den Auth-Nutzer
(`supabase/migrations/20261128000000_f9_delete_account.sql`): eigene Listen mit weiteren Mitgliedern gehen an das
Mitglied, das zuerst beigetreten ist, die übrigen werden gelöscht; Rezepte der Person werden gelöscht; Artikel in
fremden Listen bleiben ohne ihren Namen. Einkäufe, die die Person erfasst hat, die aber jemand anderes bezahlt hat,
gehen an den Zahler; offene Beträge, die andere der Person schulden, gelten als beglichen; Benachrichtigungen anderer,
die die Person nennen, werden gelöscht. In fremden Einkäufen bleibt der Name der Person als Text stehen (Zahler-,
Einkäufer- und Teilnehmername), nur die Verknüpfung zum Konto fällt weg. Die Function antwortet 200 gleich nach dem
Datenbankschritt; Storage-Dateien (direktes Löschen in `storage.objects` ist gesperrt) und der Apple-Token-Widerruf
(nur mit gesetzten Apple-Secrets) laufen danach im Hintergrund und ändern das Ergebnis nicht.

## Plattformen

iOS ist die Hauptplattform. `android/`, `macos/` und `web/` (Deep-Link-Seite und AASA) sind noch im Repo;
`linux/` und `windows/` sind entfernt. In-App-Käufe gibt es nur auf iOS.

Privacy Manifests (Apple verlangt sie für App, Erweiterungen und gängige SDKs, sonst wird der Upload abgelehnt):
`ios/PrivacyInfo.xcprivacy` (App: erhobene Datentypen und Required-Reason-APIs, auch für statisch gelinkte Plugins),
`ios/ShoppingListWidget/PrivacyInfo.xcprivacy` (Widget, App Group). Für Plugins, deren Podspec kein passendes Manifest
bündelt (`share_plus`, `connectivity_plus`, ohne Swift Package Manager auch `package_info_plus`, `file_picker`), kopiert
der `post_install`-Hook im `ios/Podfile` die Dateien aus `ios/PrivacyManifests/<pod>/` in das Framework. Neues Plugin
mit Required-Reason-API: Gründe im App-Manifest ergänzen, bei eigenem Framework ohne Manifest auch dort. Die
Berechtigungstexte stehen deutsch in `Info.plist` und übersetzt in `ios/Runner/{de,en}.lproj/InfoPlist.strings`; jede
Aussage muss zum Code passen. Version und Build kommen aus `pubspec.yaml`, die App liest sie über `package_info_plus`.

## Prüfen

- `dart analyze` (0 Errors, 0 Warnings) und `flutter test`. Jeder Screen und jede Komponente hat einen Test mit
  `layoutMatrix` aus `test/layout/layout_matrix.dart` (320–440 pt, Textgröße ×1,0–×3,1, fett, dunkel, Kontrast).
- `bash tool/design_check.sh A` (bzw. `B`): D2-Regeln in Screens und Widgets (keine festen Farben, Schriftgrößen,
  Animationsdauern, Material-Icons, direkte Haptik, keine Sheets oder Slider). Ausnahmen stehen im Skript;
  gewollte Einzelfälle tragen `// D2`, `// brand data` oder `// design-check: ok <Grund>`.
- Leistung: `integration_test/perf/` (S1 Liste scrollen, S2 Abhaken in Serie, S5 Rezepte-Tab) nur am echten iPhone
  mit `flutter drive --profile`, Anleitung im README dort. Nie im Simulator: das ersetzt die installierte App.
