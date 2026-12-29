import 'package:flutter/foundation.dart';

/// Console output for the whole app goes through Flutter's [debugPrint]
/// (lines like `debugPrint('AI load failed: $e')`). This is the one place
/// that decides whether those lines reach the device log.
///
/// Release builds replace [debugPrint] with a function that prints nothing,
/// so nothing the app logs reaches the system log of a shipped build. Debug
/// and profile builds keep printing as before. Call once, first thing in
/// `main`. [release] is for tests; it defaults to [kReleaseMode].
void quietConsoleInRelease({bool release = kReleaseMode}) {
  if (release) debugPrint = silentDebugPrint;
}

/// A [DebugPrintCallback] that prints nothing.
void silentDebugPrint(String? message, {int? wrapWidth}) {}
