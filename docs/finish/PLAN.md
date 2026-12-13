# Avo fertig machen: TestFlight für Dominiks Mutter, dann App Store

Diese Datei ist der **einzige aktuelle Stand** der Fertig-Phase (ab 27.11.2026). Jede Claude-Code-Sitzung liest sie
zuerst, nimmt sich genau ein Paket, arbeitet es fertig ab und schreibt das Ergebnis hierher zurück. Wissen lebt nur
hier und im Code, nicht in Sitzungen. `docs/redesign/a-sitzungen.md`, `b-sitzungen.md`, `status-A.md`, `status-B.md`
sind ab jetzt nur Nachschlagewerk (Konzepte, Specs, alte Funde); die Pakete dort sind durch diese Datei ersetzt.

**Ziel (Owner Dominik, 27.11.2026):** Die App ist fertig genug, dass seine Mutter sie täglich zum Einkaufen nutzt:
erst TestFlight, dann App Store. Fokus zuerst auf dem ganzen Einkaufsteil (Listen, Einkaufsmodus, Teilen, Angebote,
Einkauf abschließen, Verlauf). Alles soll sich wie eine native iOS-26-App mit Liquid Glass anfühlen und überall flüssig
sein, egal wo man hintippt.

**Nachtschicht 13.12.2026:** Auftrag, Regeln und Pakete G1–G12 stehen in
[`NACHT-2026-12-13.md`](NACHT-2026-12-13.md); sie gehen dieser Datei vor (Budget bis 97/98 %, zwei Familien A und B).
F4 → G5, F8 → G11, F10 → G8, F11 → G2/G4/G9. Die Regeln und die Simulator-Tabelle unten gelten weiter.

**Budget:** Es wird gearbeitet, bis das Wochenlimit („Weekly · all models“ in `mcp__ccd_session_mgmt__get_usage`)
90 % erreicht. Stand beim Start: 53 % (27.11.2026, Reset 29.11.2026 14:59 Uhr).

## Start-Prompt (immer derselbe, in einer neuen Claude-Code-Sitzung im Ordner `~/shoply-main`)

Steht in [`START-PROMPT.md`](START-PROMPT.md).

## Regeln für jede Sitzung

1. **Lesen:** diese Datei ganz, dann `CLAUDE.md` (Design System, Hard Rules, Build), dann nur die Unterlagen, die das
   Paket nennt.
2. **Arbeitskopie:** Die Sitzung läuft in ihrem eigenen Git-Worktree. Läuft sie direkt in `~/shoply-main`, legt sie
   zuerst mit dem Tool `EnterWorktree` einen eigenen Worktree an (`~/shoply-main` bleibt auf `main` und unberührt,
   dort liegen die geheimen Dateien). Zu Beginn: `git fetch -q origin`, dann
   `git merge --ff-only origin/main` (der Worktree ist von einem älteren lokalen `main` abgezweigt). Die drei geheimen
   Dateien aus `~/shoply-main` kopieren (`lib/core/config/env.dart`, `lib/firebase_options.dart`,
   `ios/Runner/GoogleService-Info.plist`; nie committen, nie ausgeben). Dann `flutter pub get`,
   `cd ios && LANG=en_US.UTF-8 pod install`, und sofort im Hintergrund `flutter build ios --simulator --debug` starten
   (der erste Build in einem neuen Worktree dauert bis zu 25 Minuten).
3. **Flutter-Version:** Auf diesem Mac läuft Flutter 3.44.8, das Repo erwartet 3.47. `flutter pub get` ändert deshalb
   `pubspec.lock`. **`pubspec.lock`, `ios/Podfile.lock` und `Package.resolved` nie committen**, außer das Paket ändert
   bewusst Abhängigkeiten (dann vorher hier eintragen). Vor jedem Commit `git checkout -- pubspec.lock`, falls nur so
   verändert.
4. **Paket nehmen (Claim):** In der Tabelle unten das erste Paket mit Stand „offen“ wählen, dessen „Wartet auf“ erledigt
   ist und dessen Dateien kein Paket „in Arbeit“ berührt. Stand auf `in Arbeit (<Sitzungsname>, <TT.MM.JJJJ HH:MM>)`
   setzen, nur diese Datei committen (`docs(finish): <Paket> in Arbeit`) und sofort `git push origin HEAD:main`. Wird der
   Push abgelehnt: `git fetch`, `git rebase origin/main`, prüfen, ob das Paket inzwischen vergeben ist, sonst erneut
   pushen. Ein „in Arbeit“, das älter als 6 Stunden ist und keinen Commit seitdem hat, gilt als verwaist und darf
   übernommen werden (in der Zeile vermerken).
5. **Höchstens 5 Pakete gleichzeitig in Arbeit** (Owner 27.11.2026 abends: „schneller, mehr Agenten überall“). Achtung: 16 GB RAM, am 27.11.2026 nur 17,7 GB Platte frei
   (Xcode-Zwischendateien 22 GB, Simulatoren 25 GB). Vor dem Start einer weiteren Sitzung `df -h /System/Volumes/Data`
   prüfen: unter 12 GB frei, keine weitere Sitzung starten.
