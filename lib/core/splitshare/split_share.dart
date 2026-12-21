/// Sharing one split group with friends who use Pulse, end to end encrypted.
///
/// A shared group is a log of the sync engine (`core/sync`), like the
/// couple-mode household log, under its own random channel id and key. The
/// key travels only inside the invite code; the relay stores ciphertext.
///
/// Everyone in the group edits the same rows (the group's name, its people,
/// expenses and settlements), merged per field, last writer wins. Member ids
/// are the same on every phone except one: each phone calls its own person
/// `me` locally (the rest of the app relies on that), and the bridge swaps
/// `me` for that person's real id on the way out and back on the way in,
/// also inside an expense's participants and shares.
///
/// What never enters the log: phone numbers, IBAN digits, which of your own
/// transactions an expense came from, sync bookkeeping. Allow-listed below.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../sync/change.dart';
import '../sync/sync_bridge.dart';
import '../sync/sync_state.dart';

/// Version of the log's row layout; a phone refuses a newer one.
const splitLogVersion = 1;

/// Object-name namespace of a split group's log (one channel per group).
const splitNamespace = 'split';

/// HKDF purpose of the log key.
const splitKeyPurpose = 'split.segments';

abstract final class STable {
  static const group = 'group';
  static const members = 'members';
  static const expenses = 'expenses';
  static const settlements = 'settlements';
  static const all = {group, members, expenses, settlements};
}

/// Columns that may be written to the log, per table.
const splitColumns = <String, Set<String>>{
  // `closed`: whoever made the group deleted it for everyone. `kind`: a
  // group, or `direct` (splits with people outside any group), so a direct
  // split shows under People on every phone. Older builds drop it.
  STable.group: {'name', 'emoji', 'closed', 'kind'},
  STable.members: {'name', 'color', 'joined'},
  STable.expenses: {
    'title',
    'paid_by',
    'amount_minor',
    'participants',
    'shares',
    'date_ms',
  },
  STable.settlements: {
    'from',
    'to',
    'amount_minor',
    'date_ms',
    'status',
    'method',
  },
};

/// How this phone takes part in one shared group.
class SplitShareConfig {
  const SplitShareConfig({
    required this.groupId,
    required this.channel,
    required this.key,
    required this.me,
    required this.myName,
    this.made = false,
  });

  final String groupId;

  /// 32 hex characters: the relay channel.
  final String channel;

  /// 32 random bytes; never leaves the phone except inside an invite.
  final Uint8List key;

  /// My member id in the log (other phones know me by it).
  final String me;

  /// My name as the others see it.
  final String myName;

  /// This phone made the group and sent the first invite. Only then can it
  /// delete the group for everyone; a phone that joined can only leave.
  final bool made;

  String abs(String local) => local == 'me' ? me : local;
  String loc(String absolute) => absolute == me ? 'me' : absolute;

  SplitShareConfig copyWith({String? myName}) => SplitShareConfig(
    groupId: groupId,
    channel: channel,
    key: key,
    me: me,
    myName: myName ?? this.myName,
    made: made,
  );

  Map<String, Object?> toJson() => {
    'group': groupId,
    'channel': channel,
    'key': base64.encode(key),
    'me': me,
    'my_name': myName,
    if (made) 'made': true,
  };

  static SplitShareConfig fromJson(Map<String, dynamic> j) => SplitShareConfig(
    groupId: j['group'] as String,
    channel: j['channel'] as String,
    key: Uint8List.fromList(base64.decode(j['key'] as String)),
    me: j['me'] as String,
    myName: j['my_name'] as String? ?? '',
    made: j['made'] == true,
  );
}

/// Table -> id -> column -> value.
typedef SRows = Map<String, Map<String, Map<String, Object?>>>;

/// The phone's side of one group, in local form (`me` is me). Implemented
/// over drift in the app and over maps in tests.
abstract class SplitShareSource {
  SplitShareConfig get config;

  /// The group's rows in the log's columns, local ids. Missing group: empty.
  Future<SRows> localRows();

  /// Writes (or deletes, null) one merged row, local ids.
  Future<void> apply(String table, String id, Map<String, Object?>? values);
}

String _mapIdsInJson(String? json, String Function(String) f) {
  if (json == null) return 'null';
  final v = jsonDecode(json);
  if (v is List) return jsonEncode([for (final x in v) f('$x')]);
  if (v is Map)
    return jsonEncode({for (final e in v.entries) f('${e.key}'): e.value});
  return json;
}

