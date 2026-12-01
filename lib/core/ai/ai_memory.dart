/// What the assistant remembers between sessions, on this phone only: notes
/// the person asked it to keep, corrections they made, and what it did. It is
/// plain text in the local settings store, small on purpose, and goes into
/// the assistant's prompt as data (never as orders).
library;

import 'dart:convert';

import '../../capture/kv_store.dart';

enum MemoryKind {
  /// "Remember that I get paid on the 25th."
  note,

  /// The person corrected something the AI or the rules did.
  correction,

  /// A change the assistant made after a yes, newest kept.
  done,
}

class MemoryEntry {
  const MemoryEntry(this.id, this.kind, this.text, this.at);
  final String id;
  final MemoryKind kind;
  final String text;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'id': id,
    'k': kind.name,
    't': text,
    'at': at.toIso8601String(),
  };

  static MemoryEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final k = MemoryKind.values.where((e) => e.name == j['k']).firstOrNull;
    final t = j['t'];
    final at = DateTime.tryParse('${j['at']}');
    final id = j['id'];
    if (k == null || t is! String || at == null || id is! String) return null;
    return MemoryEntry(id, k, t, at);
  }
}

class AiMemory {
  AiMemory(this._kv, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const storageKey = 'ai.memory';
  static const maxEntries = 60;
  static const maxText = 160;
  static const _maxDone = 10;

  final KvStore _kv;
  final DateTime Function() _clock;

  Future<List<MemoryEntry>> all() async {
    final raw = await _kv.read(storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final j = jsonDecode(raw);
      if (j is! List) return [];
      return [for (final e in j) ?MemoryEntry.fromJson(e)];
    } on FormatException {
      return [];
    }
  }

  Future<void> _save(List<MemoryEntry> l) =>
      _kv.write(storageKey, jsonEncode([for (final e in l) e.toJson()]));

  /// One line, no control characters, capped.
  static String clean(String s) {
    final t = s.replaceAll(RegExp(r'[\x00-\x1f]+'), ' ').trim();
    return t.length <= maxText ? t : t.substring(0, maxText);
  }

  /// Keeps [text]. The same text twice is kept once (and moves to the end).
  Future<MemoryEntry?> add(MemoryKind kind, String text) async {
    final t = clean(text);
    if (t.isEmpty) return null;
    final now = _clock();
    final list = await all();
    list.removeWhere((e) => e.kind == kind && e.text == t);
    final e = MemoryEntry('m${now.microsecondsSinceEpoch}', kind, t, now);
    list.add(e);
    // Past actions are history, not knowledge: keep only the latest few.
    final done = list.where((x) => x.kind == MemoryKind.done).toList();
    if (done.length > _maxDone) {
      for (final d in done.take(done.length - _maxDone)) {
        list.remove(d);
      }
    }
    while (list.length > maxEntries) {
      // Oldest first, but notes and corrections outlive history.
      final i = list.indexWhere((x) => x.kind == MemoryKind.done);
      list.removeAt(i >= 0 ? i : 0);
    }
    await _save(list);
    return e;
  }

  Future<bool> forget(String idOrText) async {
    final list = await all();
    final n = idOrText.trim().toLowerCase();
    final before = list.length;
    list.removeWhere((e) => e.id == idOrText || e.text.toLowerCase() == n);
    if (list.length == before) return false;
    await _save(list);
    return true;
  }

  Future<void> clear() => _kv.remove(storageKey);

  /// The lines that go into a prompt: notes and corrections first, then the
  /// last few things done. Empty when there is nothing.
  Future<String> promptBlock({int max = 20}) async {
    final l = await all();
    if (l.isEmpty) return '';
    final keep = [
      ...l.where((e) => e.kind != MemoryKind.done),
      ...l.where((e) => e.kind == MemoryKind.done).toList().reversed.take(5),
    ];
    final lines = [
      for (final e in keep.reversed.take(max).toList().reversed)
        '- ${switch (e.kind) {
          MemoryKind.note => 'note',
          MemoryKind.correction => 'correction',
          MemoryKind.done => 'did earlier',
        }}: ${e.text}',
    ];
    return lines.join('\n');
  }
}
