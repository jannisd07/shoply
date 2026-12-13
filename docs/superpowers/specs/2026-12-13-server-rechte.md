# G8 Server-Rechte für Listen und Profile (Spec, 13.12.2026)

Paket G8 der Nachtschicht (`docs/finish/NACHT-2026-12-13.md`, war F10 in `docs/finish/PLAN.md`). Grundlage: die
RLS-Regeln aus Produktion (`docs/finish/pg_policies-2026-11.md`, am 13.12. 00:40 erneut gelesen: unverändert),
OPEN-ISSUES §1, OWNER.md §1. **Nichts wird angewendet oder deployt**; der Owner bekommt fertige Dateien und Befehle
(OWNER.md §1).

## Ziel

1. `shopping_lists` lesen nur Besitzerin und Mitglieder. Heute kann jedes Konto alle geteilten Listen samt Code lesen.
2. Beitreten nur mit Code über eine RPC `join_list_with_code`, die `role = 'member'` und `joined_at` selbst setzt.
   Heute kann sich jedes Konto per Insert in jede Liste eintragen, auch als `owner` und mit beliebigem `joined_at`
   (F9: das älteste `joined_at` erbt beim Konto löschen die Liste).
3. `owner_id` ändert nur die Besitzerin. Heute kann jedes Mitglied die Liste übernehmen.
4. `users` liest jede Person nur in der eigenen Zeile; für andere gibt es nur `id, display_name, avatar_url` über eine
   RPC. Heute sind E-Mail, Allergien, Alter, Größe und FCM-Token aller Konten lesbar.
5. Pushes gehen per User-ID an die Edge Function; die Tokens liest nur noch der Server.
6. Die App läuft mit den alten **und** den neuen Regeln und mit der alten **und** der neuen Edge Function.

## Fakten aus Produktion (nur gelesen, 13.12.2026 00:35–00:45)

- Policies der vier Tabellen wie in `pg_policies-2026-11.md`. Keine anderen Policies, Views oder Funktionen in
  `public` lesen `users`/`shopping_lists`/`list_members` mit den Rechten des Aufrufers, außer
  `list_store_b_can_access` (prüft nur Besitz/Mitgliedschaft, bleibt richtig) und `get_incompatible_ingredients`
  (liest `users` für eine übergebene ID, wird von der App nicht aufgerufen).
- `list_members`: `UNIQUE (list_id, user_id)`, FK auf `shopping_lists` und `public.users` (beide `ON DELETE CASCADE`),
  `role text default 'member'`, `joined_at timestamp default now()`, keine Trigger. `shopping_lists`:
  `share_code` `UNIQUE`, Trigger `update_shopping_lists_updated_at`. `users`: keine FK auf `auth.users`.
- Zahlen (nur Summen): 65 Listen, 33 mit Code, alle davon `is_shared = true`, alle Codes `^[A-Z0-9]{6}$`; jede Liste hat
  eine `owner`-Zeile ihrer Besitzerin, keine `owner`-Zeile einer anderen Person; 33 `member`-Zeilen, kein
  `joined_at` leer. 50 Profile, **8 davon mit einer E-Mail-Adresse als `display_name`** (`handle_new_user` setzt die
  E-Mail, wenn kein Name mitkommt).
- Edge Function `send-push-notification` in Produktion ist Version 24 (März 2026): **ohne jede Prüfung des Aufrufers**,
  `verify_jwt = false`, schickt Debug-Logs an den Aufrufer. Der Stand im Repo (mit Prüfung) wurde nie deployt. Beide
  antworten auf einen Aufruf ohne `token` mit `400 {"error": "FCM token required"}`.
- `functions.invoke` (functions_client 2.5.0) wirft bei jedem Status außer 2xx eine `FunctionException`; das
  410-Aufräumen in `PushNotificationService._sendToToken` lief deshalb nie (und hätte fremde Zeilen ohnehin nicht
  ändern dürfen).
- Advisor (Sicherheit): nichts Neues zu diesen Tabellen; die neuen RPCs erscheinen künftig unter Lint 0029
  („Signed-In Users Can Execute SECURITY DEFINER Function“), gewollt.

## Entscheidungen der Nacht

