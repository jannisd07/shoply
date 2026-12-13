# G1: Echte iOS-26-Tab-Bar (Spec, Nacht 13.12.2026)

Paket G1 aus [`docs/finish/NACHT-2026-12-13.md`](../../finish/NACHT-2026-12-13.md). Der Owner schläft; alle Fragen, die
`superpowers:brainstorming` sonst stellt, sind unten unter „Entscheidungen der Nacht“ selbst beantwortet.

## Warum

Dominik (12.12. abends): „Die Nav-Bar unten ist nicht richtig Liquid Glass, es ist so was Nachgebautes. Mach es
richtig!“ Bisher war die Tab-Bar (`AppTabBar`) eine Flutter-Kapsel auf echtem `UIGlassEffect`, aber Symbole,
Beschriftung und Auswahl waren in Flutter gezeichnet. Es fehlte, was die System-Tab-Bar von iOS 26 ausmacht: die
Auswahl-Linse, die beim Wechseln fließt und beim Drücken und Ziehen über die Tabs mitwandert, SF Symbols, System-Maße,
der Large Content Viewer.

**Ziel:** Unten ist die System-Tab-Bar von iOS 26. Wer Apples Musik-App daneben hält, sieht keinen Unterschied in
Glas, Linse, Bewegung, Maßen und Symbolen.

**Nicht-Ziele:** keine neue Navigation (fünf Tabs, `StatefulShellRoute` bleiben), keine neuen Routen, kein Umbau der
Screens. Android und iOS < 26 behalten `AppTabBar`.

**Anti-Ziele:** alles, was wieder nach Nachbau aussieht (Linse in Flutter, eigene Minimier-Animation am System-Teil),
Ruckeln beim Tab-Wechsel, verlorener Tab-Zustand, eine Tab-Bar, die über Vollbild-Seiten stehen bleibt.

## Wege (Recherche, Kurzfassung)

| Weg | Was es ist | Dafür | Dagegen |
|---|---|---|---|
| **(a) `UITabBar` als Platform View** | Eigener `FlutterPlatformView` (`ios/Runner/NativeTabBar.swift`), Flutter sagt per Kanal, welche Tabs es gibt und welcher gewählt ist | Echte System-Bar mit Glas, Linse, Ziehen, SF Symbols, LCV, VoiceOver. Liegt im Flutter-Baum: Vollbild-Routen decken sie ab, beim Zurück-Wischen kommt sie mit, Dialoge dimmen sie. Die App hat schon eine Platform View an derselben Stelle (Glas-Hintergrund der alten Bar), die Kosten bleiben gleich. Klein, ohne Abhängigkeit | Minimieren beim Scrollen und der runde Such-Knopf gibt es nur im `UITabBarController` |
| (b) `UITabBarController` als Root um den `FlutterViewController` | Native Bar über der ganzen Flutter-Ansicht | Alle iOS-26-Funktionen inkl. Minimieren und `bottomAccessory` | Die Bar liegt über *jeder* Flutter-Route: Vollbild-Seiten, Dialoge und Zurück-Wischen müssten per Kanal nachgespielt werden (Bar springt statt mitzugleiten). Ein `FlutterViewController` für fünf Tab-Controller (umhängen ohne Containment). Minimieren reagiert nur auf `UIScrollView`, Flutter-Listen sind keine. Safe-Area springt beim Ein-/Ausblenden |
| (c) `UITabBarController` in einer Platform View | Controller mit leeren Platzhalter-Tabs als Kind-View in Flutter | `UISearchTab` (runder Knopf), Minimieren nur mit Trick (Pan-Recognizer einer versteckten Scroll-View auf die Flutter-View umhängen) | Schwer, mehr Teile pro iOS-Version, die brechen können; großer View-Bereich mit Treffer-Zonen |
| Pakete | `adaptive_platform_ui` (Abhängigkeit, lokal 0.1.100), `cupertino_native(_better)`, `native_glass_navbar`, `uikit_tab_bar`, `veneer` | Zeigen, dass (a) trägt | 0.1.100: Taps kommen teils nicht an (nur `TapGestureRecognizer`), Rand fängt Taps, Hell/Dunkel nach System statt App, NSLog. Neue Versionen brauchen Flutter ≥ 3.47 (Mac: 3.44.8). Fremdcode an der wichtigsten Stelle der App |

**Entscheidung: (a)**, eigene kleine Platform View. Begründung unten.

## Entscheidungen der Nacht

1. **Weg (a), eigener Code statt Paket.** Er liefert alles, was man sieht und fühlt (Glas, Linse, Ziehen, Symbole,
   Maße, LCV, VoiceOver), vom System selbst. Vollbild-Seiten, Dialoge und Zurück-Wischen funktionieren ohne Kanal, weil
   die Bar im Flutter-Baum liegt. Kein Paket: die brauchbaren Versionen setzen Flutter 3.47 voraus, die alte hat genau die
   Fehler, die wir vermeiden wollen; ~250 Zeilen Swift und ~250 Zeilen Dart sind überschaubar und testbar.
2. **Kein Minimieren beim Scrollen.** Gibt es nur im `UITabBarController` (`tabBarMinimizeBehavior`), und nur über eine
   beobachtete `UIScrollView`. Apple setzt es in Medien- und Lese-Apps ein (Musik, News, Podcasts); in einer
   Einkaufsliste sollen die Tabs immer erreichbar sein. Ein Nachbau (Skalieren der Platform View) wäre genau das
   „Nachgebaute“, das der Owner nicht will.
