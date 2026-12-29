import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

import '../core/log/release_logging.dart';
import 'gmail_fill_providers.dart' show MailCheck;
import 'mail_background.dart' show runBackgroundMailRefresh;

/// The phone's "an email just arrived" signal (#754, #755).
///
/// Android: the alert of a mail app, seen through Notification access
/// (`MailAlerts.kt`). iPhone: the "Check for new mail" action a Shortcuts
/// automation runs (`MailCheck.swift`). Neither passes on anything from the
/// email or its alert: the signal only starts a check, and Pulse reads the
/// mailbox itself.
const mailTriggerChannel = MethodChannel('pulse/mail_check');

class MailTriggerPlatform {
  const MailTriggerPlatform([this._channel = mailTriggerChannel]);
  final MethodChannel _channel;

  /// Tells the phone whether a mailbox is connected: with none, a mail alert
  /// starts nothing. Never throws (a background run has no such channel).
  Future<void> setConnected(bool connected) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('setConnected', connected);
    } on Object {
      // No native side here: tests, or a run without screens.
    }
  }

  /// [onCheck] runs when the phone signals new mail while Pulse is running;
  /// the phone is answered once it is done.
  void listen(Future<void> Function() onCheck) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'check') await onCheck();
      return null;
    });
  }
}

/// Entry point of the engine the iPhone action starts when Pulse is not
/// running (`MailCheck.swift` names it and this file): one check, then
/// "done". Runs in its own isolate; `main` never ran here.
@pragma('vm:entry-point')
Future<void> mailCheckMain() async {
  quietConsoleInRelease();
  WidgetsFlutterBinding.ensureInitialized();
  var ok = false;
  try {
    ok = await runBackgroundMailRefresh(check: MailCheck.alert);
  } on Object catch (e) {
    debugPrint('Mail check failed: ${e.runtimeType}');
  }
  await mailTriggerChannel.invokeMethod<void>('done', ok);
}