(Der Owner schläft; begründet entschieden nach Regel 9 der Nachtdatei.)

1. **Zwei Migrationen statt einer.** Alte App-Builds treten per direktem Insert bei, lesen Mitgliedernamen per
   `users(*)` und Push-Tokens fremder Konten. Würden die offenen Regeln sofort fallen, könnten alte Builds nicht mehr
   beitreten, sähen keine Namen und schickten keine Pushes. Darum:
   - **Stufe 1** `20261213000000_g8_server_rights.sql` (jederzeit, bricht nichts): neue RPCs, Wächter-Trigger für
     `owner_id`, `role` und `joined_at`, Tabelle für Fehlversuche. Schließt schon „Mitglied übernimmt die Liste“,
     „trägt sich als `owner` ein“ und „wählt sein `joined_at`“.
   - **Stufe 2** `20261213000100_g8_close_open_reads.sql` (erst wenn alle Geräte den Build mit G8 haben): entfernt die
     offenen Lese-Regeln auf `shopping_lists` und `users` und die Selbst-Eintragung in `list_members`.
   Muster wie `b_trip_checkout` / `b_trip_checkout_rls`.
2. **Wächter als Trigger, nicht als Policy.** Eine Policy kann alten und neuen Wert nicht vergleichen. Die Trigger
   greifen nur bei direkten Schreibzugriffen der Rollen `authenticated` und `anon` (`current_user`); Server-Code
   (`service_role`, `security definer`-Funktionen wie `delete_account` aus F9, das SQL-Dashboard) bleibt frei. Darum
   sind die Trigger-Funktionen selbst **nicht** `security definer`.
   - `owner_id` ändern: nur die bisherige Besitzerin, und nur an ein Mitglied der Liste (die App bietet heute keine
     Übergabe an; so bleibt sie später ohne neue Migration möglich). Sonst `42501`.
   - Insert in `list_members`: `joined_at` setzt immer der Server (`now()`); `role` außer `member` nur als `owner` der
     eigenen, selbst angelegten Liste (so legt `createList` die Besitzer-Zeile an). Sonst `42501`.
3. **`join_list_with_code(p_code text) returns jsonb`** (`security definer`, `search_path = ''`, nur
   `authenticated`): normalisiert wie die App (`A–Z`, `0–9`, Großbuchstaben, 6 Zeichen), sucht nur Listen mit
   `is_shared = true`, trägt mit `role = 'member'` und `joined_at = now()` ein (`on conflict do nothing`), antwortet
   `{"list": <Zeile>, "joined": true|false}` oder `null` (kein Treffer). Die Besitzerin der Liste wird nicht als
   Mitglied eingetragen (`joined: false`). **Schutz vor Raten:** 36⁶ Codes reichen bei wenigen Listen, aber nicht bei
   vielen; höchstens 20 Fehlversuche je Person und Stunde (Tabelle `list_join_attempts`, RLS an, keine Policies, nur die
   RPC schreibt), danach `P0001 too_many_attempts`. Die App zeigt dann den vorhandenen Fehlertext „hat nicht
   geklappt“ (kein neuer Text, der Fall ist selten).
4. **Profile anderer über die RPC `get_public_profiles(p_ids uuid[])`, keine View.** Eine View mit Besitzerrechten
   umgeht RLS (Advisor-Fehler 0010 „security definer view“); eine `security_invoker`-View sähe wieder nur die eigene
   Zeile. Die RPC liefert `id, display_name, avatar_url`, nur für angemeldete Personen, höchstens 200 IDs je Aufruf,
   kein Auflisten ohne IDs. Sichtbar für jede angemeldete Person, die die ID kennt (IDs sieht man nur über gemeinsame
   Listen, Rezepte, Kommentare): so funktionieren Rezept-Autoren, Mitgliederlisten und „hinzugefügt von“ ohne
   Sonderwege. **Datenschutz-Ausnahme:** Ein `display_name`, der eine E-Mail-Adresse ist (enthält `@`; 8 von 50
   Konten), geht nur an die Person selbst und an Personen mit gemeinsamer Liste; sonst `null` (die App zeigt dann den
   gespeicherten Autorennamen bzw. „Unbekannt“).
