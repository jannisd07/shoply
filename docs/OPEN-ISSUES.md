# Offene Punkte für den Owner

Dinge, die Claude nicht selbst erledigen kann oder darf: Backend-Änderungen, Deploys, Secrets und
Produktentscheidungen. Erledigtes **löschen**, Neues oben in der passenden Gruppe eintragen.
Stand: 2026-11-27. Die Reihenfolge bis TestFlight steht in `docs/finish/OWNER.md`.

## 1. Dringend: Dinge, die gerade kaputt sind

- **Sicherheitslücken in den Tabellenrechten: Lösung liegt bereit (G8, 13.12.2026), angewendet ist nichts.** Heute
  kann jedes Konto alle geteilten Listen samt Code lesen, sich in jede Liste eintragen (auch als `owner`), als Mitglied
  die Liste übernehmen und alle Profile mit E-Mail, Allergien, Alter, Größe und Push-Token lesen; die deployte
  `send-push-notification` (Version 24) prüft den Aufrufer nicht. G8 bringt zwei Migrationen (Stufe 1 jederzeit, Stufe 2
  erst wenn alle Geräte den neuen Build haben), die Push-Function per User-ID und die App, die vorher und nachher
  läuft. Schritte (a)–(d) mit Befehlen in `docs/finish/OWNER.md` §1, Spec
  `docs/superpowers/specs/2026-12-13-server-rechte.md`.
- **Konto löschen wartet auf deinen Deploy:** Edge Function `delete-account` und SQL-Funktion `public.delete_account`
  (F9) liegen im Repo, sind aber weder angewendet noch deployt. Ohne beides schlägt „Konto löschen“ in der App fehl
  (Apple-Pflicht vor dem App Store). Schritte in `docs/finish/OWNER.md` §8.
- **`shoplyai.app` ist geparkt** (Werbeseite eines Domain-Parkers). Die App nutzt ab 1.2.0 `joinavo.app`; Domain
  zurückholen oder aufgeben, AASA von joinavo.app braucht später `/join/*` (OWNER.md §7).
- **Avo antwortet nicht: Secret `ANTHROPIC_API_KEY` fehlt in Supabase (BS6, 09.11.2026; Stand G7 13.12.2026).**
  Jede KI-Anfrage endet mit `502 provider_error` (Log nennt das fehlende Secret, kein Kontingent verbraucht). Die
  App zeigt dafür klare Meldungen mit „Erneut versuchen“, Kategorien kommen lokal. Der Server-Code im Repo ist fertig
  (BA8 + G7, 214 Deno-Tests grün), aber nicht deployt. **Fertige Befehlsliste: `docs/finish/OWNER.md` ganz oben**
  (Schlüssel, Monatsgrenze, Secret, Sicherung, `supabase functions deploy ai` und `extract-shopping-list`, Rauchtest,
  Logs), nur nach Ja des Owners.
- **Nach dem Deploy einmal in die `ai`-Logs schauen (G7):** Nach einer Sicherheits-Ablehnung fällt Sonnet 5.5 auf
  Sonnet 5 zurück, das keine System-Nachricht mitten im Gespräch kennt; `avo_chat` schickt den Kontext so. Mögliche
  Folge: selten ein 400/`provider_error` statt der Ersatz-Antwort. Taucht es auf: Kontext in die Nutzer-Nachricht
  verschieben (Spec `docs/superpowers/specs/2026-12-13-ki-fertig.md`).
- **Wochenplan freischalten heißt auch Server ändern (G7):** `PLAN_NOT_YET` in `supabase/functions/_shared/avo_tools.ts`
  und die Wochenplan-Zeile in `avo_system.ts` sagen dem Modell „kommt bald“, für alle App-Versionen. Mit
  `AppModule.mealPlan.released = true` beide anpassen und `ai` deployen.
- **Push scheitert an APNs (`BadEnvironmentKeyInToken`, Logs 08./09.11.).** FCM meldet „Invalid APNs credential“:
  der APNs-Schlüssel in Firebase (`shoply-92f28` → Cloud Messaging → Apple-App-Konfiguration) passt nicht zur
  Umgebung (Sandbox/Produktion) oder zum Team. Schlüssel (.p8) mit Key-ID und Team-ID neu hochladen.
