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
   Eingriff in die Screens: die Shell nimmt den `PrimaryScrollController` der obersten Route, sonst die erste senkrechte
   Scroll-Ansicht. Ist schon oben, geht der Tipp zur Startadresse des Tabs.
10. **Keine Haptik beim Tab-Wechsel** (Konzept 00 §11, Apple macht es auch nicht).
11. **Vollbild-Routen bleiben, wie sie sind:** alles auf dem Root-Navigator (Einkaufsmodus, Editoren, Paywall, Rezept
    hinzufügen …) deckt die Bar ab, beim Zurück-Wischen gleitet sie mit der Shell zurück (wie
    `hidesBottomBarWhenPushed`). Seiten im Tab (Listen-Detail mit Zubehör über der Bar, Kalorien, Angebote, Verlauf)
    behalten die Bar wie heute; welche Seite Vollbild ist, entscheidet das D2-Konzept, nicht G1.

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
Leiste), keine pro Listenzeile. Messung auf Gerät mit `flutter run --profile` steht aus (Owner, siehe OPEN-ISSUES).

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
| Dart → nativ | `select` | Index, setzt die Auswahl ohne Tipp |
| Dart → nativ | `metrics` | gibt die Maße unten zurück |
| nativ → Dart | `didSelect` | Index, auch für den schon gewählten Tab |
| nativ → Dart | `metrics` | `height` (ganze View inkl. 14 pt Luft), `width`, `barHeight`, `platterLeft/Top/Right/Bottom` (ruhende Kapsel), `safeBottom` – nur wenn sich Breite, Höhe, Safe Area oder Textgröße ändern |

Dart: `NativeTabBar` (`lib/presentation/widgets/design/native_tab_bar.dart`) gibt der View die gemeldete Höhe und
lässt Treffer außerhalb der Kapsel an Flutter durch. `MainScaffold` legt die Maße als `TabBarGeometry` über die Tabs.

## Prüfung

_(wird gefüllt)_