3. **Avo bleibt ein normaler Tab, kein runder Knopf rechts.** Der abgesetzte runde Knopf ist im System die Rolle
   „Suche“ (`UISearchTab` im `UITabBarController`); Avo dort hinzulegen hieße, die Suchrolle zu missbrauchen (VoiceOver,
   HIG) und Weg (c) mit seinen Tricks zu nehmen. Fünf gleichwertige Tabs sind HIG-konform.
4. **Die Bar sitzt randlos ganz unten**, die Platform View ist so breit wie der Bildschirm und so hoch, wie UIKit es
   misst (`sizeThatFits`). UIKit legt die Kapsel selbst über den Home-Indikator. Treffer außerhalb der Kapsel gehen an
   Flutter durch (Inhalt neben und unter der Kapsel bleibt bedienbar).
5. **`ShellInsets` misst, statt zu raten.** Die Platform View meldet nach jedem Layout die echte Lage der Kapsel; die
   Shell legt sie als `TabBarGeometry` über die Tabs, `ShellInsets.tabBarBottom/tabBarHeight/tabBarTop/bottom/
   aboveTabBar` lesen daraus. Bis zur ersten Messung gelten die D2-Werte.
6. **Symbole:** Home `house`/`house.fill`, Listen `cart`/`cart.fill` (wie bisher), Avo `sparkles`, Rezepte
   `fork.knife`, Profil `person.crop.circle`/`person.crop.circle.fill` (Apples Konto-Symbol).
7. **Farbe:** Auswahl in der App-Tönung (`context.colors.tint`, wie Musik in Rot); nicht gewählte Tabs in Systemfarbe.
   Hell/Dunkel kommt aus dem App-Thema (`overrideUserInterfaceStyle`), nicht aus dem System, weil die App ein eigenes
   Thema einstellen kann.
8. **Tastatur:** Die Bar bleibt erhalten, wird aber unsichtbar (`Offstage`), solange die Tastatur oben ist. So bleibt
   das bisherige Verhalten, auf das Zubehör, Hinweise und Liste bauen (Eingabe sitzt direkt auf der Tastatur), und die
   Platform View wird nicht neu gebaut.
9. **Tipp auf den aktiven Tab:** erst zur Wurzel des Tabs (wie bisher), an der Wurzel nach oben scrollen (UIKit). Ohne
   Eingriff in die Screens: die Shell nimmt den `PrimaryScrollController` der obersten Route und jede äußerste
   senkrechte Scroll-Ansicht darin und bringt sie an den Anfang (bei Reduce Motion ohne Animation; umgedrehte Listen
   wie der Avo-Chat landen damit bei der neuesten Nachricht). Ist nichts gescrollt, geht der Tipp zur Startadresse des
   Tabs.
10. **Keine Haptik beim Tab-Wechsel** (Konzept 00 §11, Apple macht es auch nicht).
11. **Vollbild-Routen bleiben, wie sie sind:** alles auf dem Root-Navigator (Einkaufsmodus, Editoren, Paywall, Rezept
    hinzufügen …) deckt die Bar ab, beim Zurück-Wischen gleitet sie mit der Shell zurück (wie
    `hidesBottomBarWhenPushed`). Seiten im Tab (Listen-Detail mit Zubehör über der Bar, Kalorien, Angebote, Verlauf)
    behalten die Bar wie heute; welche Seite Vollbild ist, entscheidet das D2-Konzept, nicht G1.
12. **Avo-Modul im Test-Konto nicht eingeschaltet.** Im angemeldeten Simulator ist das Modul aus, die Bar zeigt vier
    Tabs. Einschalten würde eine Einstellung des Owners in `user_preferences` auf dem Server ändern; Regel 8 erlaubt nur
    die Liste „Avo-Test“. Die fünf Tabs (Titel, Symbole, Reihenfolge, Indizes mit und ohne Avo) prüfen die Tests in
    `main_scaffold_test.dart`; das Tab-Layout macht UIKit, es teilt die Breite selbst auf.
13. **Kein heller Screenshot aus dem Owner-Konto.** Das Thema ist eine Konto-Einstellung (mit Supabase synchronisiert) und
    steht auf Dunkel; umstellen ist aus demselben Grund wie in Punkt 12 nicht erlaubt. Der helle Weg ist derselbe Code
    mit `style: 'light'` (UIKit `overrideUserInterfaceStyle`), die Parameter prüfen die Tests in
    `native_tab_bar_test.dart`. Hell im Simulator ist für den Owner offen (Profil → Darstellung → Hell, zurückstellen).
14. **Screenshots im Repo nur als Leisten-Streifen.** Das Repo ist öffentlich; die Inhalte unter der Leiste (Listennamen,
    Namen geteilter Personen, Profil) gehören nicht hinein. Im Repo liegt je Bild nur der Streifen mit der Kapsel, alles
    außerhalb der Kapsel ist weichgezeichnet. Die größeren Ausschnitte liegen nur lokal im Notizordner der Nachtschicht.

## Spike (Ergebnis für G2)

Gebaut und auf iPhone 17 Pro, iOS 26.0 (Simulator) geprüft, 13.12. 00:30–00:45.

