# Was nur Dominik tun kann (Fertig-Phase)

Sitzungen ergänzen diese Liste; erledigte Punkte löschen. Details zu Server-Punkten: `docs/OPEN-ISSUES.md`.
Stand 27.11.2026 (F7 Release-Vorbereitung). Reihenfolge = Reihenfolge der Arbeit. Befehle im Ordner `~/shoply-main`.
Supabase-Projekt: `rtwzzerhgieyxsijemsd`. Apple-Team: `CTBGYBDPP4`. Bundle-ID: `com.dominik.shoply`.

## KI einschalten (G7, 13.12.2026): Schlüssel setzen, sichern, deployen, Rauchtest

Heute läuft keine KI: in Supabase fehlt `ANTHROPIC_API_KEY`, jede Anfrage endet mit `502 provider_error` (die App
zeigt dann klare Meldungen mit „Erneut versuchen“, Kategorien kommen lokal). Der Server-Code im Repo ist fertig und
getestet (214 Deno-Tests), aber nicht deployt. Dieser Block ersetzt die alten Avo-Schritte aus §2. Reihenfolge, alles
im Ordner `~/shoply-main` nach `git pull`:

- [ ] **Schlüssel anlegen:** Claude Console → API Keys → neuer Schlüssel; dort auch **Settings → Limits** eine
      harte Monatsgrenze setzen (z. B. 20 €).
- [ ] **Secret setzen.** `read -rs` fragt den Schlüssel unsichtbar ab, so landet er weder in der Shell-History noch
      auf dem Bildschirm (einfügen, Enter):
      ```bash
      read -rs K && supabase secrets set ANTHROPIC_API_KEY="$K" --project-ref rtwzzerhgieyxsijemsd; unset K
      supabase secrets list --project-ref rtwzzerhgieyxsijemsd   # Name muss erscheinen
      ```
- [ ] **Laufende Version sichern.** In einem leeren Ordner **außerhalb** des Repos, sonst überschreibt der Download
      die neuen Dateien in `supabase/functions/`:
      ```bash
      mkdir -p ~/g7-sicherung/supabase
      supabase functions download ai --project-ref rtwzzerhgieyxsijemsd --workdir ~/g7-sicherung --use-api
      supabase functions download extract-shopping-list --project-ref rtwzzerhgieyxsijemsd --workdir ~/g7-sicherung --use-api
      ```
      (Kennt deine CLI `--use-api` nicht, ohne den Schalter; dann braucht sie Docker.)
- [ ] **Sicherung prüfen.** Nur wenn beide Befehle ohne Fehler durchlaufen, ist die Sicherung brauchbar:
      ```bash
      ls ~/g7-sicherung/supabase/functions/ai/index.ts ~/g7-sicherung/supabase/functions/ai/deno.json \
         ~/g7-sicherung/supabase/functions/_shared ~/g7-sicherung/supabase/functions/extract-shopping-list/index.ts
      (cd ~/g7-sicherung/supabase/functions/ai && npx --yes deno check --config deno.json index.ts ../extract-shopping-list/index.ts)
      ```
      **Fehlt etwas oder ist `deno check` rot: nicht deployen**, erst die Commits der laufenden Versionen notieren,
      für jede Function einzeln. In `supabase functions list --project-ref rtwzzerhgieyxsijemsd` die Spalte
      `UPDATED_AT` von `ai` und von `extract-shopping-list` ablesen (die Zeit ist UTC, darum das `+0000`), dann:
      ```bash
      git log -1 --format='%h %ci %s' --until='<UPDATED_AT von ai> +0000' -- supabase/functions/ai supabase/functions/_shared
      git log -1 --format='%h %ci %s' --until='<UPDATED_AT von extract-shopping-list> +0000' -- supabase/functions/extract-shopping-list supabase/functions/_shared
      ```
      Hashes notieren: `ai` `________`, `extract-shopping-list` `________`. Das ist die beste Annahme: wurde damals
      ungespeicherter Code deployt, weicht die laufende Version davon ab.
- [ ] **Tests, dann deployen:**
      ```bash
      (cd supabase/functions/ai && npx --yes deno test --config deno.json --allow-env --allow-net=127.0.0.1 . ../_shared ../extract-shopping-list)
      supabase functions deploy ai --project-ref rtwzzerhgieyxsijemsd
      supabase functions deploy extract-shopping-list --project-ref rtwzzerhgieyxsijemsd
      ```
      Wird mit `ai` deployt (kein eigener Schritt): `check_items` sagt dem Modell jetzt auch, was `pending: true`
      heißt (G12-B, Avo hakt offline über die Warteschlange ab).
- [ ] **Rauchtest im Simulator.** Vorher im Testkonto: Profil → Module → **Avo an** (sonst gibt es keinen Avo-Tab)
      und eine Liste **„Avo-Test“** anlegen, damit keine echte Liste angefasst wird. Dann: Avo fragen „Was steht auf
      meiner Liste Avo-Test?“ (Antwort läuft ein, Listenkarte kommt); „Setz Milch auf Avo-Test“ (Karte „1
      hinzugefügt“, Kategorie Milchprodukte, nach ein paar Sekunden ggf. verfeinert); „Kann ich den Wochenplan
      einschalten?“ (Avo sagt „kommt bald“); über das Menü der Liste „Avo-Test“ ein Foto eines Zettels lesen lassen.
      Läuft die App seit dem 502 schon, bis zu 5 Minuten warten oder neu starten (die Kategorie-KI pausiert nach
      Fehlern).
