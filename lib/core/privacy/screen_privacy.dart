import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/kv_store.dart';
import 'app_lock.dart';

/// Talks to the phone about what it may show outside Pulse: the app switcher
/// picture, screenshots of a few screens, and notifications on the lock
/// screen. Faked in tests.
abstract class PrivacyPlatform {
  /// Hands the native side the current choices. Android keeps them for
  /// notifications posted while Pulse is closed and for the recents picture;
  /// iOS for the cover drawn when Pulse leaves the screen.
  Future<void> configure({
    required bool coverInSwitcher,
    required bool hideOnLockScreen,
  });

  /// Android: no screenshots or screen recording while [on]. iOS ignores it.
  Future<void> setSecure(bool on);
}

/// Where there is no native side (tests, web, previews).
class NoopPrivacyPlatform implements PrivacyPlatform {
  const NoopPrivacyPlatform();
  @override
  Future<void> configure({
    required bool coverInSwitcher,
    required bool hideOnLockScreen,
  }) async {}
  @override
  Future<void> setSecure(bool on) async {}
}

/// `MethodChannel('pulse/privacy')`: `PrivacyChannel.kt` on Android, the
/// channel in `SceneDelegate.swift` on iOS. A platform without it answers
/// nothing, and that is fine.
class MethodChannelPrivacyPlatform implements PrivacyPlatform {
  MethodChannelPrivacyPlatform([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('pulse/privacy');
  final MethodChannel _channel;

  @override
  Future<void> configure({
    required bool coverInSwitcher,
    required bool hideOnLockScreen,
  }) => _call('configure', {
    'coverInSwitcher': coverInSwitcher,
    'hideOnLockScreen': hideOnLockScreen,
  });

  @override
  Future<void> setSecure(bool on) => _call('setSecure', {'on': on});

  Future<void> _call(String method, Map<String, Object?> args) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // No native side here.
    } on PlatformException catch (e) {
      debugPrint('privacy channel $method failed: ${e.code}');
    }
  }
}

/// Test double that remembers every call.
class RecordingPrivacyPlatform implements PrivacyPlatform {
  final configured = <({bool cover, bool hide})>[];
  final secure = <bool>[];
  @override
  Future<void> configure({
    required bool coverInSwitcher,
    required bool hideOnLockScreen,
  }) async => configured.add((cover: coverInSwitcher, hide: hideOnLockScreen));
  @override
  Future<void> setSecure(bool on) async => secure.add(on);
}

/// Store keys, next to the app lock's own (`applock.*`). Both live on this
/// phone only and are never copied into a backup.
const switcherCoverKey = 'privacy.switcher_cover';
const hideOnLockScreenKey = 'privacy.hide_lock_screen';

/// The lock-screen choice as stored: an explicit 'true'/'false', or nothing,
/// which follows the app lock (on when the lock is on). Shared by the
/// controller and by code that runs with no app open (scheduled reminders).
bool effectiveHideOnLockScreen({
  required String? stored,
  required bool lockEnabled,
}) => switch (stored) {
  'true' => true,
  'false' => false,
  _ => lockEnabled,
};

/// Reads the lock-screen choice straight from [kv], for code that runs
/// without the app's providers.
Future<bool> readHideOnLockScreen(KvStore kv) async {
  try {
    final stored = await kv.read(hideOnLockScreenKey);
    final lock = await kv.read(AppLockController.enabledKey);
    return effectiveHideOnLockScreen(
      stored: stored,
      lockEnabled: lock == 'true',
    );
  } on Object {
    return false;
  }
}

/// What Pulse shows outside itself:
/// - [coverInSwitcher]: a plain cover in the app switcher. On by default, and
///   always on while the app lock is on.
/// - [hideOnLockScreen]: notifications and the iOS widget keep amounts off a
///   locked phone. Follows the app lock until chosen.
class ScreenPrivacyController extends ChangeNotifier {
  ScreenPrivacyController(
    this._kv,
    this._lock, [
    this._platform = const NoopPrivacyPlatform(),
  ]) {
    _lock.addListener(_lockChanged);
    _lastLock = _lock.enabled;
  }

  final KvStore _kv;
  final AppLockController _lock;
  final PrivacyPlatform _platform;
  String? _cover;
  String? _hide;
  late bool _lastLock;
  ({bool cover, bool hide})? _pushed;

  bool get coverInSwitcher => _cover != 'false' || _lock.enabled;

  /// The app lock always covers the app switcher, so the choice is moot.
  bool get coverForcedByLock => _lock.enabled;

  bool get hideOnLockScreen =>
      effectiveHideOnLockScreen(stored: _hide, lockEnabled: _lock.enabled);

