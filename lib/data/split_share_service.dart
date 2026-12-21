import 'dart:async';

import 'package:drift/drift.dart';

import '../backup/backup_crypto.dart';
import '../core/splitshare/split_share.dart';
import '../core/sync/sync_engine.dart';
import '../core/sync/sync_state.dart';
import '../core/sync/sync_transport.dart';
import '../core/utils/app_clock.dart';
import 'household_service.dart' show ClearableStateStore;
import 'local/database.dart';
import 'local/split_share_store.dart';
import 'repository.dart';

/// Why joining did not work, in words a person can act on.
class SplitJoinError implements Exception {
  const SplitJoinError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What a shared group's last sync did.
class SplitShareResult {
  const SplitShareResult({this.sent = 0, this.received = 0});
  final int sent, received;
}

/// Shares split groups with friends who use Pulse, end to end encrypted
/// (`core/splitshare`, `docs/SHARING.md`). One encrypted log per group on
/// the share relay; the relay never sees names, amounts or who is in it.
class SplitShareService {
  SplitShareService({
    required this.db,
    required this.ledger,
    this.transportFor,
    this.stateStoreFor,
    int Function()? nowMs,
  }) : configs = SplitShareConfigStore(db),
       _nowMs = nowMs; // ignore: prefer_initializing_formals

  final PulseDatabase db;
  final SplitShareConfigStore configs;

  /// Puts my share of what friends paid into my own transactions.
  final SplitLedger? ledger;

  /// Null: this build cannot share (demo data, no server configured).
  final SyncTransport Function(String channel, List<int> key)? transportFor;
  final SyncStateStore Function(String groupId)? stateStoreFor;
  final int Function()? _nowMs;

  final _changes = StreamController<String>.broadcast();

  /// Ids of groups that changed because of another phone.
  Stream<String> get changes => _changes.stream;

  final _running = <String, Future<SplitShareResult>>{};

  bool get available => transportFor != null && stateStoreFor != null;

  Future<SplitShareConfig?> config(String groupId) => configs.get(groupId);
  Future<String?> myName() => configs.myName();

  void dispose() => _changes.close();

  /// Turns sharing on for [groupId] (once) and returns the invite for the
  /// person [memberId]. Sending it is up to the caller (the share sheet).
  Future<SplitInvite> invite(
    String groupId,
    String memberId, {
    required String myName,
  }) async {
    if (memberId == 'me') throw ArgumentError('Cannot invite yourself');
    final name = myName.trim();
    if (name.isEmpty) throw ArgumentError('Your name is needed');
    await configs.setMyName(name);
    final g = await (db.select(
      db.splitGroups,
    )..where((t) => t.id.equals(groupId))).getSingle();
    final m =
        await (db.select(db.splitMembers)
              ..where((t) => t.groupId.equals(groupId) & t.id.equals(memberId)))
            .getSingle();
    var cfg = await configs.get(groupId);
    if (cfg == null) {
      cfg = SplitShareConfig(
        groupId: groupId,
        channel: BackupCrypto.hex(BackupCrypto.randomBytes(16)),
        key: BackupCrypto.randomBytes(32),
        me: 'm${BackupCrypto.hex(BackupCrypto.randomBytes(16))}',
        myName: name,
        made: true,
      );
    } else if (cfg.myName != name) {
      cfg = cfg.copyWith(myName: name);
    }
    await configs.save(cfg);
    return SplitInvite(
      channel: cfg.channel,
      key: cfg.key,
      groupId: groupId,
      memberId: memberId,
      memberName: m.name,
      // A split with no group shows up named for you on their phone.
      groupName: g.kind == 'direct' ? name : g.name,
    );
  }

  /// Joins the group in [text] (a code, or a whole forwarded message). The
  /// group appears at once; its expenses arrive with the first sync.
  Future<SplitInvite> join(String text) async {
    final inv = SplitInvite.find(text) ?? _decode(text);
    final existing = await configs.get(inv.groupId);
    if (existing != null) {
      if (existing.me == inv.memberId) return inv; // already in it
      throw const SplitJoinError(
        'You are already in this group as someone else on this phone.',
      );
    }
    final local = await (db.select(
      db.splitGroups,
    )..where((t) => t.id.equals(inv.groupId))).getSingleOrNull();
    if (local != null) {
      // My own group (I made the invite on this phone).
      throw const SplitJoinError(
        'This invite is for someone else. Send it to them.',
      );
    }
    await db.transaction(() async {
      await db
          .into(db.splitGroups)
          .insert(
            SplitGroupsCompanion.insert(
              id: inv.groupId,
              name: inv.groupName.isEmpty ? 'Shared group' : inv.groupName,
              createdAt: Value(AppClock.now()),
            ),
          );
      await db
          .into(db.splitMembers)
          .insert(
            SplitMembersCompanion.insert(
              groupId: inv.groupId,
              id: 'me',
              name: 'You',
              colorValue: 0xFF5BC2A8,
              onPulse: const Value(true),
              createdAt: Value(AppClock.now()),
            ),
          );
      await configs.save(
        SplitShareConfig(
          groupId: inv.groupId,
          channel: inv.channel,
          key: inv.key,
          me: inv.memberId,
          myName: inv.memberName,
        ),
      );
    });
    final mine = await configs.myName();
    if (mine == null || mine.isEmpty) await configs.setMyName(inv.memberName);
    return inv;
  }