- [ ] **Logs prüfen:** Dashboard → Edge Functions → `ai` → Logs. Erwartet: `✅ [AI] categorize 200`,
      `🔵 [AI] avo_chat stream started`, `✅ [AI] avo_chat end_turn`. `… 502 provider_error … ANTHROPIC_API_KEY secret
      is not set` heißt: Secret fehlt noch. Andere 502/400 bei `avo_chat`: bitte die Zeile an Claude geben (Restrisiko
      laut Spec `docs/superpowers/specs/2026-12-13-ki-fertig.md`: Ersatzmodell nach einer Ablehnung).
- [ ] **Rückweg**, falls nach dem Deploy Avo oder „Zettel lesen“ schlechter laufen als vorher. Mit geprüfter
      Sicherung:
      ```bash
      supabase functions deploy ai --project-ref rtwzzerhgieyxsijemsd --workdir ~/g7-sicherung
      supabase functions deploy extract-shopping-list --project-ref rtwzzerhgieyxsijemsd --workdir ~/g7-sicherung
      ```
      Ohne brauchbare Sicherung von den notierten Commits aus (je Function ihr eigener Hash von oben):
      ```bash
      git worktree add ~/g7-rueckweg-ai <hash ai>
      supabase functions deploy ai --project-ref rtwzzerhgieyxsijemsd --workdir ~/g7-rueckweg-ai
      git worktree remove ~/g7-rueckweg-ai
      git worktree add ~/g7-rueckweg-esl <hash extract-shopping-list>
      supabase functions deploy extract-shopping-list --project-ref rtwzzerhgieyxsijemsd --workdir ~/g7-rueckweg-esl
      git worktree remove ~/g7-rueckweg-esl
      ```
      Das Secret bleibt dabei gesetzt; die alte Version nutzt es nur, wenn sie es kennt.
- [ ] Den alten Gemini-Key in Google AI Studio widerrufen (steckt in alten Builds).

## 0. Jetzt

- [ ] Im Simulator **iPhone 17 (iOS 26.5)** in der App anmelden, damit zwei Sitzungen parallel testen können.
- [ ] Platz schaffen: Xcode-Zwischendateien (werden beim nächsten Build neu erzeugt) löschen, wenn gerade keine
      Sitzung baut: `rm -rf ~/Library/Developer/Xcode/DerivedData/*`

## 1. Dringend, unabhängig vom Release: Sicherheitslücken auf dem Server (F7-Scan, 27.11.2026; G8, 13.12.2026)

Heute in Produktion (am 13.12. erneut gelesen): Jedes Konto kann alle geteilten Listen samt Code lesen, sich selbst in
jede Liste eintragen (auch als `owner` und mit beliebigem `joined_at`), als Mitglied die Liste übernehmen
(`owner_id`), alle Profile mit E-Mail, Allergien, Alter, Größe und Push-Token lesen, und die deployte Push-Function
(Version 24) prüft den Aufrufer gar nicht. **G8 hat das gebaut, angewendet ist nichts.** Spec:
`docs/superpowers/specs/2026-12-13-server-rechte.md`. Die App ab G8 läuft in jedem Zwischenschritt; alte Builds
laufen bis Schritt (d). Reihenfolge einhalten:

- [ ] **Vorher: laufende Push-Function sichern** (Version 24 liegt nicht im Repo). In einem leeren Ordner
      **außerhalb** des Repos, sonst überschreibt der Download die neue Function:
      ```bash
      mkdir -p ~/g8-sicherung/supabase
      supabase functions download send-push-notification --project-ref rtwzzerhgieyxsijemsd \
        --workdir ~/g8-sicherung --use-api
      ```
      Liegt danach unter `~/g8-sicherung/supabase/functions/send-push-notification/`. Rückweg zu Version 24, falls nach
      (a) etwas klemmt: `supabase functions deploy send-push-notification --project-ref rtwzzerhgieyxsijemsd
      --no-verify-jwt --workdir ~/g8-sicherung`. (Kennt deine CLI `--use-api` nicht, ohne den Schalter; dann braucht
      sie Docker.)
- [ ] **Vorher: Tests der Push-Function** (auf dem Mac der Nacht war kein Deno installiert; die 92 grünen Tests aus
      G12-B sind von der Abnahme nicht nachgeprüft). Nur bei „ok … 0 failed“ weiter mit (a):
      ```bash
      (cd supabase/functions/send-push-notification && npx --yes deno test --config deno.json --allow-env --allow-net=127.0.0.1 .)
      ```