- **Claude ist live (S3, 08.11.2026):** alle sechs B-Migrationen angewendet, `ai` und
  `extract-shopping-list` deployt (das Secret fehlt aber, siehe oben). Gemini-Key widerrufen und Monatsgrenze
  setzen stehen jetzt in der Befehlsliste in `docs/finish/OWNER.md`.
- **Abo-RPCs: Sofortmaßnahme angewendet (08.11., `20261108003000_b_lock_subscription_rpcs`).** `anon` kann
  `activate_subscription`, `activate_trial`, `expire_subscriptions`, `get_recommended_items` und `is_premium_user`
  nicht mehr aufrufen; Abo und Testphase gehen nur noch fürs eigene Konto. **Offen bleibt:** Eine angemeldete Person
  kann sich weiter selbst ohne Beleg auf Pro setzen und bekommt damit die Pro-KI-Limits, bis die Belegprüfung unter 2.
  steht.
- **Firebase-Konfiguration auf Jannis' Mac (`~/Apps/shoply-neu`) ist veraltet.** Richtig ist das Projekt
  `shoply-92f28` (CLAUDE.md, Edge Function `send-push-notification`). Dort ist aber `lib/firebase_options.dart`
  ein Platzhalter und `ios/Runner/GoogleService-Info.plist` gehört zum alten Projekt `shoplyai-1554e`. Folge:
  Builds von diesem Mac laufen ohne Firebase, Analytics und Push (Log: `❌ [FIREBASE]`), und alte Tokens aus
  `shoplyai-1554e` scheitern mit `SENDER_ID_MISMATCH`. Beide Dateien vom anderen Mac holen (oder
  `flutterfire configure --project=shoply-92f28`), die verirrte `./GoogleService-Info.plist` im Repo-Wurzelordner
  löschen und `database/clear_invalid_fcm_tokens.sql` einmal ausführen.
- **Spalte `shopping_lists.order_index` fehlt** (Fehler 42703). Listen umsortieren schlägt immer fehl und springt
  zurück. Spalte anlegen (besser pro Mitglied: `list_members.order_index`) oder Umsortieren entfernen.
- **Migrationen „Einkauf abschließen“ anwenden (B8, W10), in zwei Schritten.** Beide Dateien sind idempotent.
  0. **Erst auf einem Supabase-Branch testen, dann Produktion:** beide Dateien auf einem Branch anwenden und mit zwei
     Mitgliedern einer Liste einmal durchspielen: abschließen → widerrufen → teilen (`save_trip_split`) → Betrag
     ändern (`set_trip_amount`) → erste Aufteilung widerrufen (`clear_trip_split`) → Markt ändern und „Kein Markt“
     (`set_trip_store`). Erst wenn alles klappt, Schritt 1 in Produktion. Spalten von `shopping_items`,
     `shopping_lists.updated_at` und `users.display_name` wurden am 09.11. gegen die Datenbank geprüft (keine
     generierten oder Identitäts-Spalten); die App fällt bei einem Laufzeitfehler von `complete_shopping_trip` auf die
     alten Inserts zurück.
  1. `supabase/migrations/20261109000000_b_trip_checkout.sql` nach Schritt 0: `complete_shopping_trip` (atomar, „schon
     abgeschlossen“, nur noch abgehakte Artikel), `undo_shopping_trip`, `save_trip_split` (nur Mitglieder),
     `set_trip_amount`, `set_trip_store` (W11, „Markt ändern“ im Einkauf-Detail), `clear_trip_split` (W11, Widerrufen
     einer ersten Aufteilung samt Betrag und Zahler), `open_split_shares`, Spalten `store_chain`, `store_source`, `total_cost_source`,
     `completed_by`, `undo_*`. Alte Builds laufen damit unverändert weiter.
  2. `supabase/migrations/20261109000100_b_trip_checkout_rls.sql` erst, wenn nur noch Builds mit B8a im Umlauf sind
     (TestFlight aktualisiert, App-Store-Rollout fertig): schärfere RLS für `expense_splits` (direkt nur noch „bezahlt“)
     und Spalten-Rechte auf `shopping_history`/`shopping_history_items`. Vorher ausgeführt, scheitert „Kosten teilen“
     in alten Builds (sie schreiben Anteile direkt). „Widerrufen“ einer ersten Aufteilung läuft dann über
     `clear_trip_split` aus Schritt 1.
  Bis Schritt 1 speichert die App mit den alten Einzel-Inserts (ohne „schon abgeschlossen“). Danach einmal einen
  Einkauf abschließen, teilen und widerrufen.
  Zwei Dinge vor Schritt 1: (a) `complete_shopping_trip` kennt keine Einkaufs-ID. Vorher den Parameter `p_trip_id uuid`
  ergänzen (Einkauf mit dieser ID anlegen, bei Konflikt „schon gespeichert“ melden), damit ein erneutes Senden nach
  verlorener Antwort nicht ein falsches spätes „Nichts abgehakt“ zeigt; danach übergibt die App `tripId` auch an die
  Funktion. (b) Bis zur Migration gilt „Markt ändern“ im Einkauf-Detail nur auf diesem Gerät, andere Mitglieder sehen
  die Änderung nicht.