  /// True while the lock-screen choice still follows the app lock.
  bool get hideFollowsLock => _hide != 'true' && _hide != 'false';

  Future<void> load() async {
    try {
      _cover = await _kv.read(switcherCoverKey);
      _hide = await _kv.read(hideOnLockScreenKey);
    } on Object {
      // Defaults stand: cover on, lock screen follows the lock.
    }
    notifyListeners();
    await push();
  }

  Future<void> setCoverInSwitcher(bool on) async {
    _cover = '$on';
    notifyListeners();
    await _kv.write(switcherCoverKey, _cover!);
    await push();
  }

  Future<void> setHideOnLockScreen(bool on) async {
    _hide = '$on';
    notifyListeners();
    await _kv.write(hideOnLockScreenKey, _hide!);
    await push();
  }

  /// Sends the current choices to the native side when they changed.
  Future<void> push() async {
    final now = (cover: coverInSwitcher, hide: hideOnLockScreen);
    if (now == _pushed) return;
    _pushed = now;
    await _platform.configure(
      coverInSwitcher: now.cover,
      hideOnLockScreen: now.hide,
    );
  }

  void _lockChanged() {
    if (_lock.enabled == _lastLock) return;
    _lastLock = _lock.enabled;
    notifyListeners();
    unawaited(push());
  }

  @override
  void dispose() {
    _lock.removeListener(_lockChanged);
    super.dispose();
  }
}

/// Overridden in `main()` with the phone's store and native channel. The
/// default keeps everything in memory, so tests and previews are unaffected.
final screenPrivacyProvider = Provider<ScreenPrivacyController>((ref) {
  final c = ScreenPrivacyController(
    MemoryKvStore(),
    ref.watch(appLockProvider),
  );
  ref.onDispose(c.dispose);
  return c;
});

/// The native side used by [SecureScreen]. Overridden in `main()`.
final privacyPlatformProvider = Provider<PrivacyPlatform>(
  (ref) => const NoopPrivacyPlatform(),
);

// ---------------------------------------------------------------------------
// What a notification says where a locked phone can show it
// ---------------------------------------------------------------------------

/// A notification's two lines.
@immutable
class NoticeText {
  const NoticeText(this.title, this.body);
  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is NoticeText && other.title == title && other.body == body;
  @override
  int get hashCode => Object.hash(title, body);
  @override
  String toString() => 'NoticeText($title | $body)';
}

/// The plain words used in place of a payment notice while amounts are
/// hidden: posted as the whole notice on iOS, and as the lock-screen version
/// of the bank-text notice on Android (`CaptureNotifier.kt`).
const lockedPaymentNotice = NoticeText('Payment logged', 'Tap to review');

/// The body iOS shows for a reminder while amounts are hidden.
const lockedReminderBody = 'Open Pulse to see the details.';

/// The title iOS shows for a reminder whose own title names an amount.
const lockedReminderTitle = 'Pulse reminder';

final _amount = RegExp(
  r'(\b(AED|INR|USD|EUR|GBP|SAR|QAR|KWD|BHD|OMR|Dhs?|Rs)\.?\s?\d)|[₹$€£]\s?\d|\d[\d,]*\.\d{2}\b',
  caseSensitive: false,
);

/// True when [text] names a sum of money.
bool namesAmount(String text) => _amount.hasMatch(text);

/// The text a captured-payment notice is posted with. Android always posts
/// the real text: with [hide] on it goes to a channel that is private on the
/// lock screen, so a locked phone shows only that Pulse has a notification
/// (Android's own "contents hidden" line) until it is unlocked. iOS has no
/// such second version, so with [hide] on it posts [lockedPaymentNotice]
/// itself.
NoticeText paymentNoticeText(
  NoticeText full, {
  required bool hide,
  required TargetPlatform platform,
}) => hide && platform == TargetPlatform.iOS ? lockedPaymentNotice : full;

/// The text a reminder is scheduled with, by the same rule as
/// [paymentNoticeText]: iOS with [hide] on keeps the title unless it names an
/// amount and swaps the body for [lockedReminderBody].
NoticeText reminderNoticeText(
  NoticeText full, {
  required bool hide,
  required TargetPlatform platform,
}) {
  if (!hide || platform != TargetPlatform.iOS) return full;
  return NoticeText(
    namesAmount(full.title) ? lockedReminderTitle : full.title,
    lockedReminderBody,
  );
}

/// Android notification channels for notices posted while amounts are hidden.
/// `PrivacyChannel.kt` creates them as private on the lock screen before
/// Dart posts to them.
const privateCaptureChannelId = 'pulse_capture_private';
const privateRemindersChannelId = 'pulse_reminders_private';
