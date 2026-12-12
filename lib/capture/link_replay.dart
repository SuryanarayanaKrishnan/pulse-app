import 'dart:convert';

import 'kv_store.dart';

/// A `pulse://ingest` link with no `ts` has no time of its own, so the
/// payment's time is when the app opened it. When the same link is opened
/// again a few minutes later (a Shortcut re-run, iOS handing the link over a
/// second time), that would be a new time and a second payment. This keeps
/// the first time for an identical no-ts link opened again within [window],
/// so it maps to the same payment id and is not counted twice (Muse #277).
///
/// Links with a `ts`, and every tap the Wallet automation queues on the
/// phone, carry their own time and never come here, so two genuine taps
/// seconds apart stay two payments.
class LinkReplayGuard {
  LinkReplayGuard(this._kv, {this.window = const Duration(minutes: 10)});

  final KvStore _kv;
  final Duration window;
  static const _key = 'ingest.noTsLinks';

  /// The time to use for a no-ts link with these parameters opened at [now].
  Future<DateTime> timeFor(Map<String, String> params, DateTime now) async {
    final id = _linkKey(params);
    final seen = await _read();
    seen.removeWhere(
      (_, ms) =>
          now.difference(DateTime.fromMillisecondsSinceEpoch(ms)) > window,
    );
    final first = seen[id];
    if (first != null) {
      await _kv.write(_key, jsonEncode(seen));
      return DateTime.fromMillisecondsSinceEpoch(first, isUtc: now.isUtc);
    }
    seen[id] = now.millisecondsSinceEpoch;
    await _kv.write(_key, jsonEncode(seen));
    return now;
  }

  Future<Map<String, int>> _read() async {
    try {
      final raw = await _kv.read(_key);
      if (raw == null) return {};
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          if (e.value is int) '${e.key}': e.value as int,
      };
    } catch (_) {
      return {};
    }
  }

  static String _linkKey(Map<String, String> params) {
    final keys = params.keys.toList()..sort();
    return [for (final k in keys) '$k=${params[k]!.trim()}'].join('&');
  }
}
