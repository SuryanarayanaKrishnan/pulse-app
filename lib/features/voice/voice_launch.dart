import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:quick_actions/quick_actions.dart';

import '../../core/router/router.dart' show rootNavigatorKey;
import 'voice_sheet.dart';

/// Every door into voice logging that is not the in-app mic button:
///  * the app icon's long-press menu ("Log by voice", iPhone and Android),
///  * `pulse://voice` (a Shortcut, Back Tap),
///  * on iPhone, the "Log by voice" action Pulse gives Siri, Spotlight and
///    the Action button (`ios/Runner/ShortcutCapture.swift`).
/// All of them open the same sheet, once.
class VoiceLaunch {
  const VoiceLaunch._();

  static const _channel = MethodChannel('pulse/voice');
  static const shortcutType = 'voice';
  static DateTime? _last;
  static bool _started = false;

  /// Opens the voice sheet as soon as the app can show it. Repeats within a
  /// couple of seconds (a link and a shortcut for the same tap) are one.
  static void request() {
    final now = DateTime.now(); // instant
    if (_last != null && now.difference(_last!) < const Duration(seconds: 2)) {
      return;
    }
    _last = now;
    _openWhenReady(0);
  }

  static void _openWhenReady(int tries) {
    Timer(const Duration(milliseconds: 300), () {
      if (rootNavigatorKey.currentContext != null) {
        unawaited(showVoiceLog());
      } else if (tries < 60) {
        // A cold start from the shortcut: the app is still opening.
        _openWhenReady(tries + 1);
      }
    });
  }

  /// Wires the app icon shortcut and the iPhone action. Safe to call twice.
  static Future<void> start() async {
    if (_started || kIsWeb) return;
    _started = true;
    try {
      const qa = QuickActions();
      await qa.initialize((type) {
        if (type == shortcutType) request();
      });
      await qa.setShortcutItems(const [
        ShortcutItem(
          type: shortcutType,
          localizedTitle: 'Log by voice',
          localizedSubtitle: 'Say what you spent',
        ),
      ]);
    } on Object catch (e) {
      debugPrint('Voice shortcut setup failed: $e');
    }
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openVoice') request();
      return null;
    });
    // Opened cold by the "Log by voice" action: it left a request behind.
    await checkPending();
  }

  /// Picks up a "Log by voice" request the iPhone action left while Flutter
  /// was not running. Also called when the app returns to the front.
  static Future<void> checkPending() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      final pending = await _channel.invokeMethod<bool>('takeRequest');
      if (pending ?? false) request();
    } on Object catch (e) {
      debugPrint('Voice request check failed: $e');
    }
  }
}
