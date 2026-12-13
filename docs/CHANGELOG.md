# Changelog

Größere Änderungen am Repo, neueste oben. Kleine Fixes stehen nur in der Git-Historie.

## 2026-12-13: G11 Gesamttest wie die Mutter, Version 1.3.0 (33)

- Listen-Übersicht zeigt neue und geänderte Artikel sofort (der Realtime-Kanal scheiterte, weil `shopping_lists` nicht
  in der Publikation steht; jetzt eine Tabelle je Kanal, Artikel nur INSERT/UPDATE).
- Zeiten von Listen und Artikeln stimmen („gerade eben“ statt „vor 1 Std.“, „heute, 4:01“ statt „3:01“): Server-Zeiten
  ohne Zone gelten als UTC.
- Neue Teilen-Codes ohne die leicht verwechselbaren Zeichen 0/O und 1/I.

## 2026-12-13: G12-B Rest der Familie B

- Avo-Karten: Eine offline wartende Mengen-Erhöhung zeigt „Menge 3, vorher 1“ statt „1 hinzugefügt“; ein Verschieben,
  bei dem einzelne Artikel abgelehnt werden oder aus der Warteschlange fallen, zeigt „x nicht verschoben“ und behält
  den Rest statt „Nicht gespeichert“ für alles.
- „Neu anmelden“ nach einer abgelehnten Sitzung erneuert erst die Sitzung und stellt die Frage noch einmal; nur wenn
  der Server das Refresh-Token ablehnt, öffnet sich die Anmeldung (vorher sprang der Knopf bei lokaler Sitzung nach Home).
- Push (G8-Folge-Fix, nicht deployt): Abmelden gibt nur das Token dieses Geräts ab; die Function hält bei einem
  fehlerhaften oder gekürzten Prüf-Block nur dessen Tokens zurück statt 500 für alle, zählt exakt, Token höchstens 512
  Zeichen.
- Avo hakt offline ab: `check_items` geht über die Warteschlange der Liste, die Karte zeigt „wird gesendet“ und bietet
  „Widerrufen“ erst nach dem Senden; der Haken auf einer Avo-Karte geht denselben Weg. Lehnt der Server einzelne
  Haken ab, zeigt die Karte „x Artikel nicht abgehakt“ und behält den Rest.
- Gemeinsame Listen: Löscht der Partner einen Artikel, verschwindet er jetzt sofort (Supabase kann Lösch-Ereignisse
  nicht nach Liste filtern; die App hört sie ungefiltert und nimmt nur IDs der offenen Liste). Nachladen nach Fehlern
  wartet auf laufende Direkt-Writes.
- Tests: `pending` in den Avo-Werkzeug-Ergebnissen, Übersetzungstest mit Ausnahmen je Datei und Interpolation,
  Deep-Link-Test folgt Umleitungen. Avo-Werkzeug-Abgleich in `docs/redesign/b-avo-tool-abdeckung.md` §11. Spec:
  `docs/superpowers/specs/2026-12-13-rest-b.md`.

## 2026-12-13: G10 Leistung und Stabilität

- Einkaufsmodus: Beim Abhaken werden nur noch die geänderten Zeilen neu gebaut (30 Haken bei 60 Artikeln:
  `ItemRow`-Builds 1261 → 105, Widget-Builds 53 478 → 21 213); Gänge werden nur neu berechnet, wenn sich etwas
  geändert hat. Artikelbilder rechnen ihre Kandidaten einmal und gecacht (Liste scrollen: halb so viele Aufrufe).
- Ein eigener Haken lädt die Liste nicht mehr komplett neu (Realtime-Echo eigener Schreibvorgänge wird erkannt);
  die Listen-Übersicht setzt bei gleichem Stand keinen neuen Zustand und fragt die Widget-Vorschläge höchstens alle
  10 min ab. Die Liste baut sich pro Haken nicht mehr wegen der geänderten Zähler neu.
- Offline: Listen und Artikel geben nach 10 s auf und zeigen den Cache, nach dem Wiederverbinden laden sie neu.
  Allergien und Ernährung warnen auch offline (Profil im Cache, aus der Kopie wird nichts zurückgeschrieben).
  Verlauf zeigt bei Netzfehler „Erneut versuchen“ statt „Dieser Einkauf wurde gelöscht“.
- Fixrunde nach der Abnahme: Änderungen anderer Mitglieder gehen nicht mehr verloren, wenn man gleichzeitig selbst
  abhakt (Laden, das ein eigener Write verwirft, lädt neu; jeder Realtime-Join lädt; gescheitertes Laden wird mit
  Pausen wiederholt); späte Antworten nach der 10-s-Frist gelten. Der Profil-Cache enthält nur noch die nötigen
  Felder (keine E-Mail, kein Push-Token).
- Release zeigt bei einem Fehler im Aufbau eine leere Fläche statt der grauen Box. 19 lazy angelegte
  AnimationController/Ticker entstehen jetzt in `initState` (ein Test wacht darüber).
- Benchmarks: `AVO_BENCH=1 flutter test test/perf/g10_bench_test.dart`. Spec:
  `docs/superpowers/specs/2026-12-13-leistung.md`.

## 2026-12-13: G4 Artikel hinzufügen neu, Plus-Fehler

- Plus im Eingabefeld: Bei fokussiertem, leerem Feld tat es nichts (auf iOS 26 und 27 nachgestellt). Jetzt hat es drei
  klare Zustände: ohne Fokus holt es Fokus und Tastatur, mit Fokus und leerem Feld ist es gedimmt (40 %) und gibt nur
  eine leichte Haptik, mit Text fügt es hinzu. Spec: `docs/superpowers/specs/2026-12-13-artikel-hinzufuegen.md`.
- Vorschläge liegen jetzt als **eine Reihe Glas-Chips** direkt über dem Eingabefeld (`SuggestionChipRow`), nicht mehr
  in einer deckenden weißen Karte; die Liste bleibt beim Tippen sichtbar. Vor dem ersten Buchstaben: Rhythmus-Artikel,
  meist gekaufte, sonst feste Vorschläge (ohne offene und ausgeblendete); langer Druck „Nicht mehr vorschlagen“.
  Beim Tippen: Chip 1 ist genau der getippte Text, dahinter höchstens zwei lokale Ergänzungen mit Menge
  („2 Mil“ → „2 Milchreis“), ohne Netz und ohne KI (`add_suggestions.dart`).