5. **Mitglieder in zwei Schritten.** `getListMembers` liest `list_members` (für Mitglieder erlaubt) und holt die Namen
   über `PublicProfileService` (RPC, sonst Rückfall). Die Zeilen behalten die Form `{..., "user": {"id",
   "display_name", "avatar_url"}}`, damit `ListMember.fromRow`, `listDetailMembersProvider` und die Kostenteilung
   unverändert bleiben. Ein Fehler beim Laden der Namen ist ein Fehler der Abfrage (wie heute), damit kein
   namenloser Stand für die ganze Sitzung im Cache bleibt.
6. **Rückfall der App**, wenn eine RPC fehlt (`PGRST202`, `42883`, „could not find the function“): der heutige Weg
   (`users` direkt, nur `id, display_name, avatar_url`; Beitritt per Select + Insert). Das Fehlen merkt sich die App
   bis zum nächsten Start (kein doppelter Aufruf je Anfrage); nach dem Anwenden genügt ein Neustart. Andere Fehler
   werden nicht in einen Rückfall umgedeutet.
7. **Pushes per User-ID.** Neuer Vertrag der Edge Function: `{"user_ids": [...], "notification": {title, body},
   "data": {...}}` → `200 {"sent", "skipped", "removed", "not_allowed"}`. Der Server prüft je Empfänger „selbst oder
   gemeinsame Liste (Besitz oder Mitgliedschaft)“, liest die Tokens mit dem Service-Key, wandelt `data`-Werte in Text
   (FCM verlangt Strings), kürzt Titel (200) und Text (1000), und löscht ein Token bei `UNREGISTERED` selbst (nur wenn
   es noch dasselbe ist). Der alte Vertrag `{"token": ...}` bleibt für alte Builds (mit derselben Empfänger-Prüfung).
   Antwortet der Server mit `400 FCM token required`, ist es die alte Function: die App schickt dann wie heute je
   Token (Rückfall, gemerkt bis zum Neustart). Nie Tokens, IDs oder Texte in den Logs.
8. **Reihenfolge für den Owner:** (a) Edge Function deployen, (b) Stufe 1, (c) neuen Build an alle Geräte, (d) Stufe 2.
   Stufe 2 vor der neuen Function hieße: keine Pushes mehr, bis sie deployt ist.
9. **`web/list.html`** las mit dem anon key `shopping_lists` per ID. Für `anon` gibt es keine Lese-Regel, das lief also
   nie; der Abruf und der Schlüssel fliegen raus, die Seite zeigt den allgemeinen Text.
10. **Nicht in G8** (bewusst): `is_list_member` ist für `anon` ausführbar (Advisor 0028; Entzug würde anonyme Abfragen
    auf `list_members` von „leer“ zu „Fehler“ machen, eigenes Thema); Abo-Spalten in `users` sind vom Client
    schreibbar (OPEN-ISSUES §2); doppelte Policies auf `shopping_items` (funktionieren, nur unschön).
11. **Tests:** PGlite gegen einen Nachbau der vier Tabellen mit den Produktions-Policies (wie F9), je Stufe; dazu ein
    Lauf mit F9-Nachbau + `delete_account` + G8, der zeigt, dass die Übergabe beim Konto löschen weiter geht.
    Deno-Tests der Edge Function mit eingespritzten Abhängigkeiten (wie `delete-account`). Dart-Tests mit einem
    nachgebauten PostgREST über `http.MockClient` (wie `list_repository_share_code_test.dart`).