- [ ] **(a) Push-Function deployen** (Pushes per User-ID, prüft „selbst oder gemeinsame Liste“, baut die
      Bewertungs-Push selbst, löscht tote Tokens selbst; alte Builds mit `{token}` gehen weiter):
      ```bash
      supabase functions deploy send-push-notification --project-ref rtwzzerhgieyxsijemsd --no-verify-jwt
      ```
      `--no-verify-jwt` hält die heutige Einstellung (Version 24 läuft so); die Function prüft das Login selbst.
      Rauchtest mit einem Build ab `main` 436311b (G8) auf einem **echten iPhone** (`flutter run -d <iPhone>`; der
      Simulator bekommt keine FCM-Pushes) oder dem nächsten TestFlight-Build: eine mit Jannis geteilte Liste öffnen und
      einen Artikel hinzufügen. Im Dashboard unter Edge Functions → `send-push-notification` → Logs steht dann eine
      Zeile `[send-push-notification] mode=user_ids recipients=1 sent=1 skipped=0 removed=0 failed=0 not_allowed=0
      shared_token=0 bad_token=0` (eine Zeile).
      Solange APNs nicht geklärt ist (§3), steht dort `failed=1 fcm_errors=…` statt `sent=1`; wichtig ist
      `not_allowed=0`. Ab (a) bekommen **Bewertungs-Pushes alter Builds 403** (sie schicken ein Token, und auf diesem
      Weg erlaubt die neue Function nur sich selbst und Listenpartner; teilen Bewerterin und Autorin eine Liste, geht der
      alte Weg weiter, mit dem Text des alten Builds); mit dem G8-Build gehen sie wieder, sobald (b) angewendet ist.
      **Mit (a) kommt auch die Doppel-Token-Sperre** (G8-Folge): Ein Push-Token, das in mehr als einer `users`-Zeile
      steht, wird nicht mehr beliefert (sonst kann jemand ein fremdes Token in die eigene Zeile schreiben und sich selbst
      einen Push mit eigenem Text schicken). Echte Doppel gibt es, wenn auf einem Gerät nacheinander zwei Konten
      angemeldet waren und das erste sein Token behalten hat; dieses Gerät bekäme dann gar keine Pushes mehr. Darum
      gleich nach (a) im SQL-Editor nachsehen und die Doppel leeren (die Geräte speichern ihr Token beim nächsten
      App-Start von selbst neu). Die beiden Blöcke **einzeln** ausführen (sonst zeigt der Editor nur das Ergebnis des
      zweiten), erst zählen:
      ```sql
      select count(*) as doppelte_tokens from (
        select fcm_token from public.users where fcm_token is not null and fcm_token <> ''
        group by fcm_token having count(*) > 1
      ) d;
      ```
      Nur wenn die Zahl über 0 ist, dann leeren:
      ```sql
      update public.users set fcm_token = null
      where fcm_token in (
        select fcm_token from public.users where fcm_token is not null and fcm_token <> ''
        group by fcm_token having count(*) > 1
      );
      ```
      Im Log steht danach `shared_token=0`; steht dort später öfter eine Zahl über 0, sag Claude Bescheid.
- [ ] **(b) Stufe 1 anwenden**, gleich nach (a) (bricht nichts; bis dahin gehen auch neue Bewertungs-Pushes nicht,
      weil ihr Merker `recipe_rating_pushes` fehlt): Inhalt von
      `supabase/migrations/20261213000000_g8_server_rights.sql` im **SQL-Editor** ausführen. Neu: RPCs
      `join_list_with_code` und `get_public_profiles`, Wächter für `owner_id`, `role` und `joined_at` (Einträge in
      `list_members` nur noch für sich selbst, als Mitglied nur in geteilte Listen), Tabellen `list_join_attempts` und
      `recipe_rating_pushes`. Prüfen:
      ```sql
      select proname from pg_proc where proname in ('join_list_with_code', 'get_public_profiles');
      select tgname from pg_trigger where tgname like 'g8_guard%';
      select to_regclass('public.recipe_rating_pushes'), to_regclass('public.list_join_attempts');
      ```
      Erwartet: zwei Funktionen, zwei Trigger, zwei Tabellen. Danach App neu starten und einmal per Code einer Liste
      beitreten (zweites Konto) und die Mitglieder einer geteilten Liste ansehen (Namen da).
- [ ] **(c) Den Build mit G8 auf alle Geräte bringen** (TestFlight, Mama, Jannis, beide Macs). Prüfsignal, dass kein
      altes Gerät mehr läuft: **14 Tage lang keine Zeile `mode=token`** in den Logs von `send-push-notification`
      (Dashboard → Logs, Suche `mode=token`). Die Logs reichen dort je nach Tarif nur wenige Tage zurück: darum
      mindestens alle 2–3 Tage nachsehen oder im Log Explorer den ganzen Zeitraum abfragen. Erst dann (d).