- Angebote: keine eigene Angebotskarte mehr. Passt ein Angebot des Listen-Markts zum getippten Text, trägt der
  getippte Chip ein Preisschild; Tipp fügt mit Angebot hinzu, langer Druck öffnet es. Fehlt die PLZ, einmal pro
  Sitzung ein Chip „PLZ für Angebote“. `OfferSuggestionsBar` und `add_suggestion_panel.dart` sind gelöscht.
- „Vielleicht auch“ in der Liste entfällt (die Quelle steckt in den Start-Chips; Ausblenden 30 Tage bleibt).
- Nach dem Hinzufügen scrollt die Liste zur neuen (oder erhöhten) Zeile über dem Eingabefeld und hebt sie kurz hervor;
  VoiceOver sagt „Gurke hinzugefügt“. Fokus und Tastatur bleiben.
- `ItemsNotifier.addItem` liefert die gespeicherte Zeile (`Future<ShoppingItemModel?>`); `offer_actions` rät nicht mehr.
- Nacharbeit nach der Abnahme: Return mit Hardware-Tastatur verliert keine Buchstaben mehr und bringt nach dem Leeren
  keinen alten Text zurück (Absenden in `onEditingComplete`, Formatter gegen späte Tastatur-Updates; gilt auch für den
  Avo-Composer). Chips halten nach einem Tipp still (Haken, 0,7 s), ein Doppeltipp legt nichts doppelt an. Feld
  höchstens 200 Zeichen. Leerzustand einer leeren Liste rückt bei offener Tastatur über die Chips. Ein Artikel, der
  vor dem ersten Laden hinzugefügt wird, wird nicht doppelt angelegt. Verwaiste Übersetzungen entfernt.

## 2026-12-13: G7 KI fertig (ohne Schlüssel, nicht deployt)

- Jeder KI-Einstieg (Avo-Chat, Kategorie, Kalorien-Schätzung, Essensfoto, Zettel lesen, Avo-Foto) zeigt bei
  `provider_error` (heute: Schlüssel fehlt), Limit, abgeschaltet, offline und Zeitüberschreitung eine eigene Meldung
  auf Deutsch und Englisch, mit „Erneut versuchen“ wo es hilft. Nichts hängt, Eingabe und Foto bleiben stehen.
- Avo: eine gescheiterte Runde fällt ganz aus dem Verlauf, jedes Werkzeug hat 60 s, „Stopp“ wirkt immer; Karten
  folgen der Offline-Warteschlange („Wird gesendet“, dann erledigt oder „Nicht gespeichert“). Bestätigungskarte nutzt
  `AppButton`. „Postleitzahl“ statt „Region“.
- Kategorie-KI pausiert nach Fehlern (30 s bis 5 min) statt für jeden Artikel neu zu fragen.
- Kalorien: Fristen 15 s (Text) und 45 s (Foto), Getipptes wird nie von einer späten Schätzung überschrieben, S10
  zeigt „Kalorien pro Portion“ immer. Zettel lesen: Limit und „viel los“ getrennt, letztes Bild 15 min erneut lesbar
  (nur im Speicher, nur fürs eigene Konto).
- Server (`ai`, nicht deployt): Avo-Werkzeuge an die App angepasst (Wochenplan „kommt bald“, keine Wochen- und
  Challenge-Screens, kein Löschziel „Mitglied“), Modell-Aufrufe gegen die API-Regeln geprüft, 212 Deno-Tests.
  Befehle für den Owner oben in `docs/finish/OWNER.md`.

## 2026-12-13: Funktions-Reste (Nacht-Paket G9)

- CI-Test der Offline-Warteschlange wieder grün (Test-Uhr statt echter Uhr).
- „Liste beitreten“ per Link: wer schon Mitglied ist, sieht kein „beigetreten“ mehr, auch wenn die eigenen Listen noch
  laden (`ListRepository.joinListWithCodeResult` meldet, ob der Aufruf jemanden hinzugefügt hat).
- `shoply://`-Links werden nur noch an einer Stelle übersetzt (`mapCustomSchemeLink`); `DeepLinkService` und Router
  landen gleich (`shoply://lists` öffnet den Listen-Tab statt Home, Rezeptsuche mit „&“ bleibt ganz; über Siri noch
  offen, OPEN-ISSUES §5).
- Konto löschen bestätigt mit einer wirklich verknüpften Identität (Apple, Google, sonst E-Mail-Code) statt immer mit
  der, mit der das Konto angelegt wurde.
- „Offene Beträge“: „Bezahlt“ und „Widerrufen“ kurz hintereinander schicken der anderen Person keine zweite Push mehr.
- Kein festes Englisch mehr als Listentitel; Pushes der Kostenteilung, „Mitglied beigetreten“ und „Neue Bewertung“
  (die letzten beiden aus G8) in der App-Sprache der Absenderin; alte `AppLocalizations`-Getter entfernt;
  Übersetzungstest prüft beide Sprachen, Platzhalter und feste Wörter in Screens.
- Fixrunde nach der Abnahme: Das Mikrofon der Avo-Karte auf Home (und `shoply://avo/voice`) öffnet den Avo-Chat statt
  der Fehlerseite (Sprachmodus fehlt noch). Artikel-Pushes an Listenmitglieder („hat … abgehakt“) und der
  Listenname des Home-Widgets in der App-Sprache. Übersetzungstest auch für `lib/data` und `?? 'Wort'`-Ersatztexte.

## 2026-12-13: Echte iOS-26-Tab-Bar (Nacht-Paket G1)

- Ab iOS 26 zeigt die Shell die System-Tab-Bar statt der in Flutter gezeichneten `AppTabBar`: ein `UITabBar` als
  Platform View `shoply/tab_bar` (`ios/Runner/NativeTabBar.swift`, Dart `NativeTabBar`). Glas, Auswahl-Linse (auch beim
  Ziehen über die Tabs), SF Symbols, Large Content Viewer, VoiceOver und Bedienungshilfen kommen von UIKit. Android und
  iOS < 26 behalten `AppTabBar`; `StatefulShellRoute` und Routen bleiben.
- `ShellInsets` nimmt UIKits Messung (`TabBarGeometry`) statt der D2-Konstanten: Kapsel 21 pt über dem Rand, 62 pt hoch,
  21 pt seitlich (iPhone 17 Pro, iOS 26.0). Neu: `ShellInsets.tabBarHeight`, `tabBarTop`, `tabBarSide`.
- Erneuter Tipp auf den aktiven Tab: zurück zur Wurzel, an der Wurzel nach oben scrollen. Bei offener Tastatur ist die
  Leiste weg, Vollbild-Routen decken sie ab wie bisher.
