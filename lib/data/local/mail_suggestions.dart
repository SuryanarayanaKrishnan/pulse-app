/// What policy and deposit emails left for the person to see (#554, #555):
/// suggestions to accept ("Add your motor policy from Orient Insurance?")
/// and short notes on a change Pulse made from a mail ("renewal updated").
///
/// Kept on this phone in `app_settings` (never synced). Only the fields the
/// detectors extracted are stored, never a mail's text. A dismissed or
/// accepted suggestion is remembered by its key so the same mail, read
/// again, never brings it back.
library;

import 'dart:convert';

import '../../core/engine/dates.dart';
import 'database.dart';

enum MailSuggestionKind {
  /// "Add your policy from Orient Insurance?": opens the policy sheet prefilled.
  addPolicy,

  /// Note: a policy's renewal date moved later from a mail.
  policyRenewed,

  /// Note: a premium receipt was tied to the payment already on the ledger.
  premiumLinked,

  /// "Add this fixed deposit?": opens the deposit sheet prefilled.
  addDeposit,

  /// Note: a deposit rolled into the new term a renewal advice states.
  depositRenewed,

  /// "Mark it as paid out?" after a maturity or closure advice.
  closeDeposit,

  /// "Mark Acme policy as surrendered?" after the insurer's mail says a
  /// policy ended (#627). Never applied by itself: the person confirms.
  endPolicy,

  /// "Update Acme policy renewal date?" when the on-device AI helped read
  /// a change to a saved policy or deposit (#762): opens its sheet with the
  /// new figures; nothing changes until the person saves.
  checkMail;

  /// A note only tells; nothing waits for an answer.
  bool get isNote =>
      this == policyRenewed || this == premiumLinked || this == depositRenewed;
}

class MailSuggestion {
  const MailSuggestion({
    required this.id,
    required this.kind,
    required this.title,
    required this.detail,
    required this.date,
    required this.seenOn,
    this.refId = '',
    this.data = const {},
  });

  /// Stable key: the same thing read twice has the same id.
  final String id;
  final MailSuggestionKind kind;
  final String title, detail;

  /// The date that matters (renewal, maturity, or the day it was read).
  final CalDate date;

  /// The day Pulse read the mail; notes are dropped a month later.
  final CalDate seenOn;

  /// The policy or deposit it is about, when there is one.
  final String refId;

  /// Prefill for the sheet the suggestion opens.
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'detail': detail,
    'date': date.toIso(),
    'seenOn': seenOn.toIso(),
    if (refId.isNotEmpty) 'refId': refId,
    if (data.isNotEmpty) 'data': data,
  };

  static MailSuggestion? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = MailSuggestionKind.values
        .where((k) => k.name == j['kind'])
        .firstOrNull;
    final id = j['id'], date = j['date'], seen = j['seenOn'];
    if (kind == null || id is! String || date is! String || seen is! String) {
      return null;
    }
    try {
      return MailSuggestion(
        id: id,
        kind: kind,
        title: '${j['title'] ?? ''}',
        detail: '${j['detail'] ?? ''}',
        date: CalDate.parse(date),
        seenOn: CalDate.parse(seen),
        refId: '${j['refId'] ?? ''}',
        data: j['data'] is Map
            ? Map<String, Object?>.from(j['data'] as Map)
            : const {},
      );
    } on Object {
      return null;
    }
  }
}

/// Key-value storage under the store, so tests can run without a database.
abstract class MailSuggestionKv {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class DbMailSuggestionKv implements MailSuggestionKv {
  DbMailSuggestionKv(this.db);
  final PulseDatabase db;
  @override
  Future<String?> read(String key) => db.setting(key);
  @override
  Future<void> write(String key, String value) => db.putSetting(key, value);
}

class MemoryMailSuggestionKv implements MailSuggestionKv {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

class MailSuggestionStore {
  MailSuggestionStore(this.kv);
  final MailSuggestionKv kv;

  static const listKey = 'mail.wealth.suggestions';
  static const doneKey = 'mail.wealth.done';
  static const depositKeysKey = 'mail.wealth.depositKeys';

  /// Notes stay this long after the mail was read.
  static const noteDays = 30;

  /// Most remembered keys of dismissed or accepted suggestions.
  static const maxDone = 300;

  Future<List<MailSuggestion>> _load() async {
    final raw = await kv.read(listKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return [for (final j in list) ?MailSuggestion.fromJson(j)];
    } on FormatException {
      return [];
    }
  }

  Future<void> _save(List<MailSuggestion> list) =>
      kv.write(listKey, jsonEncode([for (final s in list) s.toJson()]));

  Future<List<String>> _done() async {
    final raw = await kv.read(doneKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      return list is List ? [for (final x in list) '$x'] : [];
    } on FormatException {
      return [];
    }
  }

  /// What waits for the person, asks first, then notes, soonest date first.
  /// Notes older than [noteDays] are dropped.
  Future<List<MailSuggestion>> all({required CalDate today}) async {
    final list = await _load();
    final kept = [
      for (final s in list)
        if (!s.kind.isNote || today.daysSince(s.seenOn) <= noteDays) s,
    ];
    if (kept.length != list.length) await _save(kept);
    kept.sort((a, b) {
      if (a.kind.isNote != b.kind.isNote) return a.kind.isNote ? 1 : -1;
      return a.date.compareTo(b.date);
    });
    return kept;
  }

  /// Adds or refreshes [s]. False when it was dismissed or accepted before.
  Future<bool> add(MailSuggestion s) async {
    if ((await _done()).contains(s.id)) return false;
    final list = await _load();
    final i = list.indexWhere((x) => x.id == s.id);
    if (i >= 0) {
      list[i] = s;
    } else {
      list.add(s);
    }
    await _save(list);
    return true;
  }

  /// Takes [id] off the list (dismissed, accepted or read) for good.
  Future<void> resolve(String id) async {
    final list = await _load();
    list.removeWhere((x) => x.id == id);
    await _save(list);
    final done = [
      for (final d in await _done())
        if (d != id) d,
      id,
    ];
    final cut = done.length > maxDone ? done.length - maxDone : 0;
    await kv.write(doneKey, jsonEncode(done.sublist(cut)));
  }

  /// Resolves every [kind] suggestion about [refId] (the person did by hand
  /// what it offered, like marking the policy as ended).
  Future<void> resolveRef(String refId, MailSuggestionKind kind) async {
    if (refId.isEmpty) return;
    for (final x in await _load()) {
      if (x.refId == refId && x.kind == kind) await resolve(x.id);
    }
  }

  /// Takes every suggestion about [refId] off (its policy or deposit went).
  Future<void> forgetRef(String refId) async {
    if (refId.isEmpty) return;
    final list = await _load();
    final before = list.length;
    list.removeWhere((x) => x.refId == refId);
    if (list.length != before) await _save(list);
  }

  /// Deposit match keys (bank plus last four digits) to holding ids.
  Future<Map<String, String>> depositKeys() async {
    final raw = await kv.read(depositKeysKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw);
      return m is Map
          ? {for (final e in m.entries) '${e.key}': '${e.value}'}
          : {};
    } on FormatException {
      return {};
    }
  }

  Future<void> setDepositKey(String key, String holdingId) async {
    final m = await depositKeys();
    m[key] = holdingId;
    await kv.write(depositKeysKey, jsonEncode(m));
  }
}