- [ ] **Restrisiko bis (d) — Termin jetzt festlegen.** Bis Stufe 2 angewendet ist, liest jedes angemeldete Konto
      E-Mail, Allergien, Alter, Größe und Push-Token **aller** Konten und kann jeder geteilten Liste ohne Code
      beitreten (die alten offenen Regeln bleiben bis (d) stehen, damit alte Builds laufen). Die Doppel-Token-Sperre
      aus (a) verhindert nur den Push-Missbrauch mit fremden Tokens, nicht das Mitlesen. Darum (d) mit **festem
      Termin direkt nach den 14 Tagen ohne `mode=token`** in den Kalender eintragen (also 14 Tage nach dem Tag, an dem
      das letzte Gerät den G8-Build hat), nicht „irgendwann“. Was auch nach (d) bleibt: ein vorher abgegriffenes Token
      eines inzwischen abgemeldeten Geräts lässt sich weiter eintragen (OPEN-ISSUES §2, „FCM-Token beim Abmelden
      löschen“). **Gegenstück der Sperre (bewusst hingenommen):** Wer bis (d) ein fremdes Token liest und in die eigene
      Zeile schreibt, kann damit das fremde Gerät **stummschalten** (es steht dann doppelt da und bekommt keine Pushes
      mehr), ohne dass die Person es merkt; mit vorher abgegriffenen Tokens geht das auch nach (d), solange das Token
      gilt. Das Aufräum-SQL oben hilft nur, bis es wieder eingetragen wird. Steht `shared_token=` im Log öfter über 0,
      ist das ein Zeichen dafür → Claude Bescheid geben. Echte Abhilfe wäre ein Besitznachweis (das Gerät bestätigt eine
      Push-Nonce); das ist ein eigenes Paket (OPEN-ISSUES).
- [ ] **(d) Stufe 2 anwenden**, erst nach (a)–(c): Inhalt von
      `supabase/migrations/20261213000100_g8_close_open_reads.sql` im SQL-Editor ausführen (bricht mit klarer
      Meldung ab und ändert nichts, wenn Stufe 1 fehlt oder danach noch eine offene Regel übrig wäre). **Nicht mit
      `supabase db push`**: das nähme beide Stufen auf einmal und sperrte alte Builds sofort aus. Prüfen:
      ```sql
      select tablename, policyname, cmd from pg_policies
      where schemaname = 'public' and tablename in ('users', 'shopping_lists', 'list_members')
      order by tablename, cmd, policyname;
      ```
      Erwartet: keine Regel „Anyone can find shared lists by share code“, „Anyone can join shared lists“, „Users can
      join lists“, „Owners can add members“ und keine `true`-Leseregel auf `users` mehr; neu „Owners add their own
      row“. Danach die App einmal neu starten (sie merkt sich bis zum Neustart, ob die neuen Wege fehlen) und prüfen:
      Listen, Mitgliedernamen, Beitreten per Code, eine Push an Jannis.
      **Rückweg**, falls nach (d) ein Gerät mit altem Build nicht mehr beitreten kann oder keine Namen zeigt: Inhalt von
      `supabase/rollback/20261213000100_g8_close_open_reads_down.sql` im SQL-Editor ausführen (stellt die alten
      Regeln wörtlich wieder her, Stufe 1 bleibt). Nie mit `db push`; die Datei liegt absichtlich nicht in `migrations/`.
- [ ] Gut zu wissen: Wer aus einer Liste entfernt wurde, kommt mit dem alten Code wieder hinein; zum Aussperren in der
      Liste einen neuen Code erzeugen (Produktfrage in OPEN-ISSUES §4). Nach (b) meldet der Supabase-Advisor die zwei
      neuen RPCs unter „Signed-In Users Can Execute SECURITY DEFINER Function“ und `list_join_attempts` sowie
      `recipe_rating_pushes` unter „RLS Enabled No Policy“: alles gewollt.
- [ ] Alten Gemini-Key loswerden: Zeile `geminiApiKey` aus `lib/core/config/env.dart` löschen (auf beiden Macs, wird
      nirgends benutzt; im Release-Build 1.2.0 steckt er nachweislich nicht, aber in alten Builds), den Key in Google AI
      Studio widerrufen. Falls du die CI nutzt: Secret `ENV_DART_BASE64` neu
      erzeugen (`base64 -i lib/core/config/env.dart | pbcopy`).
- [ ] In der Claude Console eine harte Monatsgrenze setzen (OPEN-ISSUES §1).
- [ ] *Gut zu wissen, nichts zu tun (G12-B, 13.12.2026):* Partner-Löschungen kommen per Realtime an, weil die App
      seit G12-B zusätzlich **alle** Lösch-Ereignisse von `shopping_items` hört (ohne Filter: `shopping_items` hat
      die Standard-Replica-Identity, damit kommt ein auf `list_id` gefiltertes DELETE nie an; die Ereignisse tragen
      wegen RLS nur die Artikel-ID, die App nimmt nur IDs der offenen Liste). Jedes Gerät mit offener Liste bekommt so jede Löschung
      aller Nutzer (nur IDs, zählt aufs Realtime-Kontingent). Erst bei vielen Nutzern lohnt der saubere Weg: ein
      DB-Trigger mit `realtime.broadcast_changes` auf ein privates Thema je Liste, dann kann der Listener in einem
      App-Update weg. Die Doku-Stände widersprechen sich: ältere sagen „Delete events are not filterable“, die aktuelle
      (Postgres Changes, „Receive old records“/„Limitations“) sagt, mit `alter table public.shopping_items replica
      identity full;` lassen sich DELETEs filtern. Nicht live geprüft; der ungefilterte Listener funktioniert in
      beiden Fällen, darum heute **nichts** tun.