**Weg:** ein eigener `FlutterPlatformView` pro System-Bauteil, registriert in `AppDelegate.swift`
(`registrar(forPlugin:)` + `register(_:withId:gestureRecognizersBlockingPolicy:)`), ein eigener `MethodChannel`
pro View (`<viewType>/<id>`). Glas, Linse und Bewegung zeichnet UIKit; Flutter schickt nur Zustand. Das trägt: die
Kapsel ist echtes Liquid Glass, Inhalt und Fotos laufen sichtbar darunter durch, die Linse fließt beim Wechsel.

**Was UIKit misst (402 pt breit, Safe Area unten 34):** `sizeThatFits` 402 × 83. Die sichtbare Kapsel liegt oben in
der Bar: 21 pt Rand links/rechts, 62 pt hoch, 21 pt bis zur Unterkante des Bildschirms (D2 hatte 12 / 64 / 20).
Vier Tab-Knöpfe je 98 × 54, Linse 98 × 54, Symbole ~28 pt, Beschriftung 12 pt. Beim Drücken wächst die Kapsel
(Rand ~14 pt, etwas höher) – darum 14 pt Luft über der Bar in der Platform View.

**Kosten pro Frame:** Auf dem Simulator nicht seriös messbar (Mac-Last schwankte zwischen 5 und 500). Strukturell
gleich wie vorher: die alte `AppTabBar` hatte schon eine Platform View (`shoply/liquid_glass`) an derselben Stelle,
die neue Bar ersetzt sie, die Zahl der Platform Views im Bild bleibt 1. Seit Flutter 3.44 gibt es kein Thread-Merging
mehr; jede Platform View im Bild kostet etwas Zusammensetzen pro Frame, eine zusätzliche Überlagerungs-Ebene nur dann,
wenn Flutter über ihr Rechteck malt (Dialog, Toast über der Bar). Für G2: **wenige, große** Platform Views (eine pro
Leiste), keine pro Listenzeile. Messung auf Gerät mit `flutter run --profile` steht aus (Owner, siehe OPEN-ISSUES §3).

**Was über den Kanal geht (und was G2 übernehmen kann):**
- `style` → `overrideUserInterfaceStyle` (`light`/`dark` aus dem App-Thema; die Engine setzt das nie selbst).
- `tint` → `tintColor` als ARGB-Int. Für `UIGlassEffect` zusätzlich sinnvoll: `glassStyle` (`regular`/`clear`),
  `glassTint` (ARGB, `UIGlassEffect.tintColor`), `interactive` (`isInteractive`), `cornerRadius`. Nicht getestet in
  G1, aber dieselbe Mechanik.
- Inhalte (`items`) und Auswahl über `update`, nicht über `creationParams` (die liest UIKit nur einmal).
- Zurück: Ereignisse (`didSelect`) und Maße (`metrics`).

**Fallen, die G2 kennen muss:**
- Ein Vorfahr mit Deckkraft < 1 oder einem Clip/Mask macht das Glas kaputt (flach grau). Keine `Opacity`/`ClipRRect`
  um Platform Views; ein-/ausblenden über `Offstage` (View bleibt erhalten) statt Deckkraft.
- Flutter legt die View mit Breite 0 an. Inhalte, die bei Breite 0 gesetzt werden, bleiben leer (Beschriftungen fehlten),
  also erst setzen, wenn `layoutSubviews` eine Breite hat. Frames selbst setzen, nicht über `autoresizingMask`.
- Maße nur melden, wenn sich Eingaben ändern (Breite, Höhe, Safe Area, Textgröße), und die ruhende Lage lesen
  (`bounds`/`center`, nicht `frame`), sonst springt der Flutter-Inhalt beim Drücken.
- UIKit nimmt jeden Touch im Rechteck der Platform View. Damit Flutter-Inhalt daneben bedienbar bleibt, prüft ein
  `RenderProxyBox` auf der Dart-Seite den Treffer gegen die gemeldete Form und lässt alles außerhalb durch.
- `FlutterPlatformViewGestureRecognizersBlockingPolicyEager` + `EagerGestureRecognizer` in Dart, sonst wandert die Linse
  beim Ziehen nicht sofort mit.
- `UITabBarAppearance`/`unselectedItemTintColor` nicht setzen, das schaltet Liquid Glass ab; nur `tintColor`.

## Kanal `shoply/tab_bar`

Platform View `shoply/tab_bar` (Fabrik in `AppDelegate.swift`, Gesten-Politik „eager“), je View ein Kanal
`shoply/tab_bar/<id>`, `StandardMessageCodec`. Quelle der Wahrheit ist der Kopfkommentar in
`ios/Runner/NativeTabBar.swift`.

| Richtung | Methode | Inhalt |
|---|---|---|
| Dart → nativ | `creationParams`, `update` | `items` (Liste aus `title`, `symbol`, `selectedSymbol`, `accessibilityId`), `selectedIndex`, `tint` (ARGB), `style` (`light`/`dark`). Nur Änderungen werden geschickt. |
| Dart → nativ | `metrics` | gibt die Maße unten zurück |
| nativ → Dart | `didSelect` | Index, auch für den schon gewählten Tab |
| nativ → Dart | `metrics` | `height` (ganze View inkl. 14 pt Luft), `width`, `barHeight`, `platterLeft/Top/Right/Bottom` (ruhende Kapsel, in der View bei gemeldeter Höhe, auch solange Flutter noch die geschätzte Höhe gibt), `safeBottom` – nur wenn sich Breite, Höhe, Safe Area oder Textgröße ändern |

