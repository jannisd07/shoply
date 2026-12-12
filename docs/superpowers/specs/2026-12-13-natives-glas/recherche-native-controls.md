# Recherche: echte iOS-26-Glas-Controls für die schwebende Ebene (Paket G2)

Stand 13.12.2026. Nur Lektüre, kein Build, kein Simulator. Die Tab-Bar erforscht G1. Projektstand: Flutter 3.44.8
([NACHT-2026-12-13.md](../../../finish/NACHT-2026-12-13.md)), `adaptive_platform_ui` 0.1.100 laut `pubspec.lock`,
eigenes Systemglas in `ios/Runner/LiquidGlassViewFactory.swift` (`UIGlassEffect`, `UIGlassContainerEffect`) und
`lib/presentation/widgets/common/liquid_glass_container.dart`.

Kennzeichnung: **belegt** steht nicht extra dran, jede Aussage hat einen Link. **unbelegt** heißt: nicht in einer
Quelle gefunden, nur Vermutung oder eigene Schlussfolgerung. **Code-Lektüre** heißt: aus Quellcode abgeleitet, nicht
ausprobiert.

---

## 1. UIKit in iOS 26: was ist von selbst Glas, was braucht Konfiguration?

### 1.1 Überblick je Control

| Control | Glas von selbst? | Was man tun muss | Quelle |
|---|---|---|---|
| `UIButton` | Nein | `configuration = .glass()` (Standardglas) oder `.prominentGlass()` (mit App-Tönung). Dazu gibt es `.clearGlass()` und `.prominentClearGlass()`. Alle ab iOS 26. | [Apple: glass()][btn-glass], [prominentGlass()][btn-pglass], [clearGlass()][btn-cglass], [prominentClearGlass()][btn-pcglass], [WWDC25 284][w284] |
| Eigene Ansicht | Nein | `UIVisualEffectView` mit `UIGlassEffect` (Stil `.regular` oder `.clear`). Den Effekt in einem Animationsblock setzen, damit er sich „materialisiert“; zum Entfernen `effect = nil` animieren, nicht `alpha`. Form über `cornerConfiguration` (Standard ist Kapsel, sonst fester Radius oder `containerRelative`). | [Apple: UIGlassEffect][glass], [Style][glass-style], [WWDC25 284][w284] |
| `UIGlassEffect.isInteractive` | Nein (aus) | `true` setzen: das Glas reagiert wie Systemknöpfe auf Berührung (federt, leuchtet). | [Apple: isInteractive][glass-inter], [WWDC25 284][w284], [WWDC25 219][w219] |
| `UIGlassEffect.tintColor` | Nein | Tönung setzen, die das System in eine „vibrant“ Variante umrechnet; Änderungen zusammen mit den anderen Glaseigenschaften animieren. | [Apple: tintColor][glass-tint], [WWDC25 284][w284] |
| `UIGlassContainerEffect` | Nein | Ein `UIVisualEffectView` mit Container-Effekt; die einzelnen Glasansichten kommen in dessen `contentView`. `spacing` legt fest, ab welchem Abstand sie zu verschmelzen beginnen. Der Container sorgt außerdem für eine einheitliche Anpassung aller Formen. | [Apple: UIGlassContainerEffect][container], [spacing][container-spacing], [WWDC25 284][w284] |
| `UIBarButtonItem` in `UINavigationBar`/`UIToolbar` | Ja | Das System gruppiert Knöpfe automatisch unter gemeinsamen Glashintergründen. Bild-Knöpfe teilen sich eins, Text-Knöpfe, „Fertig“/„Schließen“ und `.prominent` bekommen eigene. `.fixedSpace(0)` trennt Gruppen, `hidesSharedBackground`/`sharesBackground` steuern das Teilen, `style = .prominent` tönt den Hintergrund. Leisten-Hintergrund ist jetzt standardmäßig durchsichtig; `UIBarAppearance` oder `backgroundColor` stören das Glas. | [WWDC25 284][w284], [hidesSharedBackground][hsb], [sharesBackground][sb], [.prominent][prominent], [WWDC25 356][w356] |
| `UIMenu` (Pull-down an einem Knopf) | Ja | `button.menu` + `showsMenuAsPrimaryAction = true`. Menüs bekommen die neue Animation automatisch, Glasknöpfe „morphen“ in das Menü. | [WWDC21 10064][w21-btn], [WWDC25 284][w284], [WWDC25 219][w219] |
| `UIAlertController` | Ja (Systemmaterial) | Keine Konfiguration. Die HIG nennen Alerts als Beispiel für die `regular`-Variante; die Schrift in Alerts ist jetzt fetter und linksbündig. Aktionsblätter sollen eine Quelle haben (`sourceItem`/`sourceView`), dann erscheinen sie am auslösenden Element und ohne Abbrechen-Knopf. | [HIG Materials][hig-mat], [WWDC25 356][w356], [WWDC25 284][w284] |
| `UISegmentedControl` | Teilweise | Der „Daumen“ bekommt bei Berührung automatisch Glas. Im Ruhezustand ist das Control kein Glaselement (unbelegt, ob es in einer Toolbar anders aussieht). | [WWDC25 284][w284] |
| `UISwitch` | Teilweise | Daumen bei Berührung automatisch Glas; die Größe hat sich leicht geändert, Layouts müssen das aushalten. Laut HIG nehmen Schalter und Schieber im Inhalt beim Bedienen Glas an. | [WWDC25 284][w284], [HIG Materials][hig-mat] |
| `UISearchBar` / `UISearchController` | Nur in Systemcontainern | Auf dem iPhone wandert die Suche automatisch in die Toolbar (über `navigationItem` und `searchBarPlacementBarButtonItem`); `searchBarPlacementAllowsToolbarIntegration` (Standard `true`) verhindert das bei Bedarf. Dazu kommt ein eigener Such-Tab (`automaticallyActivatesSearch`). Ein **freistehender** `UISearchBar` außerhalb von Navigationsleiste/Toolbar: **unbelegt**, ob er Glas bekommt. Ein Forum-Thread meldet, dass `.minimal` mit Xcode 26 keinen Hintergrund mehr hat. | [WWDC25 284][w284], [searchBarPlacementAllowsToolbarIntegration][sbpati], [Forum 792691][forum-sb] |
| `UISlider` | Teilweise | Bewegt sich mit Schwung, Tick-Marken über `trackConfiguration`, Stil `.thumbless`. **Nicht verwenden** (harte Regel „keine Slider“ in CLAUDE.md). | [WWDC25 284][w284] |