## 2. Supabase vor TestFlight

- [ ] KI: Secret setzen, `ai` und `extract-shopping-list` sichern, prüfen und deployen, Rauchtest, Rückweg:
      alles im Block „KI einschalten (G7)“ ganz oben (ersetzt die früheren Schritte hier).
      `send-push-notification` nicht hier, sondern nach §1 (vorher sichern, mit `--no-verify-jwt`, Stufe 1 gleich danach).
- [ ] Dashboard → Authentication → Providers prüfen: **Apple** hat `com.dominik.shoply` unter „Client IDs“;
      **Google** hat die iOS-Client-ID `595687303381-0lkcria4dis8m5u36iflej3alosaep1a.apps.googleusercontent.com`
      (die App meldet sich damit an, `supabase_service.dart:145`).
- [ ] Dashboard → Authentication → Emails: Vorlagen „Confirm signup“ und „Magic Link“ enthalten `{{ .Token }}`
      (6-stelliger Code, die App meldet per Code an; Details OPEN-ISSUES §2).
- [ ] Nicht nötig für TestFlight: die Migrationen `b_trip_checkout*` (die App läuft ohne sie, OPEN-ISSUES §1).
- [ ] Optional, nicht nötig für TestFlight: Spalte für die eigene Reihenfolge der Listen. Im SQL-Editor ausführen:
      `supabase/migrations/20261128120000_shopping_lists_order_index.sql` (legt `shopping_lists.order_index` und einen
      Index an, mehrfach ausführbar). Ohne sie scheitert jedes Umsortieren; die App bietet es deshalb gerade nirgends an.
      Erst wenn das hier abgehakt ist, darf eine Sitzung das Umsortieren der Listen wieder einblenden.

## 3. Firebase (Push)

- [ ] APNs-Schlüssel neu (Push scheitert seit 08.11. mit `BadEnvironmentKeyInToken`): developer.apple.com →
      Certificates, IDs & Profiles → Keys → „+“ → „Apple Push Notifications service (APNs)“, Umgebung „Sandbox &
      Production“ → `.p8` laden, Key-ID notieren. Dann Firebase Console → Projekt `shoply-92f28` →
      Projekteinstellungen → Cloud Messaging → Apple-App `com.dominik.shoply` → APNs-Authentifizierungsschlüssel
      hochladen (Key-ID, Team-ID `CTBGYBDPP4`).
- [ ] Analytics passend zu „kein Tracking“ halten: Google Analytics → Verwaltung → Datenerhebung: **Google Signals aus**,
      keine Google-Ads-Verknüpfung (die App erklärt Apple gegenüber „kein Tracking“).

## 4. Apple Developer und App Store Connect (einmalig)

- [ ] App Store Connect → Business: Vereinbarung **„Paid Apps“** aktiv, Bank- und Steuerangaben ausgefüllt (sonst laden
      die Abos auch in TestFlight nicht).
- [ ] App Store Connect → Apps: Gibt es die App mit Bundle-ID `com.dominik.shoply`? Wenn nicht: „+“ → „Neue App“, iOS,
      Primärsprache Deutsch, Bundle-ID `com.dominik.shoply`, SKU frei wählbar. Der Name im Store muss eindeutig sein
      (z. B. „Avo – Einkaufsliste“); auf dem Homescreen steht unabhängig davon „Avo“. Heißt der Eintrag noch
      „Shoply“, unter „App-Informationen“ umbenennen.
- [ ] App → Abonnements: eine Gruppe mit `shoply_premium_monthly` (2,99 $/Monat) und `shoply_premium_yearly`
      (29,99 $/Jahr), je mit Einführungsangebot „14 Tage kostenlos“, Status „Bereit zur Einreichung“. In TestFlight
      laufen Käufe über die Sandbox und kosten nichts. **Seit F5 zeigt die Paywall eine Testphase nur noch, wenn
      StoreKit dieses Gratis-Angebot meldet** (und Apple die Apple-ID dafür zulässt): fehlt das Einführungsangebot an
      einem Abo, steht dort nur „Abonnieren“. Für Tests im Simulator gehört dasselbe Angebot in eine
      StoreKit-Konfiguration (`ios/Runner/Configuration.storekit` ist gitignored und fehlt auf diesem Mac).
- [ ] Nur falls das Archivieren mit einem Signierfehler abbricht: developer.apple.com → Identifiers →
      `com.dominik.shoply` braucht Push Notifications, Sign in with Apple, App Groups (`group.com.shoply.app`,
      `group.com.dominik.shoply`), HealthKit, Associated Domains; `com.dominik.shoply.ShoppingListWidget` braucht
      App Groups. Mit automatischer Signierung legt Xcode das normalerweise selbst an.

## 5. Build 1.2.0 (32) hochladen

