# Was nur Dominik tun kann (Fertig-Phase)

Sitzungen ergänzen diese Liste; erledigte Punkte löschen. Details zu Server-Punkten: `docs/OPEN-ISSUES.md`.
Stand 27.11.2026.

## Jetzt

- [ ] Im Simulator **iPhone 17 (iOS 26.5)** in der App anmelden, damit zwei Sitzungen parallel testen können.
- [ ] Platz schaffen: Xcode-Zwischendateien (22 GB, werden beim nächsten Build neu erzeugt) löschen, wenn gerade keine
      Sitzung baut: `rm -rf ~/Library/Developer/Xcode/DerivedData/*`

## Vor TestFlight

- [ ] Avo antwortet nur mit dem Supabase-Secret `ANTHROPIC_API_KEY` (fehlte am 09.11.2026): prüfen mit
      `supabase secrets list --project-ref rtwzzerhgieyxsijemsd`, sonst setzen und `ai` sowie
      `extract-shopping-list` neu deployen (OPEN-ISSUES §1).
- [ ] Push: APNs-Schlüssel (.p8) in Firebase `shoply-92f28` neu hochladen (OPEN-ISSUES §1).
- [ ] Hochladen: entweder Xcode (Archive → Distribute, CLAUDE.md „TestFlight Upload“) oder die GitHub-Secrets für
      `.github/workflows/ios-testflight.yml` anlegen (OPEN-ISSUES §3).
- [ ] Rest kommt aus Paket F7.
