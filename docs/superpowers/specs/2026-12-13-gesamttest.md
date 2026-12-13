# G11 Gesamttest wie die Mutter + Release-Check (13.12.2026)

Paket G11 der Nachtschicht (Familie B, `docs/finish/NACHT-2026-12-13.md`). Stand von `main` ab `a332354`, ohne G3
(Listen-Tab bleibt der bisherige, Entscheidung Dirigent B 03:05).

## Rahmen

- Simulator iPhone 17 Pro iOS 26.0 `81B02A59-…`, Owner-Konto angemeldet, Pro aktiv, dunkles Konto-Thema.
- Sprache: Das Konto hat keine eigene App-Sprache gespeichert, die App folgt dem Gerät. Der Simulator stand auf
  Englisch; für den Test Gerätesprache auf Deutsch (`AppleLanguages de-DE`, `AppleLocale de_DE`), Schrift
  „extra-extra-large“ (Mutter: große Schrift), kurz AX „accessibility-large“. Vorher: `en-US`, `en_US`, `large`;
  am Ende zurückgestellt.
- Nur in der neuen Liste **„Avo-Test“** (Markt Lidl) gearbeitet. Keine andere Liste, kein Profil, kein Modul, keine
  Einstellung geändert. Module im Konto: Avo und Angebote aus (nicht umgeschaltet).
- Tippen per Bildschirmtastatur (das Simulator-Werkzeug kann keinen Text einfügen), also so wie die Mutter.
- Skill `idiotensicher-testen` sinngemäß: Ablauf als Laie, jede Unklarheit ist ein Fund. Die Mehr-Agenten-Wellen des
  Skills sind für Web gebaut (ein Browser); hier gab es einen Simulator, darum ein Durchgang in der Sitzung.

## Geprüfte Abläufe

| Ablauf | Ergebnis |
|---|---|
| App öffnen, Home | grün (deutsch nach Gerätesprache; vorher alles englisch, weil der Simulator englisch war) |
| Liste „Avo-Test“ anlegen (Name, Markt Lidl) | grün |
| Artikel per Text („2 Milch“, „Äpfel“, „Eier“ im Einkaufsmodus), Return und Plus mit Text | grün |
| Vorschlags-Chips (Ingwer, Kiwi, Wasser) | grün; Chips liegen im Leerzustand über „Zettel importieren“ (Fund A1) |
| Kategorie lokal, dann verfeinert (Ingwer: Sonstiges → Obst & Gemüse) | grün |
| Abhaken in der Liste, „Widerrufen“ im Hinweis | grün (ohne Last; 4 s sichtbar, 0,8 s Tippsperre) |
| Einkaufsmodus: abhaken, Widerrufen, „Im Wagen“, Plus → Vollbild-Editor | grün |
| Einkauf abschließen (ohne Betrag), Erfolgs-Moment | grün (Server-Funktion fehlt, Rückfall „using inserts“ greift) |
| Verlauf, Einkauf ansehen, Artikel zurück auf die Liste, Widerrufen | grün |
| Liste teilen: Mitteilungs-Hinweis („Nicht jetzt“), Teilen-Dialog geöffnet ohne Senden, Code anzeigen | grün; Code mit 0/O (behoben, siehe unten) |
| Listen-Info, Listen-Menü | grün; Menü-Glas mit wenig Kontrast (Fund A4) |
| Rezept ansehen, „Zutaten auf die Liste“ → Avo-Test vorgewählt, Kochmodus | grün |
| Profil ansehen, Module, Hilfe | grün (nichts geändert) |
| Listen-Übersicht nach eigenen Änderungen | **rot → behoben** (`b5b0e93`) |
| Listen-Übersicht „vor 1 Std.“ für eine neue Liste | **rot → behoben** (`b5b0e93`) |
| Avo-Tab | nicht im Simulator: Modul im Konto aus (nicht umgeschaltet). Widget-Tests `avo_chat_failures_test` + Layout B grün (19), Meldungen deutsch |
| Sprache (Diktieren) | nicht geprüft: braucht Mikrofon-Freigabe |
| Angebote, PLZ 80331 | nicht geprüft: Modul aus, nur mit Kontoänderung sichtbar |

## Behobene Funde (Familie B)

1. **Listen-Übersicht blieb nach eigenen Änderungen stehen** (P1 für die Mutter: neue Liste zeigte „Leer“, Zähler alt,
   bis man nach unten zog). Ursache: `ListRepository.subscribeToItemChanges` band `shopping_items` und
   `shopping_lists` an einen Realtime-Kanal. `shopping_lists` steht nicht in der Publikation `supabase_realtime`
   (gelesen: nur `notifications`, `shopping_items`); `realtime_client` meldet dann „mismatch between server and
   client bindings“ und schließt den ganzen Kanal. Fix: eine Tabelle je Kanal. Im Simulator nachgeprüft: abhaken,
   zurück, Übersicht zeigt sofort „1/9 · 8 offen“.
2. **„vor 1 Std.“ für eine gerade angelegte Liste** (P2). `shopping_lists.created_at/updated_at` sind `timestamp`
   ohne Zone (UTC aus `now()`), `DateTime.parse` las sie als Ortszeit. Fix: `ShoppingListModel.serverTime` (ohne
   Zone = UTC), Cache schreibt UTC mit „Z“. Nachgeprüft: „gerade eben“.
3. **Teilen-Code mit 0 und O** (P2): „0TV 6S0“ wird leicht als „OTV6SO“ abgetippt. Neue Codes ohne 0/O/1/I
   (`3d43778`), alte bleiben gültig.

## Funde für Familie A

Stehen in der Nachtdatei unter „Funde für die andere Familie“ (13.12. 04:xx, „gefunden von g11“). Belege in
`docs/finish/g11/`.

## Hinweise ohne Fix

- `shopping_items` hat dasselbe Zonen-Muster (`timestamp`), wird aber nur verglichen, nicht als „vor …“ gezeigt.
- `shopping_lists` in die Realtime-Publikation aufzunehmen (Umbenennen/Löschen durch Partner live) ist eine
  Owner-Entscheidung (OPEN-ISSUES).