- [ ] Stand holen und vorbereiten (die Pods müssen neu installiert werden, weil das Podfile jetzt Privacy Manifests
      in `share_plus` und `connectivity_plus` einbettet, auf diesem Mac auch in `package_info_plus` und `file_picker`;
      ohne das lehnt Apple den Upload ab):
      ```bash
      cd ~/shoply-main && git pull --rebase origin main
      ```
      ```bash
      flutter clean && flutter pub get
      ```
      ```bash
      cd ios && LANG=en_US.UTF-8 pod install && cd ..
      ```
      ```bash
      flutter build ios --release --config-only
      ```
      (Der letzte Befehl schreibt Version 1.2.0 und Build 32 aus `pubspec.yaml` ins Xcode-Projekt.)
- [ ] `open ios/Runner.xcworkspace` → links „Runner“ → Targets **Runner** und **ShoppingListWidgetExtension** →
      „Signing & Capabilities“: „Automatically manage signing“ an, Team `CTBGYBDPP4`.
- [ ] Oben als Ziel „Any iOS Device (arm64)“ wählen → Product → **Archive**.
- [ ] Im Organizer beim Archiv per Rechtsklick **Generate Privacy Report** ansehen (alle Frameworks sollten ein
      Manifest haben), dann **Validate App**, dann **Distribute App** → App Store Connect → Upload.
- [ ] Nach dem Upload die Mail von App Store Connect abwarten (meist unter 30 Minuten). Steht darin `ITMS-90683`,
      `ITMS-91053` oder `ITMS-91061`, den Build nicht verteilen und den Text einer Sitzung geben.
- [ ] Danach die Dateien zurücksetzen, die Flutter 3.44.8 und Xcode auf diesem Mac verändern (sonst scheitert das
      nächste `git pull --rebase`):
      ```bash
      git checkout -- pubspec.lock ios/Podfile.lock ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved
      ```
- [ ] Meldet App Store Connect „Build 32 schon vorhanden“: in `pubspec.yaml` die Zahl nach `+` erhöhen, den
      `--config-only`-Befehl wiederholen, neu archivieren.
- Alternative ohne Xcode-Klicks: die sechs GitHub-Secrets anlegen und den Workflow „iOS TestFlight Deploy“ von Hand
  starten (OPEN-ISSUES §3).

## 6. TestFlight für Mama

- [ ] App Store Connect → TestFlight: Build 32 erscheint nach 5–30 Minuten. Die Frage zur Exportkonformität kommt
      nicht (die App erklärt „nur Standard-Verschlüsselung“).
- [ ] TestFlight → Testinformationen: kurze Beschreibung, Feedback-E-Mail, Datenschutz-URL
      `https://joinavo.app/privacy`.
- [ ] **Vorher entscheiden:** Mama erst nach Paket F10 (Migration aus §1 angewendet) starten lassen, oder bewusst
      vorher. Bis F10 kann jedes Avo-Konto ihr Profil mit E-Mail, Allergien, Alter und Größe lesen und ihre geteilten
      Listen übernehmen; solange sie keine Liste teilt und nur ihr beide Konten habt, ist das Risiko klein.
- [ ] Mama als Testerin, **Weg A (sofort, ohne Prüfung durch Apple):** App Store Connect → Benutzer und Zugriff → „+“ →
      Mama mit Rolle „Marketing“ einladen; nach ihrer Bestätigung TestFlight → Interne Tests → Gruppe → Tester
      hinzufügen. **Weg B (ohne App-Store-Connect-Zugang):** TestFlight → Externe Tests → neue Gruppe → Mama per E-Mail;
      die erste Version geht in die Beta-Prüfung (meist 1–2 Tage) und braucht unter „Informationen zur Beta-App-Prüfung“
      ein Demo-Konto für Apple. Apples Prüfer bekommen keinen Mail-Code, deshalb ein Konto mit Passwort anlegen:
      Supabase-Dashboard → Authentication → Users → „Add user“ → E-Mail und Passwort, „Auto Confirm User“ an; in der
      App meldet man sich damit über „Mit Passwort anmelden“ an. Zugangsdaten nur in App Store Connect eintragen.
- [ ] Auf Mamas iPhone: App „TestFlight“ aus dem App Store laden, Einladung öffnen, „Avo“ installieren, anmelden.
- Hinweis: Liste teilen geht ab F2 per Code (Listen → Mehr → „Liste beitreten“) und per Link, sobald die AASA in §7
  `/join/*` kennt; Konto löschen erst nach F9 und den Schritten in §8.

## 7. Domain und Webseite

- [ ] **`shoplyai.app` ist geparkt** (Werbeseite eines Domain-Parkers, IP `91.195.240.94`, geprüft 27.11.2026): AGB,
      Anleitung, Teilen-Links und die Support-Adresse dort liefen ins Leere. Ab 1.2.0 nutzt die App nur noch
      `joinavo.app` (AGB `/terms`, Hilfe `/faq`, Rezept- und Listen-Links) und `contact@joinavo.app` aus dem Impressum
      als Support-Adresse; alte `shoplyai.app`-Links nimmt sie weiter an. Entscheiden: Domain zurückholen oder
      aufgeben. Bei „aufgeben“ eine Sitzung `applinks:shoplyai.app`/`www.shoplyai.app` aus den Entitlements und die
      beiden Hosts aus `AppConfig.acceptedHosts` entfernen lassen (wer die Domain dann hat, könnte sonst Links in die
      App leiten). Andere Support-Adresse gewünscht: in `lib/core/constants/legal_links.dart` ändern lassen.