- Bewusst nicht: Minimieren beim Scrollen, runder Avo-Knopf (beides nur mit `UITabBarController`), eigene Haptik.
  Gründe in `docs/superpowers/specs/2026-12-13-native-tab-bar.md`.
- Nacharbeit nach der Abnahme: unplausible Kapsel → ganze Bar als Trefferfläche; View oder Kanal tot → `AppTabBar`;
  gescheiterte Updates und verworfene Tipps werden neu abgeglichen. Auf iOS 27.0 ging der erste kurze Tipp
  nach dem Start verloren, weil Flutters Touch-Verzögerung die Bar bis zur Antwort aus Dart festhielt. Die Verzögerung
  ist jetzt für die Bar aus (27.0: 18 von 18, 26.0: 8 von 8). Liegt Flutter-Inhalt über der Kapsel (Route, Dialog,
  Erfolgs-Moment, Toast), entscheidet wieder Flutter über jede Berührung: Ein Tipp auf den Erfolgs-Moment wechselt
  keinen Tab mehr, und direkt nach dem Schließen einer Vollbild-Route ist die Bar nie taub (Funde aus G11). Der
  Kochmodus schließt jetzt mit dem Tipp auf ✕ und speichert dahinter; vorher blieb er bis zum Speichern offen, und ein
  schneller Tipp auf „Profil“ blätterte in ihm weiter.

## 2026-12-13: G8 Server-Rechte für Listen und Profile (nicht angewendet)

- Zwei Migrationen für die Sicherheitslücken aus dem F7-Scan: Stufe 1 (`20261213000000_g8_server_rights.sql`, bricht
  nichts) bringt `join_list_with_code` (Beitritt nur per Code, setzt Rolle und Beitrittszeit selbst, höchstens 20
  Fehlversuche pro Stunde), `get_public_profiles` (nur Name und Bild anderer, E-Mail als Name nur für Listenpartner) und
  Wächter für `owner_id`, `role` und `joined_at`. Stufe 2 (`20261213000100_g8_close_open_reads.sql`, erst wenn alle
  Geräte den neuen Build haben) schließt das Lesen fremder Listen und Profile und das Selbst-Eintragen. Getestet mit
  PGlite gegen einen Nachbau der Produktions-Regeln, auch zusammen mit `delete_account` (F9).
- `send-push-notification` schickt per User-ID, prüft „selbst oder gemeinsame Liste“, liest Tokens nur noch auf dem
  Server und löscht tote Tokens selbst; der alte `{token}`-Aufruf alter Builds geht weiter. Die Bewertungs-Push an die
  Autorin eines gerade bewerteten Rezepts baut der Server selbst (Rezeptname, Note, Sprache der Empfängerin) und schickt
  sie je Rezept und Person nur einmal (Merker `recipe_rating_pushes`).
- Nach der Abnahme (Fix-Runde): Wächter lässt App-Rollen nur sich selbst eintragen, als Mitglied nur in geteilte
  Listen; Migrationen in einer Transaktion, Stufe 2 prüft am Ende auf übrig gebliebene offene Regeln; Rückweg für
  Stufe 2 in `supabase/rollback/`. Die App fällt nur noch bei „RPC fehlt“ auf den alten Weg zurück (nicht bei jedem
  `42883`), schickt Pushes in Blöcken zu 100, Beitritts- und Bewertungs-Push, Rezept-Teilen-Text und „Unbekannt“ sind
  zweisprachig, neue Rezepte speichern nie eine E-Mail als Autorname.
- Die App tritt per RPC bei, holt Mitgliedernamen, Rezept-Autoren und „hinzugefügt von“ über `PublicProfileService` und
  schickt Pushes per User-ID; fehlen RPC oder neue Function, nimmt sie bis zum Neustart den alten Weg.
  `web/list.html` liest keine Listen mehr mit dem anon key (lief nie). Schritte für den Owner: `OWNER.md` §1.
- G8-Folge (Sicherheits-Review): Die Push-Function beliefert kein Token, das in mehr als einer `users`-Zeile steht
  oder kein reines FCM-Token ist (sonst Push mit eigenem Text auf ein fremdes Gerät), und jedes Abmelden leert vorher
  das eigene Token; Grenzfälle in der G8-Spec, Restrisiko bis (d) in `OWNER.md` §1.

## 2026-11-27: F3 Angebote, Einkauf abschließen, Verlauf

- Einkauf abschließen geht nicht mehr verloren: Ein Abschluss ohne Netz wartet dauerhaft auf dem Gerät, wird mit
  Wartezeit neu gesendet und nach einem Neustart als „Nicht gespeichert“ wieder angezeigt. Erneutes Senden legt keinen
  zweiten Einkauf an. Die App läuft mit und ohne die Server-Migrationen `b_trip_checkout*`.
- „Markt ändern“ funktioniert auch ohne die Migration (dann nur auf diesem Gerät).
- Angebote: Listen ohne Markt zeigen „Markt für {Liste} wählen, um Angebote zu sehen“ statt „nichts im Angebot“.
- Verlauf-Bildschirme nutzen die Bausteine aus B8c: `AmountField` (Betrag, groß im Betrags- und Aufteilen-Bildschirm),
  `MenuValueRow` für „Bezahlt von“, `RowActions` statt Wischen und Langdruck einzeln; im Einkauf-Detail ist „Bezahlt
  von“ eine Zeile mit Unterzeile. „Andere Liste wählen“ öffnet bei großer Schrift wieder.
- Monatskarte und Home auf `AvoBarChart` und `numberXL`; „Wieder auf die Liste“ über `addItemsSkippingOpen`.
- Angebote: „Auf die Liste“ zeigt den Hinweis sofort und mit ehrlichem „Widerrufen“, auch wenn der Artikel schon auf der
  Liste stand (dann stellt es die alte Menge wieder her). Angebotszeilen wischen und öffnen ihr Menü per langem Druck wie
  der Rest der App (`RowActions`); die Wochenseite lädt ihre Zeilen lazy (`SliverList.builder`), die Suche flackert nicht
  mehr.
- Angebote: Postleitzahl- und Markt-Seiten haben Zurück-Pfeil und Wischen vom Rand; „Postleitzahl“ statt „Region“, „Meine
  Märkte“ statt „Lieblingsmärkte“. Der Wortlaut steht in `offers.dart`, `angebote.md` ist darauf angeglichen.
