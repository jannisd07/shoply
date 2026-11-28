# App-Datenschutz: Herleitung für Privacy Manifest und App Store Connect

Erstellt in Paket F7 (27.11.2026) aus dem Code (Worktree-Stand `1b00e22`), Grundlage für `ios/PrivacyInfo.xcprivacy`,
`ios/ShoppingListWidget/PrivacyInfo.xcprivacy`, `ios/PrivacyManifests/` und die Tabelle „App-Datenschutz“ in
[`OWNER.md`](OWNER.md) §8. Stand nach F7: Die Manifeste aus 2.5 sind eingebaut; zusätzlich bettet der Podfile-Hook
Manifeste in `package_info_plus` (C617.1) und `file_picker` (3B52.1) ein, wenn Flutter ohne Swift Package Manager baut;
HealthKit fragt keine Leserechte mehr an. Zeilennummern können seitdem gewandert sein. Bei einem neuen Plugin, einer
neuen Tabelle oder einem neuen Empfänger diese Datei, das Manifest und die ASC-Angaben gemeinsam anpassen.
Pfade relativ zum Repo, Plugin-Pfade relativ zu `~/.pub-cache/hosted/pub.dev/`. „unsicher“ = nicht vollständig
belegbar, Grund steht dabei.

Grundlagen:
- App-Manifest liegt in `ios/PrivacyInfo.xcprivacy`, Gruppe „Runner-Root“ (`ios/Runner.xcodeproj/project.pbxproj:213-216`), Ressource
  des Runner-Targets (`project.pbxproj:418`). Hinweis: `docs/finish/PLAN.md:98` nennt fälschlich `ios/Runner/PrivacyInfo.xcprivacy`.
- Plugin-Einbindung: Swift Package Manager **und** CocoaPods gemischt. Pods laut `ios/Podfile.lock`: adaptive_platform_ui,
  connectivity_plus, pdfx, permission_handler_apple, ReachabilitySwift, share_plus, sign_in_with_apple (dynamische Frameworks,
  `ios/Podfile:31` `use_frameworks!`). Alle übrigen Plugins über `FlutterGeneratedPluginSwiftPackage`, **statisch** in das
  Runner-Binary gelinkt (`ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift:15`, `type: .static`).
  Deren API-Nutzung steckt also im Runner-Binary; ihre Manifeste kommen als Ressourcen-Bundles mit.
- Plugin-Versionen aus `pubspec.lock` = `.flutter-plugins-dependencies` (die lokale Änderung an `pubspec.lock` betrifft nur reine
  Dart-Pakete wie intl/meta/matcher, keine iOS-Plugins).
- Firebase/Google-SDK-Manifeste gelesen aus dem DerivedData-Checkout `Runner-bwvjnawxtkolslakwrbswgcgscrj` (firebase-ios-sdk 12.17.0,
  GoogleSignIn 8.0.0). `ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved` verlangt firebase-ios-sdk 12.19.3,
  googleappmeasurement 12.19.2, GoogleSignIn 8.0.0: **unsicher**, ob sich die Firebase-Manifeste zwischen 12.17 und 12.19 geändert haben.

---

## 1. Required-Reason-APIs je Binary

### 1.1 Runner-App, eigener Swift-Code (`ios/Runner/**/*.swift`)

| API | Beleg | Kategorie / Grund |
|---|---|---|
| `UserDefaults(suiteName: "group.com.shoply.app")` | `ios/Runner/AppDelegate.swift:11`, `:108`, `:139`, `:158`, `:193`, `:216`, `:243`; `ios/Runner/AppIntents.swift:13`, `:17` | UserDefaults **1C8F.1** (App Group, geteilt mit Widget) |
| `UserDefaults.standard` | im eigenen Swift-Code **nicht** vorhanden | (CA92.1 kommt von statisch gelinkten Plugins, s. 1.2) |
| Datei-Zeitstempel (`attributesOfItem`, `creationDate`, `modificationDate`, `URLResourceKey`) | nicht vorhanden | – |
| `systemUptime` / `mach_absolute_time` | nicht vorhanden. `CACurrentMediaTime()` in `ios/Runner/NativeChannels/VoiceChannel.swift:307` steht **nicht** auf Apples Liste | – |
| Speicherplatz (`volumeAvailableCapacity…`, `NSFileSystemFreeSize`, `statfs`) | nicht vorhanden | – |
| Aktive Tastaturen (`activeInputModes`) | nicht vorhanden | – |

Dart-Code (`lib/`): kein `File.stat`/`lastModified`/`FileStat` gefunden. Die Dart-VM steckt in `Flutter.framework`, das ein eigenes
Manifest mitbringt (Flutter 3.44.8: FileTimestamp 0A2A.1 + C617.1, SystemBootTime 35F9.1;
`~/Documents/flutter2/bin/cache/artifacts/engine/ios-release/Flutter.xcframework/ios-arm64/Flutter.framework/PrivacyInfo.xcprivacy`).

### 1.2 Plugins (Versionen aus `pubspec.lock`)

