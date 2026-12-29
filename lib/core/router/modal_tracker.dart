import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

/// Counts the sheets and dialogs open on the root navigator, so floating
/// buttons drawn above the app can step aside while one is showing (they
/// would otherwise sit on top of the sheet's own buttons).
class ModalTracker extends NavigatorObserver {
  ModalTracker() {
    last = this;
  }

  /// The tracker the app made last, for release QA to report on.
  @visibleForTesting
  static ModalTracker? last;

  /// How many pop-up routes are open right now on the app's root navigator
  /// (counted as they open, without waiting for the next frame like [open]).
  /// 0 before the app has made a tracker. The intro scheduler reads it so
  /// no intro opens over a sheet.
  static int get openNow => last?._n ?? 0;

  /// [open] of the app's tracker, or null before there is one: for code
  /// that waits for a sheet to close (a tab tip held back by one).
  static ValueListenable<int>? get openCount => last?.open;

  /// How many pop-up routes (sheets, dialogs, menus) are open.
  final open = ValueNotifier<int>(0);

  void _set(int n) {
    // Routes can change while a frame is building; tell listeners afterwards.
    WidgetsBinding.instance.addPostFrameCallback((_) => open.value = n);
  }

  var _n = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _set(++_n);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _set(_n = (_n - 1).clamp(0, 1 << 20));
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _set(_n = (_n - 1).clamp(0, 1 << 20));
  }
}