6. **Tempo (Owner 27.11.2026):** Paket sofort in möglichst viele unabhängige Teile schneiden, mindestens 4 Subagents gleichzeitig, Review-Agent parallel zum Weiterarbeiten. Jeden fertigen, grünen Teil sofort nach `main` bringen (Regel 10/11), nicht erst am Paketende, damit abhängige Pakete früher starten.
   **Arbeitsweise:** Für jedes Paket einen kurzen Plan machen und dann mit **mehreren Subagents** (Agent-Tool) parallel
   arbeiten: je unabhängigem Teil ein Agent, jeder bekommt die Regeln aus `CLAUDE.md` „Design System“ und die genaue
   Dateiliste, Agents berühren nur Dateien ihres Teils. Skills laut `CLAUDE.md` (u. a.
   `superpowers:subagent-driven-development`, `superpowers:systematic-debugging` für Bugs,
   `superpowers:test-driven-development`, `frontend-design`/`ui-ux-pro-max` für UI). Vor dem Merge **ein
   Review-Agent**, der den ganzen Diff gegen `CLAUDE.md` und dieses Paket prüft (`superpowers:requesting-code-review`),
   dann `superpowers:verification-before-completion`.
7. **Im Simulator prüfen, nicht nur Tests:** Jede sichtbare Änderung wird im Simulator angesehen
   (`mcp__Claude_Code_iOS_Simulator__control`: `launch` mit dem gebauten `build/ios/iphonesimulator/Runner.app`, dann
   `screenshot`/`tap`). Simulator aus der Tabelle unten nehmen und dort als belegt eintragen (im Claim-Commit). Die App
   braucht eine Anmeldung; **Claude meldet sich nie selbst an** und gibt keine Passwörter oder Codes ein. Ist der
   Simulator nicht angemeldet, den Owner bitten, sich dort anzumelden, und so lange an Code und Tests weiterarbeiten.
8. **Testdaten im echten Konto:** Erlaubt ist eine eigene Liste **„Avo-Test“** im angemeldeten Konto (anlegen, Artikel
   hinzufügen, abhaken, Einkauf abschließen, teilen ohne Empfänger). Die echten Listen des Owners (z. B.
   „Einkaufsliste“) nur ansehen, nie ändern. Postleitzahl für Angebote im Simulator: 80331. Keine Käufe, kein Abo, keine
   Mitteilungen an andere Personen, kein Konto löschen.
9. **Server:** Keine Supabase-Migrationen anwenden, keine Edge Functions deployen, keine Secrets setzen. Was der Server
   braucht, kommt als Punkt in [`OWNER.md`](OWNER.md) (mit fertigem Befehl bzw. SQL-Datei).
10. **Last begrenzen (27.11.2026, Mac lief mit Last 400 und vollem Swap):** `flutter test` immer mit `-j 2` und nur die betroffenen Testdateien; die ganze Suite nur einmal pro Paket am Ende und nur, wenn `sysctl -n vm.loadavg` unter 40 liegt. Höchstens ein Testlauf und ein Build gleichzeitig pro Sitzung. Subagents schreiben Code, Tests startet nur die Hauptsitzung.
    **Prüfen vor dem Merge:** `dart analyze` (0 errors, 0 warnings), `bash tool/design_check.sh` (keine neuen Funde),
    betroffene Tests plus `flutter test test/layout` für geänderte Screens, `flutter build ios --simulator --debug` grün,
    Simulator-Screenshot der geänderten Screens. Die ganze Suite `flutter test` einmal im Hintergrund laufen lassen;
    rote Tests, die nicht vom Paket kommen, hier unter „Bekannte rote Tests“ eintragen statt sie zu ignorieren.
11. **Merge:** `git fetch`, `git rebase origin/main` (Konflikte selbst lösen, Absicht beider Seiten erhalten), erneut
    `dart analyze`, dann `git push origin HEAD:main`. Nie force-pushen. Paketzeile auf `erledigt (<Datum>, <Commit>)`
    setzen und unter „Ergebnis der Pakete“ 3–6 Zeilen schreiben: was jetzt geht, was bewusst offen blieb, neue Funde.
    Neue Funde, die kein Paket abdeckt, als neue Zeile in die Tabelle (Stand „offen“).
12. **Aufräumen am Ende:** Das eigene Xcode-DerivedData des Worktrees löschen
    (`~/Library/Developer/Xcode/DerivedData/Runner-*`, dessen `info.plist` als `WorkspacePath` den eigenen Worktree
    nennt), Simulator in der Tabelle freigeben.
13. **Weiter oder Schluss (gleich nach dem eigenen Claim und noch einmal am Ende):**
    `mcp__ccd_session_mgmt__list_sessions` und diese Datei ansehen, `mcp__ccd_session_mgmt__get_usage` lesen. Liegt „Weekly · all models“ unter 88 %, es ein
    freies Paket gibt und weniger als 5 Pakete in Arbeit sind: eine neue Sitzung mit `mcp__ccd_session__start_session`
    starten (`initiation: "user_asked"`, `context: "fresh"`, `use_worktree: true`, `effort: "xhigh"`, `prompt` = der
    Text aus `START-PROMPT.md`, `background` = „Fertig-Phase der Avo-App, Stand in docs/finish/PLAN.md“). Ab 88 %:
    keine neue Sitzung, laufende Arbeit sauber abschließen, „Stand“ unten aktualisieren. Am Schluss dem Owner in 5–8
    Zeilen sagen, was erledigt ist und was er selbst tun muss (`OWNER.md`).

## Simulatoren

