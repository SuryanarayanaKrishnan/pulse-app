import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../capture/kv_store.dart';

/// Asks the phone to confirm it is the owner: Face ID, fingerprint or face
/// unlock, falling back to the phone passcode. Faked in tests.
abstract class AppLockAuthenticator {
  /// True when the phone has a biometric or a passcode to check against.
  Future<bool> isSupported();

  /// Shows the phone's own prompt. False when it was cancelled or failed.
  Future<bool> authenticate(String reason);

  /// Why the last [authenticate] failed (platform error text), or null when it
  /// succeeded or was simply cancelled. Shown on the lock screen so a failure
  /// is never silent.
  String? get lastError => null;
}

/// What runs where no lock is possible (tests, web, a phone with no passcode).
class UnsupportedAuthenticator implements AppLockAuthenticator {
  const UnsupportedAuthenticator();
  @override
  Future<bool> isSupported() async => false;
  @override
  Future<bool> authenticate(String reason) async => false;
  @override
  String? get lastError => null;
}

/// The real thing, through the platform's own prompt. Never sees a face or a
/// fingerprint: it is only told yes or no.
class LocalAuthAuthenticator implements AppLockAuthenticator {
  LocalAuthAuthenticator([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;
  String? _lastError;

  @override
  String? get lastError => _lastError;

  @override
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      // Not biometric-only: the phone passcode is the way back in when a face
      // or finger is not recognised, so nobody gets locked out of their money.
      _lastError = null;
      return await _auth.authenticate(localizedReason: reason);
    } on Object catch (e) {
      final text = e.toString();
      _lastError = text.length > 120 ? text.substring(0, 120) : text;
      return false;
    }
  }
}

/// How long Pulse may sit in the background before it asks again.
enum LockDelay {
  immediately('Immediately', Duration.zero),
  oneMinute('After 1 minute', Duration(minutes: 1)),
  fiveMinutes('After 5 minutes', Duration(minutes: 5));

  const LockDelay(this.label, this.after);
  final String label;
  final Duration after;
}

/// Why turning the lock on did not work.
enum LockEnableResult { enabled, notSupported, cancelled }

/// The answer to [AppLockController.confirmOwner].
enum OwnerCheck {
  /// The phone confirmed it is the owner.
  passed,

  /// The prompt was cancelled or did not recognise them.
  failed,

  /// This phone has no passcode or biometric to check against.
  unavailable,
}

/// The app lock. Off by default. When on, Pulse asks for Face ID (or the
/// phone's own fingerprint, face or passcode) when it opens and when it comes
/// back after [delay]. The choice is kept on this phone only; nothing about it
/// is shared.
class AppLockController extends ChangeNotifier {
  AppLockController(this._kv, this._auth, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final KvStore _kv;
  final AppLockAuthenticator _auth;
  final DateTime Function() _clock;

  static const enabledKey = 'applock.enabled';
  static const delayKey = 'applock.delay';

  bool _enabled = false;
  bool _locked = false;
  bool _busy = false;
  bool _supported = false;
  LockDelay _delay = LockDelay.immediately;
  DateTime? _leftAt;

  bool get enabled => _enabled;

  /// True while the lock screen should cover the app.
  bool get locked => _enabled && _locked;

  /// A prompt is on screen.
  bool get busy => _busy;

  /// Platform error from the last prompt, if it failed rather than cancelled.
  String? get lastError => _auth.lastError;

  /// This phone can lock (it has a passcode or a biometric).
  bool get supported => _supported;
  LockDelay get delay => _delay;

  Future<void> load() async {
    _supported = await _auth.isSupported();
    try {
      _enabled = (await _kv.read(enabledKey)) == 'true' && _supported;
      final d = await _kv.read(delayKey);
      _delay = LockDelay.values.firstWhere(
        (e) => e.name == d,
        orElse: () => LockDelay.immediately,
      );
    } on Object {
      _enabled = false;
    }
    // A fresh start is a fresh lock.
    _locked = _enabled;
    notifyListeners();
  }

  /// Turn the lock on. Asks once first, so a phone that cannot unlock itself
  /// is never locked out.
  Future<LockEnableResult> enable() async {
    _supported = await _auth.isSupported();
    if (!_supported) {
      notifyListeners();
      return LockEnableResult.notSupported;
    }
    if (!await _prompt('Turn on the Pulse lock')) {
      return LockEnableResult.cancelled;
    }
    _enabled = true;
    _locked = false;
    await _kv.write(enabledKey, 'true');
    notifyListeners();
    return LockEnableResult.enabled;
  }

  /// Turn the lock off. Asks first, so a borrowed unlocked phone cannot.
  Future<bool> disable() async {
    if (!_enabled) return true;
    if (!await _prompt('Turn off the Pulse lock')) return false;
    _enabled = false;
    _locked = false;
    await _kv.write(enabledKey, 'false');
    notifyListeners();
    return true;
  }

  Future<void> setDelay(LockDelay d) async {
    _delay = d;
    await _kv.write(delayKey, d.name);
    notifyListeners();
  }

  /// The app went to the background.
  void onLeft() => _leftAt ??= _clock();

  /// The app is back. Locks if it was away longer than [delay].
  void onReturned() {
    final at = _leftAt;
    _leftAt = null;
    if (!_enabled || _locked || at == null || _busy) return;
    if (_clock().difference(at) >= _delay.after) {
      _locked = true;
      notifyListeners();
    }
  }

  /// Lock now (also used by tests and a future "lock now" action).
  void lockNow() {
    if (!_enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  /// Asks the phone to confirm the owner before something private is shown
  /// (the backup recovery phrase), whether or not the app lock is on. Works
  /// the same way as unlocking: Face ID, fingerprint or the phone passcode.
  Future<OwnerCheck> confirmOwner(String reason) async {
    _supported = await _auth.isSupported();
    if (!_supported) {
      notifyListeners();
      return OwnerCheck.unavailable;
    }
    return await _prompt(reason) ? OwnerCheck.passed : OwnerCheck.failed;
  }

  /// Ask the phone to unlock. True when the app is open.
  Future<bool> unlock() async {
    if (!locked) return true;
    if (!await _prompt('Unlock Pulse')) return false;
    _locked = false;
    notifyListeners();
    return true;
  }

  Future<bool> _prompt(String reason) async {
    if (_busy) return false;
    _busy = true;
    notifyListeners();
    try {
      return await _auth.authenticate(reason);
    } finally {
      _busy = false;
      // The prompt itself sends the app to the background on some phones:
      // that trip must not count as leaving.
      _leftAt = null;
      notifyListeners();
    }
  }
}

/// Overridden in `main()` with the real authenticator. The default never
/// locks, so tests and previews are unaffected.
final appLockProvider = Provider<AppLockController>(
  (ref) => AppLockController(MemoryKvStore(), const UnsupportedAuthenticator()),
);