- **Mitteilungen nach dem Einkauf serverseitig (B8).** Die App hält „{name} hat bei {store} eingekauft“ bis zum Ende
  des Widerrufen-Fensters auf dem Gerät zurück (höchstens 2 Minuten, nach App-Ende beim nächsten Start) und schreibt
  sie in der Sprache des Absenders. Für die Sprache des Empfängers und Bündelung (Kap. 19) braucht es eine Edge
  Function mit Verzögerung.
- **Datenschutz: Standort beim Abschluss (B8).** Beim Einkauf abschließen gehen Koordinaten an Overpass
  (OpenStreetMap), um den Markt zu erkennen. In die Datenschutzerklärung aufnehmen.

## 2. Sicherheit und Abos

- **FCM-Token beim Abmelden löschen (G8-Folge, 13.12.):** Die Push-Function sperrt Tokens, die in mehr als einer
  `users`-Zeile stehen. Ein Token, das in keiner Zeile mehr steht (Gerät abgemeldet oder Mitteilungen aus), bleibt bei
  FCM aber gültig; wer es vor Stufe 2 (d) abgegriffen hat, kann es als einzige Besitzerin eintragen und dem Gerät
  Pushes mit eigenem Text schicken. Lösung: beim Abmelden und bei „Mitteilungen aus“ zusätzlich
  `FirebaseMessaging.instance.deleteToken()` aufrufen (beim nächsten Anmelden gibt es ein neues Token). Claude kann es
  bauen; braucht danach einen Test auf einem echten iPhone (Push nach Ab- und Wiederanmelden), darum nicht nachts.
- **`shopping_items` (F1, Listen-Warteschlange), am 13.12. gelesen (G8):** Die INSERT-Regel prüft nur die
  Mitgliedschaft, eine von der App gewählte `id` und ein fremdes `added_by` gehen also durch (Hinzufügen nach
  Verbindungsabbruch bleibt ohne Doppel). Aber der Trigger `update_shopping_items_updated_at` setzt `updated_at` bei
  jedem Update neu: Die Warteschlange erkennt einen schon gelandeten Mengen-Versuch („Milch“ + „Milch“) daran nicht, eine
  verlorene Antwort kann die Menge doppelt erhöhen. Sichere Lösung später: RPC `increase_item(id, delta, op_id)`
  (Migration, Claude kann sie bauen). Offen bleibt nur die Frage, ob `restoreItem` Spalten schickt, die es im Schema
  nicht gibt (dann wird ein spätes „Widerrufen“ still zur neuen Zeile).

- **Anmeldung mit Code (A7 Konto) im Supabase-Dashboard prüfen:** Mailvorlagen „Confirm signup“ und „Magic Link“
  enthalten `{{ .Token }}` (6 Ziffern); Mindestabstand zwischen zwei Codes 60 s; Gültigkeit 3600 s; Passwortregeln
  8 Zeichen, ein Großbuchstabe, eine Ziffer; Kontoverknüpfung bei bestätigter E-Mail (F-17-05). Die App nutzt dafür
  `SupabaseService.sendEmailCode`/`verifyEmailCode`.
- **Abo-Status ist vom Client schreibbar.** Server-seitige Belegprüfung bauen (Edge Function, die bei Apple prüft
  und `users.subscription_*` schreibt) und Client-Updates dieser Spalten per RLS/Column-Grant sperren.
