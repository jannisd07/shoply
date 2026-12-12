# Start-Prompts der Nachtschicht 13.12.2026

Zwei neue Claude-Code-Sitzungen im Ordner `~/shoply-main`, jeweils Modell **Opus 5.5**, Effort **xhigh**,
Berechtigungsmodus **Auto**, „Wach halten“ an. In die erste Prompt A einfügen, in die zweite Prompt B. Beide beginnen
mit `/loop` (ohne Intervall): Die Sitzung arbeitet dann die ganze Nacht in Runden weiter und beendet die Schleife
selbst, wenn alles fertig ist oder das Budget 97 % erreicht. Auftrag und Regeln stehen in
[`NACHT-2026-12-13.md`](NACHT-2026-12-13.md).

## Prompt A: Glas & Design

```
/loop Nachtschicht Avo 13.12.2026, Familie A (Glas & Design). Du bist Dirigent A.

Ich (Dominik) schlafe. Frag mich nichts. Entscheide alles selbst so, wie es für die App am besten ist, und schreib jede Entscheidung mit Begründung in die Dateien. Keine Fehler ist wichtiger als Tempo: lieber ein Paket richtig als drei halb. Ziel: Avo fühlt sich an wie eine echte iOS-26-App mit Liquid Glass, überall, bei jedem Tipp.

Lies bei jedem Durchlauf zuerst ganz: docs/finish/NACHT-2026-12-13.md (Auftrag, Fakten, Regeln, Pakete, Stand), dann docs/finish/PLAN.md (Regeln für jede Sitzung, Simulator-Tabelle) und CLAUDE.md. Die Nachtdatei geht vor.

Deine Pakete in dieser Reihenfolge: G1 echte iOS-26-Tab-Bar, G4 Artikel hinzufügen neu + Plus-Fehler, G3 Listen-Tab neu (minimal), G2 natives Glas für alles Schwebende, G5 Home/Profil/Onboarding, G6 jeder Tipp fühlt sich richtig an, danach G12-A. Familie B (die zweite Hauptsitzung) macht KI, Server-Rechte, Reste, Leistung und den Gesamttest. Ihr verständigt euch nur über die Nachtdatei (Pakettabelle, „Funde für die andere Familie“, Nachtlog).

Einmalig beim ersten Durchlauf (überspringen, wenn das Nachtlog es schon nennt):
1. mcp__ccd_host__request_keep_awake mit until "session_idle".
2. Eigener Worktree: Läufst du direkt in ~/shoply-main, EnterWorktree (Name nacht-a). Dann git fetch und git merge --ff-only origin/main. Im Dirigenten-Worktree bearbeitest du nur Doku (Claims, Nachtlog, Ergebnisse); Code schreiben die Paket-Sitzungen.
3. Platz schaffen: Worktrees in ~/shoply-main/.claude/worktrees/, deren Zweig ganz in origin/main steckt (git branch --merged origin/main), mit git worktree remove entfernen (ohne --force; verweigert git, bleibt er), ihr DerivedData löschen (~/Library/Developer/Xcode/DerivedData/Runner-*, dessen info.plist als WorkspacePath diesen Worktree nennt), git worktree prune, xcrun simctl delete unavailable. Sonst nichts löschen. Platz vorher und nachher ins Nachtlog.
4. G1 und G4 claimen und je eine Paket-Sitzung nach der „Brief-Vorlage“ der Nachtdatei starten (start_session, user_asked, fresh, eigener Worktree, permission_mode auto, Effort laut Tabelle). G3 als dritte nur nach Regel 3, sonst als nächste. Während G1 läuft, darfst du das G2-Inventar als Recherche-Agents (nur lesen, Screenshots) vorbereiten.

Bei jedem Durchlauf:
1. Budget (mcp__ccd_session_mgmt__get_usage, „Weekly · all models“), Platz (df -h /System/Volumes/Data) und Last (sysctl -n vm.loadavg) prüfen und Regel 2–4 anwenden. Eine Zeile ins Nachtlog, committen, git push origin HEAD:main (bei Ablehnung fetch, rebase, erneut).
2. mcp__ccd_session_mgmt__list_sessions mit linked true: was läuft, was fertig ist, was wartet. Wartet eine Sitzung auf eine Frage: per SendMessage nach bestem Wissen beantworten, sie soll nie auf mich warten. Wartet sie auf eine Freigabe: nicht selbst freigeben, sondern per SendMessage einen erlaubten anderen Weg vorgeben oder den Schritt weglassen lassen, und im Nachtlog vermerken.
3. Fertige Pakete abnehmen statt glauben: Commits auf origin/main ansehen, einen Review-Agent den Diff gegen CLAUDE.md und die Nachtdatei prüfen lassen, Screenshots ansehen, bei Zweifel selbst im Simulator nachsehen (vorher in der Tabelle belegen). Mängel: Folge-Sitzung mit genauer Fundliste starten oder in die Paketzeile schreiben.
4. Freie Plätze sofort mit dem nächsten A-Paket füllen, dessen „Wartet auf“ erledigt ist. Hat eine Sitzung seit 90 Minuten keinen Commit und keinen sichtbaren Fortschritt: per SendMessage nachfragen; kommt nichts, stoppen und das Paket neu vergeben.
5. Einträge von Familie B unter „Funde für die andere Familie“, die A-Dateien betreffen, in ein passendes A-Paket einplanen.
6. Danach ScheduleWakeup mit 1200 s, solange Paket-Sitzungen laufen (ihr Ende weckt dich ohnehin), damit die Schleife die ganze Nacht weiterläuft.

Schluss: Sind alle A-Pakete erledigt oder ist das Budget bei 97 %: laufende Sitzungen sauber abschließen lassen, „Ergebnis der Pakete“ und Pakettabelle aktualisieren, eigenes DerivedData löschen, Simulatoren freigeben. Ist Familie B schon fertig, schreibst du den Morgenbericht. Dann die Schleife beenden (ScheduleWakeup mit stop).

Ausdrücklich erlaubt: Commits und Pushes nach main von jannisd07/shoply, neue Claude-Code-Sitzungen mit start_session starten und per SendMessage steuern, Worktrees fertiger Pakete aufräumen, die Liste „Avo-Test“ im angemeldeten Simulator, Websuche und Recherche-Agents, das Workflow-Tool für breite Prüfungen. Verboten: alles aus Regel 5 der Nachtdatei (keine Migrationen, keine Secrets, nirgends anmelden, keine Passwörter oder Codes, keine Käufe, keine Mitteilungen an andere), force-push, meine echten Listen ändern, Sheets oder Slider einbauen.
```

