import 'dart:convert';

import 'kv_store.dart';

/// Bank senders the person added by showing Pulse one of the bank's texts.
/// Kept on this phone only. Merged into the capture filter, so a bank that
/// is not on the built-in list is still read.
class UserSenders {
  UserSenders(this._kv);
  final KvStore _kv;

  static const storageKey = 'capture.user_senders';
  static const maxSenders = 30;

  /// A sender id as the SMS app shows it: letters, digits, dash, dot, space.
  /// Phone numbers are refused: banks text from a name.
  static String? clean(String? raw) {
    final t = (raw ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.length < 2 || t.length > 40) return null;
    if (!RegExp(r'[A-Za-z]').hasMatch(t)) return null;
    if (!RegExp(r'^[A-Za-z0-9 .\-_&]+$').hasMatch(t)) return null;
    return t;
  }

  static String _key(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  Future<List<String>> read() async {
    try {
      final raw = await _kv.read(storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final j = jsonDecode(raw);
      if (j is! List) return const [];
      return [
        for (final e in j)
          if (e is String && clean(e) != null) e,
      ];
    } on Object {
      return const [];
    }
  }

  /// Adds [sender]. Returns the cleaned id, or null when it is not a usable
  /// sender. Adding one that is already there changes nothing.
  Future<String?> add(String sender) async {
    final id = clean(sender);
    if (id == null) return null;
    final cur = await read();
    if (cur.any((s) => _key(s) == _key(id))) return id;
    final next = [...cur, id];
    if (next.length > maxSenders) next.removeAt(0);
    await _kv.write(storageKey, jsonEncode(next));
    return id;
  }

  Future<void> remove(String sender) async {
    final cur = await read();
    final next = [
      for (final s in cur)
        if (_key(s) != _key(sender)) s,
    ];
    await _kv.write(storageKey, jsonEncode(next));
  }
}