- `activate_subscription` existiert in Produktion (geprüft 08.11.); `increment_recipe_view_count` ebenfalls.
- Weitere Hinweise des Supabase-Advisors (alt, nicht von Teil B): `update_expense_splits_updated_at` ohne festen
  `search_path`, `pg_trgm` im Schema `public`, Leaked-Password-Schutz aus.
- Wochenplan live zwischen Geräten: `meal_plan_entries` und `meal_plans` zur Publication `supabase_realtime`
  hinzufügen (bis dahin lädt die App beim Öffnen neu).

## 3. CI und Release

- **CI „Analyze and test“ ist abgeschaltet** (Owner, 09.11.2026: schlug immer fehl). Wieder an mit
  `gh workflow enable "Analyze and test"`, sobald die Suite in CI grün läuft. Bis dahin prüfen die Sitzungen lokal.
- **Routine `claude/daily` pausieren** (Entscheidung 09.11.2026): im Routine-Menü von Claude Code abschalten, nach
  dem Redesign wieder einschalten. Der Zweig hat keine eigenen Commits.
- **TestFlight-Secrets** im GitHub-Repo anlegen: `ENV_DART_BASE64`, `FIREBASE_OPTIONS_DART_BASE64`,
  `GOOGLE_SERVICE_INFO_PLIST_BASE64`, `APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`,
  `APP_STORE_CONNECT_API_KEY` (Inhalt der `.p8`, Rolle Admin). Die alten `IOS_CERTIFICATE_*`-Secrets werden nicht
  mehr gebraucht. Danach den Workflow manuell starten.
- Supabase: `supabase db dump --schema-only` als Basis nach `supabase/migrations/` committen und einen
  pg_cron-Plan für `expire-subscriptions` in `supabase/config.toml` festhalten. Nach dem Pull auf jedem Mac
  einmal `supabase link` (`supabase/.temp/` ist jetzt ignoriert).
- **Kalorien: auf dem Gerät prüfen (B6 W3b).** Die eigene Foto-Kamera (`ios/Runner/NativeChannels/MealCameraChannel.swift`,
  neu im Xcode-Projekt) ist nur gegen das iOS-SDK typgeprüft, nicht gebaut. Beim nächsten Build bitte: Foto aufnehmen
  (Blitz, Auslöser, „Aus Fotos“), Fotoauswahl aus „Essen eintragen“, Barcode scannen bis zur Menge, VoiceOver auf der
  Kamera.
- **`integration_test.framework` im Release-Bundle (F7, G9 geprüft): bleibt, bis Flutter es kann.** Ohne Swift
  Package Manager installiert der Podhelper jedes Plugin für alle Konfigurationen. Der Pod lässt sich zwar per
  Podfile auf Debug/Profile beschränken, aber Flutter 3.44 nimmt Dev-Abhängigkeiten auf iOS nicht aus
  `GeneratedPluginRegistrant.m` heraus (`injectPlugins`: „iOS and macOS doesn't yet support filtering out dev
  dependencies“); der Release-Build bricht dann mit „Module 'integration_test' not found“ ab (am 13.12. so gebaut).
  Harmlos, etwa 100 KB. Wieder ansehen, wenn Flutter Dev-Abhängigkeiten auch auf iOS filtert.
- **System-Tab-Bar (G1) auf dem Gerät prüfen** (iOS 26+). Zuerst auf iOS 27: Im Simulator 27.0 ging der erste kurze
  Tipp nach dem Start verloren; seit dem Fix (Flutters Touch-Verzögerung für die Bar aus) kamen dort 18 von 18 an.
  Auf dem Gerät: App neu starten, sofort einmal kurz auf einen Tab tippen, dann zehnmal schnell wechseln; dazu einen
  Dialog über der Bar öffnen und auf die Tab-Stelle tippen (darf nichts wechseln); nach „Einkauf speichern“ auf die
  Tab-Stelle des Erfolgs-Moments tippen (schließt ihn, wechselt keinen Tab). Im Simulator
  nicht prüfbar waren außerdem: der Großtext-Viewer (bei AX-Textgröße lange auf einen Tab drücken: Symbol und Titel groß), VoiceOver („Listen, Tab,
  2 von 5“), Reduce Transparency und die Kosten pro Frame (`flutter run --profile`, DevTools: Raster-Thread beim
  Scrollen unter der Bar). Details: `docs/superpowers/specs/2026-12-13-native-tab-bar.md`, Abschnitt „Prüfung“.