/// A row on its way out: allow-listed columns, absolute member ids.
Map<String, Object?> exportSplitRow(
  String table,
  String id,
  Map<String, Object?> values,
  SplitShareConfig cfg,
) {
  final cols = splitColumns[table] ?? const <String>{};
  final out = <String, Object?>{
    for (final e in values.entries)
      if (cols.contains(e.key)) e.key: e.value,
  };
  String a(String x) => cfg.abs(x);
  switch (table) {
    case STable.members:
      if (id == 'me') {
        out['name'] = cfg.myName;
        out['joined'] = true;
      }
    case STable.expenses:
      if (out['paid_by'] is String)
        out['paid_by'] = a(out['paid_by']! as String);
      out['participants'] = _mapIdsInJson(out['participants'] as String?, a);
      if (out['shares'] != null) {
        out['shares'] = _mapIdsInJson(out['shares'] as String?, a);
      }
    case STable.settlements:
      for (final k in const ['from', 'to']) {
        if (out[k] is String) out[k] = a(out[k]! as String);
      }
  }
  return out;
}

/// A row that arrived from the log: allow-listed columns, local member ids.
Map<String, Object?> importSplitRow(
  String table,
  Map<String, Object?> values,
  SplitShareConfig cfg,
) {
  final cols = splitColumns[table] ?? const <String>{};
  final out = <String, Object?>{
    for (final e in values.entries)
      if (cols.contains(e.key)) e.key: e.value,
  };
  String l(String x) => cfg.loc(x);
  switch (table) {
    case STable.expenses:
      if (out['paid_by'] is String)
        out['paid_by'] = l(out['paid_by']! as String);
      if (out['participants'] is String) {
        out['participants'] = _mapIdsInJson(out['participants'] as String?, l);
      }
      if (out['shares'] is String) {
        out['shares'] = _mapIdsInJson(out['shares'] as String?, l);
      }
    case STable.settlements:
      for (final k in const ['from', 'to']) {
        if (out[k] is String) out[k] = l(out[k]! as String);
      }
  }
  return out;
}

/// The group's log as the sync engine sees it.
class SplitShareBridge implements SyncBridge {
  SplitShareBridge(this.source);
  final SplitShareSource source;

  @override
  int get schemaVersion => splitLogVersion;

  @override
  Future<LocalSnapshot> read() async {
    final cfg = source.config;
    final out = <String, Map<String, Map<String, Object?>>>{
      for (final t in STable.all) t: {},
    };
    (await source.localRows()).forEach((t, rows) {
      if (!STable.all.contains(t)) return;
      rows.forEach((id, v) {
        out[t]![t == STable.members ? cfg.abs(id) : id] = exportSplitRow(
          t,
          id,
          v,
          cfg,
        );
      });
    });
    return out;
  }

  @override
  Future<Set<RowKey>> write(List<RowWrite> writes) async {
    final cfg = source.config;
    final failed = <RowKey>{};
    for (final w in writes) {
      try {
        if (!STable.all.contains(w.table)) continue;
        if (w.table == STable.group && w.id != cfg.groupId) continue;
        final id = w.table == STable.members ? cfg.loc(w.id) : w.id;
        // Nobody else can take me out of my own copy of the group.
        if (w.table == STable.members && id == 'me' && w.values == null) {
          continue;
        }
        await source.apply(
          w.table,
          id,
          w.values == null ? null : importSplitRow(w.table, w.values!, cfg),
        );
      } catch (_) {
        failed.add(w.key);
      }
    }
    return failed;
  }
}