12. **Nachtrag aus dem Review: Bewertungs-Push an Rezept-Autoren.** `RecipeService.rateRecipe` schickt der Autorin
    eine Push, wenn jemand ihr Rezept zum ersten Mal bewertet (`data.type = recipe_rating`). Bewertende und Autorin
    teilen fast nie eine Liste, die Prüfung aus 7 hätte die Push still verworfen. Entscheidung: genau diesen Fall
    erlauben, eng geprüft mit dem Service-Key: ein Empfänger, `data.recipeId` ist eine UUID, das Rezept gehört dem
    Empfänger, und der Aufrufer hat es in den letzten 10 Minuten zum ersten Mal bewertet (`recipe_ratings.created_at`;
    ein erneutes Bewerten ändert nur die Zeile, nicht `created_at`; mehrere Pushes gehen also nur in diesen 10 Minuten). Fehler in der Prüfung
    heißen „nicht erlaubt“. Alte Builds (Vertrag `{token}`) bekommen für Bewertungen weiter 403, das ist hinnehmbar.
    Begründung: Die Push gibt es heute, Wegfall wäre ein stiller Funktionsverlust; die Prüfung lässt keine freie
    Nachricht an Fremde zu (Inhalt bleibt aber vom Aufrufer gewählt, wie bei allen Pushes). Rest-Lücke: Ein selbst
    gebauter Client kann seine Bewertung löschen und neu anlegen (oder `created_at` setzen, falls die Regeln es
    erlauben) und so je Durchgang eine Push an diese Autorin schicken; ein `created_at` mehr als 60 s in der Zukunft
    zählt nicht. Ganz schließen würde es erst ein Merker „Bewertungs-Push für dieses Rezept und diese Person schon
    gesendet“ in der Datenbank (eigene kleine Migration, OPEN-ISSUES §5). Heute (Version 24) prüft die Function gar
    nichts.
13. **Weitere Review-Funde, bewusst nicht in G8:** E-Mail als gespeicherter Rezept-Autorname (`recipes.author_name`,
    öffentlich lesbar, OPEN-ISSUES §5), englische Push-Texte (§5), wer entfernt wurde, kommt mit dem alten Code wieder
    hinein (Produktfrage §4), Rechte-Prüfung der Function liest höchstens 1000 Mitgliedschaften (scheitert sicher:
    „nicht erlaubt“, nie „erlaubt“; bei heute 65 Listen kein Thema), Rückfall-Merker überleben in einer laufenden App
    die Migration (Neustart genügt, steht in OWNER.md).
14. **Abnahme durch Dirigent B (01:40), Fix-Runde 2.** Ändert 12 und Teile von 3, 6 und 7:
    - *Bewertungs-Push baut der Server.* Für `data.type = recipe_rating` nimmt die Function immer den Bewertungs-Weg
      (auch unter Listenpartnern): Titel und Text aus Rezeptname und `rating` der Datenbank in der Sprache der
      Empfängerin (`users.language`, sonst Deutsch), Name des Bewertenden aus `display_name` (mit `@` oder leer:
      „Jemand“/„Someone“), Text des Clients wird ignoriert, an FCM gehen nur `type` und `recipeId`. Vor dem Senden
      trägt sie (Rezept, Person) in die neue Tabelle `recipe_rating_pushes` ein (Stufe 1, RLS ohne Regeln, nur
      Service-Key); steht das Paar schon drin, geht keine zweite Push raus. Damit ist die Rest-Lücke aus 12 zu
      (`recipe_ratings` erlaubt Update aller Spalten und Löschen). Zwischen (a) und (b) fehlt die Tabelle: dann gehen
      keine Bewertungs-Pushes raus (sicher statt offen); OWNER.md sagt „(b) gleich nach (a)“.
    - *Wächter `list_members` enger.* App-Rollen tragen nur noch sich selbst ein, als Mitglied nur in geteilte Listen
      (`is_shared`). Vorher hätte man bis Stufe 2 fremde IDs in die eigene Liste schreiben und darüber Pushes und
      Profile freischalten können. Alte Builds schreiben nur die eigene Zeile (createList, Beitreten per Code).
    - *Migrationen in `begin; … commit;`*, Stufe 2 prüft am Ende, dass keine weitere offene INSERT-Regel auf
      `list_members` und keine weitere Leseregel auf `users` übrig ist, sonst bricht sie ab und ändert nichts.
    - *Rückweg für (d)* als Datei `supabase/rollback/20261213000100_g8_close_open_reads_down.sql` (nicht in
      `migrations/`, damit `db push` sie nie nimmt), getestet in PGlite.
    - *Rückfall der App nur bei „RPC fehlt“:* `PGRST202`, oder `42883` bzw. „could not find the function“ nur, wenn die
      Meldung die gerufene RPC nennt; ein `42883` aus einem Trigger ist ein echter Fehler.
    - *Pushes in Blöcken zu 100* (mehr nimmt die Function nicht an).
    - *Zweisprachig* (Wunsch aus G9): Beitritts- und Bewertungs-Push in der App-Sprache des Absenders
      (`pushLanguageCode()`, für den Weg über die alte Function), Rezept-Teilen-Text und „Unbekannt“ in der App-Sprache.
      Neue Rezepte speichern nie eine E-Mail als Autorname (leer, Anzeige dann „Unbekannt“); alte Zeilen bereinigt erst
      eine Owner-Migration (OPEN-ISSUES §5).
    - *Nur notiert:* `g8_guard_list_owner` passt bei einer Besitz-Übergabe `list_members.role` nicht an; heute gibt es
      keinen App-Weg dafür (nur `delete_account`, das die Rollen selbst setzt).

