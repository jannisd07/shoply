# Natives Glas für alles Schwebende (Paket G2): Inventar und Ausgangslage

Stand 13.12.2026, 00:41 Uhr. Vorbereitet von Dirigent A, während G1 lief (Nachtdatei G2 Punkt 1: „Inventar darf
sofort starten“). Fünf Agents haben nur Code gelesen. Sie haben nichts gebaut und keinen Simulator benutzt, weil G1
und G4 die Simulatoren belegt hatten. **Die Screenshots fehlen noch**; die G2-Sitzung macht sie in ihrer ersten
Simulator-Runde. **Die Entscheidungen je Baustein trifft die G2-Sitzung** nach dem G1-Spike und ihrem eigenen Spike
und schreibt sie unten unter „Entscheidungen der Nacht“.

## Belege (Unterordner `2026-12-13-natives-glas/`)

| Datei | Inhalt |
|---|---|
| [`inventar-bausteine.md`](2026-12-13-natives-glas/inventar-bausteine.md) | Jeder Baustein in `widgets/design/`, `liquid_glass_container.dart`, Swift: Klasse, Parameter, Empfehlung, Aufwand. Dazu der F3-Parameterfehler mit Fix, Platform Views je Screen, Barrierefreiheit, alle 7 F11-Punkte mit Datei:Zeile, 15 Spike-Fragen |
| [`inventar-einkauf.md`](2026-12-13-natives-glas/inventar-einkauf.md) | Listen, Einkaufsmodus, Angebote, Verlauf, Deals: etwa 100 Stellen |
| [`inventar-rezepte-avo-paywall.md`](2026-12-13-natives-glas/inventar-rezepte-avo-paywall.md) | Rezepte, Editor, Kochmodus, Avo, Paywall, Tipps: etwa 100 Stellen |
| [`inventar-home-profil-rest.md`](2026-12-13-natives-glas/inventar-home-profil-rest.md) | Home, Profil und Einstellungen, Onboarding, Anmeldung, Kalorien, System: 74 Stellen |
| [`recherche-native-controls.md`](2026-12-13-natives-glas/recherche-native-controls.md) | UIKit iOS 26 (was von selbst Glas ist), Kosten von Platform Views in Flutter 3.44, Pakete (`adaptive_platform_ui`, `cupertino_native(_better)`, `veneer`, Shader-Pakete), Empfehlung je Control-Art, 15 Spike-Fragen, alles mit Quellen |

Klassen in allen Dateien: 1 = System-Control (echtes UIKit-Control als Platform View), 2 = Systemglas mit
Flutter-Inhalt, 3 = nachgebaut (nur Flutter), 4 = Glas falsch (auf Inhalt, auf Glas, auf deckendem Grund).

## Gesamtbild

- **Kein einziges System-Control in der App (Klasse 1).** Es gibt genau zwei Platform-View-Typen,
  `shoply/liquid_glass` und `shoply/liquid_glass_group` (`AppDelegate.swift:29-43`). Alles Schwebende mit Glas ist
  Klasse 2: Toolbar-Knöpfe, schwebende `AppButton`s, `AvoMenu`, Eingabekapseln, Tab-Bar. Alerts (27 Aufrufe
  `showAvoConfirm`), Schalter (`CupertinoSwitch`), Segmente, Suche und `AvoToast` sind Klasse 3.
- **Das Glas reagiert nirgends auf Berührung.** `interactive` ist nur an der Tab-Bar an. Ob das native Glas hinter
  Flutter (`hitTestBehavior: transparent`, keine `gestureRecognizers`) überhaupt Touches sieht, ist nach dem
  Engine-Code eher nein (Recherche 2.4). Spike-Frage 1.
- **Benachbarte Glasknöpfe verschmelzen nie.** `LiquidGlassGroup` (`UIGlassContainerEffect`) ist nativ gebaut, hat aber
  keinen einzigen Aufrufer und ignoriert geänderte Parameter ganz.
- **F3-Parameterfehler, genau verortet:** Swift liest Tönung, Form und `interactive` nur im `init`
  (`LiquidGlassViewFactory.swift:146-152`) und hat keinen Kanal. Dart umgeht das mit einem `ValueKey`
  (`liquid_glass_container.dart:65-71`), also mit einer neuen Platform View bei jedem Wechsel aktiv/inaktiv, bei AX
  und bei Hell/Dunkel. Fix mit Kanal `shoply/liquid_glass/<viewId>` und `update`: `inventar-bausteine.md`, Abschnitt
  „Parameter-Fehler“. `UIVisualEffectView.effect` ist `@NSCopying`; es muss ein neuer `UIGlassEffect` zugewiesen werden.
