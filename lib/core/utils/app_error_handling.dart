import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Keeps errors away from the person using the app (G10).
///
/// - A widget that fails to build shows Flutter's red error box only in
///   debug builds, where it helps; in profile and release it leaves a calm,
///   empty space instead of Flutter's grey box. There is no `BuildContext`
///   there, so no text (no translation, no theme).
/// - [FlutterError.onError] keeps doing what it did before (by default
///   [FlutterError.presentError]) and adds one short line with the error's
///   type, never its message, which can hold item or list names.
/// - [PlatformDispatcher.onError] (errors outside the framework, e.g. an
///   unawaited future) logs the same way and reports the error as handled,
///   so it does not end the app. A handler installed before stays in the
///   chain.
///
/// `debugPrint` is silent in release (`silenceDebugPrintInRelease`), so the
/// lines only show while developing. Call it once in `main()`, right after
/// `WidgetsFlutterBinding.ensureInitialized()`. Tests do not run `main()`,
/// so they keep Flutter's own handlers; [debug] exists for this file's test.
void installAppErrorHandling({bool debug = kDebugMode}) {
  final originalBuilder = ErrorWidget.builder;
  ErrorWidget.builder = (details) =>
      debug ? originalBuilder(details) : const SizedBox.shrink();

  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    debugPrint(
      '❌ [ERROR] ${details.exception.runtimeType}'
      '${details.library == null ? '' : ' (${details.library})'}',
    );
    if (previousFlutterError != null) {
      previousFlutterError(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  final dispatcher = PlatformDispatcher.instance;
  final previousPlatformError = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    debugPrint('❌ [ERROR] uncaught ${error.runtimeType}');
    final handled = previousPlatformError?.call(error, stack) ?? false;
    // Debug: let the engine print the error and its stack as before.
    return debug ? handled : true;
  };
}