Dart: `NativeTabBar` (`lib/presentation/widgets/design/native_tab_bar.dart`) gibt der View die gemeldete Höhe und
lässt Treffer außerhalb der Kapsel an Flutter durch. `MainScaffold` legt die Maße als `TabBarGeometry` über die Tabs.

## Prüfung

**Automatisch (Regel 7):** `dart analyze` 0 Fehler, 0 Warnungen (1 Info, alt: `list_activity.dart`);
`tool/design_check.sh` ohne Funde; betroffene Tests (main_scaffold, shell_insets, native_tab_bar, undo_toast,
add_item_accessory, app_tab_bar) 416 grün; `test/layout` 3470 grün; `native_tab_bar_test.dart` mit `layoutMatrix`
41 grün; volle Suite (`flutter test -j 2`): 14 327 grün, 2 rot, beide auch ohne G1 rot (alter Stand, gegengeprüft mit `lib` von `8ddca1a`): `item_write_queue_test.dart` „writes older than seven days …“ und `onboarding_flow_test.dart` „mit Angeboten: die Region kommt …“; `flutter build ios --simulator --debug` grün (nach den Review-Fixes, Xcode 41 s).

**Simulator** (iPhone 17 Pro, iOS 26.0, finaler Build, Konto-Thema Dunkel, Avo-Modul aus → vier Tabs):

| Prüfung | Ergebnis |
|---|---|
| Echte Glas-Bar, SF Symbols, gefüllt bei Auswahl, Auswahl in App-Grün | ok (`dunkel-*.png`) |
| Inhalt läuft unter dem Glas, letzter Inhalt endet über der Kapsel | ok |
| Tipp knapp über der Kapsel (im Linsen-Freiraum) erreicht die Zeile darunter | ok |
| Ziehen über die Tabs (Listen → Profil), Linse folgt, Auswahl beim Loslassen | ok |
| Aktiven Tab erneut tippen: gescrollte Liste geht nach oben | ok |
| Zurück-Wischen im Tab (Listen-Detail → Listen) | ok (Start 10 pt vom Rand; ab 4 pt greift die System-Geste) |
| Vollbild-Route (Einkaufsmodus) deckt die Bar, Zurück-Wischen bringt sie zurück | ok |
| Tastatur oben (Suche in Listen): Bar weg; Abbrechen: Bar wieder da, ohne Neuaufbau | ok |
| Erhöhter Kontrast: heller Rand, hellere Tönung (UIKit) | ok (`kontrast-2-listen.png`) |
| Textgröße AX5: Flutter-Inhalt wächst, Bar bleibt Systemgröße, Abstände stimmen | ok (`ax5-*.png`) |
| Großtext-Viewer (lange auf Tab drücken bei AX5) | im Simulator nicht ausgelöst, die Linse hebt sich; auf Gerät prüfen |
| VoiceOver „Listen, Tab, 2 von 5“ | nicht im Simulator geprüft (kein VoiceOver dort); Bedienelemente sind echte `UITabBarItem`s |
| Reduce Transparency | nicht im Simulator schaltbar (`simctl ui` kennt es nicht); macht UIKit selbst |
| Hell | in dieser Runde nicht (Entscheidung 13); nachgeholt auf iOS 27.0, siehe unten |

**Review** (Agent, Diff `8ddca1a..9f93797`, „With fixes“): behoben sind die Kapsel-Maße im falschen Rahmen (nativ
maß im aktuellen Container, meldete aber die Soll-Höhe; beim ersten Layout lag die Kapsel 1 pt daneben, bei sehr
anderer Schätzung wäre die Meldung verworfen worden), der fehlende `deinit` (Kanal-Handler) und der nie benutzte
Kanal-Aufruf `select`. Bewusst offen, für G2/G6: `ShellInsets.tabBarSide` (21 pt) nutzt noch niemand, Zubehör (16 pt)
und Import-Kapsel (12 pt) richten sich nicht an der Kapsel aus; das Einblenden der Shell nach der Anmeldung
(`app_router.dart`, Deckkraft 400 ms) macht Glas währenddessen wohl flach; `scrollTabToTop` besucht auch versteckte
Scroll-Ansichten in einem Screen; mit VoiceOver landet das Abtasten im Freiraum über der Kapsel auf der Bar statt auf
dem Inhalt darunter.

Nach der Runde zurückgestellt: Textgröße `large`, Kontrast aus, Thema unverändert. Gelesen wurden nur Listen,
nichts geändert.

**Bilder** in `2026-12-13-native-tab-bar/`: `dunkel-1-home`, `dunkel-2-listen`, `dunkel-2b-listendetail`,
`dunkel-4-rezepte`, `dunkel-5-profil`, `ax5-1-home`, `ax5-2-listen`, `ax5-4-rezepte`, `ax5-5-profil`,
`kontrast-2-listen` (Nummer = Tab-Position mit Avo; Avo selbst fehlt, siehe Entscheidung 12).

### Zweite Runde: iOS 27.0 (nach der Abnahme)