- [ ] Wenn F2 die Route `/join/<CODE>` baut: in der AASA-Datei von joinavo.app
      (`/.well-known/apple-app-site-association`, Repo der Landingpage) unter `components` ergänzen:
      `{"/": "/join/*", "comment": "Join a shared list by code"}`. Heute stehen dort `/recipe/*`, `/list/*`, `/invite/*`,
      `/author/*`.
      Die Vorlage liegt jetzt in `web/.well-known/apple-app-site-association` im App-Repo.
      Die Landingpage braucht außerdem eine Seite für `/join/<CODE>` für Leute ohne App (sonst 404): Vorlage
      `web/list.html` (zeigt den Code groß mit „Listen > Liste beitreten“) und die `location`-Regel in `web/nginx.conf`
      (dort steht noch `server_name shoplyai.app`).
- [ ] **Datenschutzerklärung neu schreiben** (heute eine englische Vorlage, an vielen Stellen falsch; vor externen
      Testern, spätestens vor dem App Store). Was rein muss:
      - KI-Anbieter ist **Anthropic (Claude)** über Supabase, nicht „Google Cloud AI“; was dorthin geht: Artikelnamen,
        Speisen, Essensfotos, Fotos/PDFs von Einkaufszetteln, Avo-Chat (auch Sprachtext), Gesundheitsangaben nur mit
        Einwilligung; keine Nutzer-ID.
      - Empfänger mit Zweck: Supabase (Speicherung), Anthropic, Google Firebase (Analytics, Push), OpenStreetMap
        Overpass (Koordinaten beim Einkauf abschließen/Markt wählen), Open Food Facts/Open Prices (Strichcodes,
        Suchbegriffe), marktguru (Suchbegriff + Postleitzahl für Angebote), Apple (Anmeldung, Abo, Push, Health),
        Google (Anmeldung); Übermittlung in die USA.
      - Anmeldung mit **Apple und Google** (nicht Facebook/X); **keine** Telefonnummern.
      - **Kaufverlauf wird gespeichert** (Einkäufe mit Preisen, Kostenaufteilung, Abo-Status).
      - **Keine Werbung, kein Remarketing, kein Tracking** (passt sonst nicht zum Privacy Manifest).
      - Gesundheit: Tagebuch (Essen, Gewicht, Wasser, Workouts, Ziele, Allergien) liegt in Supabase; Avo schreibt
        Einträge in Apple Health und liest dort nichts; keine Nutzung für Werbung.
      - Standort nur „beim Verwenden“, Postleitzahl bleibt auf dem Gerät.
      - Fotos: Profil- und Rezeptbilder sind über Links öffentlich, Essensfotos privat, Einkaufszettel nur zum Auslesen.
      - Sprache: Audio bleibt auf dem iPhone, nur der Text geht raus.
      - Konto löschen in der App beschreiben.
      - Rechtsgrundlage für Analytics prüfen: es startet heute ohne Einwilligung (§ 25 TDDDG).

## 8. Vor dem App Store (nach den ersten TestFlight-Tagen)

- [ ] **Konto löschen** (Paket F9, Code liegt im Repo, Apple-Pflicht nach Richtlinie 5.1.1(v)). Geht danach auch schon
      für TestFlight. Der Reihe nach:
      1. Vorher prüfen (nur lesen). Am 28.11.2026 schon gelaufen und in Ordnung; nur wiederholen, wenn du viel später
         anwendest. Erwartet genau drei Zeilen: `recipe_collections_created_by_fkey`, `shopping_history_list_id_fkey`,
         `shopping_items_added_by_fkey`:
         ```sql
         select conrelid::regclass, conname from pg_constraint
         where contype = 'f' and confdeltype in ('a', 'r')
           and confrelid in ('auth.users'::regclass, 'public.users'::regclass, 'public.shopping_lists'::regclass,
                             'public.recipes'::regclass, 'public.shopping_history'::regclass);
         ```
         Dann Migration anwenden: Inhalt von `supabase/migrations/20261128000000_f9_delete_account.sql` im
         Supabase-SQL-Editor einfügen und ausführen. Danach prüfen (nur lesen), erwartet `false` und `true`:
         ```sql
         select has_function_privilege('authenticated', 'public.delete_account(uuid)', 'execute') as authenticated_darf,
                has_function_privilege('service_role', 'public.delete_account(uuid)', 'execute') as service_role_darf;
         ```
      2. Function deployen:
         ```bash
         supabase functions deploy delete-account --project-ref rtwzzerhgieyxsijemsd
         ```
      3. Optional, für Apple empfohlen: Apple verlangt seit 2022, dass Apps mit „Mit Apple anmelden“ beim Löschen den
         Token widerrufen; ohne die Secrets kann die App-Prüfung das bemängeln. Löschen funktioniert trotzdem.
         Apple Developer → Certificates, Identifiers & Profiles → Keys → neuer Key mit „Sign in with Apple“ für die
         primäre App ID `com.dominik.shoply`. Die `.p8`-Datei lässt sich nur einmal laden; Key ID und Team ID notieren.
         ```bash
         supabase secrets set APPLE_TEAM_ID=<Team-ID> APPLE_KEY_ID=<Key-ID> APPLE_PRIVATE_KEY="$(cat AuthKey_<Key-ID>.p8)" --project-ref rtwzzerhgieyxsijemsd
         ```
         Dann die Function noch einmal deployen (Befehl aus Schritt 2). Ohne diese Secrets klappt das Löschen trotzdem; nur bleibt die Verknüpfung in den Apple-ID-Einstellungen der
         Person stehen, bis sie sie dort entfernt.
      4. Mit einem Wegwerf-Konto in der App testen (Profil → Konto → Konto löschen), nie mit deinem echten. Bei
         Google und E-Mail fragt die App direkt vor dem Löschen noch einmal nach der Anmeldung. Erwartet:
         Das Konto ist weg (Anmelden mit derselben Mail legt ein neues, leeres an), geteilte Listen des Kontos gehören
         danach dem Mitglied, das zuerst beigetreten ist, Listen ohne weitere Mitglieder sind gelöscht. Schnellprüfung: Das Konto fehlt danach in Supabase →
         Authentication → Users.