## Teile (parallel, Dateien getrennt)

- **T1 Migrationen + PGlite-Test:** `supabase/migrations/20261213000000_g8_server_rights.sql`,
  `supabase/migrations/20261213000100_g8_close_open_reads.sql`, `supabase/tests/fixtures/server_rights_schema.sql`,
  `supabase/tests/server_rights_test.ts`.
- **T2 App: Profile, Beitritt, Mitglieder:** neu `lib/core/utils/server_features.dart`,
  neu `lib/data/services/public_profile_service.dart`, `lib/data/repositories/list_repository.dart`,
  `lib/data/services/recipe_service.dart` (Autoren), `itemAuthorNameProvider` in
  `lib/presentation/screens/lists/item_editor_screen.dart`, Tests.
- **T3 Edge Function:** `supabase/functions/send-push-notification/**` (Handler mit Abhängigkeiten, Deno-Tests).
- **T4 App: Pushes:** `lib/data/services/push_notification_service.dart`, `lib/data/services/list_activity_service.dart`,
  `web/list.html`, Tests.
- **Danach:** Review über den ganzen Diff, Doku (`OWNER.md` §1, `OPEN-ISSUES.md` §1, `ARCHITECTURE.md`, `CHANGELOG.md`,
  Nachtdatei).

## Prüfung

`dart analyze` 0/0, `bash tool/design_check.sh`, betroffene Dart-Tests, `test/widget_test.dart`, PGlite-Test
(`npx -y deno@2 test --config supabase/tests/deno.json --allow-read --allow-env supabase/tests/server_rights_test.ts`),
Deno-Tests der Function, Review-Agent. Kein Simulator nötig (nichts Sichtbares geändert außer Fehlertexten, die es
schon gibt).

## Folge nach Sicherheits-Review (G8-Folge, 13.12.2026 nachts)

**Fund (vorbestehend, schon in v24):** Bis Stufe 2 (d) liest jedes Konto alle `users.fcm_token` und darf jede Spalte
der eigenen Zeile schreiben; sich selbst darf man immer einen Push schicken. Wer ein fremdes Token in die eigene Zeile
(oder in ein zweites eigenes Konto als „Partner“) schreibt, landet mit frei gewähltem Text als Shoply-Push auf dem
fremden Gerät.

**Entscheidung: Doppel-Token-Sperre in der Function** (`handler.ts`, Kopfkommentar „Shared-token lock“).
- Ein Token, das in mehr als einer `users`-Zeile steht, wird nie beliefert: user_ids-Weg (auch Bewertungs-Push) und
  alter Token-Weg (dort 403 „Recipient not allowed“). Prüfabfrage mit service_role über **alle** Zeilen mit dem Token,
  nicht nur die der Empfänger, in Blöcken zu 20 Tokens (kurze URL). Keine Zeile kann beweisen, dass sie die echte
  Besitzerin des Geräts ist; darum wird keine bevorzugt (auch nicht die neueste: die wäre die des Angreifers).
- Ein Token, das kein reines FCM-Token ist (`[A-Za-z0-9_:-]`, höchstens 4096, seit dem Fix 512 Zeichen), wird ebenfalls nicht beliefert,
  damit eine Abwandlung („Token “ mit Leerzeichen) nicht am exakten Vergleich vorbeirutscht.