iPhone 17 Pro, iOS 27.0 (`8D683CF3`), Build mit der Nacharbeit. Auf diesem Simulator steht das System auf Hell, und
die App ist dort hell: Es musste nichts umgestellt werden, weder im System noch im Konto. Avo-Modul an, fünf Tabs.
Kein `[TabBar]`-Hinweis im Log, die Kapsel wurde also plausibel gefunden, ohne Rückfall.

| Prüfung | Ergebnis |
|---|---|
| Glas-Bar hell, SF Symbols, Auswahl in App-Grün, alle fünf Tabs | ok (`hell-1-home` … `hell-5-profil`) |
| Erhöhter Kontrast (`simctl ui … increase_contrast`, danach wieder aus) | ok, kräftigere Symbole, deutlicherer Rand (`kontrast-hell-5-profil`) |
| Ziehen über die Tabs (Listen → Rezepte) | ok |
| Tipp knapp links neben der Kapsel (x 18) | ok, das Rezept darunter öffnet sich |
| Tipp knapp über der Kapsel (Freiraum, y 789) | ok, das Rezept darunter öffnet sich |
| **Tipp auf einen Tab** | **nicht ok: 7 von 17 Tipps gingen verloren** (siehe unten) |

**Tipp-Verlust auf iOS 27.0: gelöst in der dritten Runde (unten).** Die ersten Zahlen (7 von 17 verloren, gehäuft
nach Start und Pausen) stammen vom Build, der nach jedem Tipp ein `update` schickte.

### Dritte Runde: Tipp-Verlust auf iOS 27.0 (Diagnose und Lösung)

**Diagnose.** Diagnose-Build mit Protokoll in `hitTest` und `didSelect` und den Zuständen aller Gesten-Erkenner von
der Bar bis zur `FlutterView` (sofort, nach 50, 150 und 400 ms). Die Bar hat einen `_UIContinuousSelectionGestureRecognizer`.
Flutter legt um jede Platform View einen `FlutterTouchInterceptingView` mit `FlutterDelayingGestureRecognizer`
(verzögert Beginn und Ende der Berührung) und `ForwardingGestureRecognizer`. Laut Engine-Quelltext 3.44.8 müssen alle
Erkenner in der View warten, bis der Verzögerer scheitert, und das passiert erst, wenn Dart die Geste per Kanal annimmt
(`acceptGesture`). Ein angekommener Tipp: Auswahl-Erkenner „began“, nach unter 50 ms ist der Verzögerer freigegeben,
`didSelect` nach etwa 90 ms. Ein verlorener Tipp: Der Verzögerer bleibt bis 400 ms unberührt, der Auswahl-Erkenner
steht schon beim Aufsetzen auf „ended“, kein `didSelect`. Sicher reproduzierbar ist **der erste Tipp nach dem Start**:
auf 27.0 dreimal von drei verloren (auch mit `WaitUntilTouchesEnded`), in Serie danach kamen 16 von 16 an. Ein
bekanntes Flutter-Problem genau dafür gibt es nicht; verwandt sind flutter/flutter#185126 (neue Strategie
`doNotBlockGesture`, ab Flutter 3.47), #198280 und #190815 (Platform Views auf iOS 27 träge).

**Gemessene Kandidaten (27.0, `8D683CF3`, erster Tipp nach dem Start):**

| Kandidat | Ergebnis |
|---|---|
| `EagerGestureRecognizer` am `UiKitView` (war schon so) | 0 von 3 |
| Registrierung mit `WaitUntilTouchesEnded` | 0 von 1, gleicher Weg über `acceptGesture`, laut Recherche dazu ein Fehler in 3.44.8 |
| eigener nativer Tipp-Erkenner in der Kapsel | nicht weiter verfolgt: muss nach Flutters Regel ebenfalls auf den Verzögerer warten |
| Verzögerer nur für diese View abschalten | 3 von 3 |

**Entscheidung.** `PinnedTabBar.didMoveToWindow` schaltet den Verzögerer der eigenen View ab (Klassenname endet auf
`DelayingGestureRecognizer`, nur der nächste Vorfahr). Grund: Dart nimmt jede Berührung auf der Kapsel ohnehin an
(`EagerGestureRecognizer`), der Verzögerer bringt hier nur die Wartezeit. Damit Flutter-Inhalt über der Bar keine
Tipps an die Bar verliert, schickte Dart `interactive: false`, solange die Route der Bar nicht oben lag
(`ModalRoute.isCurrent`); nativ setzte das `isUserInteractionEnabled` und blendete die Bar für VoiceOver aus. Seit der
vierten Runde (unten) ersetzt durch `covered`. Kein Rückfall auf `AppTabBar` für iOS 27 nötig.

**Ergebnis mit der Lösung:**

| Prüfung | 27.0 (`8D683CF3`) | 26.0 (`81B02A59`) |
|---|---|---|
| erster Tipp nach dem Start | 3 von 3 | 1 von 1 |
| Serie kurzer Tipps ohne Dauer | 15 von 15, Reihenfolge stimmt | 7 von 7, Reihenfolge stimmt |
| Ziehen über die Tabs | ok | ok |
| Tipp knapp neben und über der Kapsel | ok, geht an den Inhalt | (wie in Runde 1) |
| Vollbild-Route (Kochmodus) über der Bar, Tipp auf die Tab-Stelle | kein Tab-Wechsel, Route bleibt | – |
| nach dem Schließen der Route | Bar nimmt Tipps wieder | – |

