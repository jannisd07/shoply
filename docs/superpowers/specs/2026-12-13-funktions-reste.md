# G9 Funktions-Reste (Nacht 13.12.2026, Familie B)

Auftrag: Abschnitt „G9“ in `docs/finish/NACHT-2026-12-13.md`. Die Avo-Karte „hinzugefügt“ und `avo_set_region` macht G7.

## Entscheidungen der Nacht

1. **`item_write_queue_test` rot (CI):** Ursache bestätigt: `ItemWrite.update` ohne `now:` nimmt die echte Uhr
   (13.12.), die Warteschlange im Test die feste Test-Uhr (27.11. + 8 Tage → Grenze 28.11.), also war der Eintrag „jung“.
   Der Dienst ist richtig (in der App nehmen beide `DateTime.now`). Fix nur im Test, dazu ein Gegentest „jünger als
   sieben Tage bleibt“, damit der Test nicht leer grün sein kann.
2. **`JoinLinkScreen` „beigetreten“ bei schon Mitglied:** Die Wahrheit hat der Server: die RPC antwortet mit
   `joined`, der alte Weg weiß es aus der vorhandenen Mitgliedschaft. Darum `ListRepository.joinListWithCodeResult`
   (`(list, joined)`); `joinListWithCode` bleibt für alle anderen Aufrufer. Die schnelle Prüfung in den geladenen
   eigenen Listen bleibt (kein Netz nötig). Der alte Weg trägt die Besitzerin nicht mehr als Mitglied ein (wie die RPC).
   Nicht geändert: „Liste beitreten“ per Code in der Listen-Übersicht (`share_join_screen.dart` →
   `all_lists_screen.dart`) zeigt denselben Fehler im Toast; die Übersicht baut G3 gerade neu, darum Fund für A.
3. **Deep Links:** `DeepLinkService.webPathFor` ruft für `shoply://` nur noch `mapCustomSchemeLink` auf; die eigene
   Übersetzung ist gelöscht. Verhalten ändert sich nur dort, wo die alte falsch war (`shoply://lists` → Listen-Tab statt
   Home, `shoply://offers`, `shopping`, `plan` usw. statt Home oder kaputtem Pfad). `shoply://recipe` ohne ID und
   `shoply:///recipe/1` landen jetzt wie beim Router auf Home; niemand erzeugt sie. Die Rezeptsuche baut die Adresse
   mit `Uri(queryParameters:)`, damit „&“ in der Suche bleibt.
4. **Konto löschen bei fehlender Apple-Identität:** `app_metadata.provider` bleibt die Art, mit der das Konto angelegt
   wurde. Fehlt diese Identität, kann die Bestätigung nie gelingen (der Server prüft Apple gegen die verknüpfte
   Apple-Identität, Google würde ein anderes Konto anmelden). `signInMethodOf` nimmt dann eine verknüpfte Apple- oder
   Google-Identität, sonst den E-Mail-Code (der Server verlangt dafür nur eine frische Sitzung). Leere oder fehlende
   Identitäten gelten als unbekannt (alles wie bisher). Nur Logik, kein Code in Profil-Screens (G5). **Sichtbare
   Wirkung** (Fixrunde): `accountIdentityProvider` liefert die neue Methode, und die Konto-Seite richtet sich danach.
   Bei einem Konto, dessen Anlege-Identität nicht mehr verknüpft ist, zeigt „Angemeldet mit“ (Konto-Seite und Profil)
   die verknüpfte Methode statt der beim Anlegen; fällt es auf E-Mail zurück, erscheinen dort auch „E-Mail ändern“ und
   „Passwort“ (beide nur bei E-Mail), bei Apple/Google verschwinden sie. Konten mit unveränderter Identität und
   E-Mail-Konten sehen alles wie bisher.
5. **V8 „Bezahlt“ doppelte Push:** Ursache: nach „Bezahlt“ + „Widerrufen“ und später Ablehnung der ersten Speicherung
   schickte „Offene Beträge“ die neueste Wahl noch einmal; jede Speicherung schickt eine Push. Statt nachzusenden
   entscheidet in `OpenSharesController` nur die neueste Speicherung über die Zeile; eine abgelehnte neueste geht auf
   den zuletzt bestätigten Stand zurück; speichert danach noch eine ältere, zeigt die Zeile den Serverstand, sobald
   nichts mehr wartet. Die Reihenfolge der Antworten gilt als Reihenfolge auf dem Server (Näherung, wie vorher).