- **Glas auf deckendem Grund (Klasse 4), oft zu sehen:**
  - `ScrollEdgeFade` ist bis zur Toolbar-Mitte deckend (`glass_toolbar.dart:105-108, 128`). Der Inhalt läuft oben
    also nirgends sichtbar unter dem Glas durch.
  - Avo-Tab `_BottomEdgeFade` ist deckend bis unter die Tab-Bar (`avo_tab_screen.dart:1200ff`).
  - Paywall-Kaufleiste (`paywall_view.dart:364`), Rezept-Editor-Kopf (`recipe_editor_frame.dart:92`), angeheftete
    Rezeptsuche (`recipes_browse_home.dart:382`).
  - Onboarding: Der Hauptknopf sitzt auf allen 17 Schrittseiten auf einer deckenden Leiste
    (`onboarding_step_scaffold.dart:353, 372`).
  - `CalorieFlowScaffold` und „Eintragen“ stapeln Glas und Inhalt in einer `Column`.
- **Kein Glas, wo welches hingehört:** `AvoToast` ist eine deckende Kapsel (`undo_toast.dart:849-851`, Kommentar
  „opaque glass fallback“). Er erscheint bei jedem Abhaken und ist das häufigste schwebende Element. „Einkauf speichern“
  (`checkout_screen.dart:645`) ist deckend, das direkt davor gezeigte „Einkauf abschließen“ dagegen schwebendes Glas.
- **Deaktiviert = `Opacity(0.4)` über dem ganzen Glas-View** (`glass_icon_button.dart:70`, `:150`;
  `full_screen_editor.dart:474`). Zu sehen z. B. bei Avo „Neues Gespräch“ im leeren Chat. `AppButton` schwebend macht
  es schon richtig (`app_button.dart:299-303`).

## Echte Fehler, die ohne Spike behebbar sind (klein)

1. **„Transparenz reduzieren“ zur Laufzeit kommt nie an.** `AvoDesignScope` wartet auf den Methodenaufruf
   `reduceTransparencyChanged` (`avo_design_scope.dart:44, 64-67`). Swift schickt Änderungen aber nur auf dem
   Ereigniskanal `shoply/accessibility/events` (`AccessibilityChannel.swift:32-42`). Von Dirigent A im Code
   nachgeprüft. Fix: auf den Ereigniskanal umstellen, es gibt schon `AccessibilityChannel.watchReduceTransparency`
   (`data/services/native/accessibility_channel.dart:46-58`). Test mit gemocktem Kanal.
2. **Natives Glas folgt dem System statt dem App-Thema:** Ist die App fest dunkel und das System hell, bleibt das Glas
   hell (kein `overrideUserInterfaceStyle`, kein `brightness`-Parameter). Fix zusammen mit dem `update`-Kanal.
3. **Ungenutzter Code:** `AdaptiveGlass` (`liquid_glass_container.dart:115-168`) und `confirmDestructive`
   (`widgets/common/confirm_dialog.dart`) haben keine Aufrufer. Löschen, sobald der eigene Alert-Kanal steht.

## Widersprüche und offene Entscheidungen (die G2-Sitzung entscheidet)

- **Schwebende Icon-Knöpfe (`GlassIconButton`, `GlassButtonGroup`):** Das Bausteine-Inventar empfiehlt einen nativen
  `UIButton` mit `.glass()`/`.prominentGlass()`. Gründe: Drück-Animation, Deaktiviert-Look und Large Content Viewer
  wie im System, gleiche Kosten. Die Recherche empfiehlt Flutter-Inhalt auf einer `LiquidGlassGroup` je Gruppe. Gründe:
  `AvoIcons` sind keine SF Symbols, weniger Platform Views, Dynamic Type bleibt in Flutter. Das entscheiden die
  Spike-Fragen 1 (interaktives Glas unter Flutter), 7 (SF Symbols oder `AvoIcons`) und 7 der Recherche (verschmilzt
  ein `UIButton.glass()` in unserem Container).
