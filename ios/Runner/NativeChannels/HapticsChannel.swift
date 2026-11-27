import UIKit

/// `shoply/haptics`: the notification haptics Flutter's `HapticFeedback`
/// lacks (`UINotificationFeedbackGenerator`).
///
/// `notification` takes the type as a plain string argument: `success`,
/// `warning` or `error` (what `AvoHaptics` in lib/core/design/avo_haptics.dart
/// sends). Impact and selection stay on Flutter's `HapticFeedback`. iOS itself
/// stays silent when the person switched system haptics off.
final class HapticsChannel: NativeMethodHandler {
  private let generator = UINotificationFeedbackGenerator()

  func handle(method: String, arguments: Any?, result: @escaping NativeResult) {
    switch method {
    case "notification":
      guard let name = arguments as? String, let type = Self.feedbackType(for: name) else {
        result(.error(.invalidArgs, "Expected success, warning or error"))
        return
      }
      generator.prepare()
      generator.notificationOccurred(type)
      result(.value(nil))
    default:
      result(.notImplemented)
    }
  }

  private static func feedbackType(for name: String) -> UINotificationFeedbackGenerator.FeedbackType? {
    switch name {
    case "success": return .success
    case "warning": return .warning
    case "error": return .error
    default: return nil
    }
  }
}