- **Artikel hinzufügen (G4) auf dem Gerät: 10 Artikel schnell hintereinander.** Einmal mit der Bildschirmtastatur
  (Name, Return, nächster Name), einmal mit iPad- oder Mac-Tastatur, dazu Enter auf dem Ziffernblock. Im Simulator
  ist der Fehler (alter Text kam zurück, Teilstücke) seit der Nacharbeit behoben; das Gerät zeigt, ob UIKit dort
  genauso schnell abgleicht. Details: `docs/superpowers/specs/2026-12-13-artikel-hinzufuegen.md`, Abschnitt 7.

## 4. Produktentscheidungen

| Thema | Optionen |
|---|---|
| Eigene Kategorien und Kategorie-Reihenfolge | Bisher nur auf dem eigenen Gerät. Für alle Listenmitglieder teilen (Supabase-Tabelle) oder so lassen? |
| Listen-Aktivitätsverlauf | Nur lokal, und es schreibt nichts mehr hinein. In eine Tabelle `list_activities` verschieben oder Feature (Screen, Route, Push-Typ) entfernen? |
| Akzentfarbe | `accentColorProvider` wirkt nirgends. Ins Theme einbauen oder samt Avo-Tool "Akzentfarbe ändern" entfernen? |
| Listen live bei Partner-Änderungen (G11) | `shopping_lists` steht nicht in der Realtime-Publikation; Umbenennen, Farbe oder Löschen durch Partner zeigt die Übersicht erst beim nächsten Laden (Artikel-Änderungen kommen live). Aufnehmen: `alter publication supabase_realtime add table public.shopping_lists;` (RLS gilt auch für Realtime) oder so lassen? |
| Zeichengrenze im Hinzufügen-Feld (G4/G11) | Das Feld nimmt höchstens 200 Zeichen. Eine eingefügte Liste („Milch, Eier, …“) über 200 Zeichen wird mitten im Wort abgeschnitten, Return legt das Bruchstück an; lange Listen gehen über „Zettel importieren“. So lassen, die Grenze nur je Artikel (zwischen Kommas) zählen oder am letzten Komma abschneiden? |
| Zuletzt geöffnete Liste beim Start öffnen | Wird jetzt pro Nutzer lokal gespeichert, aber nicht mehr automatisch geöffnet. Gewünscht? |
| Listen-Hintergründe | Menüpunkt entfernt, weil Hintergründe nie angezeigt wurden. Im Redesign wieder einbauen? |
| Push-Erlaubnis | Wird beim ersten Start gefragt. Lieber im Onboarding oder beim ersten Teilen fragen? |
| Crash-Reporter | Im Release zeigt ein Widget, das beim Bauen scheitert, eine leere Stelle statt der grauen Box; der Fehler steht nur im Geräte-Log (G10). Von solchen Fehlern erfahren wir nur, wenn jemand sich meldet. Sentry oder Firebase Crashlytics einbauen (Datenschutzerklärung, Kosten) oder so lassen? |
| "Verlauf löschen" | Soll das auch die Kaufstatistik (Grundlage der Empfehlungen) löschen? |
| Mehrere Geräte | Nur das zuletzt benutzte Gerät bekommt Pushes (`users.fcm_token`). Auf `user_devices` umstellen? |
| Mengenlimit für Pushes | `send-push-notification` hat kein Limit je Aufrufer: ein Konto kann sich und seinen Listenpartnern beliebig oft Pushes schicken (G8-Folge, Sicherheits-Review 13.12.). Vorschlag: höchstens n Aufrufe pro Minute je Konto (z. B. 30), gezählt in einer kleinen Tabelle wie `list_join_attempts`; braucht eine Migration (Claude baut sie, du wendest sie an). Einführen, und mit welchem n? |
| Mitglied entfernen | Wer entfernt wurde, kommt mit dem alten Code wieder hinein (G8). Beim Entfernen automatisch einen neuen Code erzeugen (alte Links gehen dann nicht mehr) oder so lassen? |
| `macos/`, `web/` | Behalten? `web/` enthält die Deep-Link-Seite und die AASA-Datei. |
| Eigener Markt pro Liste | „Markt wählen“ bietet „„Bio Kaiser“ als eigenen Markt verwenden“ nur ohne Liste an: `list_store_assignments_b.chain_id` nimmt nur Ketten-IDs. Für eigene Märkte eine Spalte (z. B. `custom_name`) per Migration ergänzen? |
| Angebots-Einstellungen pro Konto | Die fünf Schalter aus „Preise & Angebote“, „Meine Märkte“, „Markt automatisch erkennen“, „Diese Woche ausblenden“, „Dieses Angebot ausblenden“, „Nicht interessiert“ und ausgeblendete Listen liegen pro Konto, aber nur auf diesem Gerät (ein zweites Gerät kennt sie nicht). Migration `user_offer_prefs` (angebote.md Owner-Frage 14) freigeben? |
| Postleitzahl pro Gerät statt pro Konto | Postleitzahl, Ort, „Standort verwenden“ und „Postleitzahl entfernen“ gelten für das Gerät (`offers_zip_manual`, `offers_zip_code_v2`, `offers_region_removed_v1`), nicht für das Konto: Ein zweites Konto auf dem Gerät nutzt die Region des ersten, und „Postleitzahl entfernen“ wirkt für beide. Die Spec sieht das Konto vor (angebote.md S11, „Speicherort Konto (L4)“). Mit `user_offer_prefs` ins Konto verschieben? |
| PLZ-Tabelle (Ort zur Postleitzahl) | Ohne Tabelle zeigt „Postleitzahl“ für eine getippte PLZ nur „PLZ 79098“ (den Ort gibt es nur über den Standort), und „Diese Postleitzahl kennen wir nicht.“ prüft nur Zone 00 und 99999. Quelle und Lizenz einer offenen PLZ-Liste wählen (angebote.md Owner-Frage 11, Lücke L10)? |
| Angebote für Listen ohne Markt | Laut Spec zeigen Listen ohne festen Markt die Angebote der Märkte aus „Meine Märkte“ in deren Reihenfolge (K12-03, Owner-Frage 7). Die Daten dafür (Abgleich über mehrere Märkte pro Artikel) sind noch nicht gebaut: solche Listen zeigen keine Angebote (die Wochenseite nennt dann Zeilen „Markt für {Liste} wählen, um Angebote zu sehen“ statt „nichts im Angebot“; die Regel für „Meine Märkte“ selbst bleibt offen), und „Meine Märkte“ sagt deshalb nur „Diese Märkte stehen oben, wenn du für eine Liste einen Markt wählst.“ Als Nächstes bauen? |
| Essensfotos und Anthropic | S3/S4/S5 sagen „Das Foto wird nur für die Schätzung verwendet und privat gespeichert.“ Passt das zur Aufbewahrung bei der Claude-API (kalorien.md §7.3)? Sonst den Satz anpassen lassen. |
| „Alle Essensfotos löschen“ | Fotos eines gelöschten Eintrags werden jetzt gelöscht. Ein Knopf für alle Essensfotos kommt erst mit S23 (Einstellungen „Kalorien & Gesundheit“); bis dahin verspricht kein Text diese Einstellung. |
| Avo: Menge der Essens-Schätzung | Avos Schätzungskarte kennt nur ganze Portionen (Stepper 1–10). B6's Mengen-Eingabe (Vollbild) ist jetzt auf main. So lassen oder „Menge“ auf B6's Seite öffnen lassen? |
| Avo: Rezept auf die Liste ohne Angebotspreise | Avo hängt beim Rezept auf die Liste keine Angebotspreise mehr an (vorher eine Suche über alle Märkte, Plan 8). Bestätigen? |
| Avo schaltet sich selbst aus | „Schalte Avo aus“ wirkt nach dem Ende der Antwort, danach Toast „Avo ausgeschaltet · Widerrufen“. So gewollt? |
| Avo: Kosten teilen ohne Widerrufen | „Teilen“ auf Avos Vorschau ersetzt eine frühere Aufteilung (die Karte sagt, wessen „bezahlt“ zurückgesetzt wird; der Zahler des Einkaufs bleibt); zurück geht es noch nicht. Rückweg bauen (`ExpenseSplitService` stellt alte Anteile wieder her) oder so lassen? |
| Fotoauswahl als System-Blatt | „Foto auswählen“ zeigt Apples Fotoauswahl (PHPicker) als Blatt, das von unten hereinfährt; die Kamera kommt bildschirmfüllend, ebenfalls von unten. Beides steuert iOS (image_picker), A's Zettel-Import macht es genauso. Hinnehmen oder die Vollbild-Kamera aus B6 (Kalorien, jetzt auf main) auch für Avo nutzen? |