- Fail closed: schlägt die Prüfabfrage fehl oder kommt ein Block mit 1000 Zeilen oder mehr zurück (PostgREST kürzt
  dort, eine zweite Besitzerin könnte fehlen), wird für diese Anfrage nichts gesendet, Antwort 500 „Internal error“
  (seit dem G8-Folge-Fix unten nur noch je Block).
- Antwort unverändert: Gesperrte zählen unter `skipped` (die App liest nur die Zahlen). Log zusätzlich
  `shared_token=` und `bad_token=` (Teile von `skipped`), alter Weg `mode=token result=shared_token|bad_token`; nie
  Tokens oder Ids. 15 neue/geänderte Deno-Tests (89 insgesamt), gegen den alten Handler alle rot.

**App:** Bisher leerte nur „Abmelden“ im Konto-Bildschirm das Token. Jetzt macht es `SupabaseService.signOut` selbst
(vor dem signOut mit der noch gültigen Sitzung, höchstens 3 s, Fehler nur geloggt), also auch der Abbruch beim
Passwort-Zurücksetzen. Hat beim Konto-Löschen Google ein anderes Konto angemeldet, nimmt die App ihr Token dort wieder
heraus (nur solange es noch das dieses Geräts ist). Anmelden setzt das Token wie bisher neu (`main.dart`, `signedIn`).

**Grenzfälle:**
- *Ein Gerät, zwei Konten nacheinander:* Wurde das erste Konto ordentlich abgemeldet, ist sein Token leer, das zweite
  bekommt Pushes. Blieb es stehen (alte Builds, Abmelden offline über 3 s, Sitzung serverseitig beendet, Google-Fall
  mitten im Speichern), bekommt keines der beiden Konten auf diesem Gerät Pushes, bis eines das Token abgibt (Abmelden,
  anderes Gerät, Mitteilungen aus). Bewusst hingenommen; alte Doppel räumt die SQL-Zeile in `OWNER.md` §1 mit (a) auf.
- *Ein Konto, zwei Geräte:* unverändert (eine Spalte, das zuletzt gespeicherte Gerät gewinnt). Abmelden leert die
  Spalte nur, solange sie noch das Token dieses Geräts hält (G8-Folge-Fix).
- *Nicht abgedeckt:* Ein Token, das in **keiner** Zeile mehr steht (Gerät abgemeldet, Mitteilungen aus), ist bei FCM
  weiter gültig. Wer es vorher abgegriffen hat, kann es als einzige Besitzerin eintragen. Stufe 2 (d) beendet das
  Abgreifen; schon abgegriffene Tokens sterben erst, wenn die App beim Abmelden ihr FCM-Token löscht
  (`FirebaseMessaging.deleteToken()`, braucht einen Test auf einem echten Gerät, OPEN-ISSUES §2).
- *Mengenlimit je Aufrufer:* fehlt weiter, Owner-Entscheidung (OPEN-ISSUES §2), bräuchte eine Migration.

**G8-Folge-Fix (Nach-Review, 13.12. ca. 03:40, g12-b; nichts deployt):**
- Fail closed nur noch je Block: Ein Prüf-Block, der fehlschlägt oder gekürzt sein kann, hält nur seine eigenen
  Tokens zurück (zählen unter `skipped`, Log `holder_check_failed=`); die anderen Blöcke werden beliefert, keine 500
  mehr für die ganze Anfrage. „Gekürzt“: `select(..., { count: "exact" })` meldet mehr Zeilen als geliefert; ohne
  Zählung wie bisher ab 1000 Zeilen.
- Token höchstens 512 Zeichen (`MAX_TOKEN_CHARS`, FCM-Tokens haben ca. 160); Kopfkommentar „never 500“ richtiggestellt.
- App: `SupabaseService.signOut` nutzt `FCMService.releaseDeviceToken` (leert nur, solange die Zeile noch das Token
  dieses Geräts hält) statt das bedingungslose `removeTokenForCurrentUser`; das zweite Gerät eines Kontos behält
  seine Pushes. `FcmTokenSync._save` schreibt nicht mehr, wenn inzwischen ein anderes Konto (oder keins) angemeldet
  ist (Google-Fall beim Konto-Löschen).
- Tests: Deno 92/92 (3 neu, 2 angepasst), Dart `fcm_sign_out_test` + `startup_scheduler_test` je 1 neu.