/// The invite: how a friend's phone learns the group's channel and key, and
/// which person in the group they are (so they never have to pick).
///
/// `PULSE-SP1-XXXXX-...`: base32 of version(1) | channel(16) | key(32) |
/// group id | member id | member name | group name (each a length byte +
/// UTF-8) |
/// checksum(4, SHA-256 of the rest). Anyone holding it can read the group,
/// so it goes only to that person (the share sheet, WhatsApp, in person).
class SplitInvite {
  SplitInvite({
    required this.channel,
    required List<int> key,
    required this.groupId,
    required this.memberId,
    required this.memberName,
    required this.groupName,
  }) : key = Uint8List.fromList(key) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(channel)) {
      throw const FormatException('Channel');
    }
    if (key.length != 32) throw const FormatException('Key');
  }

  final String channel;
  final Uint8List key;
  final String groupId;
  final String memberId;

  /// What the group calls this person (their name in the group).
  final String memberName;
  final String groupName;

  static const prefix = 'PULSE-SP1';
  static const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Finds an invite inside a longer text (a forwarded WhatsApp message).
  static final pattern = RegExp(r'PULSE-SP1(?:-[A-Z2-7]{1,5})+');

  static List<int> _str(String s, int max) {
    var b = utf8.encode(s);
    if (b.length > max) {
      // Cut on a character boundary.
      var cut = s;
      while (utf8.encode(cut).length > max) {
        cut = cut.substring(0, cut.length - 1);
      }
      b = utf8.encode(cut);
    }
    return [b.length, ...b];
  }

  String encode() {
    final ch = [
      for (var i = 0; i < 32; i += 2)
        int.parse(channel.substring(i, i + 2), radix: 16),
    ];
    final body = [
      1,
      ...ch,
      ...key,
      ..._str(groupId, 64),
      ..._str(memberId, 64),
      ..._str(memberName, 40),
      ..._str(groupName, 40),
    ];
    final sum = sha256.convert(body).bytes.sublist(0, 4);
    final s = _base32([...body, ...sum]);
    final groups = <String>[
      for (var i = 0; i < s.length; i += 5)
        s.substring(i, i + 5 > s.length ? s.length : i + 5),
    ];
    return '$prefix-${groups.join('-')}';
  }

  /// The first invite found in [text]; null when there is none.
  static SplitInvite? find(String text) {
    final m = pattern.firstMatch(text);
    if (m == null) return null;
    try {
      return decode(m.group(0)!);
    } on FormatException {
      return null;
    }
  }

  static SplitInvite decode(String code) {
    const p = 'PULSESP1';
    var s = code.trim().toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');
    if (!s.startsWith(p)) throw const FormatException('Not a group invite');
    s = s.substring(p.length);
    final bytes = _unbase32(s);
    if (bytes.length < 1 + 16 + 32 + 4 + 4 || bytes[0] != 1) {
      throw const FormatException('Not a group invite');
    }
    var i = 1 + 16 + 32;
    String str() {
      if (i >= bytes.length) throw const FormatException('Not a group invite');
      final n = bytes[i++];
      if (i + n > bytes.length) {
        throw const FormatException('Not a group invite');
      }
      final v = utf8.decode(bytes.sublist(i, i + n));
      i += n;
      return v;
    }

    final groupId = str(), memberId = str(), memberName = str();
    final name = str();
    if (bytes.length != i + 4)
      throw const FormatException('Not a group invite');
    final sum = sha256.convert(bytes.sublist(0, i)).bytes;
    for (var k = 0; k < 4; k++) {
      if (bytes[i + k] != sum[k]) {
        throw const FormatException('The code has a typo');
      }
    }
    if (groupId.isEmpty || memberId.isEmpty || memberId == 'me') {
      throw const FormatException('Not a group invite');
    }
    return SplitInvite(
      channel: bytes
          .sublist(1, 17)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join(),
      key: bytes.sublist(17, 49),
      groupId: groupId,
      memberId: memberId,
      memberName: memberName,
      groupName: name,
    );
  }

  static String _base32(List<int> data) {
    final out = StringBuffer();
    var buffer = 0, bits = 0;
    for (final b in data) {
      buffer = (buffer << 8) | b;
      bits += 8;
      while (bits >= 5) {
        out.write(_alphabet[(buffer >> (bits - 5)) & 31]);
        bits -= 5;
      }
      buffer &= (1 << bits) - 1;
    }
    if (bits > 0) out.write(_alphabet[(buffer << (5 - bits)) & 31]);
    return out.toString();
  }

  static Uint8List _unbase32(String s) {
    final out = <int>[];
    var buffer = 0, bits = 0;
    for (final ch in s.split('')) {
      final v = _alphabet.indexOf(ch);
      if (v < 0) throw const FormatException('Not a group invite');
      buffer = (buffer << 5) | v;
      bits += 5;
      if (bits >= 8) {
        out.add((buffer >> (bits - 8)) & 255);
        bits -= 8;
        buffer &= (1 << bits) - 1;
      }
    }
    return Uint8List.fromList(out);
  }
}