6. **Englisch in der deutschen App:** Fundliste per Agent: Screens und Bausteine sind sauber, alle Schlüssel haben
   beide Sprachen. Behoben: fester Listentitel „Shopping List“/„Shared List“ (Routen und Push-Taps zeigen jetzt
   übersetzt „Einkaufsliste“), Push-Sprache aus der App statt dem Gerät. Die 19 `AppLocalizations`-Getter hatten keine
   Aufrufer mehr und sind gelöscht (statt umgestellt). Der Übersetzungstest prüft jetzt: jeder Schlüssel in beiden
   Sprachen, gleiche Platzhalter, keine festen Wörter in sichtbaren Texten unter `lib/presentation` und `lib/routes`.
   Offen (OPEN-ISSUES §5): Push-Texte an andere in `item_repository.dart`, `list_repository.dart`,
   `recipe_service.dart` (G8-Dateien, Fix-Runde läuft), Rezept-Teilen-Text, „Unknown“, Widget-Listenname in
   `items_provider.dart` (G4).
7. **`integration_test.framework` im Release:** Podfile-Weg gebaut und verworfen: der Pod lässt sich auf
   Debug/Profile beschränken (`whitelist_pod_for_configuration`), aber Flutter 3.44 nimmt Dev-Abhängigkeiten auf iOS
   nicht aus `GeneratedPluginRegistrant.m`; `flutter build ios --release --no-codesign` brach mit „Module
   'integration_test' not found“ ab. Statisch linken würde das Framework nur ins Binary verschieben. Bleibt, bis
   Flutter das kann (OPEN-ISSUES §3).

## Fixrunde nach Abnahme (13.12. 02:35–02:55, g9-fix)

1. **Verwaiste Schlüssel:** Von den elf genannten gab es nur noch `complete_shopping`; die übrigen zehn hatte A12
   (09c6ee5) schon gelöscht, nur die Getter waren übrig (G9 hat sie entfernt). Kein Aufrufer, auch nicht
   zusammengesetzt (`complete_shopping_trip` ist die Server-Funktion), darum gelöscht.
2. **`list_fallback_title`** steht in `system.dart` (Teil-B-Datei), ohne Bereichs-Präfix, weil die Nachtdatei den Namen
   vorgibt. Genutzt von `listNameOf` (Routen) und dem Home-Widget (`items_provider.dart`); `sys_widget_list` bleibt der
   Name des Widgets in den Einstellungen.
3. **`/avo/voice`:** Gemeint ist der Sprachmodus von Avo (Konzept 01: `/avo/voice` = Sprachmodus). Den gibt es noch
   nicht (`VoiceChannel` ist da, `AvoComposer` bekommt kein `onVoice`, der Knopf ist dort ausgeblendet). Aufrufer:
   das Mikrofon der Avo-Karte auf Home (`context.go('/avo/voice')`) und `shoply://avo/voice`; beide zeigten die
   Fehlerseite. Entscheidung: eine Kind-Route `voice` mit Umleitung auf `/avo` in `avo_routes.dart` (B-Datei), statt
   das Ziel in `mapCustomSchemeLink` umzubiegen: so greift sie für beide Wege, und der spätere Sprachmodus-Screen
   ersetzt nur die Umleitung. Die Beschriftung „Diktieren“ des Home-Mikrofons verspricht damit mehr, als passiert:
   Fund für A (G5). Der Deep-Link-Test prüft jetzt jedes Ziel gegen die echte Routentabelle (`findMatch`).
4. **Warteschlangen-Test:** `_check` und `_add` stempeln mit der Uhr des laufenden Tests (`_testClock`, in `setUp`).
5. **Artikel-Pushes** (hinzugefügt, abgehakt, Haken entfernt, gelöscht) über `ItemRepository.itemPushBody` und
   `notif_item_*` in der App-Sprache (`pushLanguageCode()`), Name über `personNameForPush` (E-Mail wird „Jemand“), wie
   Beitritt und Kostenteilung. Die Sprache der Empfängerin bleibt Server-Sache (OPEN-ISSUES §5).
6. **Übersetzungstest:** schaut jetzt auch in `lib/data` und hat einen Test gegen `?? 'Wort'`-Ersatztexte (ganze Datei,
   auch umbrochen und in doppelten Anführungszeichen). Als Text zählt nur, was ein Leerzeichen oder ein großes Wort
   hat; Codes wie `other`, `EUR`, `/home` nicht. Ausnahmen mit Grund im Test: Logs, Avo-Werkzeugantworten an das
   Modell, ein nie gezeigter Fehlerstrom, „Avo“. Treffer: nur `list_activity_service.dart` („Someone“) → leerer Name,
   die Liste zeigt dann übersetzt „Jemand“. `notifyCategoryChange` (ohne Aufrufer, fest englisch, las früher
   `fcm_token`) gelöscht. Keine Treffer in A-Dateien.

## Prüfung

Siehe „Ergebnis der Pakete“ in der Nachtdatei.