### 1.2 Regeln von Apple, die für die Avo-App zählen

- Glas gehört auf die funktionale Ebene, die über dem Inhalt schwebt, nicht in den Inhalt; sparsam einsetzen, nur für
  die wichtigsten Elemente. Ausnahme: Schalter und Schieber im Inhalt werden beim Bedienen kurz zu Glas.
  ([HIG Materials][hig-mat], [WWDC25 219][w219], [WWDC25 284][w284])
- Kein Glas auf Glas. Elemente auf Glas sollen Füllungen, Transparenz und Vibrancy nutzen, kein zweites Glas.
  ([WWDC25 219][w219])
- Bei eigenen Controls das Material direkt auf das Control legen, nicht auf innere Ansichten. ([WWDC25 356][w356])
- Kleine Glaselemente wechseln je nach Hintergrund zwischen hell und dunkel, Symbole darauf wechseln mit. Ein
  `UILabel` im `contentView` wird automatisch „vibrant“. Flutter-Inhalt über einer Platform View bekommt das nicht
  (Schlussfolgerung, siehe 2.4). ([WWDC25 219][w219], [WWDC25 284][w284])
- `clear` nur über bildreichem Inhalt, mit Abdunklung (bei hellem Inhalt etwa 35 %); `regular` überall sonst.
  Beide Varianten nicht mischen. ([HIG Materials][hig-mat], [WWDC25 219][w219])
- Scroll-Kanten-Effekt: Scroll Views unter Leisten bekommen ihn automatisch; für eigene schwebende Container gibt es
  `UIScrollEdgeElementContainerInteraction`, für dichte Oberflächen den Stil `.hard`. ([WWDC25 284][w284],
  [UIScrollEdgeEffect][see])

### 1.3 Reduce Transparency, Increase Contrast, Reduce Motion

- Das Systemmaterial passt sich selbst an, ohne Code: Reduce Transparency macht das Glas milchiger und verdeckt mehr
  vom Hintergrund, Increase Contrast macht Elemente überwiegend schwarz oder weiß mit kontrastierendem Rand, Reduce
  Motion dämpft Effekte und schaltet das elastische Verhalten ab. Das gilt „überall“, wo das neue Material benutzt
  wird. ([WWDC25 219][w219])
- Die HIG ergänzen: Das Aussehen von `regular` und `clear` ändert sich auch mit der vom Nutzer gewählten
  Liquid-Glass-Darstellung in den Einstellungen. ([HIG Materials][hig-mat]) Diese Wahl („Klar“/„Getönt“) kam mit
  iOS 26.1 ([Engadget][engadget]).
- **Unbelegt:** ob ein `UIGlassEffect` in einer Flutter-Platform-View diese Anpassungen genauso bekommt wie in einer
  reinen UIKit-App. Naheliegend ist es (es ist dieselbe `UIVisualEffectView`), geprüft hat es hier niemand.
- **Folge für Flutter-Inhalt auf Glas:** Das Glas passt sich an, der Flutter-Inhalt darauf nicht. Unsere Regel
  „Reduce Transparency/Increase Contrast machen Glas deckend“ (CLAUDE.md, `AvoDesignScope.reduceTransparencyOf`)
  ersetzt das Systemglas heute durch eine deckende Flutter-Fläche. Das ist nicht Apples Verhalten (milchig bzw.
  schwarz/weiß mit Rand), aber für Flutter-Text darauf der sichere Weg (Schlussfolgerung).
- Laut Paketbeschreibung von `real_liquid_glass` gibt es in iOS 27 zusätzlich einen Transparenz-Regler
  ([pub.dev real_liquid_glass][p-real]); in Apple-Quellen nicht nachgeprüft, also **unbelegt**.

---

## 2. Flutter-Seite: was kosten Platform Views auf iOS?

### 2.1 Wie iOS Platform Views zusammensetzt

- iOS kennt nur Hybrid Composition: Die native `UIView` wird in die Ansichtshierarchie gehängt.
  ([docs.flutter.dev iOS Platform Views][fd-pv], [Hybrid-Composition.md][hc])
- Was Flutter **über** eine Platform View malt, landet in einer eigenen Overlay-Ebene. Die Engine berechnet pro Bild
  für jede Platform View höchstens **ein** Overlay-Rechteck (die Vereinigung aller Flutter-Zeichnungen darüber) und
  holt die Ebenen aus einem Pool. ([view_slicer.cc][slicer], [ios_external_view_embedder.mm][embedder])
- Code-Lektüre (Engine `master`, Dez. 2026): Jede Overlay-Ansicht ist so groß wie die ganze Flutter-Ansicht und wird
  nur auf ihr Rechteck zugeschnitten, damit sich die Textur bei Animationen nicht jedes Bild neu anlegt.
  ([FlutterPlatformViewsController.mm][pvc]) Was das an Speicher pro Overlay kostet, ist **unbelegt** (nicht gemessen).
- Für unser Muster „Flutter-Inhalt auf Systemglas“ heißt das: jede Glasfläche = 1 Platform View + 1 Overlay. Eine
  `LiquidGlassGroup` für eine ganze Knopfgruppe = 1 Platform View + 1 Overlay (Schlussfolgerung aus den Quellen oben).
- Nicht unterstützt über/um Platform Views: `ShaderMask`, `ColorFiltered`; `BackdropFilter` nur eingeschränkt.
  ([docs.flutter.dev iOS Platform Views][fd-pv])

### 2.2 Threads