- [ ] F10-Migration (Listen- und Profil-Rechte) nach Test auf einem Supabase-Branch anwenden.
- [ ] Abo-Belege serverseitig prüfen (OPEN-ISSUES §2); heute kann sich ein Konto selbst auf Pro setzen.
- [ ] App Store Connect → App → **App-Datenschutz** ausfüllen. Erste Frage „Daten erheben?“: Ja. Tracking: **Nein**.
      Ankreuzen (alle „nicht für Tracking“):

      | ✓ | Datentyp | Mit Identität verknüpft | Zwecke |
      |---|---|---|---|
      | [ ] | Kontaktinformationen → Name | ja | App-Funktionalität |
      | [ ] | Kontaktinformationen → E-Mail-Adresse | ja | App-Funktionalität |
      | [ ] | Gesundheit und Fitness → Gesundheit | ja | App-Funktionalität |
      | [ ] | Gesundheit und Fitness → Fitness | ja | App-Funktionalität |
      | [ ] | Standort → Ungefährer Standort | nein | Analysen |
      | [ ] | Benutzerinhalte → Fotos oder Videos | ja | App-Funktionalität |
      | [ ] | Benutzerinhalte → Andere Benutzerinhalte | ja | App-Funktionalität |
      | [ ] | Kennungen → Benutzer-ID | ja | App-Funktionalität |
      | [ ] | Kennungen → Geräte-ID | ja | App-Funktionalität, Analysen |
      | [ ] | Käufe → Kaufverlauf | ja | App-Funktionalität, Produktpersonalisierung, Analysen |
      | [ ] | Nutzungsdaten → Produktinteraktion | ja | App-Funktionalität, Analysen |
      | [ ] | Diagnose → Andere Diagnosedaten | nein | App-Funktionalität, Analysen |
      | [ ] | Andere Daten → Andere Datentypen (Alter, Geschlecht; Metadaten von Firebase Messaging) | ja | App-Funktionalität, Analysen |

      Grenzfälle (deine Entscheidung, strengere Auslegung): Telefonnummer und „Andere Nutzungsdaten“ (stehen nur im
      Manifest des Google-Anmelde-SDK), „Genauer Standort“ (Koordinaten an Overpass, nur in Echtzeit), „Andere
      Finanzinformationen“ (Kostenaufteilung). Herleitung mit Belegen: [`app-datenschutz.md`](app-datenschutz.md).
- [ ] App-Informationen: Datenschutz-URL `https://joinavo.app/privacy`, Support-URL `https://joinavo.app/faq`,
      Kategorie (z. B. „Essen und Trinken“), Altersfreigabe-Fragebogen.
- [ ] Abos an die Version 1.2.0 anhängen; in die App-Beschreibung einen Link zu den Nutzungsbedingungen
      (`https://joinavo.app/terms`) aufnehmen (Pflicht bei Abos, Richtlinie 3.1.2).
- [ ] Screenshots für 6,9 Zoll (iPhone 17 Pro Max). Die App ist heute auch für iPad freigegeben
      (`TARGETED_DEVICE_FAMILY = 1,2`): entweder iPad-Screenshots (13 Zoll) liefern und auf dem iPad testen, oder
      entscheiden „nur iPhone“ (dann ändert eine Sitzung das Projekt).
- [ ] Notizen für die App-Prüfung: Demo-Konto; Apple Health: Avo schreibt nur Essen, Wasser, Gewicht und Workouts
      hinein und liest nichts, nie für Werbung; KI über Anthropic.
- [ ] Rechtlich prüfen lassen: Angebote kommen über eine inoffizielle Schnittstelle von marktguru
      (`offer_price_service.dart:10-17`).