Review (Agent, keine kritischen Funde): Die Suche geht jetzt nur bis zu Flutters `FlutterTouchInterceptingView`, nie
weiter hinauf; Dart nutzt `ModalRoute.isCurrentOf`. Nachgeprüft auf 27.0: Tipp unter der Kapsel, Tipp am Rand und
Ziehen am Rand ändern den Tab nicht, keine Linse; der erste Tipp nach dem Start kommt an.

Risiko: Der Griff hängt am privaten Klassennamen; fehlt er, bleibt alles wie vorher (im Debug ein Hinweis
`⚠️ [TabBar] Flutter's delaying recognizer not found`). Flutter-Inhalt über der Bar ohne eigene Route (etwa ein Overlay
direkt auf der Kapsel) teilte Tipps mit der Bar, weil Flutters `rejectGesture` ohne Verzögerer nichts mehr bewirkt
(Erfolgs-Moment, Rückgängig-Toast beim Einblenden, Textauswahl mit Hardware-Tastatur). Gelöst in der vierten Runde.

### Vierte Runde: „bedeckt“ statt „interaktiv“ (Funde aus dem Gesamttest G11)

**Funde.** (1) Auf 26.0 ging ein Tipp auf „Profil“ direkt nach dem Schließen des Kochmodus (✕) einmal verloren, der
zweite kam an. (2) `showSuccessMoment` ist ein Vollbild-Overlay ohne Route: Ein Tipp auf die Kapsel schloss es und
wechselte zugleich den Tab. Dasselbe galt für den Rückgängig-Toast, solange er über die Kapsel steigt.

**Diagnose zu (1).** Die Vermutung „`interactive` bleibt bis zum Ende der Zurück-Animation aus“ trifft nicht zu: Ein
Widget-Test mit dem alten Code zeigt `interactive: true` schon im ersten Frame des Pops (die verlassende Route und ihre
Barriere ignorieren ab da Berührungen). Verloren gehen konnte ein Tipp nur, bevor das `update` nativ ankam (ein Frame
plus Kanal, unter der Last der Nacht länger) oder bevor der Kochmodus wirklich schloss (`_close` speichert erst). In
dieser Zeit war die Bar mit `isUserInteractionEnabled = false` taub.

Im Simulator 26.0 (Last über 100) ließ sich der zweite Weg nachstellen: ✕ und gleich danach „Profile“. Der Tab
wechselte nicht, und das Rezept zeigte danach „Weiter: Schritt 1“. `_close` wartete auf `_save()`, bevor es die Route
schloss. Bis dahin lag der Kochmodus noch vollständig über der Bar, und sein „Weiter“-Knopf sitzt genau dort, wo
„Profile“ ist (x 349 statt 336). Der Tipp ging also nicht verloren, sondern blätterte im Kochmodus weiter. `covered`
war noch `true`, Flutter gab den Tipp richtigerweise dem Inhalt. Behoben im Kochmodus: `_close` und `_finish` schließen
die Route sofort und speichern dahinter. `_save` liest den Zustand vor seinem ersten `await`. Test: Die Route ist
schon beim Loslassen des Fingers nicht mehr aktuell, vor jedem `await`.

**Lösung (ein Mechanismus für beide Funde).**
- Nach jedem Frame fragt Dart Flutters eigenen Hit-Test an mehreren Punkten der Kapsel, ob eine Berührung dort bis
  zur Bar käme (`_RenderHitRegion.covered`). Die Punkte liegen an der Oberkante, in der Mitte und an der Unterkante
  (je 2 pt innen), jeweils an beiden Enden und unter jedem Tab. Kommt eine Berührung an einem Punkt nicht an, meldet
  Dart `covered: true`.
  - Das erfasst Routen, Dialoge und jedes Overlay ohne Route, ohne dass sich jedes einzeln melden muss. Eine
    durchlässige Ebene (translucent, `IgnorePointer`) zählt nicht. `ModalRoute.isCurrent` entfällt.
  - Kosten: 3 × (n + 2) Hit-Tests pro Frame, bei 5 Tabs also 21. Die Umrechnung in globale Koordinaten passiert
    einmal pro Durchlauf. Der Test läuft nur, wenn ohnehin ein Frame läuft (Post-Frame-Callback, plant keinen
    eigenen).
- Eine Bar, die nicht gezeichnet wird, gilt als frei. Das betrifft die Bar offstage unter einer deckenden Route
  (erkannt an `TickerMode`, das Overlay schaltet dort die Ticker aus) und unter der Tastatur (erkannt daran, dass ein
  Vorfahr per `paintsChild` nicht zeichnet). UIKit hat die View dann aus dem Fenster genommen. Kommt sie zurück, weil
  der Kochmodus schließt oder die Tastatur geht, muss sie auf dem direkten Weg kommen. Sonst landet der erste schnelle
  Tipp auf iOS 27 wieder beim Verzögerer.