- Verlauf: Monatsliste lazy, Zeilen mit Druck-Hervorhebung (`PressHighlight`), bezahlte und gelöschte Zeilen schrumpfen
  weg statt zu verschwinden; im Einkauf abschließen steht ein klares „Nicht gespeichert“ mit „Erneut versuchen“.

## 2026-11-28: Listen teilen und beitreten (Fertig-Phase F2)

- Teilen-Links `https://joinavo.app/join/<CODE>` öffnen „Liste beitreten“ statt Home (auch kleingeschriebene Codes,
  `shoply://join/<CODE>`, alte `/invite/<id>?code=`-Links); wer schon Mitglied ist, landet direkt in der Liste.
- `ListRepository.removeMember` (nur die Besitzerin, nie der Besitzer-Eintrag), Codes werden vor dem Beitreten
  normalisiert, die Push „ist beigetreten“ öffnet die Liste.
- Listen-Info: „Zuletzt geändert“ nur mit Einträgen, Entfernen mit Rückmeldung und Schutz gegen Doppeltipp,
  Löschen/Verlassen erst, wenn der Besitzer bekannt ist.
- Listen-Karte ohne Foto: helle Tönung der Listenfarbe mit Farbquadrat und Symbol statt rotem Block.
- `web/`: AASA und nginx kennen `/join/*`, `list.html` zeigt den Code mit Anleitung. Migration für
  `shopping_lists.order_index` liegt bereit (OWNER.md §2, nicht angewendet).

## 2026-11-28: F9 Konto löschen: Edge Function und SQL-Funktion (nicht deployt)

- Neue Edge Function `delete-account` (JWT, Frische der Anmeldung, Apple-Identity-Token) und SQL-Funktion
  `public.delete_account` löschen Konto, Daten und Auth-Nutzer in einer Transaktion; Storage-Dateien danach über die
  API, Apple-Token-Widerruf optional. Geteilte Listen gehen an das zuerst beigetretene Mitglied, eigene Rezepte werden
  gelöscht, Artikel in fremden Listen bleiben ohne Namen.
- App: Apple-Identity-Token wird mitgeschickt, ein abgelehnter Nachweis (403) führt zu erneuter Bestätigung.
- Migration und Deploy stehen aus: `docs/finish/OWNER.md` §8.

## 2026-11-27: Apple-Gefühl Teil 2: Avo-Tab, Rezepte, Paywall (Fertig-Phase F5)

- Avo-Tab: Inhalt scrollt sichtbar unter Composer, Tab-Bar und Toolbar (Scroll-Kante folgt dem Gerät), angeheftetes
  Statusband und Kontext-Kapsel sind Glas; Gespräch bleibt beim Öffnen der Tastatur unten verankert; Kontextmenü an
  der Fingerposition (lange Antworten), „Teilen“; Zeilen mit Tipp-Hervorhebung (`AvoPressRow`); Streamen baut nur
  den letzten Block neu; neun neue `AvoIcons`, keine CupertinoIcons mehr im Avo-Tab.
- Rezepte: Inline-Titel in der Toolbar auf allen Seiten, Suchfeld bleibt bei aktiver Suche oben stehen,
  Kontextmenüs mit Vorschau (Karten, Bibliothek, Zutaten, Schritte), iOS-Wischen über `SwipeActions`, Ersteller-Seite
  liegt jetzt im Rezepte-Tab (`/recipes/author/:id`, `/author/:id` leitet weiter), Suche zwischengespeichert,
  Offline-Leerzustände. Kochmodus: Seiten laufen unter die Glasleisten, Portionen inline. Editor: Zeiten als
  Inline-Räder statt Minuten-Stepper, Zurück-Wischen folgt dem Finger, Kopf schwebt über dem Inhalt.
- Paywall: Ladezustand statt sofortigem Fehler, Offline-Zustand reagiert auf das Netz, Schließen funktioniert auch
  nach `shoply://pro`, Testphase nur noch, wenn StoreKit ein Gratis-Angebot meldet, schwebende Glas-Kaufleiste,
  Wiederherstellen meldet echte Fehler.
- Neu in `AvoMotion`: `AvoSpringCurve`, `standardCurve`, `standardSettle` (Feder für `AnimatedSize` u. Ä.).

## 2026-11-27: Liste und Einkaufsmodus fertig für TestFlight (Fertig-Phase, F1)

- Rückgängig im Hinweis hakt nichts mehr ab: Ein Tipp, der erst nach Ablauf des Hinweises ankam, traf die Zeile
  darunter. Danach bleibt 0,8 s nur die Stelle von „Widerrufen“ aktiv und führt die Aktion noch aus. Schwebende
  Glas-Flächen (`GlassSurface`) nehmen Tipps auf ihrer ganzen Form an, statt sie durch das native Glas an Zeilen
  dahinter durchzulassen. Neu: `AvoToastClearance` hält den Hinweis über Eingabeleiste, Vorschlägen und
  „Einkauf abschließen“ (Liste, Einkaufsmodus, Avo-Tab).
- „Einkauf abschließen“ ist vor dem ersten Haken deckendes Glas mit gedämpfter Schrift statt halb durchsichtig
  (schwebender `AppButton` deaktiviert); `AppButton.heightOf` statt kopierter Maße.
- Keine leeren grauen Kästchen neben Artikeln: ohne mögliches Bild rückt die Zeile bündig, in Abschnitten mit Bildern
  und im Artikel-Vollbild steht ein ruhiges Beutel-Symbol; Trennlinien beginnen an der Textkante.
- Return im Eingabefeld schickt ab, die Tastatur bleibt offen.
- Offline: Hinzufügen, Abhaken, Ändern und Löschen laufen über `ItemWriteQueue` (erst gespeichert, dann gesendet, je
  Konto und Zeile in Tipp-Reihenfolge, Client-UUID, Mengen-Erhöhung relativ). Rückgängig beim Löschen bringt dieselbe
  Zeile zurück, auch im Artikel-Vollbild. „Einkauf abschließen“ wartet höchstens 2 s auf wartende Änderungen.
- Kategorie: Ein Tiefkühl-Hinweis im Namen (Tiefkühl…, TK, tiefgekühlt, gefroren) gewinnt vor dem Lebensmittelwort;
  Gefrierbeutel und andere Behälter bleiben Haushalt.
- Haptik: nativer Kanal `shoply/haptics` (Erfolg, Warnung, Fehler) statt Rückfall auf einfache Vibration.

## 2026-11-27: Kalorien für TestFlight (Fertig-Phase, F6)