- Das allgemeine Hybrid-Composition-Dokument sagt, solange eine Platform View sichtbar ist, werde die Flutter-UI auf
  dem Plattform-Thread zusammengesetzt und konkurriere dort mit anderen Aufgaben. ([Hybrid-Composition.md][hc])
- Für iOS ist das veraltet: Seit Flutter 3.27 rendert iOS (Impeller) Platform Views **ohne** Zusammenlegen von
  Raster- und Plattform-Thread ([engine PR 53826][pr53826], [Release Notes 3.27][rn327]). Im aktuellen Code gibt
  `IOSExternalViewEmbedder::SupportsDynamicThreadMerging()` `false` zurück ([embedder][embedder]); die tote
  Merge-Logik wurde im Juli 2026 entfernt (PR #189753 laut [Commit-Historie][embedder-hist]).
- Seit Flutter 3.29 läuft Dart auf iOS auf dem Haupt-Thread der App, es gibt keinen eigenen UI-Thread mehr.
  ([What's new in Flutter 3.29][fl329]) Ein Methodenkanal-Aufruf an eine Platform View wird damit auf demselben
  Thread bearbeitet, auf dem UIKit läuft. Das Paket `veneer` hat im Simulator gemessen, dass Kanal-Nachrichten im
  selben Bild ankommen wie Flutters Pixel (nur Simulator, Debug-Build). ([veneer architecture.md][veneer-arch])

### 2.3 Leistung, Scrollen, Anzahl

- Die offizielle Doku nennt keine Zahlen, nur „Performance-Abwägungen“, und schlägt vor, während Dart-Animationen ein
  Bild der nativen Ansicht als Platzhalter zu zeigen. ([docs.flutter.dev iOS Platform Views][fd-pv])
- Flutter 3.22 hat Platform Views in Scroll-Listen auf iOS deutlich verbessert: im Benchmark 50 % weniger GPU-Last,
  mittlere Bildzeit −1,66 ms (33 %), schlechteste −3,8 ms (21 %) ([What's new in Flutter 3.22][fl322]). Der Benchmark
  zeigt 4–5 Banner (320×50) gleichzeitig in einer Scroll-Liste ([PR 144745][pr144745]).
- Eine offizielle Obergrenze „so viele Platform Views pro Screen“ gibt es nicht (**unbelegt**). Eigene Faustregel,
  nicht gemessen: Platform Views nur auf der schwebenden Ebene, eine pro Glas-Gruppe, nicht in Scroll-Listen.
- Barrierefreiheit in Listen: offener Fehler #194389 (Okt. 2026) – in einer Scroll View erreicht der
  VoiceOver-Treffertest die nativen Unteransichten einer Platform View nicht (Beispiel: `UISegmentedControl` in einer
  `ListView`). ([Issue 194389][i194389])
- Semantik: Für eine Platform View legt die Engine einen Container an, dessen Barrierefreiheit die native Ansicht
  selbst liefert ([SemanticsObject.h][semobj]). Ein nativer `UIButton` bringt also sein eigenes VoiceOver-Element mit;
  liegt zusätzlich ein Flutter-Label darüber, gibt es zwei Elemente, eines muss ausgeblendet werden
  (Schlussfolgerung).

### 2.4 Berührungen (wichtig für `isInteractive`)

- Jede Platform View steckt in einer `FlutterTouchInterceptingView` mit einem verzögernden Gesture Recognizer. Flutter
  blockiert native Erkenner nach einer Richtlinie: `eager` (Standard; sobald Flutter entscheidet; nur
  `touchesBegan` ist garantiert), `waitUntilTouchesEnded` (native Erkenner sehen die ganze Folge, erkennen aber nie).
  ([FlutterPlugin.h][plugin-h])
- In Flutter **3.47** kam `doNotBlockGesture` dazu (blockiert nur nach Treffertest, ohne Gesture-Arena) und die
  Richtlinie ist pro `UiKitView` aus Dart wählbar (`gestureBlockingPolicy`). In **3.44.8** (unser Stand) gibt es beides
  nicht. ([FlutterPlugin.h 3.44.8][plugin-h-344], [FlutterPlugin.h 3.47.0][plugin-h-347],
  [platform_views.dart 3.47.0][pvs-347], [UiKitView-API][uikitview])
- `gestureRecognizers` leer (Standard): Die native Ansicht bekommt eine Berührung nur, wenn kein anderer Erkenner in
  der Arena sie beansprucht. Mit `EagerGestureRecognizer` beansprucht die Platform View alles in ihren Grenzen.
  ([UiKitView.gestureRecognizers][uikit-gr])
- `PlatformViewHitTestBehavior.transparent`: Die Platform View bekommt keine Ereignisse ([API][hittest]). Code-Lektüre
  (`rendering/platform_view.dart`, 3.44.8): Ein Pointer-Down in den Grenzen der View, das sie nicht selbst bekommen
  hat, führt zu `rejectGesture()` an die native Seite, also zum Blockieren ([platform_view.dart 3.44.8][pv-344]).
- **Folge (Code-Lektüre, nicht ausprobiert):** Unser `GlassSurface` legt das Glas mit `transparent` hin und schreibt im
  Kommentar, das Glas sehe die Berührung trotzdem („interactive highlight“). Nach dem Engine-Code oben wird die
  Berührung für die native Ansicht aber blockiert. Ob `isInteractive` dort je sichtbar reagiert, ist **unbelegt** und
  der wichtigste Punkt für den Spike. Das Inventar der Parallel-Sitzung notiert `GlassSurface` ohnehin als „nicht
  interaktiv“ ([inventar-rezepte-avo-paywall.md](inventar-rezepte-avo-paywall.md)).
- Bekannte iOS-26-Probleme mit Berührungen in Platform Views: WebView-Taps (#175099, in 3.38.6 per Hotfix behoben),
  „Durchfallen“ von Taps auf Flutter-Overlays (#179916, offen laut #175099). ([Issue 175099][i175099])
- Interaktives Glas kann über seine Grenzen hinaus leuchten. `cupertino_native_better` braucht einen Route-Observer,
  der den Glanz unter Sheets/Dialogen abschneidet und Platform Views unter Modals entfernt, sonst „blutet“ das Glas
  durch ([README cupertino_native_better][p-cnb]). Ob unser `LiquidGlassContainer` (`clipsToBounds = false`) das
  gleiche Problem hat: **unbelegt**.

### 2.5 Parameter einer laufenden Platform View ändern

- Bausteine: `UiKitView.onPlatformViewCreated(int id)` liefert die View-ID ([PlatformViewCreatedCallback][pvcc]); die
  Fabrik bekommt dieselbe ID als `viewIdentifier` ([UiKitView-API][uikitview]). Üblich ist ein Kanal je View:
  Dart `MethodChannel('name/$id')`, Swift `FlutterMethodChannel(name: "name/\(viewId)")` in `create(...)`.
  Beispiele: `cupertino_native` (`CupertinoNativeButton_\(viewId)`), `native_liquid_glass`
  (`liquid-glass-menu-view/\(viewId)`), `real_liquid_glass` (`real_liquid_glass/tab_bar_\(viewId)`)
  ([cupertino_native][p-cn], [native_liquid_glass][p-nlg], [real_liquid_glass][p-real]).
- Sauberstes gefundenes Muster: **eine** Methode `update` mit derselben Parameter-Map wie bei der Erzeugung; die
  native Seite vergleicht alt/neu und ändert nur, was anders ist (`real_liquid_glass`, `NativeTabBarPlatformView.apply`).
- Fürs Glas selbst: Tönung oder Interaktivität ändert man, indem man einen neuen `UIGlassEffect` baut und
  `effectView.effect` in `UIView.animate` setzt; Apple empfiehlt, Tönung zusammen mit den anderen Glaseigenschaften
  zu animieren ([WWDC25 284][w284]).
- Vor `onPlatformViewCreated` gibt es keinen Kanal: Aufrufe aus `didUpdateWidget` müssen bis dahin gepuffert werden
  (Schlussfolgerung; `adaptive_platform_ui`-Popup-Menü legt den Kanal genau dort an,
  `ios26_popup_menu_button.dart`).
- Heute macht unser Code das Gegenteil: `LiquidGlassContainer` erzwingt über einen `ValueKey` aus allen Parametern
  bei jeder Änderung eine **neue** native View, `LiquidGlassGroup` übernimmt geänderte Formen gar nicht
  (`liquid_glass_container.dart`, `LiquidGlassViewFactory.swift`: keine Methodenkanäle). Das ist der „bekannte Fehler“
  aus G2 Punkt 3.
- Seit Flutter 3.41 (UIScene) müssen Platform-View-Fabriken in `didInitializeImplicitFlutterEngine(_:)` registriert
  werden ([docs.flutter.dev iOS Platform Views][fd-pv]). Bei neuen Swift-Fabriken beachten.

---

## 3. pub.dev-Pakete (Quellcode gelesen)

Abgerufen am 13.12.2026 über die pub.dev-API; Quellcode aus den Archiven der jeweils neuesten Version, für
`adaptive_platform_ui` zusätzlich die lokale 0.1.100 in `~/.pub-cache/hosted/pub.dev/adaptive_platform_ui-0.1.100/`.

### 3.1 Tabelle

| Paket | Neueste Version (Datum) | Lizenz | Flutter-Minimum | Technik | Echte UIKit-Controls | Gepflegt? |
|---|---|---|---|---|---|---|
| `adaptive_platform_ui` | 1.1.0 (12.12.2026); im Projekt 0.1.100 | MIT | 1.1.0: **3.47** | `UiKitView` je Control | ja (s. 3.2) | sehr aktiv, 37 Versionen |
| `cupertino_native` | 0.1.1 (08.09.2025) | BSD-3 | 3.3 | `UiKitView` je Control, Switch per SwiftUI | ja | nein, seit Sept. 2025 still |
| `cupertino_native_better` | 2.22.1 (12.12.2026) | MIT | 3.3 | `UiKitView` je Control, viel SwiftUI über `UIHostingController`, Alerts ohne Platform View | ja | sehr aktiv, 94 Versionen |
| `native_liquid_glass` | 0.3.2 (30.11.2026) | MIT | 3.41.2 | `UiKitView`, überwiegend SwiftUI (18 von 56 Swift-Dateien) | teils (UIKit + SwiftUI) | aktiv, kleine Nutzerbasis |
| `veneer` | 0.25.7 (11.12.2026) | MIT | **3.47** | **keine** Platform View je Widget: ein Overlay über der FlutterView, Abgleich pro Bild per `dart:ffi` | ja | aktiv, vor 1.0 |
| `real_liquid_glass` | 0.3.0 (11.07.2026) | MIT | 3.27 | `UiKitView`, `UIGlassEffect` + `UIGlassContainerEffect`, Tab-Bar | nur Glas-Container, Tab-Bar | wenig |
| `uikit_liquid_glass` | 0.1.0 (29.11.2026) | MIT | 3.27 | `UiKitView`, `UIGlassEffect`, `UITabBar` | nur Glas, Tab-Bar | neu, 0 Likes |
| `liquid_glass_ios_widgets` | 0.6.1 (12.12.2026) | MIT | 3.44 | `UiKitView`, teils SwiftUI | Switch, Glas | jung, 2 Likes |
| `liquid_glass_renderer` | 1.0.0-dev.3 (27.11.2026); im Cache 0.1.1-dev.26 | Apache-2.0 | – | Flutter-Shader, braucht Impeller + Flutter GPU (Vorschau) | **nein** | aktiv |
| `liquid_glass_widgets` | 1.28.0 (11.12.2026) | MIT | 3.41 | eigener Fragment-Shader | **nein** | sehr aktiv |

Quellen: [adaptive_platform_ui][p-apu], [cupertino_native][p-cn], [cupertino_native_better][p-cnb],
[native_liquid_glass][p-nlg], [veneer][p-veneer], [real_liquid_glass][p-real], [uikit_liquid_glass][p-ulg],
[liquid_glass_ios_widgets][p-lgiw], [liquid_glass_renderer][p-lgr], [liquid_glass_widgets][p-lgw].

### 3.2 `adaptive_platform_ui` (schon Abhängigkeit)

Gelesen: `ios/Classes/*.swift` und `lib/src/widgets/ios26/*.dart` in 0.1.100, dazu das 1.1.0-Archiv.

- **Echte UIKit-Views (0.1.100), alle als `UiKitView`:** `UIButton` mit `UIButton.Configuration` inkl. `.glass()` /
  `.prominentGlass()` (`iOS26ButtonView.swift:150–186`), `UISwitch`, `UISlider`, `UISegmentedControl`, `UIButton` +
  `UIMenu` mit `showsMenuAsPrimaryAction` (`iOS26PopupMenuButtonView.swift:91–95, 146–186`), `UIAlertController`
  (in einer Platform View), `UIToolbar`, Tab-Bar, „Blur View“ (`UIBlurEffect`, **kein** Glas). In 0.1.100 kein
  `UIGlassEffect` und kein `UIGlassContainerEffect`. 1.1.0 bringt `iOS26GlassCapsuleView` (`UIGlassEffect`,
  `isInteractive`) für die iPhone-Duo-Leiste und ein natives Kontextmenü ([CHANGELOG 1.0.2][p-apu-cl]).
- **Parameter-Updates:** pro Instanz ein Kanal, dessen Name aus einem statischen Dart-Zähler kommt, nicht aus der
  View-ID (`ios26_button.dart:162–170`, ebenso Switch und Segmented Control). Button kann Stil, Text, aktiv, Farbe,
  Symbol nachträglich ändern; das Segmented Control nur den gewählten Index (`iOS26SegmentedControlView.swift:165–181`),
  neue Beschriftungen brauchen eine neue View.
- **Dynamic Type: nein.** Feste Schriftgrößen 13/15/17 pt und feste Höhen 28/36/44 pt im Button
  (`iOS26ButtonView.swift:388–412`), festes 13 pt im Segmented Control; in 1.1.0 unverändert
  (`systemFont(ofSize:)` in Button, Segmented Control, Alert). Bei AX-Größen bleibt der Text klein oder wird
  abgeschnitten (Schlussfolgerung). Verstößt gegen unsere Regel „Text nie in fester Höhe, Dynamic Type bis AX5“.
- **Eigener Unterbau über Systemglas:** Der Alert fügt dem `UIAlertController` eine eigene `UIBlurEffect`-Ansicht und
  28 pt Eckradius hinzu (`iOS26AlertDialogView.swift:178–203`, in 1.1.0 noch da). Die Toolbar setzt in 0.1.100 eine
  `UIToolbarAppearance` mit Blur und 80 % Hintergrundfarbe (`iOS26ToolbarPlatformView.swift:66–87`). Apple sagt
  ausdrücklich, dass solche Hintergründe das Glas stören ([WWDC25 284][w284]). Wie stark das sichtbar ist:
  **unbelegt**.
- **Upgrade-Hürde:** 1.1.0 verlangt Flutter 3.47 / Dart 3.12 und stellt auf die ausgelagerten Pakete `material_ui` und
  `cupertino_ui` um ([CHANGELOG 1.1.0][p-apu-cl]); wir sind auf 3.44.8. Unser `^0.1.99` zieht 1.x ohnehin nicht.
- **Taugt für:** Pull-down-Menü (echtes `UIMenu`) ja; Alert technisch ja, aber mit eigenem Blur; Knöpfe nur ohne
  große Schrift; Segmented Control nein (feste Schrift, Beschriftung nicht änderbar); Switch brauchbar; freistehende
  Suche gibt es nicht (nur Such-Tab in der Tab-Bar).

### 3.3 `cupertino_native`

- Serverpod, BSD-3. Das README nennt es selbst einen Proof of Concept und einen Startpunkt, kein fertiges Paket
  ([README][p-cn]). Seit 0.1.1 (Sept. 2025) keine Version mehr.
- Controls: Slider, Switch (SwiftUI), Segmented Control, Icon, Pull-down-Menü (`UIMenu`), Button
  (`UIButton.Configuration` inkl. Glas), Tab-Bar. Kanal je View-ID, `getIntrinsicSize` für die Größe. Kein Alert,
  keine Suche, kein Glas-Container.
- Der Popup-Menü-Code von `adaptive_platform_ui` ist fast gleich aufgebaut (gleiche Parameternamen wie `sfSymbols`,
  `isDivider`); wer von wem übernommen hat, ist **unbelegt**.

### 3.4 `cupertino_native_better`

- MIT, Fork-Linie von `cupertino_native`, das vollständigste UIKit/SwiftUI-Paket: Buttons mit Glasstilen,
  `CNGlassButtonGroup` (SwiftUI `GlassEffectContainer`, Knöpfe teilen ein Glas), `LiquidGlassContainer`
  (`UIGlassEffect`), Pull-down und Pop-up (`UIMenu`), Kontextmenü (`UIContextMenuInteraction`), `CNSearchBar`
  (SwiftUI-Suchfeld mit `.glassEffect` in `UIHostingController`), Segmented Control, Toolbar, Scroll-Kanten-Effekt,
  Alerts über einen Manager, der den `UIAlertController` vom obersten View Controller zeigt (**ohne** Platform View,
  `CNAlertManager.swift`). ([README][p-cnb])
- Zeigt die Schattenseiten: Route-Observer nötig, damit Glas nicht über Modals leuchtet und Platform Views unter
  Sheets entfernt werden ([README][p-cnb]).
- Groß (140 Swift-Dateien), mischt UIKit und SwiftUI. Als Nachschlagewerk für den Spike gut, als Abhängigkeit
  schwer (Schlussfolgerung).

### 3.5 `veneer` (anderer Ansatz)

- Keine Platform View pro Widget: **eine** durchsichtige Ansicht über der FlutterView; Widgets melden Anker, pro Bild
  gehen alle Rechtecke in einem synchronen `dart:ffi`-Aufruf an UIKit. Glasformen derselben Gruppe teilen einen
  `UIGlassContainerEffect` und verschmelzen auch über Widget-Grenzen. ([architecture.md][veneer-arch])
- Messung nur im Simulator (iOS 27, Debug): Versatz Glas/Flutter beim Scrollen im Median 0,17 pt; Anwenden im
  Mittel 0,07 ms für 10 Formen. Messungen auf echten Geräten fehlen. ([architecture.md][veneer-arch])
- Grenzen laut README: natives Glas liegt immer über Flutter-Inhalt, also muss der Inhalt darauf nativ sein;
  VoiceOver nicht geprüft; Toolbars noch nicht nativ; Flutter 3.47 nötig. ([README][p-veneer])
- Für uns jetzt zu früh, aber der Ansatz löst genau die Overlay- und Verschmelzungsfrage. Merkposten für später.

### 3.6 Shader-Pakete (`liquid_glass_renderer`, `liquid_glass_widgets`)

- Zeichnen Glas mit Flutter-Shadern, kein UIKit. `liquid_glass_renderer` braucht für volles Glas Impeller und das
  Flutter-GPU-API (noch Vorschau) ([README][p-lgr]); `liquid_glass_widgets` wirbt mit eigenen Messwerten und
  Barrierefreiheit (Herstellerangaben, nicht geprüft) ([README][p-lgw]).
- Erfüllen das G2-Ziel „echtes Systemglas“ nicht. Die frühere Abhängigkeit `liquid_glass_renderer` wurde laut
  `pubspec.yaml` schon entfernt.

---

## 4. Empfehlung für die Avo-App

Rahmen: 16-GB-Mac (jede Swift-Änderung heißt nativer Neubau, kein Hot Reload), Mutter als Zielnutzerin (große
Schrift, nichts darf hängen, vertraute iOS-Bedienung), Glas nur auf der schwebenden Ebene, Dynamic Type bis AX5,
Treffer ab 44 pt.

### 4.1 Grundsatz

1. **Eigene kleine Swift-Schicht behalten und reparieren, kein großes Paket einbauen.** Wir haben schon
   `UIGlassEffect` und `UIGlassContainerEffect` (`LiquidGlassViewFactory.swift`). `adaptive_platform_ui` 0.1.x kann
   kein Dynamic Type und legt eigene Hintergründe über Systemglas, 1.x braucht Flutter 3.47; `cupertino_native_better`
   ist sehr groß; `veneer` ist vor 1.0. (Begründung: 3.2–3.5)
2. **Parameter per Kanal aktualisieren statt neu erzeugen:** `onPlatformViewCreated` → Kanal je View-ID, eine
   Methode `update` mit der vollen Map, nativ diffen, neuen `UIGlassEffect` in `UIView.animate` setzen. Für
   `LiquidGlassGroup` auch die Formen (Rechtecke) nachführen. (2.5)
3. **Eine Platform View pro schwebender Gruppe, nicht pro Knopf.** Eine Gruppe = 1 View + 1 Overlay und verschmilzt
   wie bei Apple; einzelne Views verschmelzen nie. (2.1, [WWDC25 284][w284])
4. **Keine Platform Views in Scroll-Listen.** Kosten pro Bild, VoiceOver-Fehler #194389, Apple will dort ohnehin kein
   Glas. (2.3, 1.2)
5. **Alerts und Menüs nativ zeigen, ohne Platform View, wo das geht** (Alert über den View Controller); das ist
   billig und so „Apple“ wie möglich.

### 4.2 Je Control-Art

| Control-Art (Avo-Baustein) | Empfehlung | Warum |
|---|---|---|
| Schwebende Icon-Knöpfe und Knopfgruppen (`GlassIconButton`, `GlassToolbar`, Gruppen wie „Gespeichert + Mehr“) | **Flutter-Inhalt auf Systemglas**, eine `LiquidGlassGroup` je Gruppe; Glas zunächst nicht interaktiv. `UIButton.glass()` nur, falls der Spike zeigt, dass Flutter-Symbole auf interaktivem Glas falsch wirken. | Unsere Symbole sind eigene Vektoren (`AvoIcons`), keine SF Symbols; `UIButton` bräuchte Bild-Assets. Dynamic Type, 44 pt und VoiceOver bleiben in Flutter. Weniger Platform Views. Nachteil: keine Vibrancy, kein Hell/Dunkel-Wechsel der Symbole, und ob `isInteractive` mit Flutter-Inhalt überhaupt funktioniert, ist offen (2.4). |
| Knopf, der ein Menü öffnet (`AvoMenu`) | **System:** `UIButton` mit `.glass()` + `UIMenu` (`showsMenuAsPrimaryAction`) als Platform View; Symbol als Template-Bild aus unserem Pfad oder SF Symbol „ellipsis“. | Menü-Morph aus dem Glasknopf, Systemmenü mit Dynamic Type und VoiceOver kommen von iOS ([WWDC25 284][w284], [WWDC21 10064][w21-btn]). Ein Menü ist das stärkste „sieht aus wie Apple“-Signal. Offen: Verschmilzt so ein Knopf mit einer Nachbar-Gruppe? (Spike) |
| Bestätigungs-Alert (`showAvoConfirm`, `showModuleOffAlert`) | **System:** `UIAlertController`, über einen Kanal vom FlutterViewController präsentiert, **ohne** Platform View, ohne eigene Hintergründe. | Systemglas, Schrift, Dynamic Type, VoiceOver und Reduce Transparency kommen von iOS; kostet keine Platform View ([HIG Materials][hig-mat], [WWDC25 356][w356]). Vorbild: `CNAlertManager` in `cupertino_native_better`. Nicht den Alert von `adaptive_platform_ui` nehmen (eigener Blur, 3.2). |
| Schwebender Hauptknopf mit Text (`AppButton` auf Glas, getönt) | **Flutter-Inhalt auf getöntem Systemglas** (`tintColor`). | Text muss bis AX5 wachsen; ein nativer `UIButton` müsste seine Größe an Flutter melden (`getIntrinsicSize`-Rundreise wie in `cupertino_native`), das ist fehleranfällig. Prominent-Optik über Tönung ist laut Apple der richtige Weg ([WWDC25 284][w284]). |
| Segmented Control (`AppSegmentedControl`) | **Flutter** wie heute. | Apples Control ist im Ruhezustand kein Glas, nur der Daumen beim Ziehen ([WWDC25 284][w284]). Bekannte Pakete haben feste 13 pt (3.2). Liegt meist im Inhalt. Optional später: Glas-Daumen beim Ziehen in Flutter nachahmen. |
| Schalter | **Flutter** wie heute. | Sitzt in Einstellungszeilen, also im Inhalt und in Scroll-Listen (2.3). Glas nur beim Bedienen ([HIG Materials][hig-mat]). Lücke: der Glas-Daumen beim Ziehen fehlt. |
| Suche (`SearchField`) | **Flutter-Textfeld auf Systemglas-Kapsel.** | Apples Suche unten gibt es nur in `UINavigationController`/`UITabBarController` ([WWDC25 284][w284]); ein freistehender `UISearchBar` mit Glas ist unbelegt ([Forum 792691][forum-sb]). Tastatur, Eingabe und Dynamic Type bleiben in Flutter. |
| Toast (`AvoToast`) | Flutter, deckend oder nicht interaktives Systemglas; keine eigene Platform View nötig. | Kurzlebig, liegt oft über Inhalt; jede zusätzliche Platform View kostet ein Overlay. |
| Slider | **Nie.** | Harte Regel in CLAUDE.md. |

### 4.3 Reihenfolge

1. Spike (Abschnitt unten), am besten auf echtem Gerät, mit `integration_test/perf/` vorher und nachher.
2. `update`-Kanal für `LiquidGlassContainer` und `LiquidGlassGroup` (behebt den bekannten Fehler, ohne Optik-Risiko).
3. Nativer Alert-Presenter (klein, kein Platform View).
4. Menü-Knopf `UIButton.glass()` + `UIMenu`.
5. Toolbars auf eine Gruppe je Cluster umstellen.
6. Flutter 3.47 prüfen, falls der Spike zeigt, dass `doNotBlockGesture` für interaktives Glas nötig ist.

---

## Offene Fragen für einen Spike

1. **Interaktives Glas unter Flutter-Inhalt:** Reagiert `UIGlassEffect.isInteractive` in `GlassSurface` mit
   `hitTestBehavior: transparent` überhaupt? Erwartung nach Code-Lektüre: nein (2.4). Varianten testen: `opaque` +
   `EagerGestureRecognizer`, Flutter-Inhalt in `IgnorePointer`, Tap kommt per Kanal zurück; 3.44.8 mit `eager` und
   `waitUntilTouchesEnded` (nativ bei der Registrierung), 3.47 mit `doNotBlockGesture`.
2. **Sieht es richtig aus?** Wenn das Glas beim Tippen federt, bleibt Flutter-Inhalt darauf stehen. Direkt neben
   `UIButton.glass()` und Apples Apps vergleichen (Video, langsam).
3. **Glanz über Grenzen:** Wird der Glanz von interaktivem Glas von Flutters Clip abgeschnitten, oder leuchtet er über
   Sheets, Dialoge und die nächste Seite (wie bei `cupertino_native_better`)?
4. **`update` statt `ValueKey`:** Tönung und aktiv/inaktiv per Kanal und `UIView.animate` ändern. Flackert es? Wie
   sieht der Übergang aus im Vergleich zur Neuerzeugung?
5. **Gruppen in Bewegung:** `LiquidGlassGroup` mit Formen, die sich animieren (Knopf kommt dazu, Titel überblendet):
   reicht ein Kanalaufruf pro Bild, landet er im selben Bild (veneer sagt ja, nur Simulator)?
6. **Kosten messen:** 2, 4 und 8 sichtbare Glasflächen; Bildzeiten (ProMotion-Gerät, Release) und Speicher der
   Overlay-Ebenen in Instruments. Ab wann wird es spürbar?
7. **`UIButton.glass()` in unserem Container:** Verschmilzt ein nativer Glasknopf als Kind von
   `UIGlassContainerEffect` mit den anderen Formen der Gruppe?
8. **Menü:** `UIMenu` aus einem `UIButton.glass()` in einer Platform View: kommt die Morph-Animation, stimmen
   Dynamic Type (AX5) und VoiceOver, schließt das Menü sauber bei Seitenwechsel?
9. **Alert:** `UIAlertController` vom FlutterViewController: Glas, AX5, VoiceOver, Verhalten bei laufender Navigation
   und mehreren Alerts nacheinander; Vergleich mit dem heutigen `CupertinoAlertDialog`.
10. **Segmented Control und Schalter nativ:** Wachsen sie mit Dynamic Type, welche Größe haben sie in iOS 26 genau?
    (unbelegt)
11. **Freistehender `UISearchBar` in iOS 26:** bekommt er Glas? (unbelegt)
12. **Barrierefreiheit des Systemglases:** Wie sieht Systemglas mit Reduce Transparency und Increase Contrast aus,
    verglichen mit unserer deckenden Ersatzfläche? Behalten wir die Regel „deckend“ oder lassen wir das Glas sich
    selbst anpassen und passen nur den Flutter-Inhalt an?
13. **Liquid-Glass-Einstellung „Getönt“ (iOS 26.1) und der iOS-27-Regler** (unbelegt): Was passiert mit Flutter-Text
    auf Glas?
14. **VoiceOver:** Doppelte Elemente vermeiden (natives Element aus, Flutter-Semantik an, oder umgekehrt); Fehler
    #194389 betrifft nur Scroll-Listen, trotzdem auf der schwebenden Ebene gegenprüfen.
15. **Flutter 3.47:** Was kostet das Upgrade (Aufteilung in `material_ui`/`cupertino_ui` laut `adaptive_platform_ui`),
    und brauchen wir es für `doNotBlockGesture`?

---

## Quellen

[w284]: https://developer.apple.com/videos/play/wwdc2025/284/
[w219]: https://developer.apple.com/videos/play/wwdc2025/219/
[w356]: https://developer.apple.com/videos/play/wwdc2025/356/
[w21-btn]: https://developer.apple.com/videos/play/wwdc2021/10064/
[glass]: https://developer.apple.com/documentation/uikit/uiglasseffect
[glass-style]: https://developer.apple.com/documentation/uikit/uiglasseffect/style
[glass-inter]: https://developer.apple.com/documentation/uikit/uiglasseffect/isinteractive
[glass-tint]: https://developer.apple.com/documentation/uikit/uiglasseffect/tintcolor
[container]: https://developer.apple.com/documentation/uikit/uiglasscontainereffect
[container-spacing]: https://developer.apple.com/documentation/uikit/uiglasscontainereffect/spacing
[btn-glass]: https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct/glass()
[btn-pglass]: https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct/prominentglass()
[btn-cglass]: https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct/clearglass()
[btn-pcglass]: https://developer.apple.com/documentation/uikit/uibutton/configuration-swift.struct/prominentclearglass()
[hsb]: https://developer.apple.com/documentation/uikit/uibarbuttonitem/hidessharedbackground
[sb]: https://developer.apple.com/documentation/uikit/uibarbuttonitem/sharesbackground
[prominent]: https://developer.apple.com/documentation/uikit/uibarbuttonitem/style-swift.enum/prominent
[sbpati]: https://developer.apple.com/documentation/uikit/uinavigationitem/searchbarplacementallowstoolbarintegration
[see]: https://developer.apple.com/documentation/uikit/uiscrolledgeeffect
[hig-mat]: https://developer.apple.com/design/human-interface-guidelines/materials
[forum-sb]: https://developer.apple.com/forums/thread/792691
[engadget]: https://www.engadget.com/mobile/smartphones/how-to-adjust-the-liquid-glass-effect-in-ios-261-203634681.html
[fd-pv]: https://docs.flutter.dev/platform-integration/ios/platform-views
[hc]: https://github.com/flutter/flutter/blob/master/docs/platforms/Hybrid-Composition.md
[slicer]: https://github.com/flutter/flutter/blob/master/engine/src/flutter/flow/view_slicer.cc
[embedder]: https://github.com/flutter/flutter/blob/master/engine/src/flutter/shell/platform/darwin/ios/ios_external_view_embedder.mm
[embedder-hist]: https://github.com/flutter/flutter/commits/master/engine/src/flutter/shell/platform/darwin/ios/ios_external_view_embedder.mm
[pvc]: https://github.com/flutter/flutter/blob/master/engine/src/flutter/shell/platform/darwin/ios/framework/Source/FlutterPlatformViewsController.mm
[semobj]: https://github.com/flutter/flutter/blob/master/engine/src/flutter/shell/platform/darwin/ios/framework/Source/SemanticsObject.h
[plugin-h]: https://github.com/flutter/flutter/blob/master/engine/src/flutter/shell/platform/darwin/ios/framework/Headers/FlutterPlugin.h
[plugin-h-344]: https://github.com/flutter/flutter/blob/3.44.8/engine/src/flutter/shell/platform/darwin/ios/framework/Headers/FlutterPlugin.h
[plugin-h-347]: https://github.com/flutter/flutter/blob/3.47.0/engine/src/flutter/shell/platform/darwin/ios/framework/Headers/FlutterPlugin.h
[pvs-347]: https://github.com/flutter/flutter/blob/3.47.0/packages/flutter/lib/src/services/platform_views.dart
[pv-344]: https://github.com/flutter/flutter/blob/3.44.8/packages/flutter/lib/src/rendering/platform_view.dart
[pr53826]: https://github.com/flutter/engine/pull/53826
[rn327]: https://docs.flutter.dev/release/release-notes/release-notes-3.27.0
[fl322]: https://flutter.dev/blog/whats-new-in-flutter-3-22
[fl329]: https://flutter.dev/blog/whats-new-in-flutter-3-29
[pr144745]: https://github.com/flutter/flutter/pull/144745
[i194389]: https://github.com/flutter/flutter/issues/194389
[i175099]: https://github.com/flutter/flutter/issues/175099
[uikitview]: https://api.flutter.dev/flutter/widgets/UiKitView-class.html
[uikit-gr]: https://api.flutter.dev/flutter/widgets/UiKitView/gestureRecognizers.html
[hittest]: https://api.flutter.dev/flutter/rendering/PlatformViewHitTestBehavior.html
[pvcc]: https://api.flutter.dev/flutter/services/PlatformViewCreatedCallback.html
[p-apu]: https://pub.dev/packages/adaptive_platform_ui
[p-apu-cl]: https://pub.dev/packages/adaptive_platform_ui/changelog
[p-cn]: https://pub.dev/packages/cupertino_native
[p-cnb]: https://pub.dev/packages/cupertino_native_better
[p-nlg]: https://pub.dev/packages/native_liquid_glass
[p-veneer]: https://pub.dev/packages/veneer
[veneer-arch]: https://github.com/troyvnit/veneer/blob/main/doc/architecture.md
[p-real]: https://pub.dev/packages/real_liquid_glass
[p-ulg]: https://pub.dev/packages/uikit_liquid_glass
[p-lgiw]: https://pub.dev/packages/liquid_glass_ios_widgets
[p-lgr]: https://pub.dev/packages/liquid_glass_renderer
[p-lgw]: https://pub.dev/packages/liquid_glass_widgets

Lokaler Quellcode: `~/.pub-cache/hosted/pub.dev/adaptive_platform_ui-0.1.100/ios/Classes/` und
`.../lib/src/widgets/ios26/`; die übrigen Pakete als pub.dev-Archive der genannten Versionen (nicht ins Repo
übernommen).