- Ein gescheitertes `update` geht nach dem nächsten Frame erneut raus, nicht erst beim nächsten Build.
- Nativ macht `covered` die Bar nicht mehr taub, sondern schaltet Flutters Verzögerer wieder ein
  (`PinnedTabBar.flutterDecides`): Flutter entscheidet jede Berührung wie vor der dritten Runde. Was Flutter dem
  Inhalt gibt, erreicht die Bar nie; was Flutter der Bar gibt, kommt an, auch in der Lücke bis zum nächsten `update`.
  VoiceOver überspringt die Bar, solange sie bedeckt ist.
- Tests:
  - Vollbild-Route wie der Kochmodus: bedeckt, solange sie hereingleitet; frei (nicht gezeichnet), sobald sie steht;
    im ersten Frame des Pops weiterhin frei.
  - Dialog, echter Erfolgs-Moment.
  - Toast über dem unteren Teil der Kapsel, Toast nur über ihrer Oberkante, Ebene nur über dem rechten Ende.
  - Bleiben frei: Toast darüber, Ebene nur im Linsen-Freiraum, durchlässige Ebene, `IgnorePointer`-Ebene.
  - Bar offstage unter der Tastatur bei offenem Dialog: frei, beim Zurückkommen wieder bedeckt.
- Review (Agent, „nichts Kritisches“): Übernommen sind die Punkte an Rändern und Enden, „nicht gezeichnet = frei“, die
  einmalige Umrechnung, die Wiederholung nach einem gescheiterten Update und die Tests, die die Kapsel von der ganzen
  Bar unterscheiden. Offen siehe unten.

**Gemessen (Simulator 26.0, 13.12. 10:58–11:29, Last 360–390).**

| Fall | Ergebnis |
|---|---|
| „…“-Menü über der Bar, Tipp auf die Stelle von „Recipes“ (erster `covered`-Build) | `covered: true`, Menü schließt, kein Tabwechsel; danach `covered: false`, der nächste Tipp wechselt |
| Alter Kochmodus: ✕, nach ≈ 0,8 s „Profile“ | kein Tabwechsel, Rezept danach bei „Weiter: Schritt 1“ (Tipp ging an „Weiter“) |
| Neuer Build: erster Tipp nach dem Start („Recipes“) | kommt an |
| Neuer Build: ✕, dann „Profile“ nach 0,5 / 0,25 / 0,25 s (plus Werkzeuglatenz) | 3/3 „Profile“ offen, Rezept danach bei „Kochen“ (kein Schritt gespeichert) |
| Neuer Build: ✕ und „Profile“ direkt hintereinander (nur Werkzeuglatenz) | 0/2 Tabwechsel, Rezept bei „Kochen“: Der Tipp ging weder in den Kochmodus noch an UIKit (siehe „Offen“) |
| Erfolgs-Moment | im Simulator nicht ausgelöst (er gehört zu einem echten Einkauf); belegt durch den Widget-Test mit dem echten Erfolgs-Moment |
| iOS 27.0 | nicht geprüft, der Simulator gehörte G4 |

Tests: Kochmodus +93, betroffene Dateien (Tab-Bar, Erfolgs-Moment, Rückgängig-Toast, Shell, `ShellInsets`, App) +208,
`test/layout` +3686, alle grün. `dart analyze` ohne Fehler und Warnungen, `tool/design_check.sh` ohne Funde,
`flutter build ios --simulator --debug` grün.

## Nacharbeit nach der Abnahme (13.12.2026)

Abnahme durch Dirigent A: `2026-12-13-native-tab-bar-abnahme.md`, „Freigabe mit Auflagen“. Umgesetzt:

- **Kapsel plausibel oder ganze Bar.** Nativ gilt das gefundene Rechteck nur, wenn es mindestens 44 pt und höchstens
  so hoch wie die Bar ist, pro Tab mindestens 44 pt breit und ganz in der Bar liegt. Pro Tab statt „halb so breit wie
  die Bar“, weil auf dem iPad (normale Breite) die Kapsel mittig sitzt und viel schmaler ist als die halbe Bar (Fund des
  Reviews; im iPad-Simulator nicht geprüft). Sonst wird bis zu dreimal neu gemessen,
  danach meldet die View den Rahmen der ganzen Bar (`platterFallback: 1`). Dart prüft dasselbe noch einmal
  (`NativeTabBarMetrics.isFallback`): dann nimmt die ganze Bar Tipps an, und `ShellInsets` rechnen mit der ganzen
  Bar-Höhe. Ein falsches Rechteck kann so keine Tabs mehr unerreichbar machen.
- **Rückfall auf `AppTabBar`.** Kommt `onPlatformViewCreated` nicht innerhalb von 4 s, scheitert die erste
  `metrics`-Abfrage oder fehlt der Kanal (`MissingPluginException`), zeigt `MainScaffold` die D2-`AppTabBar`.
  `TabBarGeometry` bleibt im Baum, die Tabs behalten ihren Zustand. Eine Messung wird dafür nicht verlangt, weil die
  View bei offener Tastatur im `Offstage` liegt.
- Ein gescheitertes `update` wird beim nächsten Build wiederholt. Ein `didSelect`, das Dart verwirft, setzt die
  native Auswahl zurück, geprüft nach dem Frame, in dem die Shell neu gebaut hat. Sofort zurückzusetzen hätte während
  des Tab-Wechsels den alten Index schicken können. `accessibilityId` allein reicht jetzt für ein Update.