- Gewicht (`/calories/weight`) und „Was kann ich essen?“ (`/calories/ideas`) in D2 neu gebaut; die alten Screens Woche
  und Challenges (Material-Look) sind gelöscht, ihre Pfade leiten aufs Tagebuch.
- Kalorien-Kindrouten stehen hinter `ModuleGate`; Rückgängig beim Gewicht nimmt auch die Health-Löschung zurück.
- Der Design-Check (`tool/design_check.sh`) ist auf allen Dateien grün.

## 2026-11-27: Release-Vorbereitung TestFlight 1.2.0 (32) (Fertig-Phase, F7)

- Version 1.2.0+32. Berechtigungstexte gegen den Code geprüft und auf Deutsch, englisch über `InfoPlist.strings`;
  ungenutzte Schlüssel (Tracking, Intents, Dynamic Links, Fotos speichern) entfernt, iPhone nur Hochformat,
  Systemdialoge auf Deutsch (`CFBundleLocalizations`). HealthKit fragt nur noch Gewicht, Workouts und aktive Energie an.
- Vollständige Privacy Manifests für App und Widget, Manifeste für `share_plus`, `connectivity_plus`,
  `package_info_plus`, `file_picker` per Podfile-Hook; die wirkungslose Build-Phase „Add Privacy Manifests“ ist weg.
- `shoplyai.app` ist geparkt: AGB, Hilfe, Support-Adresse, Rezept- und Teilen-Links zeigen auf `joinavo.app`,
  `applinks:joinavo.app` in den Entitlements, alte Links gehen weiter.
- Sicherheits-Scan: in Release keine Logs mehr (`debugPrint` stumm), Aktionslinks gekürzt und geprüft, Rezept-Quellen nur
  `https`. Server-Lücken (Listen- und Profil-Rechte, `delete-account` fehlt) stehen in `docs/finish/OWNER.md` und als
  Pakete F9 und F10.
- `docs/finish/OWNER.md`: abhakbare Liste für Supabase, Firebase, Xcode, App Store Connect und TestFlight.

## 2026-11-09: Avo-Fehlersuche, Funde aus S6, Pro nach Variante B (Teil B, BS6)

- Ursache „Avo ist nicht erreichbar“: das Supabase-Secret `ANTHROPIC_API_KEY` fehlt (OPEN-ISSUES 1.); `ai` meldet das
  jetzt ausdrücklich, die App loggt Fehlercode und Status ohne Nutzerdaten. Veraltete Stub-Tests der Edge Function
  ersetzt (204 Deno-Tests grün).
- Avo-Tab zeigt nur noch einen Titel; Fundstellen aus A's Gegenprüfung S6 (Einstellungen, Symbole, Farben, Riverpod
  nach `await`, design_check) behoben.
- KI-Limit erreicht: Free sieht die Pro-Zeile bzw. Paywall statt eines Fehlers; Kalorien sind nicht mehr Pro; Avo
  kennt Pro nur aus `ProFeatures.all` („Avo Pro“, keine Preise).
- Neu: `scheduleProTrialReminder`/`cancelProTrialReminder` (Tag 12 der Testphase, 10 Uhr) für A's Paywall.

## 2026-11-09: Zeilen-Aktionen, große Zahl, Diagramm-Werte (Teil A, AB3)

- Neuer Baustein `RowActions`: Wischaktionen, Kontextmenü per Langdruck und VoiceOver-Aktionen für eine Zeile.
- Neuer Textstil `AvoTextStyle.numberXL` (34/41 Bold, tabellarisch, höchstens 51 pt); `AmountField` groß nutzt ihn.
- `AvoBarChart` zeigt die Werte über allen Balken oder über keinem.

## 2026-11-09: Verlauf in Listen und Home, Bausteine für B8 (Teil A, S5b)

- Listen-Übersicht: Gruppe „Verlauf“ mit „Einkäufe“ und „Offene Beträge“; Home zeigt den Kosten-teilen-Hinweis unter
  der Avo-Karte; Mitteilungen zu Einkauf und Aufteilung öffnen den Einkauf.
- Neue bzw. erweiterte Bausteine: `AmountField`, `AvoBarChart` mit Auswahl, Diagramm-Farben, `ValueRow(subtitle:)`,
  `AppFilterChip(trailing:)`, `AvoToast.show(onDismissed:)`; Erfolgsmoment ab AX3 ohne Figur.
- `ItemRepository.addItemsSkippingOpen` und `removeItems`.

## 2026-11-09: Paywall wächst aus dem Element, Pro-Hinweis nach dem ersten Einkauf (Teil A, A9b)

- Paywall als Zoom-Seite aus dem angetippten Element (Zurück-Wischen 1:1, Reduce Motion: Überblendung).
- Preise der letzten StoreKit-Antwort erscheinen sofort; Kaufen erst, wenn StoreKit geantwortet hat.
- Startseite: „14 Tage Avo Pro gratis testen“ nach dem ersten Einkauf, höchstens einmal am Tag, „Nicht mehr zeigen“.

## 2026-11-09: Avo Pro und neue Paywall (Teil A, A9)

- Owner-Entscheidung Variante B: Pro = mehr KI pro Tag, Kochmodus ab Schritt 2, Avo-Wochenvorschläge, Statistiken.
  Liste, Teilen, Rezepte, Angebote und Verlauf bleiben frei.
- Neue D2-Paywall (`/pro?feature=`) mit Plänen, Testphase, Links zu Nutzungsbedingungen und Datenschutz und allen
  Zuständen; die alte Paper-Paywall ist gelöscht.
- Kochmodus: Zutaten und Schritt 1 frei als Vorschau, danach Paywall (auch beim Wischen).

## 2026-11-09: Bereiche fertig (Teil A, S5)

- Diät-Filter „Vegan“/„Vegetarisch“ und „Passt zu mir“ prüfen die Zutaten wie das Rezeptdetail.
- Wischaktionen: nur eine Zeile ist offen, Scrollen schließt sie.
- „Vielleicht auch“ zeigt Artikel mit gestricheltem Plus-Kreis (`ItemRow(suggestion: true)`).
- Galerie mit allen neueren Bausteinen; Abschlussbericht Teil A in `docs/redesign/abschlussbericht-A.md`.

## 2026-11-09: Qualität der A-Screens, zweiter Teil (Teil A, A11b)