## 5. Bekannte Restarbeiten im Code (kann Claude machen)

- **Alte Rezepte mit E-Mail als Autorname (G8):** Neue Rezepte speichern seit G8 keine E-Mail mehr, und die App zeigt
  einen gespeicherten Namen mit `@` als „Unbekannt“. In der Tabelle stehen die alten Zeilen aber weiter, und `recipes`
  ist für alle lesbar. Bereinigen per Migration (SQL-Editor, Owner):
  `update public.recipes set author_name = '' where author_name like '%@%';`
- **Pushes in der Sprache der Empfängerin:** Alle Pushes von diesem Gerät (Artikel hinzugefügt/abgehakt/gelöscht seit
  der G9-Fixrunde, Kostenteilung, Beitritt) gehen in der App-Sprache des Absenders (`pushLanguageCode()`). Richtig
  wäre die Sprache der Empfängerin; das geht nur auf dem Server je Empfänger (wie die Bewertungs-Push seit G8).
- **Siri-Rezeptsuche mit „&“ (G9-Review):** `ios/Runner/AppIntents.swift` kodiert die Suche mit
  `.urlQueryAllowed`, das `&`, `+` und `=` nicht kodiert; „Pasta & Salat“ kommt als „Pasta “ an. Fix in Swift mit einem
  Zeichensatz ohne diese Zeichen (danach Simulator-Build).