- **Einig sind sich beide:** Alerts als `UIAlertController` über einen Kanal, ohne Platform View (S). Menü-Knopf
  („Mehr“) als `UIButton.glass()` + `UIMenu`. Kontextmenüs mit Vorschau aus Flutter-Zeilen bleiben `AvoMenu` auf Glas.
  `AppButton` mit Text bleibt Flutter auf Glas (AX5). `update`-Kanal statt `ValueKey`. Eine Platform View je
  schwebender Gruppe. Keine Platform Views in Scroll-Listen (Flutter-Fehler #194389, VoiceOver).
- **Schalter und Segmented Control:** Die Recherche sagt „Flutter bleibt“ (im Inhalt, in Scroll-Listen, Apples Control
  ist nur beim Ziehen Glas). Das Bausteine-Inventar sagt „`UISwitch`/`UISegmentedControl` nur nach Spike“. Ohne
  Spike-Beleg bleibt Flutter, mit begründeter Abweichung hier.
- **Pakete:** `adaptive_platform_ui` 0.1.x hat feste Schriftgrößen (kein Dynamic Type) und legt eigenen Blur über
  Alert und Toolbar. 1.x braucht Flutter 3.47 (der Mac hat 3.44.8). Die Empfehlung beider Agents: eigene kleine
  Swift-Schicht behalten und reparieren; die Pakete nur als Code-Vorlage lesen. Der Slider aus dem Paket ist verboten.

## Abstimmung mit anderen Paketen

- **G1 (native Tab-Bar):** Toast, Menü und Alerts aus Flutter können nicht über einem nativen `UITabBarController`
  liegen (Spike-Frage 11): Toast über `ShellInsets.aboveTabBar` oder nativ. Die Funde zu Hell/Dunkel, Reduce
  Transparency und dem Neuaufbau der Tab-Bar bei jeder Tastatur (`main_scaffold.dart:122`) hat Dirigent A um 00:37 an
  g1-tab-bar geschickt.
- **G4 (Hinzufügen):** Vorschlagskarten deckend (`add_suggestion_panel.dart:171`, `offer_suggestions_bar.dart:111, 290`),
  Eingabekapsel-Formwechsel per `ValueKey` (`add_item_accessory.dart:990-992`). Möglich ist Glas auf Glas beim
  Zettel-Import (`import_status_capsule.dart:103-106` über der Eingabeleiste); im Simulator prüfen.
- **G5 (Home, Profil, Onboarding):** Die deckende Onboarding-Leiste (17 Seiten). Große Titel in Profil, Einstellungen,
  Tagebuch und Gewicht wandern nicht in die Toolbar (keine `GlassToolbar` dort hat einen Titel). Uneinheitliche
  Pull-downs in Kalorien. `CalorieFlowScaffold` ohne Inhalt unter dem Glas.
- **G6 (jeder Tipp):** Uneinheitliche Langdruck-Haptik (Rezeptkarten ja, `RowActions` nein). `ContentGlass` ohne Foto
  darunter (Ersteller-Seite `recipes_library_author.dart:116, 123`, Kochmodus-Timer `cooking_mode_pages.dart:430,
  439`). Inline-Titel springen in einem Frame (F11-Überblendung).
- **Familie B (G7):** Die Avo-Lösch-Karte baut eigene Knöpfe (`avo_confirm_card.dart:305`) statt
  `AppButton.filledNeutral`/`.destructiveFilled`; steht unter „Funde für die andere Familie“.

## Vorgeschlagene Reihenfolge für die G2-Sitzung (aus Recherche 4.3, ergänzt)

1. Screenshots der Inventarstellen mit Priorität „hoch“ (hell, dunkel, AX5, Transparenz reduzieren).
2. Kleine Fehler oben (Reduce Transparency zur Laufzeit, `brightness`).
3. `update`-Kanal für `LiquidGlassContainer` und `LiquidGlassGroup`, Tests mit gemocktem Kanal.
4. Spike: interaktives Glas unter Flutter, `UIButton.glass()` in der Gruppe, Kosten bei 2, 4 und 8 Flächen, Toast über
   der G1-Tab-Bar.
5. Nativer Alert-Presenter (`showAvoConfirm`, `showModuleOffAlert`), API `Future<bool>` bleibt.
6. Menü-Knopf `UIButton.glass()` + `UIMenu`; Toolbar-Cluster als eine Gruppe je Seite.
7. Klasse-4-Stellen: `ScrollEdgeFade` nicht mehr deckend unter dem Glas, `AvoToast` auf Glas, deaktivierte Knöpfe wie
   iOS, F11-Bausteine.

## Entscheidungen der Nacht

(Schreibt die G2-Sitzung.)

## Funde aus dem Gesamttest G11 (13.12. 04:20, eingeplant von Dirigent A)

Belege unter `docs/finish/g11/` (Simulator 26.0, große Schrift, dunkel). Für G2, wenn es läuft:

- **`widgets/design/avo_menu.dart`:** Pull-down-Menüs sind im Dunkelmodus hellgraues Glas mit weißer Schrift; über
  grünen Knöpfen wird das Glas grünlich, weiße Einträge und rotes „Löschen“ haben dann zu wenig Kontrast (Bild `05`,
  auch Listen-„…“ und „Liste beitreten“). Richtung: dunkles Material im Dunkelmodus wie `UIMenu` (oder gleich `UIMenu`,
  siehe Klasse 1), Kontrast ≥ 4,5:1 auch mit Tönung aus dem Inhalt.
- **Rezept-Detail, Toolbar auf dem Foto:** weiße Symbole auf hellem Glas über hellem Foto kaum sichtbar (Bild `06`).
  Richtung: System-Glasknopf (`UIButton.Configuration.glass()`), der seine Symbolfarbe selbst wählt, oder eine
  Abdunkel-Kante oben.
- **Eingabekapsel bei AX im Dunkelmodus:** hellgraue Kapsel, grauer Platzhalter, Listentext scheint durch (Bild `08`);
  bestätigt Punkt 5 oben.
- **`screens/lists/widgets/shopping_mode_bars.dart:85–135`:** „Bildschirm bleibt an“ sieht als Glas-Kapsel in der
  Toolbar wie ein Knopf aus, Tippen tut nichts (Bild `02`). Richtung: schlichter Statustext ohne Glas (G2) oder ein
  kurzer Hinweis beim Tippen (G6).

Für G6: Einkaufsmodus nach „Einkauf speichern“ schließt sich erst nach dem Erfolgs-Moment; ein Zurück-Tipp in dem
Moment landet zwei Ebenen höher (Einkaufsmodus vorher schließen). Chip „Anderer Markt …“ bei großer Schrift
abgeschnitten (Bild `03`).