- Für B's Wochenplan: Segment im Rezepte-Tab als Sliver, schwebende Leiste und eigene Toolbar-Knöpfe, grauer Grund.
- `showAvoMenu` kann Untermenüs (`AvoSubmenu`) und eine Vorschau (Kontextmenü).
- Simulator-Rundgang: Rezepte heißen nur noch „vegan“/„vegetarisch“, wenn keine Zutat dagegen spricht; Daten aus
  früheren Jahren zeigen das Jahr.
- Alle Symbole in A-Screens kommen aus `AvoIcons` (neu: Stern, Info, Buch, Glocke, Sortieren, Ersetzen, Anpassen).
- Entwürfe zeigen einen Fehlerzustand mit „Erneut versuchen“ statt „Keine Entwürfe“.

## 2026-11-09: Verlauf, Kosten teilen und Offene Beträge neu (Teil B, B8b/W11)

- Verlauf `/history` mit Monatsrückblick (Zahl des Monats, sechs Balken zum Wählen, Einkäufe und Artikel, Ersparnis
  nur als Satz mit „ca.“), Einkäufe nach Monat wie Buchungen, Filter nach Liste, Löschen mit Rückfrage je nach Fall.
- Einkauf-Detail `/history/:tripId` (Alle wieder auf die Liste, Kosten teilen mit „Bezahlt“, Artikel), Betrag und
  Kosten teilen als Vollbild statt Sheet, Offene Beträge `/splits` mit „Erledigt“. Home: „Dein November“, „Ausgaben im
  Vergleich“, „Letzte Einkäufe“ und ein Hinweis zum Teilen. Alter Verlauf, Split-Sheet und Nudge-Cache entfernt.

## 2026-11-09: Einkauf abschließen neu (Teil B, B8a/W10)

- „Einkauf abschließen“ ist ein Vollbild `/checkout/:listId` statt Alert, Markt-Sheet und Snackbar: Markt
  vorausgewählt (Liste, gelernt, Standort „(hier)“), Betrag optional („42,8“ → „42,80 €“), Kosten teilen als Schalter,
  Ersparnis nur mit „ca.“ und „laut Händler“. Danach Erfolgsmoment und „Einkauf gespeichert · Widerrufen“.
- Datenschicht: Verlauf lokal pro Konto (3 Monate, mindestens 50), Seiten zu 30, beim Abschluss ergänzt statt neu
  geladen; Betrag nur aus Eingabe (Bug 7); Markt als Ketten-ID. Migration-Entwurf `b_trip_checkout` (Owner wendet an),
  bis dahin Rückfall auf die alten Inserts.

## 2026-11-09: Qualität der A-Screens, erster Teil (Teil A, A11)

- Prüfmatrix für die noch fehlenden A-Screens: Rezepte-Tab, Alle Rezepte, Kategorie, Bibliothek, Home als Ganzes,
  Einkaufsmodus-Hülle, E-Mail-Code-Seite (zusammen über 600 Fälle mit Zuständen und Touch-Zielen).
- `tool/design_check.sh` prüft die D2-Regeln; A-Dateien sind sauber.
- Messtests `integration_test/perf/` für das echte iPhone im Profile-Modus.
- Fehler behoben: Angebotspille gehört in Liste und Einkaufsmodus zur Zeile (VoiceOver, Menü), Rezeptdetail beachtet
  „Rezepte automatisch anpassen“, Home lud nach Kontowechsel doppelt, Onboarding-Hinweis lag im Verlauf der
  Aktionsleiste; Glas-Ersatz und Dialoge nehmen die Farbtokens (auch „Kontrast erhöhen“).

## 2026-11-09: Aufräumen und Feature-Analyse (Teil A, A12)

- 13 tote Dateien gelöscht (u. a. `paper_widgets.dart`, `app_text_styles.dart`, altes `common/empty_state.dart`,
  `liquid_glass_button.dart`, ML-Empfehlungs-Abschnitt und -Provider), tote Symbole (`AuthService`,
  `navigateToDietPreferences`, `unsentChangesProvider`, alte Sterne-Widgets).
- 543 ungenutzte Textschlüssel aus A's Übersetzungsdateien entfernt (Deutsch und Englisch).
- Paper in A-Dateien nur noch in der Paywall (A9).
- Analyse `docs/redesign/feature-ideen.md`: Wettbewerbsvergleich und 22 Ideen mit Nutzen, Aufwand, Free/Pro.

## 2026-11-09: Einstellungen von Teil B und Schnittstellen für A8 (Teil B, BA8)

- Neue Einstellungsseiten im Profil-Tab: Avo (`/settings/avo`: Einwilligungen, Gespeichertes, Gespräch löschen,
  Hinweis zu Claude), Kalorien & Gesundheit (`/settings/health`: Ziele, Ideen fürs Abendessen mit Uhrzeit, Erlaubnis
  erst beim Einschalten), Siri (`/settings/siri`) und Widgets (`/settings/widgets`) als Info-Seiten bis B9.
- Eigene Suchliste von Teil B (`bSettingsSearchEntries`) mit Seiten und Zeilen, Modul- und Kill-Switch-Regeln; jede
  B-Seite hebt die gesuchte Zeile hervor (`?row=`), auch „Preise & Angebote“.
- `b_slots`: `pendingChangesCountProvider` (zählt jetzt die richtigen Warteschlangen pro Konto),
  `openSplitBalancesCountProvider`, `proSubscriptionDetailsProvider`, `subscriptionRenewsOnProvider` und
  `subscriptionFamilySharedProvider` (ehrlich `null` bis zur Belegprüfung), `sharePresenceProvider`;
  `SupabaseService.requestEmailChange`/`verifyEmailChange`.
- Abmelden leert B's Zwischenspeicher (Standort, Angebotssuchen, Regalpreise, Märkte in der Nähe, Foto-Links).
- Avo: `update_setting` kennt die A8-Schalter und -Uhrzeiten mit Widerrufen, `accent_color` ist weg; „Lösch mein
  Konto“ führt zu einer Zeile „Konto löschen“ statt zu einer Aktion (braucht den Deploy von `ai`).
- Avos Erinnerungen kommen zu den gewählten Uhrzeiten; „Ideen fürs Abendessen“ hat einen eigenen Schalter.

## 2026-11-09: Avo-Antwortkarten für alle Werkzeuge und Foto an Avo (Teil B, B5 W1b)