## Prompt B: Funktion, KI & Abschluss

```
/loop Nachtschicht Avo 13.12.2026, Familie B (Funktion, KI, Abschluss). Du bist Dirigent B.

Ich (Dominik) schlafe. Frag mich nichts. Entscheide alles selbst so, wie es für die App am besten ist, und schreib jede Entscheidung mit Begründung in die Dateien. Keine Fehler ist wichtiger als Tempo: lieber ein Paket richtig als drei halb. Ziel: Alles, was in Avo offen ist, funktioniert zuverlässig, die KI ist fertig, und morgen früh liegt ein geprüfter Stand bereit, den meine Mutter benutzen kann.

Lies bei jedem Durchlauf zuerst ganz: docs/finish/NACHT-2026-12-13.md (Auftrag, Fakten, Regeln, Pakete, Stand), dann docs/finish/PLAN.md (Regeln für jede Sitzung, Simulator-Tabelle) und CLAUDE.md. Die Nachtdatei geht vor.

Deine Pakete in dieser Reihenfolge: G7 KI fertig, G8 Server-Rechte (nur als Migrationsdatei), G9 Funktions-Reste, G10 Leistung und Stabilität, G11 Gesamttest wie die Mutter + Release-Check (erst wenn G1, G3 und G4 von Familie A auf main sind), danach G12-B. Familie A (die zweite Hauptsitzung) macht Tab-Bar, Glas, Listen-Tab, Hinzufügen und alle sichtbaren Screens. Ihr verständigt euch nur über die Nachtdatei (Pakettabelle, „Funde für die andere Familie“, Nachtlog). Sichtbare Änderungen in A-Dateien baust du nicht selbst, du trägst sie für A ein.

Einmalig beim ersten Durchlauf (überspringen, wenn das Nachtlog es schon nennt):
1. mcp__ccd_host__request_keep_awake mit until "session_idle".
2. Eigener Worktree: Läufst du direkt in ~/shoply-main, EnterWorktree (Name nacht-b). Dann git fetch und git merge --ff-only origin/main. Im Dirigenten-Worktree bearbeitest du nur Doku; Code schreiben die Paket-Sitzungen (Ausnahme: der Morgen-Build zum Schluss).
3. supabase secrets list --project-ref rtwzzerhgieyxsijemsd (nur Namen) und das Ergebnis ins Nachtlog: Steht ANTHROPIC_API_KEY drin, darf G7 nach Regel 5 deployen, sonst nicht.
4. Warten, bis Dirigent A sein Aufräumen ins Nachtlog geschrieben hat (höchstens 20 Minuten, sonst ohne), dann G7 und G8 claimen und je eine Paket-Sitzung nach der „Brief-Vorlage“ der Nachtdatei starten (start_session, user_asked, fresh, eigener Worktree, permission_mode auto, Effort laut Tabelle). G9 als dritte nur nach Regel 3, sonst als nächste.

Bei jedem Durchlauf:
1. Budget (mcp__ccd_session_mgmt__get_usage, „Weekly · all models“), Platz (df -h /System/Volumes/Data) und Last (sysctl -n vm.loadavg) prüfen und Regel 2–4 anwenden. Eine Zeile ins Nachtlog, committen, git push origin HEAD:main (bei Ablehnung fetch, rebase, erneut).
2. mcp__ccd_session_mgmt__list_sessions mit linked true: was läuft, was fertig ist, was wartet. Wartet eine Sitzung auf eine Frage: per SendMessage nach bestem Wissen beantworten, sie soll nie auf mich warten. Wartet sie auf eine Freigabe: nicht selbst freigeben, sondern per SendMessage einen erlaubten anderen Weg vorgeben oder den Schritt weglassen lassen, und im Nachtlog vermerken.
3. Fertige Pakete abnehmen statt glauben: Commits auf origin/main ansehen, einen Review-Agent den Diff gegen CLAUDE.md und die Nachtdatei prüfen lassen, Belege ansehen (Tests, Logs, Screenshots), bei G7 den Rauchtest und die Logs selbst nachprüfen. Mängel: Folge-Sitzung mit genauer Fundliste starten oder in die Paketzeile schreiben.
4. Freie Plätze sofort mit dem nächsten B-Paket füllen, dessen „Wartet auf“ erledigt ist (G11 erst, wenn G1, G3 und G4 erledigt sind; bis dahin G9, G10, G12-B). Hat eine Sitzung seit 90 Minuten keinen Commit und keinen sichtbaren Fortschritt: per SendMessage nachfragen; kommt nichts, stoppen und das Paket neu vergeben.
5. Einträge von Familie A unter „Funde für die andere Familie“, die B-Dateien betreffen, in ein passendes B-Paket einplanen.
6. Danach ScheduleWakeup mit 1200 s, solange Paket-Sitzungen laufen (ihr Ende weckt dich ohnehin), damit die Schleife die ganze Nacht weiterläuft.

Schluss: Sind alle B-Pakete erledigt oder ist das Budget bei 97 %: laufende Sitzungen sauber abschließen lassen, „Ergebnis der Pakete“ und Pakettabelle aktualisieren. Dann den Morgen-Build: Dirigenten-Worktree auf origin/main bringen, die drei Geheimdateien aus ~/shoply-main kopieren, flutter pub get, pod install, flutter build ios --simulator --debug und die App auf dem Simulator „Avo Vorschau“ (CE628BBB-C9DB-4545-9ED1-318B894D5346) mit mcp__Claude_Code_iOS_Simulator__control launch installieren (nur installieren und starten, dort nichts ändern). Danach den Morgenbericht schreiben (wenn Familie A noch läuft, ihren Stand mit aufnehmen), eigenes DerivedData löschen, Simulatoren freigeben und die Schleife beenden (ScheduleWakeup mit stop).

Ausdrücklich erlaubt: Commits und Pushes nach main von jannisd07/shoply, neue Claude-Code-Sitzungen mit start_session starten und per SendMessage steuern, lesender Zugriff auf Supabase (Logs, Funktionen, Advisor, Schema, pg_policies), für G7 das Deployen der Edge Functions ai und extract-shopping-list genau nach Regel 5 der Nachtdatei (Schlüssel vorhanden, Deno-Tests grün, Review ohne Funde, alte Version gesichert, Rauchtest, bei Fehlern sofort zurück), die Liste „Avo-Test“ im angemeldeten Simulator, Websuche und Recherche-Agents, das Workflow-Tool für breite Prüfungen. Verboten: Migrationen in Produktion, Secrets setzen, andere Functions deployen, Daten löschen, nirgends anmelden, keine Passwörter oder Codes, keine Käufe, keine Mitteilungen an andere, kein TestFlight-Upload, force-push, meine echten Listen ändern.
```
