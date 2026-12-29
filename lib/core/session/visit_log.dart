import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/kv_store.dart';
import '../../capture/providers.dart' show kvStoreProvider;
import '../utils/app_clock.dart';

/// Away this long, coming back is a new visit even if the app was never
/// closed in between.
const newVisitAfter = Duration(minutes: 30);

/// Knows whether this is the person's first session: the one in which they
/// set Pulse up. Nothing opens by itself in it (#731).
///
/// It ends when the app is started again, or comes back after
/// [newVisitAfter] away. Someone who was already set up when this was added
/// is past it. Before [start] (screens shown on their own in tests) it reads
/// as past.
class VisitLog {
  VisitLog(this._kv, {DateTime Function()? clock})
    : _clock = clock ?? AppClock.now;

  final KvStore _kv;
  final DateTime Function() _clock;

  /// '1' once setup has been finished in some session.
  static const setUpKey = 'visit.set_up';

  bool _first = false;
  bool _later = false;
  bool _setUp = false;
  DateTime? _pausedAt;

  /// Still the session in which Pulse was set up.
  bool get firstSession => _first;

  /// A visit after one in which Pulse was already set up: the time for a
  /// question that can wait. False on an update's first start, which is
  /// past the first session but has not been counted yet.
  bool get laterVisit => _later;

  /// The app started. [setUp]: setup was already finished.
  Future<void> start({required bool setUp}) async {
    _first = !setUp;
    if (!setUp) return;
    _setUp = true;
    try {
      if (await _kv.read(setUpKey) == '1') {
        _later = true;
      } else {
        await _kv.write(setUpKey, '1');
      }
    } catch (_) {
      // Not known: nothing is asked this time.
    }
  }

  /// Setup was finished just now. This session stays the first one.
  Future<void> noteSetUp() async {
    if (_setUp) return;
    _setUp = true;
    try {
      await _kv.write(setUpKey, '1');
    } catch (_) {}
  }

  void paused() => _pausedAt ??= _clock();

  /// True when this return begins a later visit.
  bool resumed() {
    final at = _pausedAt;
    _pausedAt = null;
    if (at == null || !_setUp || _clock().difference(at) < newVisitAfter) {
      return false;
    }
    _first = false;
    return _later = true;
  }
}

final visitLogProvider = Provider<VisitLog>(
  (ref) => VisitLog(ref.watch(kvStoreProvider)),
);