| Simulator | iOS | Angemeldet | Belegt von |
|---|---|---|---|
| iPhone 17 Pro `8D683CF3-FEA0-45F7-932A-63FFE64BEF8C` | 27.0 | ja (Dominik, 27.11.2026) | frei (g1-tab-bar hatte ihn 13.12. 01:45–01:58; installiert ist der Build der G1-Nacharbeit; System hell, Kontrast aus, Textgröße `large` wie vorher; PLZ 80331) |
| iPhone 17 `EB7F5DAF-8C04-4864-AD5B-6053F2C9DA7C` | 26.5 | nein (am 27./28.11. nie angemeldet) | frei |
| iPhone 17 Pro `81B02A59-B29C-4CAC-B661-1587006A0764` | 26.0 | ja (Dominik, Pro aktiv; 27.11.2026) | frei (g1-tab-bar hatte ihn 13.12. 01:54–01:58 für einen Tipp-Vergleich; installiert ist jetzt der Build der G1-Nacharbeit statt des G7-Builds; Avo-Modul im Konto aus, nichts geändert) |
| iPhone 15 Pro `295F62EC-26AC-490D-B283-1DA215BFAA68` | 17.2 | nein | frei |
| Avo Vorschau (iPhone 17 Pro) `CE628BBB-C9DB-4545-9ED1-318B894D5346` | 26.5 | offen | **reserviert für den Owner**: die Hauptsitzung installiert dort nach jedem fertigen Paket den aktuellen `main`. Sitzungen benutzen ihn nicht. |

## Pakete

Reihenfolge = Priorität. Welle 1: F1, F3, F7. Welle 2: F2, F5, F6. Welle 3: F4, F8.

| Paket | Stand | Wartet auf | Dateien (grob) |
|---|---|---|---|
| F1 Liste und Einkaufsmodus: Bugs und Feinschliff | erledigt (28.11.2026, 873ccbb + 2cf551c) | – | `lib/presentation/screens/lists/{list_detail,shopping_mode,item_editor}_screen.dart`, `screens/lists/widgets/`, `ItemsNotifier`/`ItemRepository`, `widgets/design/avo_toast.dart`, `ios/Runner/NativeChannels/` (Haptik) |
| F3 Angebote, Einkauf abschließen, Verlauf | erledigt (28.11.2026, ea43173…8468a77) | – | `lib/presentation/screens/offers/`, `screens/history/`, B8-Dienste und -Provider |
| F7 Release-Vorbereitung TestFlight | erledigt (27.11.2026, a64f976) | – | `pubspec.yaml` (Version), `ios/Runner/Info.plist`, `ios/PrivacyInfo.xcprivacy`, App-Name, `core/constants/legal_links.dart`, `docs/finish/OWNER.md` |
| F2 Listen-Übersicht, Teilen, Beitreten | erledigt (28.11.2026, 4982f03) | F1 | `screens/lists/{all_lists,list_settings}_screen.dart`, Teilen-Widgets, `lib/routes/`, `ListRepository`, `web/` (AASA) |
| F5 Apple-Gefühl Teil 2: Avo-Tab, Rezepte, Paywall | erledigt (28.11.2026, 6602187…fa131c9) | – | `screens/avo/`, `screens/recipes/`, `screens/subscription/` |
| F6 Kalorien und Wochenplan für TestFlight | erledigt (27.11.2026, 89d0aa4) | – | `screens/calories/`, Modul-Schalter |
| F4 Apple-Gefühl Teil 1: Home, Listen-Tab, Profil, Onboarding | → G5/G1/G3 (Nacht 13.12.) | F1, F2 | `screens/home/`, `screens/profile/`, `screens/onboarding/`, `screens/auth/`, `main_scaffold.dart` |
| F8 Gesamttest wie die Mutter, Leistung, letzte Fehler | → G11/G10 (Nacht 13.12.) | F1–F7 | alles, nur Fehlerbehebung |
| F9 Konto löschen: Edge Function `delete-account` | erledigt (28.11.2026, 16b9b99…32afedc; Deploy: OWNER.md §8) | – | neu `supabase/functions/delete-account/` (nicht deployen), `screens/profile/account/account_backend_supabase.dart`, `docs/finish/OWNER.md` |
| F10 Server-Rechte: Listen und Profile (RLS) | → G8 (Nacht 13.12.) | F2; `pg_policies` vom Owner (OWNER.md §1) | neue Migration in `supabase/migrations/` (nicht anwenden), `ListRepository.joinListWithCode`/`getListMembers`, `recipe_service.dart` (Autoren), `push_notification_service.dart`, `list_activity_service.dart`, `web/list.html` |
| F11 Reste aus F3 (Bausteine, kleine Funde) | → G2/G4/G9 (Nacht 13.12.) | – | `widgets/design/{swipe_actions,row_actions,glass_toolbar}.dart`, `avo_icons.dart`, `items_provider.dart`, `screens/history/open_balances_screen.dart`, `translations/avo.dart` |

### F1 Liste und Einkaufsmodus

Funde aus dem Simulator am 27.11.2026 (iPhone 17 Pro, iOS 27, angemeldet):
1. **P1: „Undo“ im Hinweis macht nichts rückgängig, sondern hakt den Artikel darunter ab.** Einkaufsmodus: Artikel
   abhaken → Hinweis „Checked off: Milch · Undo“ → Tipp auf „Undo“ hakt den Artikel ab, der unter dem Hinweis liegt
   (zweimal nachgestellt). Der Tipp geht durch den `AvoToast` hindurch, oder die Liste springt unter dem Finger, weil
   der abgehakte Artikel nach „In the cart“ wandert. Ursache mit `superpowers:systematic-debugging` finden, Test
   schreiben, überall prüfen, wo `AvoToast` über einer Liste liegt.
2. **Leere graue Kästchen** neben jedem Artikel (Liste, Einkaufsmodus, Artikel-Vollbild): Artikelbilder fehlen (B4).
   Bis Bilder da sind: kein leeres Kästchen, sondern ein Kategorie-Symbol bzw. gar kein Platzhalter (D2-Artboards in
   `docs/redesign/design-quelle.md` prüfen).