- **Sprachmodus von Avo fehlt:** `/avo/voice` (Mikrofon der Avo-Karte auf Home, `shoply://avo/voice`) leitet seit der
  G9-Fixrunde auf den Avo-Chat um (`avo_routes.dart`), statt die Fehlerseite zu zeigen. Den Sprachmodus selbst gibt es
  noch nicht (`VoiceChannel` ist da, `AvoComposer` bekommt kein `onVoice`); wenn er kommt, ersetzt sein Screen die
  Umleitung. `deep_link_web_path_test.dart` prüft, dass jedes bekannte `shoply://`-Ziel eine echte Route trifft; wer
  einen neuen Link einführt, trägt ihn dort ein.
- Kalorien (nach F6, 27.11.2026): Woche (S15) und Challenges (S19) neu in D2 bauen (heute ausgeblendet, Pfade leiten
  aufs Tagebuch; laufende Challenges lassen sich in der App nicht mehr einchecken). Dann auch den Text von
  `get_challenge_status` in `supabase/functions/_shared/avo_tools.ts` prüfen („happens in the app“) und deployen.
  Gewicht (S16): Bereich „Jahr/Alle“ braucht einen Provider mit Zeitraum (heute 90 Tage), Health-Einträge anderer
  Apps fehlen. Ideen (S21): Sortierung „eigene zuerst“, Listenname, Allergie-Hinweis, Kontextmenü fehlen (Daten).
- `RecipeService.getRecipes()` lädt die ganze Rezepttabelle mit allen Bewertungen (jetzt nur noch einmal statt
  3–4×). Für echtes Paging braucht es eine View oder Spalten `average_rating`/`rating_count`.
- Fünf Kategorie-Systeme (ProductCategory, ProductClassifierService, SmartCategorizationService, Scanner,
  CategoryDetector) zu einem zusammenführen. Ändert das gespeicherte Format, deshalb eigenes Projekt.
- `key: ValueKey('$themeMode-$languageCode')` in `app.dart` entfernen, wenn ein Test auf dem Gerät zeigt, dass
  Hell/Dunkel und DE/EN trotzdem live wechseln (dann bleibt der Tab-Zustand erhalten).
- Auf einem echten Gerät testen: Kochmodus-Timer-Benachrichtigung, Rezept-Push-Tap (Zurück über Tabs hinweg),
  Startzeit, Listen-Zähler auf Home.
