import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/privacy/app_lock.dart';
import '../core/privacy/screen_privacy.dart';
import '../core/utils/app_clock.dart';
import 'insights.dart' show SafeToSpend;
import 'models.dart';
import 'providers.dart';
import 'widget_snapshot.dart';
import 'home_currency_providers.dart';

/// Hands the Home Screen widget its latest text over
/// `MethodChannel('pulse/home_widget')`. Android draws it
/// (`PulseWidgetProvider.kt`), and so does iOS (`HomeWidgetPlugin.swift`
/// stores it for the `PulseWidget` extension); a platform without a widget answers nothing,
/// and that is fine.
class HomeWidgetBridge {
  HomeWidgetBridge([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('pulse/home_widget');
  final MethodChannel _channel;
  String? _last;

  /// Sends [snapshot] unless it is the same as the last one sent.
  /// Returns whether it was sent.
  Future<bool> publish(WidgetSnapshot snapshot) async {
    final body = jsonEncode(snapshot.toJson());
    if (body == _last) return false;
    try {
      await _channel.invokeMethod<void>('update', body);
      _last = body;
      return true;
    } on MissingPluginException {
      _last = body; // No widget on this platform: stop asking.
      return false;
    } on PlatformException catch (e) {
      debugPrint('home widget update failed: ${e.code}');
      return false;
    }
  }
}

final homeWidgetBridgeProvider = Provider<HomeWidgetBridge>(
  (_) => HomeWidgetBridge(),
);

/// Keeps the widget in step with the app: whenever today's number, the cards
/// or the lock change, the widget gets new text. Watched from the app root.
final homeWidgetSyncProvider = Provider<void>((ref) {
  final bridge = ref.watch(homeWidgetBridgeProvider);
  final lock = ref.watch(appLockProvider);
  final privacy = ref.watch(screenPrivacyProvider);
  SafeToSpend? safe;
  List<CreditCard> cards = const [];

  Future<void> push() async {
    if (lock.enabled) {
      await bridge.publish(
        buildWidgetSnapshot(
          safe: null,
          cards: const [],
          best: const [],
          now: AppClock.now(),
          locked: true,
          hideOnLockScreen: privacy.hideOnLockScreen,
        ),
      );
      return;
    }
    if (safe == null) return;
    List<(String, BestCardPick?)> best = const [];
    try {
      final picks = await ref.read(bestByCategoryProvider.future);
      best = [for (final (_, label, p) in picks) (label, p)];
    } catch (_) {}
    await bridge.publish(
      buildWidgetSnapshot(
        safe: safe,
        cards: cards,
        best: best,
        now: AppClock.now(),
        hideOnLockScreen: privacy.hideOnLockScreen,
        currency: ref.read(homeCurrencyProvider).code,
      ),
    );
  }

  ref.listen(safeToSpendProvider, (_, next) {
    final v = next.value;
    if (v != null) {
      safe = v;
      unawaited(push());
    }
  });
  ref.listen(myCardsProvider, (_, next) {
    final v = next.value;
    if (v != null) {
      cards = v;
      unawaited(push());
    }
  });
  void onLock() => unawaited(push());
  lock.addListener(onLock);
  privacy.addListener(onLock);
  ref.onDispose(() {
    lock.removeListener(onLock);
    privacy.removeListener(onLock);
  });
});
