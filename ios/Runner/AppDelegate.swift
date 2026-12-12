import UIKit
import Flutter
import FirebaseCore
import FirebaseMessaging
import UserNotifications
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let widgetChannel = "com.shoply.widget"
  private let appGroupId = "group.com.shoply.app"
  
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Register plugins first. firebase_core configures the default
    // FirebaseApp here when GoogleService-Info.plist is bundled.
    GeneratedPluginRegistrant.register(with: self)

    // Teil B channels: shoply/health, shoply/scanner, shoply/voice,
    // shoply/accessibility. They ask for permissions only when Dart calls.
    ShoplyNativeChannels.register(registry: self)

    // Register native Liquid Glass platform view.
    // Der Messenger kommt vom Registrar, nicht von window?.rootViewController:
    // nach der UIScene-Migration sind window/rootViewController in
    // didFinishLaunchingWithOptions nicht mehr gesetzt.
    if let glassRegistrar = registrar(forPlugin: "LiquidGlassView") {
      let messenger = glassRegistrar.messenger()
      glassRegistrar.register(
        LiquidGlassViewFactory(messenger: messenger),
        withId: "shoply/liquid_glass"
      )
      // Grouped variant: several glass shapes in one UIGlassContainerEffect
      // so they merge the way the Messages composer's controls do.
      glassRegistrar.register(
        LiquidGlassGroupViewFactory(messenger: messenger),
        withId: "shoply/liquid_glass_group"
      )
    } else {
      print("❌ [LiquidGlass] Could not obtain plugin registrar")
    }

    // The real system tab bar (G1). Eager: a touch reaches the UITabBar at
    // once, so the selection lens follows a finger dragged across the tabs.
    if let tabBarRegistrar = registrar(forPlugin: "NativeTabBar") {
      tabBarRegistrar.register(
        NativeTabBarFactory(messenger: tabBarRegistrar.messenger()),
        withId: "shoply/tab_bar",
        gestureRecognizersBlockingPolicy:
          FlutterPlatformViewGestureRecognizersBlockingPolicyEager
      )
    } else {
      print("❌ [TabBar] Could not obtain plugin registrar")
    }

    // Setup widget method channel
    setupWidgetChannel()
    
    // Taps and foreground notifications reach the plugins through
    // FlutterAppDelegate (see the overrides below). No permission prompt at
    // launch: Dart asks through NotificationPermissionService when a
    // notification is useful.
    UNUserNotificationCenter.current().delegate = self
    
    // Asks for nothing; APNs hands out a device token for FCM.
    DispatchQueue.main.async {
      application.registerForRemoteNotifications()
    }
    
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  
  // MARK: - Widget Channel Setup
  private func setupWidgetChannel() {
    // Ebenfalls über den Registrar statt window?.rootViewController (UIScene).
    guard let widgetRegistrar = registrar(forPlugin: "ShoplyWidgetChannel") else {
      print("❌ [Widget] Could not obtain plugin registrar")
      return
    }

    let channel = FlutterMethodChannel(name: widgetChannel, binaryMessenger: widgetRegistrar.messenger())
    
    channel.setMethodCallHandler { [weak self] (call, result) in
      guard let self = self else {
        result(FlutterError(code: "UNAVAILABLE", message: "AppDelegate is nil", details: nil))
        return
      }
      
      switch call.method {
      case "updateShoppingListWidget":
        self.updateShoppingListWidget(call.arguments as? [String: Any], result: result)
      case "updateSavedRecipesWidget":
        self.updateSavedRecipesWidget(call.arguments as? [String: Any], result: result)
      case "clearWidget":
        self.clearWidgetData(result: result)
      case "refreshAllWidgets":
        self.refreshAllWidgets(result: result)
      case "updateAvailableLists":
        self.updateAvailableLists(call.arguments as? [String: Any], result: result)
      case "updateSupabaseCredentials":
        self.updateSupabaseCredentials(call.arguments as? [String: Any], result: result)
      case "updateRecentItems":
        self.updateRecentItems(call.arguments as? [String: Any], result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    
    print("✅ [Widget] Method channel setup complete")
  }
  
  private func updateShoppingListWidget(_ data: [String: Any]?, result: FlutterResult) {
    guard let data = data else {
      result(FlutterError(code: "INVALID_DATA", message: "No data provided", details: nil))
      return
    }

    // Save to App Group UserDefaults
    if let defaults = UserDefaults(suiteName: appGroupId) {
      if let jsonData = try? JSONSerialization.data(withJSONObject: data),
         let jsonString = String(data: jsonData, encoding: .utf8) {
        // Save with per-list key (for configurable widget)
        let listId = data["listId"] as? String ?? ""
        if !listId.isEmpty {
          defaults.set(jsonString, forKey: "widget_list_\(listId)")
        }
        // Also save as legacy key (backward compatibility / fallback)
        defaults.set(jsonString, forKey: "widget_shopping_list")
        defaults.synchronize()
        print("✅ [Widget] Shopping list data saved to App Group (list: \(listId))")
      }
    }

    // Reload widget timelines
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadTimelines(ofKind: "ShoppingListWidget")
      print("✅ [Widget] Shopping list widget timeline reloaded")
    }

    result(true)
  }
  
  private func updateSavedRecipesWidget(_ data: [String: Any]?, result: FlutterResult) {
    guard let data = data else {
      result(FlutterError(code: "INVALID_DATA", message: "No data provided", details: nil))
      return
    }
    
    // Save to App Group UserDefaults
    if let defaults = UserDefaults(suiteName: appGroupId) {
      if let jsonData = try? JSONSerialization.data(withJSONObject: data),
         let jsonString = String(data: jsonData, encoding: .utf8) {
        defaults.set(jsonString, forKey: "widget_saved_recipes")
        defaults.synchronize()
        print("✅ [Widget] Saved recipes data saved to App Group")
      }
    }
    
    // Reload widget timelines
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadTimelines(ofKind: "SavedRecipesWidget")
      print("✅ [Widget] Saved recipes widget timeline reloaded")
    }
    
    result(true)
  }
  
  private func clearWidgetData(result: FlutterResult) {
    if let defaults = UserDefaults(suiteName: appGroupId) {
      // Every App-Group key this app writes uses the "widget_" prefix
      // (per-list caches "widget_list_<id>", available lists, recent items,
      // and the cached Supabase credentials the widget's REST calls use), so
      // sweep by prefix instead of naming keys — called on sign-out, nothing
      // of the previous account may survive in the shared container.
      for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("widget_") {
        defaults.removeObject(forKey: key)
      }
      defaults.synchronize()
      print("✅ [Widget] Widget data cleared")
    }
    
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
    
    result(true)
  }
  
  private func refreshAllWidgets(result: FlutterResult) {
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
      print("✅ [Widget] All widget timelines reloaded")
    }
    result(true)
  }

  private func updateAvailableLists(_ data: [String: Any]?, result: FlutterResult) {
    guard let data = data,
          let lists = data["lists"] as? [[String: String]] else {
      result(FlutterError(code: "INVALID_DATA", message: "No lists data", details: nil))
      return
    }

    if let defaults = UserDefaults(suiteName: appGroupId) {
      if let jsonData = try? JSONSerialization.data(withJSONObject: lists),
         let jsonString = String(data: jsonData, encoding: .utf8) {
        defaults.set(jsonString, forKey: "widget_available_lists")
        defaults.synchronize()
        print("✅ [Widget] Available lists saved: \(lists.count)")
      }
    }

    // Reload widgets so they can pick up new list options
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadTimelines(ofKind: "ShoppingListWidget")
    }

    result(true)
  }

  private func updateSupabaseCredentials(_ data: [String: Any]?, result: FlutterResult) {
    guard let data = data else {
      result(FlutterError(code: "INVALID_DATA", message: "No credentials", details: nil))
      return
    }

    if let defaults = UserDefaults(suiteName: appGroupId) {
      if let url = data["url"] as? String {
        defaults.set(url, forKey: "widget_supabase_url")
      }
      if let anonKey = data["anonKey"] as? String {
        defaults.set(anonKey, forKey: "widget_supabase_anon")
      }
      if let token = data["accessToken"] as? String {
        defaults.set(token, forKey: "widget_supabase_token")
      }
      if let userId = data["userId"] as? String {
        defaults.set(userId, forKey: "widget_supabase_user_id")
      }
      defaults.synchronize()
      print("✅ [Widget] Supabase credentials saved to App Group")
    }

    result(true)
  }

  private func updateRecentItems(_ data: [String: Any]?, result: FlutterResult) {
    guard let data = data,
          let items = data["items"] as? [[String: Any]] else {
      result(FlutterError(code: "INVALID_DATA", message: "No items data", details: nil))
      return
    }

    if let defaults = UserDefaults(suiteName: appGroupId) {
      if let jsonData = try? JSONSerialization.data(withJSONObject: items),
         let jsonString = String(data: jsonData, encoding: .utf8) {
        defaults.set(jsonString, forKey: "widget_recent_items")
        defaults.synchronize()
        print("✅ [Widget] Recent items saved: \(items.count)")
      }
    }

    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadTimelines(ofKind: "QuickAddWidget")
    }

    result(true)
  }
  
  // MARK: - UNUserNotificationCenterDelegate
  // super hands each callback to every plugin that registered for it
  // (flutter_local_notifications, firebase_messaging). Each answers through
  // the completion handler, sometimes for notifications that are not its
  // own, so iOS gets exactly one combined answer here.

  // Notification while the app is in the foreground.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let answers = PresentationAnswers()
    super.userNotificationCenter(center, willPresent: notification) { pluginOptions in
      answers.answered = true
      answers.combined.formUnion(pluginOptions)
    }
    // No plugin answered: show it as before instead of dropping it.
    completionHandler(answers.answered ? answers.combined : [.banner, .list, .sound])
  }
  
  // Notification tap: routed in Dart (local reminders, FCM onMessageOpenedApp).
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    super.userNotificationCenter(center, didReceive: response) {}
    completionHandler()
  }
  
  // Register for remote notifications - MUST call super for Flutter plugin
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    // Swizzling is off (FirebaseAppDelegateProxyEnabled = false), so map the
    // APNs token by hand, but only once Firebase is configured.
    if FirebaseApp.app() != nil {
      Messaging.messaging().apnsToken = deviceToken
    }
    // CRITICAL: Call super to let Flutter plugin handle this
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }
  
  // Handle registration failure - MUST call super for Flutter plugin
  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("❌ [APNS] Failed to register: \(error.localizedDescription)")
    // CRITICAL: Call super to let Flutter plugin handle this
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }
}

/// The presentation options the plugins answer with for one notification.
/// Checked for flutter_local_notifications 19.5.0 (answers only for its own
/// notifications) and firebase_messaging 16.0.4 (answers for every one,
/// empty unless foreground options are set, so FCM pushes are not shown
/// twice): both answer synchronously inside super's call. A later answer
/// would be dropped, so re-check this after a plugin update.
private final class PresentationAnswers: @unchecked Sendable {
  var answered = false
  var combined: UNNotificationPresentationOptions = []
}
