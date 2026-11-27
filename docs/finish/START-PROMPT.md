# Start-Prompt für jede Sitzung der Fertig-Phase

In Claude Code eine neue Sitzung im Ordner `~/shoply-main` öffnen (mit eigenem Worktree), Modell Opus 5.5, Effort
„xhigh“, diesen Text einfügen, Enter. Sitzungen starten ihre Nachfolger selbst (Regel 13 in `PLAN.md`).

```
Avo-App fertig machen (Fertig-Phase). Lies docs/finish/PLAN.md vollständig und folge den „Regeln für jede Sitzung“ genau: Worktree auf origin/main bringen, Geheimdateien kopieren, ein freies Paket per Claim-Commit nehmen, mit mehreren Subagents umsetzen, im Simulator prüfen, Review-Agent, alle Prüfungen, nach main pushen, PLAN.md aktualisieren. Regel 13 (nächste Sitzung starten oder aufhören) gleich nach deinem Claim und am Ende anwenden. Ausdrücklich erlaubt: Commits und Pushes nach main von jannisd07/shoply, neue Sitzungen mit genau diesem Prompt starten, im angemeldeten Simulator eine Liste „Avo-Test“ anlegen und damit testen. Nicht erlaubt: Server-Änderungen (Migrationen, Deploys, Secrets), dich irgendwo anmelden, Käufe, meine echten Listen ändern. Frag mich nur, wenn es wirklich nicht ohne mich geht (z. B. Anmeldung im Simulator), und arbeite bis zur Antwort an Code und Tests weiter.
```
