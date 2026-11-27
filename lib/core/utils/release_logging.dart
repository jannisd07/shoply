import 'package:flutter/foundation.dart';

/// Turns [debugPrint] into a no-op in release builds.
///
/// Flutter keeps `debugPrint` in release builds, and on iOS its output ends up
/// in the device log, which anyone with the device (or a sysdiagnose) can read.
/// The app logs item and list names, invite codes and similar personal data
/// there while developing, so in release nothing is printed at all. Call it as
/// the very first line of `main()`.
void silenceDebugPrintInRelease({bool release = kReleaseMode}) {
  if (!release) return;
  debugPrint = (String? message, {int? wrapWidth}) {};
}