- Karten nach `docs/redesign/b-screens/avo.md` §5.2–§5.7 für jedes Werkzeug, das der Server heute anbietet:
  Verlauf (aufklappbar, „Alle wieder auf …“), Nachkauf („Vielleicht auch“, Tippen setzt auf die Liste), Kosten
  teilen, Rezepte (höchstens drei, kcal nur mit Modul Kalorien, Allergen-Hinweis), Nährwerte, Wochenplan (nur mit
  Modul; belegter Tag fragt „Dazulegen / Ersetzen“), Angebote nur am Markt der Liste und mit echter Region
  („laut Händler“, „in deiner Region“, „ca.“), Kalorien-Stand mit Ring, Wochen-Balken, Challenges, Ziel-Vorschau,
  Wasser, Gewicht, Training, Einstellungen in der Sprache der Person, Module, Allergie entfernen nur über die
  Sicherheits-Rückfrage. Jede Änderung mit „Widerrufen“, solange die Daten unverändert sind.
- `log_food` speichert nie selbst: Schätzungskarte mit Mahlzeit (Menü), Portionen (Stepper), Nährwerten und
  „Eintragen“.
- Foto an Avo über den Kamera-Knopf der Eingabe: Essen schätzen, Einkaufszettel lesen (abwählbare Zeilen, Ziel-Liste),
  Fehler- und Limit-Zustände, Kamera-Erklärung vor der Systemabfrage, „Kamera ist aus“.
- Aus W1 mitgenommen: Teilergebnis von `plan_to_list` zählt als erledigt, der Platz der Statuszeile verschiebt
  keine Runden mehr, Namen mit Anführungszeichen kommen nicht in die Erneut-Notiz.
- Übergangskarten (`avo_interim_sections.dart`) und die alte Deals-Zusammenfassung entfernt.

## 2026-11-09: Angebots-Screens (Teil B, W4)

Die übrigen Angebots-Screens im D2-Stil (`docs/redesign/b-screens/angebote.md` S9–S16): „Angebote bei {Markt}“
(`/offers/list/:listId`, aus der Ersparnis-Zeile), „Angebote der Woche“ (`/offers`) mit „Deine Listen“, „Oft
gekauft“, Suche nach Markt gruppiert und dem Menü „Auf welche Liste?“, Region als Vollbild (`/stores/region`,
`/settings/offers/region`) statt Postleitzahl-Sheet, „Preise & Angebote“ (`/settings/offers`), Lieblingsmärkte
(`/settings/offers/markets`), der Onboarding-Schritt `OffersSetupStep` mit Inhalt und die Rezept-Zeile mit „Angebote
für {Rezept}“ (`/offers/recipe/:recipeId`). Ohne Region zeigen Liste und Eingabefeld „Postleitzahl festlegen“. Weg
sind `weekly_deals_screen.dart`, `zip_code_sheet.dart`, die alte Rezept-Angebotskarte und ihre Texte.
## 2026-11-09: Essen eintragen komplett, Ziele ohne Slider (Teil B, B6 W3b)
- **„Essen eintragen“** hat jetzt „Foto | Barcode | Suche“. Die Suche findet eigene Lebensmittel sofort und Open Food
  Facts nach einer kurzen Pause; „Manuell eintragen“ für alles andere. „Zuletzt gegessen“: Plus trägt ein, der Text
  öffnet die Menge.
- **Neue Vollbild-Screens:** Foto aufnehmen (eigene Kamera, öffnet mit Überblendung statt von unten), Schätzung prüfen
  (ca.-Werte, Sicherheit in Worten, Bestandteile mit Gramm, Allergie-Hinweis, Foto privat behalten), Barcode mit
  Nachschlagen und Ziffern-Feld, Menge mit Portion und Packung, Manuell mit „Kalorien schätzen lassen“, Eintrag
  bearbeiten (Tippen auf eine Zeile im Tagebuch), Rezept ins Tagebuch, Ziele und Ziel berechnen.
- **Ziele ohne Slider:** Werte mit Feld und Stepper, Tempo „Gemütlich | Normal | Zügig“; „Richtwerte, kein ärztlicher
  Rat.“ auf beiden Screens.
- **Fehler behoben:** Ein hängender Abruf blockiert das Tagebuch nicht mehr (Zeitlimit 20 s); Open Food Facts meldet
  Netzfehler, statt „nichts gefunden“ zu zeigen; kein englisches „Unknown product“ mehr.
- Weg: `goal_setup_screen.dart` (mit `Slider`), `log_recipe.dart`, 16 alte Texte.
- **Nachbesserung:** Das Essensfoto wird jetzt wirklich am Eintrag gespeichert (vorher ging der Pfad verloren, sobald
  der Screen zu war), und mit dem Eintrag gelöscht. Die Nummer unter dem Strichcode lässt sich mit „Suchen“ abschicken
  (der Ziffernblock hat keine Return-Taste). Eigene Lebensmittel halten die Grenzen der Datenbank ein.
- **Zweite Nachbesserung:** „Widerrufen“ nach dem Hochladen löscht auch das Foto, liegengebliebene Foto-Löschungen
  laufen beim Start, Avo löscht das Foto mit. Eine getippte Menge in „Eintrag bearbeiten“ rechnet die Kalorien richtig
  (vorher rundete jede Ziffer weiter). „Als eigenes Lebensmittel merken“ sagt, wenn es nicht geht; bei den Zielen
  erscheint „Bitte mindestens …“ erst beim Verlassen des Feldes.

## 2026-11-08: Avo-Tab im D2-Design (Teil B, B5 W1)

- Neuer Avo-Tab (`lib/presentation/screens/avo/`) nach `docs/redesign/b-screens/avo.md` §1–§6: großer Titel mit
  Avo-Figur, Nutzer-Blase, Avo-Text Wort für Wort, Arbeits-Zeile mit Stopp, eine Ergebniskarte pro Antwort,
  Auswahlkarte „Auf welche Liste?“, Rückfrage-Karte Löschen, Pro- und Modul-Zeile, Kontext-Kapsel, Folge-Chips,
  leerer Chat mit Vorschlägen nach Herkunfts-Screen, alle Fehlerzustände (offline, Limit, Kill-Switch, Anmeldung).
- Antwortkarten für Listen und Artikel mit „Widerrufen“ (hinzufügen, abhaken, ändern, verschieben, anlegen,
  umbenennen); `?prompt=` füllt das Feld nur vor.
- Alte Chat-Dateien unter `screens/ai/` und ihre Texte (`chip_*`, `how_can_i_help` …) entfernt.

## 2026-11-08: Kalorien-Tagebuch im D2-Stil (Teil B, B6 W3)