| Plugin | Version | Einbindung | eigenes Manifest gebündelt? | Required-Reason-API im nativen Code | Folge |
|---|---|---|---|---|---|
| adaptive_platform_ui | 0.1.100 | Pod (dyn.) | **nein** | keine gefunden | ok |
| app_links | 6.4.1 | SPM | ja (keine API-Einträge) | keine | ok |
| connectivity_plus | 5.0.2 | Pod (dyn.) | **nein**: `ios/PrivacyInfo.xcprivacy` liegt im Paket, der Podspec bündelt es nicht (`connectivity_plus-5.0.2/ios/connectivity_plus.podspec`, kein `resource_bundles`) | keine; Abhängigkeit ReachabilitySwift 5.2.4 bündelt eigenes (leeres) Manifest | ok |
| file_picker | 8.3.7 | SPM | ja, aber **ohne** API-Eintrag | `attributesOfItemAtPath:` auf vom Nutzer gewählte Dateien (`file_picker-8.3.7/ios/file_picker/Sources/file_picker/FileUtils.m:92`) | App-Manifest braucht FileTimestamp **3B52.1** (Abhängigkeit DKImagePickerController deklariert 3B52.1 selbst) |
| firebase_analytics | 12.0.4 | SPM | **nein** (Google: GoogleAppMeasurement bringt bewusst kein Manifest, Support-Artikel „Prepare for Apple's App Store data-disclosure requirements“) | Plugin-Code keine; GoogleAppMeasurement-Binary nicht prüfbar (statisches Archiv, enthält `initWithSuiteName:`, `identifierForVendor`, `sysctl`) | Datentypen von GA muss das **App-Manifest** deklarieren (Abschnitt 2) |
| firebase_core | 4.2.1 | SPM | nein (Plugin); FirebaseCore-SDK hat Manifest (UserDefaults CA92.1) | keine | ok |
| firebase_messaging | 16.0.4 | SPM | ja (UserDefaults CA92.1) | – | ok |
| flutter_local_notifications | 19.5.0 | SPM | ja (UserDefaults CA92.1) | – | ok |
| geocoding_ios | 3.1.0 | SPM | ja (keine API-Einträge) | keine | ok |
| geolocator_apple | 2.3.14 | SPM | ja (keine API-Einträge) | keine | ok |
| google_sign_in_ios | 5.9.0 | SPM | ja (leer); GoogleSignIn 8.0.0 hat eigenes Manifest mit Datentypen (s. 2.4) | – | ok |
| image_picker_ios | 0.8.13+1 | SPM | ja (keine API-Einträge) | keine | ok |
| in_app_purchase_storekit | 0.4.6+1 | SPM | ja (keine API-Einträge) | keine | ok |
| in_app_review | 2.0.11 | SPM | ja (keine API-Einträge) | keine | ok |
| integration_test | SDK | SPM | nein | – | Dev-Abhängigkeit (`.flutter-plugins-dependencies`: `dev_dependency: true`), im Release-Build nicht enthalten (unsicher, nicht im Archiv geprüft) |
| package_info_plus | 9.0.0 | SPM | ja, aber **ohne** API-Eintrag | `attributesOfItemAtPath:` + `NSFileCreationDate`/`fileModificationDate` auf Documents-Ordner und App-Bundle (`package_info_plus-9.0.0/ios/package_info_plus/Sources/package_info_plus/FPPPackageInfoPlusPlugin.m:58`, `:64`, `:69`) | App-Manifest braucht FileTimestamp **C617.1** |
| path_provider_foundation | 2.4.2 | SPM | ja (keine API-Einträge) | keine | ok |
| pdfx | 2.9.2 | Pod (dyn.) | **nein** | keine gefunden | ok |
| permission_handler_apple | 9.4.7 | Pod (dyn.) | ja, über `resource_bundles` (`permission_handler_apple.podspec:21`; UserDefaults 1C8F.1) | – | ok |
| share_plus | 7.2.2 | Pod (dyn., eigenes `share_plus.framework`) | **nein**: Datei liegt im Paket, Podspec bündelt sie nicht | `attributesOfItemAtPath:` (`share_plus-7.2.2/ios/Classes/FPPSharePlusPlugin.m:210-211`, Dateigröße für die Vorschau) | **Risiko ITMS-91053** für `Frameworks/share_plus.framework`: das Framework selbst deklariert FileTimestamp nicht (unsicher, ob Apple das App-Manifest als Deckung zählt) |
| shared_preferences_foundation | 2.5.4 | SPM | ja (UserDefaults 1C8F.1) | nutzt `UserDefaults.standard` (`…/SharedPreferencesPlugin.swift:36`) | inhaltlich CA92.1; App-Manifest CA92.1 deckt es ab |
| sign_in_with_apple | 7.0.1 | Pod (dyn.) | **nein** | keine gefunden | ok |
| sqflite_darwin | 2.4.2 | SPM | ja (keine API-Einträge) | keine | ok |
| url_launcher_ios | 6.3.4 | SPM | ja (keine API-Einträge) | keine | ok |
| wakelock_plus | 1.4.0 | SPM | ja (keine API-Einträge) | keine | ok |

**Ohne eigenes gebündeltes Manifest:** adaptive_platform_ui, connectivity_plus, firebase_analytics, firebase_core (Plugin-Hülle), pdfx,
share_plus, sign_in_with_apple, integration_test (dev). Dazu die Binär-SDKs **GoogleAppMeasurement**,
**GoogleAppMeasurementIdentitySupport** und **GoogleAdsOnDeviceConversion** (keine `.xcprivacy` in den Artefakten 12.17.0 / 3.6.0).
Davon nutzt nachweislich nur **share_plus** eine Required-Reason-API.

**Build-Phase „Add Privacy Manifests“** (`project.pbxproj:467-483`): schreibt ein leeres Manifest in `connectivity_plus.framework` und
`share_plus.framework`. Befund:
- Sie läuft **vor** „[CP] Embed Pods Frameworks“ (`project.pbxproj:316-318`); „Embed Frameworks“ davor ist leer (`project.pbxproj:51-60`).
  Bei einem sauberen Build/Archiv existieren die Ordner noch nicht, das `if [ -d … ]` greift nicht: **wirkungslos** (unsicher für
  inkrementelle Builds, dort überschreibt das CocoaPods-rsync die Datei sehr wahrscheinlich wieder).
- Selbst wenn sie griffe: das leere Manifest wäre für share_plus **falsch** (FileTimestamp fehlt).
- Empfehlung: Phase entfernen; share_plus auf eine Version heben, die ihr Manifest per `resource_bundles` bündelt (welche Version,
  unsicher, auf pub.dev prüfen), oder im Podfile-`post_install` das vorhandene Manifest mit C617.1 als Ressource an den Pod hängen.

### 1.3 Widget-Extension (`ios/ShoppingListWidget/*.swift`)

| API | Beleg | Grund |
|---|---|---|
| `UserDefaults(suiteName: "group.com.shoply.app")` | `ShoppingListWidget.swift:14`, `:75`, `:88`, `:149`, `:208`; `QuickAddWidget.swift:27`, `:81`, `:137`; `SavedRecipesWidget.swift:28` | UserDefaults **1C8F.1** |
| Datei-Zeitstempel, Bootzeit, Speicherplatz, Tastaturen | nicht vorhanden (`Date()` ist keine Required-Reason-API) | – |

Das Widget schickt selbst Daten an Supabase: Abhaken (`ShoppingListWidget.swift:216-240`, PATCH `shopping_items`) und Schnell-Hinzufügen
(`QuickAddWidget.swift:91-114`, POST `shopping_items`), mit dem Access-Token aus der App Group. Das ist dieselbe Datenart wie in der
App („Andere Benutzerinhalte“), im App-Manifest erfasst.

Ablage: `ios/ShoppingListWidget/PrivacyInfo.xcprivacy`. Der Ordner ist eine synchronisierte Gruppe des Widget-Targets, nur `Info.plist`
ist ausgenommen (`project.pbxproj:121-140`), die Datei landet also ohne pbxproj-Änderung in den Widget-Ressourcen (nach dem Build im
`.appex` prüfen).

### 1.4 Ergebnis `NSPrivacyAccessedAPITypes`

App (`ios/PrivacyInfo.xcprivacy`):

| Kategorie | Gründe | Status |
|---|---|---|
| UserDefaults | **CA92.1** (shared_preferences u. a. statisch gelinkt), **1C8F.1** (eigene App Group) | 1C8F.1 **fehlt heute** |
| FileTimestamp | **C617.1** (package_info_plus, share_plus), **3B52.1** (file_picker, nutzergewählte Dateien) | 3B52.1 **fehlt heute** |
| SystemBootTime | 35F9.1 | kein Beleg in eigenem oder statisch gelinktem Quellcode (Flutter.framework deklariert selbst; GA-Binary nicht prüfbar). Unschädlich, behalten |
| DiskSpace | E174.1 | kein Beleg gefunden. Unschädlich, behalten oder streichen (Owner) |

Widget: nur UserDefaults **1C8F.1**.

---

## 2. Gesammelte Daten (Apple: verlässt das Gerät und bleibt länger abrufbar als für die Echtzeit-Anfrage nötig)

### 2.1 Deklarationspflichtig

| Apple-Schlüssel | Was genau | Beleg | Linked | Tracking | Zwecke |
|---|---|---|---|---|---|
| `EmailAddress` | Konto-E-Mail (Supabase Auth + `users.email`) | `lib/presentation/state/auth_provider.dart:105`; `lib/data/services/onboarding_answers_service.dart:322`; `lib/data/services/supabase_service.dart:242-247` | true | false | AppFunctionality |
| `Name` | `users.display_name`, Apple-Vor-/Nachname in den Auth-Metadaten, Rezept-Autorname, Name des Einkäufers im Verlauf, Teilnehmername in der Kostenaufteilung | `supabase_service.dart:109-110`, `:271`; `auth_provider.dart:106`; `lib/data/services/recipe_service.dart:258-260`; `lib/data/services/shopping_history_service.dart:239`; `supabase/migrations/20260702055031_pricing_and_cost_splitting.sql:29` (`participant_name`) | true | false | AppFunctionality |
| `UserID` | Supabase-Konto-UUID (`users.id`, `user_id` in allen Tabellen) | `auth_provider.dart:104` | true | false | AppFunctionality |
| `DeviceID` | FCM-Token in `users.fcm_token` (verknüpft); GA-App-Instance-ID (nicht verknüpft) | `lib/data/services/fcm_service.dart:57`; `lib/data/services/analytics_service.dart:19` | true (wegen FCM) | false | AppFunctionality, Analytics |
| `PhotosorVideos` | Profilbild (Bucket `profile-pictures`, öffentliche URL), Essensfotos (Bucket `meal-photos`, privat, Pfad in `food_log_entries.photo_path`), Rezeptbilder (Bucket `recipe-images`, öffentliche URL) | `lib/data/services/profile_picture_service.dart:9`, `:24-34`; `lib/data/services/meal_photo_storage_service.dart:66`, `:95-105`; `supabase/migrations/20261108000200_b_meal_photos_private.sql:23-26`; `recipe_service.dart:457-462` | true | false | AppFunctionality |
| `OtherUserContent` | Listen, Artikel (mit Preis/Menge), Mitglieder, Teilen-Code, Rezepte, Bewertungen, gespeicherte Rezepte, gefolgte Ersteller, Essenspläne, Markt je Liste; Avo-Chat (nur im Speicher, geht über `ai` an Anthropic) | `lib/data/repositories/list_repository.dart:83`, `:89`, `:150`; `lib/data/repositories/item_repository.dart:47`; `recipe_service.dart:406`; `lib/data/services/meal_plan_repository.dart:45`; `lib/presentation/screens/recipes/widgets/recipes_library_follow.dart:111`; `lib/data/services/list_store_repository.dart:53`; `lib/data/services/avo_conversation.dart:9` | true | false | AppFunctionality |
| `Health` | Ernährungstagebuch (Speise, kcal, Makros), Gewicht, Wasser, Ernährungsziele (Gewicht, Zielgewicht, Größe, kcal-Ziel), eigene Lebensmittel, Diät-Challenges, Allergien und Ernährungsweise, Körpergröße | `lib/data/services/food_log_service.dart:20`; `weight_log_service.dart:14`; `water_log_service.dart:14`; `nutrition_goal_service.dart:202`; `user_food_service.dart:15`; `diet_challenge_service.dart:23`; `onboarding_answers_service.dart:348-349`, `:394-397`; Tabellen `supabase/migrations/20260706000000_calorie_tracking.sql:14`, `:61`, `:112`, `:149`, `:187`, `20261108001000_b_calories.sql:41` | true | false | AppFunctionality |
| `Fitness` | eigene Workouts (`workout_log`) | `lib/data/services/workout_log_service.dart:16`, `:65-70`; `supabase/migrations/20261108001000_b_calories.sql:135` | true | false | AppFunctionality |
| `PurchaseHistory` | Abo (Stufe, Transaktions-ID, Ablauf über RPC `activate_subscription`); Einkaufsverlauf mit Artikeln, Preisen, Summe, Markt-Kette; Kostenaufteilung; Kaufstatistik je Artikel (für Vorschläge, Nachkauf-Hinweise, Wochenangebote); GA zählt In-App-Käufe automatisch (Produkt-ID, Preis) | `lib/data/services/subscription_service.dart:392-400`; `shopping_history_service.dart:234-255`, `:416`; `20260702055031_pricing_and_cost_splitting.sql:29`; `lib/data/services/purchase_tracking_service.dart:65`; Nutzung `lib/data/services/avo_nudge_service.dart:13`, `lib/presentation/screens/lists/widgets/add_suggestion_panel.dart:45`, `lib/presentation/providers/weekly_offers_provider.dart:180` | true | false | AppFunctionality, ProductPersonalization, Analytics |
| `ProductInteraction` | GA-Bildschirmaufrufe und Sitzungen (nicht verknüpft); KI-Aufrufe je Person/Tag/Aufgabe für das Kontingent; Listen-Import-Ereignisse; `shopping_lists.last_accessed_at` | `lib/routes/app_router.dart:41-58`; `supabase/migrations/20261108000100_b_ai_usage.sql:28-37`; `supabase/migrations/20260724000000_list_import.sql:45-49`; `lib/data/models/shopping_list_model.dart:92` | true (Kontingent je Person) | false | AppFunctionality, Analytics |
| `CoarseLocation` | GA leitet einen ungefähren Ort aus der (gekürzten) IP ab. Eigene Server speichern keinen Standort | Google-Artikel (s. oben); PLZ nur lokal: `lib/data/services/user_location_service.dart:133-136` | false | false | Analytics |
| `OtherDataTypes` | Alter und Geschlecht (für das kcal-Ziel) | `onboarding_answers_service.dart:394-397`; `lib/presentation/state/calorie_person_provider.dart:40-45` | true | false | AppFunctionality |

### 2.2 Geprüft und nicht deklarationspflichtig

- **HealthKit-Werte gehen nicht an den Server.** Gelesene Gewichte/Workouts anderer Apps (`lib/data/services/health_sync_service.dart:446-484`)
  haben derzeit **keinen Aufrufer** in `lib/`; Workouts aus Health sind schreibgeschützt und werden beim Speichern abgelehnt
  (`workout_log_service.dart:66`). Geschrieben wird nur von Avo nach Health (lokal). Passt zu `ios/Runner/Info.plist:58`.
  Die Tagebuch-Werte, die die Person in Avo einträgt, liegen dagegen in Supabase (oben `Health`/`Fitness`).
- **Sprache (`AudioData`)**: Erkennung nur auf dem Gerät. `requireOnDevice` ist standardmäßig `true`
  (`lib/data/services/native/voice_channel.dart:276`), ohne Gerät-Erkennung bricht der Kanal ab (`VoiceChannel.swift:180-182`), die
  Anfrage setzt `requiresOnDeviceRecognition` (`VoiceChannel.swift:193`), kein Aufrufer setzt `false`. Nur der erkannte Text geht als
  Chat-Nachricht raus (unter `OtherUserContent`).
- **Avo-Chat-Verlauf**: nur im Speicher (`avo_conversation.dart:9` „no I/O“, Lebensdauer 24 h `:24`), die Edge Function `ai` speichert
  keine Inhalte, nur Zähler (`supabase/functions/ai/handler.ts:87`, `supabase/functions/_shared/quota.ts:133`). An Anthropic geht keine
  Nutzer-ID (`supabase/functions/_shared/claude.ts:187`, `:196`, kein `metadata`). Anthropic bewahrt API-Daten befristet auf (Dauer nicht
  im Repo belegt, **unsicher**); ändert an den Labels nichts, weil Inhalte, Fotos und Gesundheitsdaten ohnehin deklariert sind.
- **Einkaufszettel-Fotos/PDF (Listen-Import)**: base64 an `ai` → Anthropic (`lib/data/services/list_import_service.dart:199`), nicht
  gespeichert; der Altweg `extract-shopping-list` löscht das Bild nach dem Lesen (`supabase/functions/_shared/list_import_core.ts:453`).
- **Genauer Standort**: eine Positionsbestimmung pro Anfrage, Koordinaten in voller Genauigkeit nur in Echtzeit an Overpass
  (`lib/data/services/store_locator_service.dart:25-26`, `:58-64`) und an Apples Geocoder (PLZ). Gespeichert werden nur PLZ/Ort lokal
  (`user_location_service.dart:133-136`) und die erkannte Markt-**Kette** (`shopping_history_service.dart:416`). Nicht deklariert
  (**unsicher**: ob die Overpass-Betreiber Anfragen protokollieren, ist unbekannt).
- **PLZ an marktguru**: Echtzeit-Suchanfrage (`lib/data/services/offer_price_service.dart:220-226`), nicht deklariert (unsicher, s. 2.3).
- **Suchverlauf**: Suchbegriffe nur in Echtzeit an Open Food Facts / Open Prices / marktguru, nicht gespeichert.
- **Absturz-/Leistungsdaten**: kein Crashlytics, kein Performance Monitoring (`pubspec.yaml`).
- **Kundensupport**: nur `mailto:` (`lib/presentation/screens/recipes/widgets/recipe_detail_data.dart:162`), keine In-App-Übermittlung.
- **Telefonnummer, Adresse, Kontakte, Browserverlauf, Werbedaten, sensible Daten, Zahlungsdaten**: nicht von der App (Zahlung: Apple).
- **Einstellungen** (`user_preferences` Theme/Akzent, `users.language`, `notification_preferences`): keine eigene Apple-Kategorie, nicht deklariert.

### 2.3 Grenzfälle für die Owner-Entscheidung

| Fall | Empfehlung | Konservative Variante |
|---|---|---|
| Koordinaten an Overpass (`overpass-api.de`, Ausweich `overpass.kumi.systems`) | nicht deklarieren (Echtzeit, ohne Konto-Bezug) | `PreciseLocation`, false, AppFunctionality |
| PLZ an marktguru | nicht deklarieren | bei `CoarseLocation` zusätzlich AppFunctionality |
| Kostenaufteilung (`expense_splits.amount`, `is_paid`) | als Teil von `PurchaseHistory` | zusätzlich `OtherFinancialInfo`, true, AppFunctionality |
| Google-Sign-In-SDK meldet in seinem eigenen Manifest zusätzlich Telefonnummer, ungefähren Standort, andere Nutzungsdaten, andere Datentypen (alle verknüpft, AppFunctionality/Analytics) | nicht ins App-Manifest (steht im SDK-Manifest, Xcode-Datenschutzbericht zeigt es) | in ASC mit angeben (s. 3.2) |

### 2.4 Was die eingebundenen Google-SDKs selbst deklarieren (nicht doppeln, aber in ASC berücksichtigen)

- FirebaseMessaging: `DeviceID` (false, AppFunctionality), `OtherDataTypes` (false, Analytics), `OtherDiagnosticData` (false, AppFunctionality)
- FirebaseInstallations, GoogleDataTransport: `OtherDiagnosticData` (false, Analytics)
- GoogleSignIn 8.0.0: `Name`, `EmailAddress`, `PhoneNumber`, `OtherDataTypes`, `CoarseLocation`, `UserID`, `DeviceID`, `OtherUsageData` (alle true)
- GoogleAppMeasurement (Analytics): **kein Manifest** → im App-Manifest erfasst (`DeviceID`, `ProductInteraction`, `PurchaseHistory`, `CoarseLocation` mit Analytics).

### 2.5 Fertiger Block `NSPrivacyCollectedDataTypes` (und vollständiges App-Manifest)

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>NSPrivacyTracking</key>
    <false/>
    <key>NSPrivacyTrackingDomains</key>
    <array/>
    <key>NSPrivacyCollectedDataTypes</key>
    <array>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeEmailAddress</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeName</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeUserID</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeDeviceID</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
                <string>NSPrivacyCollectedDataTypePurposeAnalytics</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypePhotosorVideos</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeOtherUserContent</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeHealth</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeFitness</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypePurchaseHistory</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
                <string>NSPrivacyCollectedDataTypePurposeProductPersonalization</string>
                <string>NSPrivacyCollectedDataTypePurposeAnalytics</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeProductInteraction</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
                <string>NSPrivacyCollectedDataTypePurposeAnalytics</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeCoarseLocation</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <false/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAnalytics</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeOtherDataTypes</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
    </array>
    <key>NSPrivacyAccessedAPITypes</key>
    <array>
        <dict>
            <key>NSPrivacyAccessedAPIType</key>
            <string>NSPrivacyAccessedAPICategoryUserDefaults</string>
            <key>NSPrivacyAccessedAPITypeReasons</key>
            <array>
                <string>CA92.1</string>
                <string>1C8F.1</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyAccessedAPIType</key>
            <string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
            <key>NSPrivacyAccessedAPITypeReasons</key>
            <array>
                <string>C617.1</string>
                <string>3B52.1</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyAccessedAPIType</key>
            <string>NSPrivacyAccessedAPICategorySystemBootTime</string>
            <key>NSPrivacyAccessedAPITypeReasons</key>
            <array>
                <string>35F9.1</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyAccessedAPIType</key>
            <string>NSPrivacyAccessedAPICategoryDiskSpace</string>
            <key>NSPrivacyAccessedAPITypeReasons</key>
            <array>
                <string>E174.1</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
```

Widget (`ios/ShoppingListWidget/PrivacyInfo.xcprivacy`, Datenerhebung ist über das App-Manifest erfasst):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>NSPrivacyTracking</key>
    <false/>
    <key>NSPrivacyTrackingDomains</key>
    <array/>
    <key>NSPrivacyCollectedDataTypes</key>
    <array/>
    <key>NSPrivacyAccessedAPITypes</key>
    <array>
        <dict>
            <key>NSPrivacyAccessedAPIType</key>
            <string>NSPrivacyAccessedAPICategoryUserDefaults</string>
            <key>NSPrivacyAccessedAPITypeReasons</key>
            <array>
                <string>1C8F.1</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
```

---

## 3. App Store Connect „App-Datenschutz“

Bezeichnungen nach der deutschen ASC-Oberfläche (aus dem Gedächtnis, Wortlaut im Detail **unsicher**).
Erste Frage „Erheben Sie oder Ihre Drittanbieter Daten aus dieser App?“: **Ja**.

### 3.1 Datentypen

| ✓ | Kategorie → Datentyp | Mit Identität verknüpft | Für Tracking | Zwecke |
|---|---|---|---|---|
| [ ] | Kontaktinformationen → Name | ja | nein | App-Funktionalität |
| [ ] | Kontaktinformationen → E-Mail-Adresse | ja | nein | App-Funktionalität |
| [ ] | Gesundheit und Fitness → Gesundheit | ja | nein | App-Funktionalität |
| [ ] | Gesundheit und Fitness → Fitness | ja | nein | App-Funktionalität |
| [ ] | Standort → Ungefährer Standort | nein | nein | Analysen |
| [ ] | Benutzerinhalte → Fotos oder Videos | ja | nein | App-Funktionalität |
| [ ] | Benutzerinhalte → Andere Benutzerinhalte | ja | nein | App-Funktionalität |
| [ ] | Kennungen → Benutzer-ID | ja | nein | App-Funktionalität |
| [ ] | Kennungen → Geräte-ID | ja | nein | App-Funktionalität, Analysen |
| [ ] | Käufe → Kaufverlauf | ja | nein | App-Funktionalität, Produktpersonalisierung, Analysen |
| [ ] | Nutzungsdaten → Produktinteraktion | ja | nein | App-Funktionalität, Analysen |
| [ ] | Diagnose → Andere Diagnosedaten | nein | nein | Analysen, App-Funktionalität (nur Firebase-SDKs) |
| [ ] | Andere Daten → Andere Datentypen | ja | nein | App-Funktionalität, Analysen (Alter/Geschlecht; FCM-Metadaten) |

Nicht ankreuzen: Telefonnummer, Physische Adresse, Genauer Standort, Finanzinformationen, Sensible Informationen, Kontakte,
E-Mails/Textnachrichten, Audiodaten, Kundensupport, Browserverlauf, Suchverlauf, Werbedaten, Absturzdaten, Leistungsdaten.

### 3.2 Nur bei strenger Auslegung (Owner-Entscheidung, s. 2.3)

| ✓ | Datentyp | Verknüpft | Tracking | Zwecke | Grund |
|---|---|---|---|---|---|
| [ ] | Telefonnummer | ja | nein | App-Funktionalität | steht nur im Manifest von GoogleSignIn 8.0.0 |
| [ ] | Nutzungsdaten → Andere Nutzungsdaten | ja | nein | Analysen | GoogleSignIn-Manifest |
| [ ] | Ungefährer Standort auf „verknüpft“ + App-Funktionalität | ja | nein | + App-Funktionalität | GoogleSignIn-Manifest; PLZ an marktguru |
| [ ] | Genauer Standort | nein | nein | App-Funktionalität | Koordinaten an Overpass |
| [ ] | Andere Finanzinformationen | ja | nein | App-Funktionalität | Kostenaufteilung |

### 3.3 „Werden Daten zum Tracking verwendet?“ → **Nein**

Begründung: Keine App-Tracking-Transparency-Abfrage und kein `NSUserTrackingUsageDescription` (`ios/Runner/Info.plist`, `lib/`,
`ios/Runner/` ohne `ATTrackingManager`/`advertisingIdentifier`), also kein Zugriff auf die IDFA. Kein Werbe-SDK im Einsatz, keine
Weitergabe an Datenhändler, kein Verknüpfen mit fremden Daten zu Werbezwecken. Firebase Analytics läuft ohne `setUserId`/User-Properties
(nur Screenviews und automatische Ereignisse, `lib/data/services/analytics_service.dart:4-5`, `:19`).
Vorbehalt: Das SPM-Produkt `FirebaseAnalytics` zieht `GoogleAppMeasurementIdentitySupport` und `GoogleAdsOnDeviceConversion` mit
(GoogleAppMeasurement 12.17.0 `Package.swift:47-67`); ohne ATT-Zustimmung liefert iOS keine IDFA, und
`initiateOnDeviceConversionMeasurement` wird nirgends aufgerufen. Die Firebase-/GA-Konsole muss dazu passen (Google Signals,
Google-Ads-Verknüpfung, Datenfreigabe aus): im Repo **nicht prüfbar**.

---

## 4. Empfänger und Drittanbieter

| Empfänger | Was ankommt | Beleg | Art |
|---|---|---|---|
| **Supabase** (Auth, Postgres, Storage, Realtime, Edge Functions) | Konto (E-Mail, Name, Anbieter, Apple-/Google-ID-Token), Profil (Alter, Geschlecht, Größe, Allergien, Ernährung, Sprache, Benachrichtigungs-Einstellungen), FCM-Token, Listen/Artikel/Rezepte/Essenspläne, Tagebuch (Essen, Gewicht, Wasser, Workouts, Ziele), Fotos (Profil, Essen, Rezepte), Einkaufsverlauf mit Preisen, Kostenaufteilung, Abo-Status, KI-Zähler; Widget mit Access-Token direkt per REST | Tabellen in Abschnitt 2; `ShoppingListWidget.swift:216`; `QuickAddWidget.swift:91` | gespeichert |
| **Anthropic** (über Edge Function `ai`) | Artikelnamen (Kategorisierung, Vorschläge), Speisen (Nährwerte), Essensfotos, Fotos/PDF-Seiten von Einkaufszetteln, Avo-Chat mit Verlauf (auch Sprachtext), Werkzeug-Ergebnisse (Listen, Rezepte, Angebote, Verlauf); Allergien/Ernährung nur mit Einwilligung „Ernährung und Allergien“, Kalorien/Gewicht/Ziele nur mit „Kalorien, Gewicht und Ziele“; keine Nutzer-ID | `supabase/functions/_shared/avo_system.ts:19-24`, `:47-51`; `lib/data/services/avo_assistant_service.dart:200-201`, `:346-348`; `claude.ts:187`, `:196` | Echtzeit, Aufbewahrung bei Anthropic laut deren Bedingungen (unsicher) |
| **Google Firebase Analytics** | App-Instance-ID, IDFV (im Binary referenziert), Screenviews, Sitzungen, In-App-Kauf-Ereignisse, Gerät/OS/Sprache, IP → ungefährer Ort | `analytics_service.dart:19`; `app_router.dart:41`; GA-Support-Artikel | gespeichert bei Google, nicht verknüpft |
| **Google Firebase Cloud Messaging / Installations** | APNs-Token, FCM-Token, Gerätemodell, Sprache, Zeitzone, OS; Push-Inhalt (Listenname, Name der handelnden Person, Kategorie) | `ios/Runner/AppDelegate.swift:298`; `lib/data/services/list_activity_service.dart:163-205`; `supabase/functions/send-push-notification/index.ts:84` | gespeichert bei Google |
| **Google Sign-In** | Google-Konto: E-Mail, Name, Profil; SDK meldet weitere Typen (2.4) | `supabase_service.dart:146-186` | Anbieter-eigene Erhebung |
| **Apple** | Sign in with Apple (Name, E-Mail oder Relay), StoreKit/Abo, APNs, Geocoder (Koordinaten → PLZ), HealthKit (nur lokal), Spracherkennung (auf dem Gerät, kein Server) | `supabase_service.dart:81-111`; `subscription_service.dart`; `VoiceChannel.swift:193` | Plattform |
| **OpenStreetMap Overpass** (`overpass-api.de`, Ausweich `overpass.kumi.systems`, anderer Betreiber) | Koordinaten in voller Genauigkeit + Radius, IP; beim Einkauf abschließen und bei der Marktwahl | `store_locator_service.dart:25-26`, `:58-64`; `lib/presentation/screens/history/checkout/checkout_data.dart:76`; `lib/presentation/providers/store_choice_provider.dart:130` | Echtzeit |
| **Open Food Facts / Open Prices** (`world.openfoodfacts.org`, `search.openfoodfacts.org`, `prices.openfoodfacts.org`) | Strichcodes, Suchbegriffe, IP; User-Agent mit App-Version und der Kontaktadresse des Entwicklers | `lib/data/services/open_food_facts_service.dart:205-210`, `:245-249`; `lib/data/services/open_prices_service.dart:116-121`, `:206-214` | Echtzeit, nur Lesen |
| **marktguru** (`api.marktguru.de`, `www.marktguru.de`) | Suchbegriff + PLZ + IP; einzige Angebots-Quelle | `offer_price_service.dart:10-17`, `:50`, `:220-226`, `:344-356` | Echtzeit, inoffizielle API |

---

## 5. Abgleich mit `https://joinavo.app/privacy` (geladen 27.11.2026, Stand der Seite 21.04.2026, Termly-Vorlage, nur Englisch)

Fehlt oder falsch:
1. **KI-Anbieter falsch**: nennt „Google Cloud AI“, tatsächlich Anthropic (Claude) über die Supabase-Edge-Function. Welche Daten an die KI
   gehen (Fotos, Chat, Gesundheitsangaben mit Einwilligung), fehlt.
2. **Keine Auftragsverarbeiter genannt**: Supabase, Anthropic, Google Firebase (Analytics, FCM), Overpass/OpenStreetMap, Open Food Facts,
   marktguru fehlen. Abschnitt „mit wem teilen wir“ nennt nur Unternehmensübergänge. Drittlandübermittlung (USA) fehlt.
3. **Social Login falsch**: nennt Facebook und X, tatsächlich Apple und Google.
4. **Telefonnummern** werden laut Erklärung erhoben, die App erhebt keine.
5. **Kaufverlauf** steht auf „NO“ (Kategorie D), tatsächlich gespeichert: Einkaufsverlauf mit Preisen und Summen, Kostenaufteilung, Abo-Status.
6. **Werbung/Tracking widerspricht dem Manifest**: Erklärung spricht von Remarketing, Display-Network-Reporting, Demografie, personalisierter
   Werbung durch Dritte. Die App nutzt nur Analytics ohne Werbefunktionen und meldet `NSPrivacyTracking = false`.
7. **Gesundheit/HealthKit zu vage**: nur „health data“. Fehlt: welche Tagebuchdaten in Supabase liegen; dass Apple-Health-Lesewerte auf dem
   Gerät bleiben; dass Avo in Apple Health schreibt; dass Health-Daten nicht für Werbung genutzt werden.
8. **Standort falsch beschrieben**: Erklärung erlaubt auch dauerhafte Ortung. Tatsächlich nur „bei Nutzung“ (`Info.plist:5`), PLZ lokal,
   Koordinaten in Echtzeit an Overpass, PLZ an marktguru (auch in `docs/OPEN-ISSUES.md:65-66` vermerkt).
9. **Fotos**: Profil- und Rezeptbilder über öffentliche Links, Essensfotos privat in Supabase, Einkaufszettel-Fotos nur zur Auswertung:
   fehlt (nur allgemein „camera“).
10. **Mikrofon/Sprache**: dass Audio auf dem Gerät bleibt und nur Text rausgeht, fehlt.
11. **Push**: Firebase/Google als Empfänger von Token und Benachrichtigungsinhalt fehlt.
12. **Rechtsgrundlage Analytics**: „berechtigtes Interesse“; Analytics startet ohne Einwilligung (`analytics_service.dart:19`). Nach
    § 25 TDDDG rechtlich prüfen.
13. **Löschen**: Erklärung verweist auf E-Mail und Kontoeinstellungen; die In-App-Löschung ist nicht beschrieben. Sie löscht Konto, Profil, eigene Rezepte und
    die eigenen Dateien (Profilfoto, Essensfotos, Rezeptbilder); geteilte Listen gehen an das zuerst beigetretene Mitglied, Artikel in fremden Listen bleiben ohne Namen.
    In fremden Einkäufen bleibt der Name der Person als Text (Zahler-, Einkäufer-, Teilnehmername), die Verknüpfung zum
    Konto fällt weg; Benachrichtigungen anderer, die sie nennen, werden gelöscht
    (Function seit F9 im Repo, Deploy: OWNER.md §8).
14. „Wir erheben keine Daten von Dritten“ widerspricht dem Abschnitt Social Login (Name/E-Mail von Apple/Google) und den Health-Lesewerten.

---

## 6. Nebenbefunde (außerhalb von Manifest und Labels, kurz)

- App ruft Edge Function `delete-account` auf (`lib/presentation/screens/profile/account/account_backend_supabase.dart:196`), im Repo liegt
  sie seit F9 (`supabase/functions/delete-account`), deployt ist sie noch nicht (OWNER.md §8). Apple verlangt In-App-Kontolöschung.
- `debugPrint` mit der Google-E-Mail (`lib/data/services/supabase_service.dart:159`): widerspricht „nie Nutzerdaten loggen“.
- Das Widget bekommt den Supabase-Access-Token über App-Group-UserDefaults (`ios/Runner/AppDelegate.swift:223-224`), nicht über den Schlüsselbund.
- Profilbilder liegen öffentlich (`profile_picture_service.dart:30`, `getPublicUrl`), `docs/redesign/abschlussbericht-A.md:50` spricht von
  „Profilfotos privat“.
- marktguru wird über eine inoffizielle API mit aus der Webseite gezogenen Schlüsseln abgefragt (`offer_price_service.dart:10-17`,
  `:344-356`): rechtliches Risiko, kein Manifest-Thema.

---

## 7. Offene Unsicherheiten

- Firebase-Manifeste aus 12.17.0 gelesen, gebaut wird 12.19.x (`Package.resolved`).
- GoogleAppMeasurement ist ein Binary ohne Manifest; ob es Bootzeit-/Speicherplatz-APIs nutzt, ist nicht prüfbar. Darum 35F9.1 und
  E174.1 behalten.
- Ob Apple das App-Manifest als Deckung für `share_plus.framework` (dynamisch, ohne eigenes Manifest) zählt: unklar. Sicher wäre ein
  share_plus-Update oder ein Patch im Podfile.
- Wirkung der Build-Phase „Add Privacy Manifests“ bei inkrementellen Builds nicht im Build geprüft (keine Builds erlaubt).
- integration_test im Release-Archiv nicht geprüft.
- Aufbewahrung bei Anthropic, Overpass, marktguru, Open Food Facts nicht im Repo belegt.
- Firebase-/GA-Konsole (Google Signals, Ads-Verknüpfung, Datenfreigabe) nicht einsehbar.
- Deutsche ASC-Bezeichnungen aus dem Gedächtnis.