3. „Finish shopping“ ist vor dem ersten Haken halb durchsichtig und liegt über dem letzten Artikel; der letzte Artikel
   ist hinter Knopf und Tab-Bar nicht ganz sichtbar (Abstand unten über `ShellInsets`).
4. Kategorie falsch: „Tiefkühlerbsen erbsen“ landet unter „Trockenwaren“, „Tiefkühlerbsen“ unter „Tiefkühl“. Erkennung
   prüfen (nicht neu bauen, eigenes Projekt laut `docs/OPEN-ISSUES.md` §5).
5. Aus `docs/redesign/a5-stand.md`: Return auf der Tastatur schickt im Eingabefeld nicht ab; Abhaken ohne Netz wird
   zurückgerollt (keine Warteschlange in `ItemsNotifier`, A's `WriteQueue` prüfen); Rückgängig beim Löschen legt den
   Artikel mit neuer ID an; `AvoToast` verdeckt kurz das Eingabefeld.
6. Haptik: `AvoHaptics.success/warning/error` rufen den Kanal `shoply/haptics`, den es nativ auf `main` nicht gibt
   (Rückfall auf einfache Vibration). Der Swift-Code liegt auf dem Zweig `backup/lokal-2026-11-27`
   (`AvoSystemChannels` in `LiquidGlassViewFactory.swift`); nur den Haptik-Teil als eigene Datei nach
   `ios/Runner/NativeChannels/` übernehmen und in `ShoplyNativeChannels` registrieren (`shoply/accessibility` gibt es
   dort schon, nicht doppelt anlegen). Neue Swift-Datei muss ins Xcode-Projekt.

### F3 Angebote, Einkauf abschließen, Verlauf

Angebote zeigten am 27.11.2026 nur „Where do you shop?“ (keine PLZ im Simulator). Mit PLZ 80331 und der Liste
„Avo-Test“ durchspielen: Angebote je Markt, Preis auf die Liste, Markt wählen, Einkauf abschließen (Erfolgsmoment,
Rückgängig), Verlauf, Einkauf-Detail, Betrag, Kosten teilen (ohne zweite Person nur bis zur Vorschau). Offen aus
`b-sitzungen.md` „B8 Reste“ und „B8c“: B's Übergangsbausteine durch A's Bausteine ersetzen (`AmountField`,
`AvoBarChart(selectedIndex:)`, `MenuValueRow`, `RowActions`, `AvoToast.show(onDismissed:)`, `numberXL`); offline
abgeschlossene Einkäufe dauerhaft speichern (heute nur Arbeitsspeicher, A-V22). Die Migrationen `b_trip_checkout*`
nicht anwenden (OWNER.md); die App muss ohne sie funktionieren. Listen ohne Markt zeigen keine Angebote
(OPEN-ISSUES §4): für TestFlight einen klaren Hinweis „Markt wählen, um Angebote zu sehen“ statt Leere.

### F7 Release-Vorbereitung TestFlight

Version `1.1.4+31` → `1.2.0+32` (Owner-Entscheid, falls anders gewünscht: hier ändern). Anzeigename auf dem
Homescreen „Avo“ (heute prüfen: `CFBundleDisplayName`), alle Berechtigungstexte in `Info.plist` auf Deutsch und
ehrlich (Standort-Text aus OPEN-ISSUES §4, Kamera, Fotos, Mikrofon, Sprache), `PrivacyInfo.xcprivacy` vollständig,
Versionsanzeige aus `package_info_plus` statt fest „1.0.0“, rechtliche Links funktionieren, Release-Build kompiliert
(`flutter build ios --release --no-codesign`). Sicherheits-Scan laut `CLAUDE.md` („Before a TestFlight/App Store
release“). App-Icon: A10 wartet auf den Owner, vorhandenes Icon bleibt. Ergebnis ist eine vollständige, abhakbare
Liste in `OWNER.md`: was der Owner in Xcode, App Store Connect, Supabase und Firebase tun muss, in der Reihenfolge, mit
fertigen Befehlen.

### F2 Listen-Übersicht, Teilen, Beitreten

Listen-Karte zeigt oben einen großen einfarbigen roten Block (Listenfarbe ohne Bild/Symbol): nach D2 gestalten.
Teilen-Link `https://shoplyai.app/join/<CODE>` führt ins Leere (Route `/join/:code` fehlt, OPEN-ISSUES §4); Beitreten
per Code im Mehr-Menü muss funktionieren, damit die Mutter eine Liste mit der Familie teilen kann.
`ListRepository.removeMember` fehlt. Listen umsortieren scheitert immer (Spalte `order_index` fehlt): Umsortieren für
TestFlight ausblenden und die Migration als Punkt in OWNER.md vorbereiten. Listen-Info „Zuletzt geändert“ leer
lassen oder ausblenden.

### F5 und F4 Apple-Gefühl (iOS 26 Liquid Glass)

Owner 27.11.2026: „gerade sind noch so viele Sachen nicht iOS Liquid Glass“. Je Screen im Simulator (hell, dunkel,
große Schrift) gegen iOS-26-Systemapps (Erinnerungen, Notizen, Musik) prüfen und angleichen, innerhalb der D2-Regeln in
`CLAUDE.md`: schwebende Ebene (Toolbar-Knöpfe, Tab-Bar, Eingabeleiste, schwebende Knöpfe) ist echtes natives Glas über
`GlassSurface`; große Titel, die beim Scrollen in die Toolbar wandern; Scroll-Kante unter der Toolbar; Zurück-Wischen
überall; Kontextmenüs beim langen Drücken; Federn statt fester Dauern; Haptik nach `AvoHaptics`; keine Ruckler beim
Öffnen jeder Seite (Profile-Build, `integration_test/perf/`). Erst eine Fundliste je Screen (Agent pro Bereich), dann
beheben. Keine Sheets/Slider (Hard Rule).

### F6 Kalorien und Wochenplan

`bash tool/design_check.sh` schlägt nur noch hier an (60 Funde in `weekly_summary_screen`, `challenges_screen`,
`what_can_i_eat_screen`, `weight_tracking_screen`, `weight_chart`, `macro_bar`). Für TestFlight: diese alten Screens
ausblenden (Einstiege entfernen, Modul bleibt optional) oder in D2 umbauen, wenn es klein ist. Der Wochenplan
(`origin/feature/b7-plan`, 1 WIP-Commit) bleibt draußen. Ziel: Design-Check grün, kein Einstieg führt in einen
alten Screen.

### F9 Konto löschen

Funde aus F7 (27.11.2026): Die App ruft beim Konto löschen die Edge Function `delete-account` auf
(`account_backend_supabase.dart:196`), die es weder im Repo noch in Supabase gibt (`list_edge_functions` am
27.11.2026: `ai`, `extract-shopping-list`, `send-push-notification`, `expire-subscriptions`, `dobi-notify`). Apple
verlangt Kontolöschung in der App (Richtlinie 5.1.1(v)). Bauen: JWT prüfen (`auth.getUser()`), mit dem Service-Key
eigene Daten (Listen, bei denen man Besitzer ist, samt Artikeln und Mitgliedschaften; Mitgliedschaften in fremden
Listen; Rezepte nach Owner-Entscheid; Verlauf, Kalorien, Fotos in den Storage-Buckets `profile-pictures`,
`meal-photos`, `recipe-images`) und zuletzt den Auth-Nutzer löschen; Antwortvertrag so, wie die App ihn erwartet;
Deno-Tests. Deploy-Befehl in OWNER.md §8 steht schon. Nichts deployen.

### F10 Server-Rechte für Listen und Profile

Funde 1 und 2 des F7-Scans (Belege in `docs/OPEN-ISSUES.md` §1 und OWNER.md §1): `shopping_lists` mit
`is_shared = true` ist für jedes Konto lesbar, `list_members` nimmt Selbst-Einträge mit beliebiger `role`,
Mitglieder dürfen `owner_id` ändern; `users` ist für fremde Konten mit allen Spalten lesbar (E-Mail, Allergien,
Alter, Größe, FCM-Token). Ziel: SELECT auf `shopping_lists` nur für Besitzer und Mitglieder; Beitritt nur über eine
`security definer`-RPC `join_list_with_code(code)` mit `role = 'member'`; `owner_id` nur durch den Besitzer;
`users` nur die eigene Zeile, für andere eine View/RPC mit `id, display_name, avatar_url`; Pushes per User-ID statt
Token. App zuerst umstellen (läuft mit alten und neuen Regeln), dann Migration als Datei für den Owner, mit Test auf
einem Supabase-Branch (OPEN-ISSUES §1, Muster „b_trip_checkout“). Grundlage: die `pg_policies`-Ausgabe aus OWNER.md
§1. Wartet auf F2, weil beide `ListRepository` ändern. Aus F9: Beim Konto löschen erbt das Mitglied mit dem
ältesten `list_members.joined_at` die Liste; solange Clients sich selbst mit beliebigem `joined_at` eintragen
können, lässt sich das ausnutzen. Die RPC `join_list_with_code` soll `joined_at` selbst setzen.

### F8 Gesamttest

Skill `foolproof-testing`: wie die Mutter (Deutsch, große Schrift, iOS 26.5): App öffnen, Liste anlegen, Artikel per
Text und Sprache, Einkaufsmodus, abhaken, rückgängig, Einkauf abschließen, Liste teilen, Avo fragen, Rezept auf die
Liste. Jeder Tipp auf jedem Screen: nichts hängt, nichts ruckelt, kein englischer Text. Funde beheben oder als Paket
eintragen.

### F11 Reste aus F3

Klein, je ein Agent: `SwipeAction` braucht einen neutralen grauen Stil („Nicht interessiert“, „Diese Woche
ausblenden“ sind jetzt grün); `RowActions` ohne Haptik beim Öffnen des Kontextmenüs; Inline-Titel-Überblendung in
`GlassToolbar`; Kategorie-Symbole der Angebotszeilen sind Material-Glyphen (`categories.dart`, mit F5's neuen
`AvoIcons` prüfen); die zwei `SpringCollapse` (Angebote, Verlauf) und `SpringRows` als ein Baustein in
`widgets/design/`; Vollbild-Seiten haben unter „Bewegung reduzieren“ kein Zurück-Wischen (Überblende-Route);
`ItemsNotifier.addItem` soll die gespeicherte Zeile liefern (dann entfällt das Raten in `offer_actions._savedRow`);
V8 „Bezahlt“: ein erneutes Senden nach später Ablehnung schickt der anderen Person eine zweite Mitteilung;
`avo_set_region` sagt noch „Region“ (Screen heißt „Postleitzahl“); `LiquidGlassGroup` übernimmt geänderte Tönung
ebenfalls erst bei neuer Ansicht.

## Ergebnis der Pakete

(Neueste oben. Je Paket 3–6 Zeilen.)

**F3 (28.11.2026, ea43173…8468a77):** Einkauf abschließen geht nicht mehr verloren: dauerhafte Warteschlange pro Konto
(`trip_outbox.dart`), Neusenden unter derselben ID ohne Doppel und ohne gelöschte Zeilen, Sendungen einer Liste
nacheinander, ein wartender Einkauf wird beim nächsten Abschluss (V1 und Avo `complete_list`) wieder aufgenommen,
Abmelden warnt; läuft mit dem heutigen Server ohne `b_trip_checkout*` („Markt ändern“ dann nur auf dem Gerät). B8c
erledigt (`AmountField`, `AvoBarChart`, `numberXL`, `MenuValueRow`, `RowActions`, `AvoToast.onDismissed`,
`addItemsSkippingOpen`), neu `PressHighlight`. Zwei Prüfungen (Mutter-Sicht 40, iOS-26-Gefühl 28 Funde) abgearbeitet:
Wochenangebote lazy und ohne Flackern, „Auf die Liste“ mit sofortigem Toast und ehrlichem „Widerrufen“, Marktwahl ohne
Sackgasse, „Postleitzahl“/„Meine Märkte“, Listen ohne Markt zeigen „Markt für {Liste} wählen“, Verlauf lazy mit
Druck-Hervorhebung. Echte Fehler behoben: `SpringCollapse` beim Schließen, ladende Liste → Angebot in vorhandenen
Artikel gemischt, Langdruck las Aufteilung nie vorab, Suchleiste lief bei AX5 über, **natives Glas übernahm neue
Parameter nicht** (schwebender Hauptknopf, der erst aktiv wird, blieb weiß auf weiß, z. B. „Fertig“ auf der
Postleitzahl-Seite; betrifft auch Rezepte/Kalorien). Simulator: iPhone 17 (26.5) war nie angemeldet, Durchgang auf
iPhone 17 Pro (iOS 27) nach F1 nur teilweise (Last 400–800, Eingaben 5–10 s verzögert): Liste „Avo-Test“, PLZ 80331
gesetzt, Glas-Fund; **F8 spielt Angebote je Markt, Preis auf die Liste, Abschluss, Verlauf, Betrag, Teilen ohne Last
durch.** Tests nach dem letzten Merge: 7060 grün, 1 rot (nicht F3, unten). `flutter build ios --simulator` lief nach dem
letzten Merge nicht mehr durch, weil iCloud das Flutter-SDK in `~/Documents/flutter2` auslagert (Platte 98 %, „readInto
failed … Operation timed out“); letzter grüner Build `367f265` (vor dem einzeiligen Glas-Fix). **Owner: Platz schaffen
oder das SDK aus `~/Documents` verlegen, sonst hängen alle Flutter-Läufe.** Offen: Zeile F11.

**F2 (28.11.2026, 4982f03):** Teilen-Links `https://joinavo.app/join/<CODE>` landeten über
`DeepLinkService._parseWebPath` auf Home (Universal Links kommen doppelt an, Flutter-Deep-Linking + app_links); jetzt
führen beide Wege, `shoply://join/<CODE>` und alte `/invite|list/<id>?code=` auf „Liste beitreten“, eine Regel für
Codes (`core/utils/share_code.dart`, auch für gemerkte Links im Onboarding), wer schon Mitglied ist, öffnet die Liste.
`ListRepository.removeMember` (nur Besitzerin), Push „beigetreten“ öffnet die Liste; Listen-Info: „Zuletzt
geändert“ nur mit Einträgen (es schreibt nie jemand hinein), Entfernen mit Rückmeldung, Löschen/Verlassen erst mit
bekanntem Besitzer; Listen-Karte ohne Foto: helle Tönung + Farbquadrat statt rotem Block. Umsortieren bot keine UI
an; Migration `order_index` liegt bereit (OWNER.md §2). `web/`: AASA/nginx `/join/*`, `list.html` zeigt den Code.
Geprüft: `dart analyze` 0/0, design_check grün, 472 betroffene Tests grün (Links, Routen, Repo, Listen-Info,
Teilen, ListCard, Übersetzungen), Simulator-Build grün; im Simulator: Listen-Karte (helle Tönung + Quadrat), „Liste
beitreten“ mit `zz9 9zz` → „Keine Liste gefunden“, Teilen-Code von „Avo-Test“, `shoply://join/<code klein>` →
„Liste beitreten?“ → Liste öffnet. **Nicht geprüft:** echter Beitritt mit zweitem Konto (keine Anmeldung erlaubt;
F8 am Gerät), Universal Link `https://joinavo.app/join/…` (AASA dort fehlt noch), ganze Suite (Last). Offen: RLS-Delete auf `list_members` für die Besitzerin (OWNER.md §1, F10);
Landingpage braucht `/join/*`-Seite (OWNER.md §7); `JoinLinkScreen` zeigt bei schon-Mitglied ohne geladene Listen
„beigetreten“ (kosmetisch, F8); `DeepLinkService._parseCustomSchemePath` ganz auf `mapCustomSchemeLink` umstellen (F8).

**F9 (28.11.2026, 16b9b99…32afedc):** Konto löschen ist gebaut, aber nicht angewendet/deployt (OWNER.md §8:
Migration, `supabase functions deploy delete-account`, optional Apple-Secrets, Test mit Wegwerf-Konto). SQL-Funktion
`public.delete_account` löscht in einer Transaktion bis einschließlich `auth.users` (geteilte Listen an das zuerst
beigetretene Mitglied, eigene Rezepte weg, von anderen bezahlte Einkäufe an den Zahler, offene Beträge erledigt),
getestet mit PGlite gegen einen Nachbau des echten Schemas (lesend abgefragt: FKs, Trigger, Rechte). Edge Function:
Frische aus der eigenen Sitzung (`amr`, 10 min; laut GoTrue-Code ändert ein Refresh sie nicht), Apple per Identity
Token + Nonce, 200 gleich nach dem Löschen, Dateien und Apple-Widerruf im Hintergrund (74 Deno-Tests). App erkennt
eine verlorene Antwort über `getUser()` (`user_not_found`). Zwei Reviews eingearbeitet. Kein Simulator-Build und
kein Durchlauf: nichts Sichtbares oder Natives geändert, 8,7 GB frei, Last 200–400; Kompilieren über
`test/widget_test.dart`, Löschen-Screen über die Layout-Matrix. Ganze Suite nicht gelaufen (Last). Offen, → F8:
Apple-Konto ohne verknüpfte Apple-Identität landet immer bei „neu bestätigen“. Owner: `subscription_transactions`
werden mitgelöscht (Aufbewahrungspflicht prüfen); der Name bleibt als Text in fremden Einkäufen (steht in der
Datenschutz-Herleitung). F10-Hinweis zu `joined_at` steht dort.

**F5 (28.11.2026, 6602187…fa131c9):** Je Bereich eine Fundliste gegen iOS-26-Systemapps (Avo-Tab 27, Rezepte 29 + 26,
Paywall 20 Funde), dann 7 Agents parallel. Avo-Tab: Inhalt läuft sichtbar unter Composer/Tab-Bar/Toolbar (deckendes
Band unten war der Kern von „nicht Liquid Glass“), Kontextmenü am Finger, Tastatur verankert das Gespräch, kein toter
Sprachknopf. Rezepte: Inline-Titel überall, gepinnte Suche, Kontextmenüs mit Vorschau (Karten, Zutaten, Schritte),
iOS-Wischen, Ersteller-Seite im Tab (`/recipes/author/:id`), Kochmodus unter Glas, Editor mit Zeit-Rädern und
mitgehendem Zurück-Wischen. Paywall: Ladezustand, Netz-Wechsel, Schließen nach `shoply://pro`, Testphase nur aus
StoreKit (OWNER.md §4). Die 82 roten Rezepte-Tests und `avo_tab_root_test` waren lazy `late final`-Controller, jetzt in
`initState` (8 Stellen). Geprüft: `dart analyze` 0/0, design_check ohne F5-Funde, betroffene Tests grün (zuletzt
+418 Avo, +1149 Rezepte/Editor/Kochmodus, +212 Paywall), Simulator-Build grün, Simulator (angemeldet, Pro): Avo-Tab,
Rezepte-Tab mit Inline-Titel, Rezept-Detail mit Kontextmenü, Pro-Ansicht der Paywall. Nicht im Simulator gesehen:
Kaufansicht (Konto ist Pro), Kochmodus, Editor, Tastatur im Avo-Tab (Last). Offen/neu: F4: Home-Hinweis verspricht
fest 14 Tage (`home_pro_hint.dart`/`kProTrialDays`), soll `subscriptionTrialOffersProvider` nutzen; F8: voller Wisch
über einem Textfeld im Rezept-Editor löst nur das Aufziehen aus (Test nutzt Aufziehen + Tippen), Glas-Budget im
Avo-Tab jetzt bis 5 Flächen (Konzept 16 §1.4 sagt 3), Umsortieren im Editor bewusst nicht gebaut; Owner:
`in_app_purchase_storekit` als direkte Abhängigkeit (heute `// ignore: depend_on_referenced_packages`). Aus F1: Aktionsleiste im
Rezept-Detail liegt in `AvoToastClearance` (erledigt); Avo-Karte „hinzugefügt“ bei wartenden Artikeln und deaktivierte
`GlassIconButton` (40 %) nicht gemacht, → F8.

**F1 (28.11.2026, 873ccbb + 2cf551c):** Undo im Hinweis: Der Tipp kam erst nach Ablauf (4 s) an und traf die Zeile
darunter; jetzt bleibt danach 0,8 s nur die „Widerrufen“-Stelle aktiv und führt die Aktion aus, und `GlassSurface`
lässt keine Tipps mehr durch das native Glas (betrifft alle schwebenden Flächen). „Einkauf abschließen“ deckend, keine
leeren Bild-Kästchen, Return schickt ab, Kategorie Tiefkühl, nativer Haptik-Kanal, Offline-Warteschlange
`ItemWriteQueue` mit Löschen-halten/Widerrufen (gleiche ID). Vier Reviews (Teile, Re-Reviews, Gesamt) eingearbeitet.
Im Simulator gesehen: Knopf, Platzhalter, Return, Kategorie, Seitenrand des Postleitzahl-Hinweises, Toast-Logs; der
Undo-Tipp selbst ließ sich unter Last (Swap voll, Eingaben 5–10 s verzögert) im Simulator nicht in 4 s auslösen, nur
per Widget-Test belegt: **F8 prüft ihn am Gerät/Simulator ohne Last.** Offen/neu: F3/F5/F6 sollen schwebende Leisten
unten (z. B. Rezept-Detail) in `AvoToastClearance` legen, sonst liegt der Hinweis darauf; F5: Avo-Karte zeigt bei
wartenden Artikeln „hinzugefügt“; F4: Abmelde-Dialog soll `ItemWriteQueue.pendingCount` zeigen (K18); F4/F5:
deaktivierte `GlassIconButton` noch mit 40 % Deckkraft; F8: ~15 weitere States legen AnimationController erst lazy an;
F10/Owner: Insert mit App-`id` und Trigger auf `updated_at` (OWNER.md §1). An F3: `checkout_flow.dart` und
`trip_history_provider.dart` warten jetzt vor dem Speichern bzw. erneuten Senden auf die Warteschlange (`flushWrites`).

**F6 (27.11.2026, 89d0aa4):** `bash tool/design_check.sh` ist auf allen 313 Dateien grün. Gewicht (S16) und „Was kann
ich essen?“ (S21) sind klein in D2 neu gebaut (inline eintragen, Wischen zum Löschen mit Rückgängig, Health-Löschung
wird beim Rückgängig zurückgenommen; Rezept öffnet über dem Home-Tab). Woche (S15) und Challenges (S19) sind gelöscht,
`/calories/week` und `/calories/challenges` leiten aufs Tagebuch, Challenges-Zeile und Wochen-Tap sind weg. Neu:
`weight`/`goals`/`ideas` stehen hinter `ModuleGate` (vorher bei Modul aus per Link offen). Wochenplan geprüft: bleibt
bei `released: false` überall aus, auch bei gespeichertem `meal_plan: true` (Test). Tagebuch-Fix wie bei F3: ein
`late final` AnimationController wurde erst in `dispose` angelegt („deactivated widget's ancestor“); dasselbe Muster
ist ein Kandidat für die roten Rezepte-Tests (F5). Kalorien-, Routen-, Modul- und Übersetzungstests: 1476 grün; ganze
Suite und Simulator-Screenshot offen (Last über 200, nur 8,4 GB frei; für F8). Offen in OPEN-ISSUES §5: S15/S19 neu in D2, Restpunkte
von S16/S21, Avo-Tool-Text zu Challenges.

**F7 (27.11.2026, a64f976):** Version 1.2.0+32. Berechtigungstexte gegen den Code geprüft, Deutsch in `Info.plist`,
Englisch über `InfoPlist.strings`; Health fragt nur noch Schreibrechte an (Lesen hatte keine Funktion); Privacy
Manifests für App und Widget, Podfile-Hook bettet Manifeste in `share_plus`, `connectivity_plus` (und ohne SPM in
`package_info_plus`, `file_picker`) ein; `ios/Podfile.lock` bewusst nur mit neuer `PODFILE CHECKSUM` committet
(Regel 3). `shoplyai.app` ist geparkt: alle Links auf `joinavo.app`, alte Links gehen weiter. In Release keine Logs
mehr, Aktionslinks geprüft. Release-Build `flutter build ios --release --no-codesign` grün (1.2.0/32, 49,1 MB), im Bundle geprüft: App-, Widget- und vier Pod-Manifeste, `de`/`en` `InfoPlist.strings`, alter Gemini-Key nicht im Binary. Tests der geänderten Dateien grün; die ganze Suite wurde wegen Regel 10 (Last über 40) abgebrochen und steht bei niedriger Last noch aus. Kein Simulator-Durchlauf (Owner-Vorgabe, nur Texte und Konfiguration). Für F8: ohne SPM landet die Dev-Abhängigkeit
`integration_test.framework` im Release-Bundle (harmlos, aber unnötig).
Offen/neu: Server-Lücken und `delete-account` (F9, F10, OWNER.md §1/§8); Datenschutzerklärung; Herleitung der
ASC-Angaben in `docs/finish/app-datenschutz.md`. Für F2: Teilen-Links bauen jetzt immer `https://joinavo.app/join/<CODE>`,
die AASA dort kennt `/join/*` noch nicht (OWNER.md §7), `_parseWebPath` verwirft beim `invite`-Link `?code=`. Für F6:
Wer die Übernahme aus Apple Health baut, muss Leserechte in `HealthKitChannel.swift` und `NSHealthShareUsageDescription`
(Info.plist + beide `InfoPlist.strings`) wieder ergänzen.

## Bekannte rote Tests

- `test/layout/screens/b/history_checkout_layout_test.dart`: seit F3 grün (Ursache `SpringCollapse` legte den
  Controller erst in `dispose` an). `test/avo/avo_tab_root_test.dart`: seit F5 grün.
- `test/data/services/item_write_queue_test.dart` „writes older than seven days are dropped when loading“ (F1): seit
  G9 (13.12.) grün; der Eintrag kam von der echten Uhr, die Test-Uhr steht auf dem 27.11. (Fix im Test).
- `test/layout/screens/b/avo_tab_layout_test.dart` und `calories_layout_test.dart` waren am 27.11. abends rot (Ticker
  in `dispose`, `avo_tab_screen.dart`, `calories_diary_screen.dart`); nach F5/F6 nicht erneut geprüft.

## Stand

28.11.2026 früh: F9 erledigt (Konto löschen, wartet auf OWNER.md §8). In Arbeit: F2, F3. Danach frei: F4 und F10
nach F2, F8 nach F2/F3/F4.

27.11.2026 abends: F7 erledigt (a64f976). Für TestFlight fehlen nur noch Owner-Schritte (OWNER.md §2–§6);
vor Mamas Start die Entscheidung zu F10 (OWNER.md §6).

27.11.2026: Fertig-Phase eingerichtet. `main` = `4f7e78e` (letzter Code 09.11.2026). App baut und läuft im Simulator,
Anmeldung klappt, Listen und Einkaufsmodus funktionieren bis auf die Funde in F1. Lokale, nicht gepushte Änderungen
von Dominiks Mac liegen auf `backup/lokal-2026-11-27`; `~/shoply-main` steht jetzt auf `main`.