- Review (Agent, „keine kritischen Funde“): Breitenregel pro Tab und Zurücksetzen nach dem Frame übernommen. Die
  Swift-Änderung aus dem Review war zuerst nur typgeprüft; in der dritten Runde lief sie gebaut auf 27.0 und 26.0, ohne
  Hinweis auf eine unplausible Kapsel.

## Offen (aus Review und Abnahme, bewusst nicht in G1)

- **Ein Frame Verzug beim Bedecken:** Erscheint ein Overlay, gilt bis zum nächsten `update` (ein Frame plus Kanal)
  noch der schnelle Weg. Dasselbe gilt, wenn die Bar unter einem offenen Dialog zurückkommt (die Tastatur geht). Ein
  Tipp genau dann ginge an Overlay und Bar; praktisch nicht zu treffen.
- **Tipp vor dem ersten Bild nach dem Zurückkommen:** Wird die Bar wieder gezeichnet (der Kochmodus schließt), hängt
  die Engine die View erst mit dem nächsten dargestellten Bild ins Fenster. Ein Tipp davor trifft die `FlutterView`;
  Flutter ordnet ihn der Bar zu, die ihn nie bekommt. Er geht verloren, aber nicht in die schließende Route. Auf dem
  Gerät sind das ein, zwei Bilder, im Simulator bei Last 360 einige hundert ms (✕ und „Profile“ direkt
  hintereinander: 0/2). Die Erklärung ist nicht instrumentiert, aber die einzige, die zu beiden Beobachtungen passt
  (kein Tabwechsel, kein gespeicherter Schritt). Ein Ersatzweg in Dart (Tab aus der x-Position wählen, wenn UIKit
  nichts meldet) könnte doppelt auslösen und ist bewusst nicht gebaut.
- **Verzögerer mitten in einer Berührung umschalten** (`covered` wechselt, während der Finger liegt): Aus dem
  Engine-Code nicht belegbar, wie UIKit das behandelt. Schlimmstenfalls geht ein Tipp verloren oder kommt einer zu
  viel; die Bar hängt nicht. Am Gerät prüfen.
- **VoiceOver bei Bedeckung:** Auch eine teilweise Bedeckung (ein Toast im Einflug) blendet alle Tabs aus. Der
  Erfolgs-Moment blendet sie für seine 10 s aus. Das Umschalten geschieht nach dem Semantik-Update des Frames und ohne
  `layoutChanged`. Wie beim alten `interactive`, keine Verschlechterung (G6).
- **Flutter 3.47 oder neuer:** auf `UiKitView(gestureBlockingPolicy: UiKitViewGestureBlockingPolicy.doNotBlockGesture)`
  umstellen und den Griff auf den Verzögerer in `PinnedTabBar.didMoveToWindow` entfernen (siehe „Dritte Runde“).
- **Großtext-Viewer:** Die eigene `UILargeContentViewerInteraction` hat keinen Delegate. Auf dem Gerät prüfen, ob
  UIKit den Viewer für Tab-Buttons selbst zeigt; dann die Interaktion entfernen, sonst einen Delegate ergänzen, der
  Titel und Symbol des Tabs unter dem Finger liefert (Owner, OPEN-ISSUES §3).
- **Toasts:** `AvoToastHost` sitzt über dem Router und nimmt die D2-Werte (84 statt 83 pt auf iPhone 17 Pro). Bewusste
  Ausnahme bis G2/G6; dort die Messung app-weit bereitstellen.
- **Erste Messung:** Bis UIKit gemessen hat (ein, zwei Frames), gelten D2-Werte. Danach springen `ShellInsets` einmal
  um 1 pt. Auf Geräten mit höherer System-Bar (SE, iPad, ungeprüft) liegt der Inhalt so lange unter der Kapsel.
- **`scrollTabToTop`** besucht auch waagrechte, versteckte (`Offstage`) und nicht sichtbare `PageView`-Seiten (G6).
- **VoiceOver-Abtasten** im Freiraum über der Kapsel landet auf der Bar statt auf dem Inhalt (G6, am Gerät prüfen).
- **Seitenränder:** `import_status_capsule.dart:104` (12 pt) und `AccessoryDock` (16 pt) fluchten nicht mit der
  Kapsel (21 pt); `ShellInsets.tabBarSide` liefert den Messwert (G2/G4).
- **Rückfall auf `AppTabBar` gilt für die ganze Sitzung.** Antwortet die View erst nach 4 s (Debugger beim Start,
  sehr langsamer Kaltstart), bleibt es bei `AppTabBar` bis zum Neustart.
- **Nativer Rückfall bleibt stehen:** Erscheint die Kapsel erst nach den drei Messversuchen, misst die View erst bei
  der nächsten Änderung (Größe, Tabs, Textgröße) neu. Bis dahin nimmt die ganze Bar Tipps, das ist sicher.
- **Test „Zustand bleibt beim Rückfall“** belegt das nur in der Variante „antwortet nie“; bei „wirft Fehler“ passiert
  der Wechsel schon beim Aufbau.
- **Tests:** Die echte Versionserkennung (`PlatformInfo`) ist nur über `debugUseSystemTabBar` abgedeckt, iOS < 26 nur
  über einen Host, der kein iOS ist.
- **iPad, iOS 27 auf dem Gerät, Reduce Transparency:** nicht im Simulator belegt (siehe „Prüfung“). Hell und
  Kontrast sind auf iOS 27.0 im Simulator belegt.