- **Tagebuch `/calories`** neu: wie viel heute noch geht (Zahl, Ring, Makros), vier Mahlzeiten mit Wischen zum
  Löschen, Kontextmenü und Rückgängig, Wasser mit Menü und Mengen-Dialog, Woche, Links zu Gewicht, Challenges und
  Zielen. Tageswechsel per Wischen oder Datums-Menü. Ohne Ziel der Einstieg „Wie viel willst du am Tag essen?“.
- **„Essen eintragen“ `/calories/add`** als Vollbild statt Bottom-Sheet: Mahlzeit im Titel-Menü, „Zuletzt gegessen“
  mit einem Tipp, Suche im eigenen Verlauf. Foto, Barcode, Menge und Manuell folgen mit den nächsten Paketen.
- **Home:** Karte „Kalorien heute“ und Kachel „Wasser heute“ mit echten Zahlen aus dem Gerätespeicher im ersten Frame.
- **Fehler behoben:** „Heute“ wechselt um Mitternacht und beim Zurückkommen aus dem Hintergrund (vorher schrieb ein
  über Nacht offener Screen in gestern); ein eigener Eintrag, der beim Neuladen noch unterwegs war (etwa offline
  eingetragen, dann zurück im Netz), verschwindet nicht mehr und kommt nicht doppelt; ein Ziel-Ladefehler sieht nicht
  mehr wie „kein Ziel“ aus; nach der Rückkehr ins Netz lädt das Tagebuch selbst.
- Weg: altes Kalorien-Dashboard, die Sheets `food_entry_sheet` und `log_recipe_sheet` (Rezept öffnet jetzt den
  Vollbild-Screen „Ins Tagebuch“), 42 alte Texte.

## 2026-11-08: Angebote an Artikeln und Markt pro Liste (Teil B, W2)

Die Angebots-Slots, die Teil A in Liste, Artikel, Einkaufsmodus und Listen-Übersicht setzt, zeigen jetzt echte
Inhalte im D2-Stil (`docs/redesign/b-screens/angebote.md` S1–S8): Markt-Chip mit Menü, Vollbild „Markt wählen“
(`/stores/pick`), grüne Angebots-Pille, Angebotskarte im Artikel, Vollbild „Angebot“ (`/offers/offer/:offerId`)
statt Bottom-Sheet, Angebote beim Tippen, Ersparnis-Zeile im Pflicht-Wortlaut und „2 Angebote“ auf der Listenkarte.
Ohne echte Region, bei Modul aus, Kill-Switch oder ausgeblendeter Liste erscheint nichts und es geht keine Anfrage
raus. Die Einzel-Schalter und „Diese Woche ausblenden“ liegen vorerst nur auf dem Gerät.

## 2026-11-07: Großes Aufräumen

Ausgangslage: 292 Dart-Dateien, ~86.000 Zeilen, 59 Analyzer-Warnungen, App langsam und fehleranfällig.
Neun parallele Prüfer fanden 300 Probleme, ein zweiter Durchgang verwarf 10 davon als falsch.
Neun Fixer haben die Funde in getrennten Branches behoben, danach wurde alles zusammengeführt.

**Ergebnis:** 259 Dateien, ~64.000 Zeilen, `dart analyze` 0 Fehler / 0 Warnungen (59 Infos statt 541),
168 Tests grün, Simulator-Build grün.

**Schneller**
- Home lädt alle Listen in **einer** Abfrage statt 1+1+N. Realtime ist entprellt und hört nur noch auf das Nötige.
- Abhaken, Bearbeiten und Löschen sind sofort sichtbar (optimistisch). Pushes an Mitglieder blockieren nicht mehr.
- Artikel hinzufügen wartet nicht mehr auf zwei Gemini-Aufrufe, wenn keine Mengenangabe im Text steht.
- Rezepte-Tab lädt die Rezepttabelle einmal statt 3–4× und nicht mehr bei jedem Tastendruck.
- Router-Redirect ohne Netzwerkabfrage. App-Start initialisiert Dienste parallel.
- Keine nativen Glas-Views mehr in Scroll-Listen. Offscreen-Tabs werden nicht mehr gezeichnet.
- Eine dauerhaft laufende Animation an der App-Wurzel entfernt.

**Bugs (Auswahl von ~100)**
- Snackbars (Fehler- und Erfolgsmeldungen) warfen auf iOS eine Exception, weil der `ScaffoldMessenger` fehlte.
- Siri-/Deep-Links beim Kaltstart wurden doppelt ausgeführt, also Artikel doppelt hinzugefügt.
- Öffnen einer Liste löschte alle geplanten Erinnerungen.
- Abo-Bildschirm drehte nach abgebrochenem Kauf endlos.
- Deutsche Kommazahlen ("1,5") wurden in Kalorien-Feldern verworfen.
- Rezept bearbeiten löschte die Beschreibung, Zutaten wurden beim Hinzufügen doppelt skaliert.
- Diät-Warnungen griffen nie. Eine fehlerhafte DB-Zeile leerte den ganzen Rezept-Feed.
- Account-Daten (Listen, gespeicherte Rezepte, Cache) blieben nach dem Abmelden für den nächsten Nutzer sichtbar.
- Avo-Chat behielt den Verlauf über Account-Wechsel, Avo-Benachrichtigungen waren immer englisch.

**Aufgeräumt**
- ~10.000 Zeilen toter Code gelöscht (alte Screens, `*_old.dart`, Tutorial-Ketten, Achievements, KI-Labeling,
  ungenutzte Widgets und Provider), außerdem ~29 MB ungenutzte Assets und 13 ungenutzte Pakete.
- Riesendateien aufgeteilt: `list_detail_screen.dart` 3.457 → ~770 Zeilen, `recipes_screen.dart` 1.566 → ~450,
  Avo-Service in Prompt, Tool-Deklarationen und Modelle zerlegt.
- `print` → `debugPrint`, harte deutsche Texte in Übersetzungen verschoben, `scripts/` (zeigte auf alten Checkout)
  entfernt, `linux/` und `windows/` entfernt.
- CI: neue Prüfung bei jedem Push (`check.yml`), TestFlight-Workflow auf API-Key-Signierung umgebaut.
- Doku neu: README, `docs/ARCHITECTURE.md`, `docs/OPEN-ISSUES.md`, `docs/DESIGN-STATUS.md`. Die veraltete
  `FEATURE_IMPLEMENTATION_STATUS.md` (6.584 Zeilen) liegt in `docs/archive/`.

Offen: siehe [OPEN-ISSUES.md](OPEN-ISSUES.md).
