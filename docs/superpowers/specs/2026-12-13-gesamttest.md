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
- Der Mac schlief von 04:27 bis 10:37 (Akku leer). Danach nur noch W4 und Abschluss, kein neuer Prüfblock.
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
| Home, „Dein Dezember“ → Verlauf mit Monatsbalken | grün |
| Artikel-Editor „Hinzugefügt von Du · heute, 3:01“ (Artikel von 4:01) | **rot → behoben** (`6773709`), nachgeprüft „4:01“ |
| Listen-Kanal nach `01ea52c` (W3): Liste öffnen, Log | grün: „Realtime joined“ (subscribed, kein Binding-Mismatch); Probe mit zwei Geräten nicht gemacht (27.0 belegt, Mac schlief), Owner-Test |
| Listen-Übersicht nach eigenen Änderungen | **rot → behoben** (`b5b0e93`) |
| Listen-Übersicht „vor 1 Std.“ für eine neue Liste | **rot → behoben** (`b5b0e93`) |
| Avo-Tab | nicht im Simulator: Modul im Konto aus (nicht umgeschaltet). Widget-Tests `avo_chat_failures_test` + Layout B grün (19), Meldungen deutsch |
| Sprache (Diktieren) | nicht geprüft: braucht Mikrofon-Freigabe |
| „Artikel hinzufügen“ nach der G4-Nacharbeit | nicht geprüft: Nacharbeit bis 04:27 nicht auf `main`, danach schlief der Mac; nur der Stand vor der Nacharbeit (Text, Chips, Plus) ist oben grün |
| Release-Build `--no-codesign` | siehe Release-Check |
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
4. **Artikel-Editor „Hinzugefügt von Du · heute, 3:01“** für einen Artikel von 4:01 (P2, dieselbe Ursache wie 2:
   `shopping_items.created_at` ist `timestamp` ohne Zone). Fix: `parseServerTime` (`lib/data/models/server_time.dart`)
   für Listen und Artikel, Cache und `restoreItem` schreiben UTC mit „Z“ (`6773709`). `checked_at` und `updated_at`
   der Artikel bleiben unverändert: die App schreibt sie selbst (teils Ortszeit ohne Zone), sie werden nur verglichen.
5. **W4 (Review Dirigent B): Übersicht lud bei jeder Löschung aller Nutzer neu.** Mit Fix 1 hörte die Übersicht
   `shopping_items` mit `all` ohne Filter; DELETE-Ereignisse filtert RLS nicht. Jetzt nur INSERT/UPDATE
   (`ListRepository.overviewRealtimeEvents`), der Listener ignoriert DELETE zusätzlich (`4fc06ca`); Tests „fremde Löschung → kein
   Laden“ und „neuer/geänderter Artikel → Laden“. **Offen:** eigene und Partner-Löschungen zeigt die Übersicht erst
   beim nächsten Laden (Ziehen, Wiederverbinden, Listen-Aktion), wie vor G11. Lösung später: ein lokales Signal aus
   `ItemRepository.deleteItem/removeItems/undoAddItems` an `ListsNotifier`.

## Release-Check

- Version `1.3.0+33` (`e37c114`).
- `flutter build ios --release --no-codesign`: grün (10:52, Code-Stand `4fc06ca`, 49 MB, Xcode 235 s)
- Sicherheits-Review der A-Änderungen dieser Nacht (Agent, nur lesen, fertig vor 04:20): release-tauglich, 0 kritisch, 0 wichtig;
  4 kleine Funde (Overlay ohne Route über der Kapsel, Hinweis-Kapsel-Überlappung, Doppeltipp auf Chip, kein
  `maxLength` im Hinzufügen-Feld), als Funde für A eingetragen und von Dirigent A eingeplant (G1, G4).

## Funde für Familie A

Stehen in der Nachtdatei unter „Funde für die andere Familie“ (13.12. 04:20, „gefunden von g11“). Belege in
`docs/finish/g11/`.

## Hinweise ohne Fix

- `shopping_lists` in die Realtime-Publikation aufzunehmen (Umbenennen/Löschen durch Partner live) ist eine
  Owner-Entscheidung (OPEN-ISSUES).

## Abnahme durch Dirigent B (13.12. 11:03)

Review-Agent über `b5b0e93`, `6773709`, `3d43778`, `4fc06ca`: **mit Fixes, 0 kritisch; alle vier bleiben im
Morgen-Build.** Offen, nach Gewicht:

- **Wichtig – Übersicht nach eigenem Löschen und „Einkauf abschließen“:** `complete_shopping_trip` löscht die
  abgehakten Artikel per DELETE (`20261109000000_b_trip_checkout.sql` ca. 220), ebenso `deleteItem`, `removeItems`,
  `undoAddItems` (`item_repository.dart` ca. 671/721/452). Seit `4fc06ca` kommt dafür kein Ereignis an die Übersicht,
  `shopping_lists` steht nicht in der Publikation, und kein Aufrufer lädt neu. Folge: Listen-Karte und „Weiter
  einkaufen“ zeigen die alte Artikelzahl bis zum Herunterziehen oder dem nächsten Laden. Kein Rückschritt gegenüber dem
  Build davor (dort war die Übersicht ganz stehen geblieben). Fix: lokales Signal aus diesen drei Methoden und nach
  erfolgreichem Checkout an `ListsNotifier._onRemoteChange` (entprellt), mit Test. Nicht mehr gebaut: Platte 12 GB,
  Last über 700 (Regel: kein neues Paket unter 15 GB / über Last 60).
- Klein: `TZ: Europe/Berlin` im `flutter test`-Schritt von `.github/workflows/check.yml` setzen; die Server-Zeit-Tests
  sind in UTC (CI) sonst auch mit dem alten `DateTime.parse` grün.
- Klein: `.subscribe()` der Übersicht ohne Status-Callback; ein `channelError` fällt niemandem auf, nach einem Rejoin
  wird nicht neu geladen (Vorbild `ItemRepository.reloadOnJoin`). Der Listen-Kanal `db_changes_lists` scheitert
  harmlos bei jedem Aufbau (Tabelle nicht in der Publikation).
- Klein: Realtime-Tests prüfen nur Config und Listener, nicht die Verdrahtung in `subscribeToItemChanges`/`unsubscribe`.
- Klein, vorbestehend: `list_members.joined_at` (`timestamp`) wird 1 Std. zu früh angezeigt; `checked_at`/`updated_at`
  schreibt die App als Ortszeit ohne Zone; optimistische Platzhalter zeigen bis zum nächsten Laden 1 Std. später.