  static SplitInvite _decode(String text) {
    try {
      return SplitInvite.decode(text);
    } on FormatException catch (e) {
      throw SplitJoinError(
        e.message.contains('typo')
            ? 'That code has a typo. Copy the whole message again.'
            : "That isn't a Pulse group invite.",
      );
    }
  }

  /// Stops sharing [groupId] on this phone (the group stays here as it is;
  /// the others keep theirs).
  Future<void> leave(String groupId) async {
    await configs.remove(groupId);
    final st = stateStoreFor?.call(groupId);
    if (st is ClearableStateStore) await st.clear();
  }

  /// How long a group I left stays in the log on this phone, so Undo can
  /// bring it back exactly as it was. After that the phone stops sharing it.
  static const leaveUndoWindow = Duration(seconds: 10);

  /// Deletes [groupId] on every phone in it. Only the phone that made the
  /// group can ([SplitShareConfig.made]). The others are told first; if that
  /// does not reach the server, nothing is deleted and this throws.
  Future<void> deleteForEveryone(String groupId) async {
    final cfg = await configs.get(groupId);
    final tf = transportFor, sf = stateStoreFor;
    if (cfg == null || !cfg.made) {
      throw StateError('Only whoever made the group can delete it');
    }
    if (tf == null || sf == null) throw StateError('Sharing is off');
    final source = DriftSplitShareSource(db, cfg, closing: true);
    await _engine(cfg, source, tf, sf).sync();
    await _remove(groupId);
  }

  /// Takes a group off this phone and stops sharing it.
  Future<void> _remove(String groupId) async {
    await (db.update(db.splitGroups)..where((t) => t.id.equals(groupId))).write(
      SplitGroupsCompanion(deletedAt: Value(AppClock.now().toUtc())),
    );
    await leave(groupId);
    if (!_changes.isClosed) _changes.add(groupId);
  }

  SyncEngine _engine(
    SplitShareConfig cfg,
    DriftSplitShareSource source,
    SyncTransport Function(String channel, List<int> key) tf,
    SyncStateStore Function(String groupId) sf,
  ) => SyncEngine(
    bridge: SplitShareBridge(source),
    transport: tf(cfg.channel, cfg.key),
    store: sf(cfg.groupId),
    dataKey: Uint8List.fromList(cfg.key),
    namespace: splitNamespace,
    keyPurpose: splitKeyPurpose,
    nowMs: _nowMs,
  );

  /// Syncs every shared group. Errors of one group do not stop the others.
  Future<void> syncAll() async {
    for (final cfg in await configs.all()) {
      try {
        await sync(cfg.groupId);
      } catch (_) {}
    }
  }

  /// One sync of one group; a call while one runs joins it.
  Future<SplitShareResult> sync(String groupId) =>
      _running[groupId] ??= _sync(groupId).whenComplete(() {
        _running.remove(groupId);
      });

  Future<SplitShareResult> _sync(String groupId) async {
    final cfg = await configs.get(groupId);
    final tf = transportFor, sf = stateStoreFor;
    if (cfg == null || tf == null || sf == null) {
      return const SplitShareResult();
    }
    final g = await (db.select(
      db.splitGroups,
    )..where((t) => t.id.equals(groupId))).getSingleOrNull();
    if (g == null) {
      await leave(groupId);
      return const SplitShareResult();
    }
    final gone = g.deletedAt;
    if (gone != null) {
      // I left it. Within the Undo window it can still come back as it was;
      // after that, stop sharing it (the others keep theirs, untouched).
      final age = AppClock.now().toUtc().difference(gone.toUtc());
      if (age >= leaveUndoWindow) await leave(groupId);
      return const SplitShareResult();
    }
    final source = DriftSplitShareSource(db, cfg);
    final r = await _engine(cfg, source, tf, sf).sync();
    if (source.closedForAll) {
      await _remove(groupId);
      return SplitShareResult(
        sent: r.pushedChanges,
        received: r.appliedChanges,
      );
    }
    if (source.changed) {
      await ledger?.syncSharedShares(
        groupId,
        removedExpenses: source.removedExpenses,
      );
      if (!_changes.isClosed) _changes.add(groupId);
    }
    return SplitShareResult(sent: r.pushedChanges, received: r.appliedChanges);
  }
}
