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
   Identitäten gelten als unbekannt (alles wie bisher). Nur Logik, keine sichtbare Änderung an Profil-Screens
   (G5); „Angemeldet mit“ zeigt dadurch die echte Methode.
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

## Prüfung

Siehe „Ergebnis der Pakete“ in der Nachtdatei.
