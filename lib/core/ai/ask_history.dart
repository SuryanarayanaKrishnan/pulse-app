/// Ask Pulse chat history, on this phone only.
///
/// Stored in the local KV store (never synced, never sent anywhere),
/// pruned to [AskHistory.maxChats] chats and [AskHistory.retentionDays]
/// days. Only plain text lines persist; structured cards are rebuilt by
/// asking again, so no stale numbers are ever resurrected as current.
library;

import 'dart:convert';

import '../../capture/kv_store.dart';

class AskChatRecord {
  const AskChatRecord({
    required this.id,
    required this.at,
    required this.lines,
  });

  final String id;
  final DateTime at;

  /// (mine, text) pairs in order.
  final List<(bool, String)> lines;

  String get title {
    for (final (mine, text) in lines) {
      if (mine && text.trim().isNotEmpty) return text.trim();
    }
    return 'Chat';
  }

  /// One-line answer summary for the history list.
  String get subtitle {
    for (final (mine, text) in lines.reversed) {
      if (!mine && text.trim().isNotEmpty) {
        final one = text.trim().split('\n').first;
        return one.length > 90 ? '${one.substring(0, 90)}…' : one;
      }
    }
    return 'No answer yet';
  }

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return lines.any((l) => l.$2.toLowerCase().contains(q));
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'at': at.toIso8601String(),
    'lines': [
      for (final (mine, text) in lines) {'m': mine, 't': text},
    ],
  };

  static AskChatRecord? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final id = j['id'];
    final raw = j['lines'];
    if (at == null || id is! String || raw is! List) return null;
    final lines = <(bool, String)>[];
    for (final l in raw) {
      if (l is Map && l['t'] is String)
        lines.add((l['m'] == true, l['t'] as String));
    }
    return lines.isEmpty ? null : AskChatRecord(id: id, at: at, lines: lines);
  }
}

/// "Today" / "Yesterday" / "This week" / "Earlier" for grouping.
String askHistoryGroup(DateTime at, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final diff = today.difference(day).inDays;
  if (diff <= 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff < 7) return 'This week';
  return 'Earlier';
}

class AskHistory {
  AskHistory(this._kv, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const storageKey = 'ai.askHistory';
  static const maxChats = 50;
  static const retentionDays = 30;

  final KvStore _kv;
  final DateTime Function() _clock;

  Future<List<AskChatRecord>> all() async {
    final raw = await _kv.read(storageKey);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      final out = [for (final j in list) ?AskChatRecord.fromJson(j)]
        ..sort((a, b) => b.at.compareTo(a.at));
      return _pruned(out);
    } on Object {
      return const [];
    }
  }

  List<AskChatRecord> _pruned(List<AskChatRecord> chats) {
    final cutoff = _clock().subtract(const Duration(days: retentionDays));
    return [
      for (final c in chats)
        if (!c.at.isBefore(cutoff)) c,
    ].take(maxChats).toList();
  }

  Future<void> _save(List<AskChatRecord> chats) => _kv.write(
    storageKey,
    jsonEncode([for (final c in _pruned(chats)) c.toJson()]),
  );

  Future<List<AskChatRecord>> add(AskChatRecord chat) async {
    final chats = [chat, ...await all()];
    await _save(chats);
    return _pruned(chats);
  }

  Future<List<AskChatRecord>> delete(String id) async {
    final chats = [
      for (final c in await all())
        if (c.id != id) c,
    ];
    await _save(chats);
    return chats;
  }

  Future<void> clearAll() => _kv.remove(storageKey);
}
