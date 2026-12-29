import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/splitshare/split_share.dart';
import '../../core/utils/app_clock.dart';
import 'database.dart';
import 'splits_store.dart' show splitCurrencies;

/// Where this phone keeps which split groups it shares, in `app_settings`
/// (inside the encrypted database, so an encrypted backup restores them).
class SplitShareConfigStore {
  SplitShareConfigStore(this.db);
  final PulseDatabase db;

  static const _prefix = 'split_share.';
  static const _nameKey = 'split_share_name';

  Future<SplitShareConfig?> get(String groupId) async {
    final raw = await db.setting('$_prefix$groupId');
    if (raw == null) return null;
    try {
      return SplitShareConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<List<SplitShareConfig>> all() async {
    final rows = await (db.select(
      db.appSettings,
    )..where((t) => t.key.like('$_prefix%'))).get();
    final out = <SplitShareConfig>[];
    for (final r in rows) {
      try {
        out.add(
          SplitShareConfig.fromJson(
            jsonDecode(r.value) as Map<String, dynamic>,
          ),
        );
      } catch (_) {}
    }
    return out;
  }

  Future<void> save(SplitShareConfig cfg) =>
      db.putSetting('$_prefix${cfg.groupId}', jsonEncode(cfg.toJson()));

  Future<void> remove(String groupId) => (db.delete(
    db.appSettings,
  )..where((t) => t.key.equals('$_prefix$groupId'))).go();

  /// The name friends see for me (asked once, then remembered).
  Future<String?> myName() => db.setting(_nameKey);
  Future<void> setMyName(String name) => db.putSetting(_nameKey, name.trim());
}

/// One shared group's rows on the on-device database, for the log.
class DriftSplitShareSource implements SplitShareSource {
  DriftSplitShareSource(this.db, this.config, {this.closing = false});
  final PulseDatabase db;

  /// This run tells every phone the group is deleted (only its maker sends
  /// that, from [SplitShareService.deleteForEveryone]).
  final bool closing;

  /// The group's maker deleted it for everyone; seen in this run.
  bool closedForAll = false;

  @override
  final SplitShareConfig config;

  String get _g => config.groupId;

  /// Expenses another phone deleted in this run (their shares go too).
  final removedExpenses = <String>{};

  /// Whether anything arrived from another phone in this run.
  bool changed = false;

  @override
  Future<SRows> localRows() async {
    final g = await (db.select(
      db.splitGroups,
    )..where((t) => t.id.equals(_g))).getSingleOrNull();
    final out = <String, Map<String, Map<String, Object?>>>{};
    if (g == null || g.deletedAt != null) return out;
    out[STable.group] = {
      _g: {
        'name': g.name,
        'emoji': g.emoji,
        'kind': g.kind,
        // The group's currency (#632). Older phones ignore it and show AED.
        'currency': g.currency,
        if (closing) 'closed': true,
      },
    };
    out[STable.members] = {
      for (final m in await (db.select(
        db.splitMembers,
      )..where((t) => t.groupId.equals(_g))).get())
        m.id: {'name': m.name, 'color': m.colorValue, 'joined': m.onPulse},
    };
    out[STable.expenses] = {
      for (final e in await (db.select(
        db.splitExpenses,
      )..where((t) => t.groupId.equals(_g))).get())
        e.id: {
          'title': e.title,
          'paid_by': e.paidBy,
          'amount_minor': e.amountMinor,
          'participants': e.participants,
          'shares': e.shares,
          'date_ms': e.date.millisecondsSinceEpoch,
          // Paid in another currency than the group's (#632).
          if (e.originalAmountMinor != null && e.originalCurrency != null) ...{
            'orig_minor': e.originalAmountMinor,
            'orig_currency': e.originalCurrency,
          },
        },
    };
    out[STable.settlements] = {
      for (final s in await (db.select(
        db.splitSettlements,
      )..where((t) => t.groupId.equals(_g))).get())
        s.id: {
          'from': s.fromMember,
          'to': s.toMember,
          'amount_minor': s.amountMinor,
          'date_ms': s.date.millisecondsSinceEpoch,
          'status': s.status,
          'method': s.method,
        },
    };
    return out;
  }

  static DateTime? _date(Object? ms) =>
      ms is int ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true) : null;
  static String? _str(Object? v) => v is String ? v : null;
  static String? _kind(Object? v) =>
      v == 'direct' || v == 'group' ? v as String : null;
  static int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : null);

  /// A group currency this build keeps (AED or INR); null for anything else,
  /// so a missing or unknown value never changes the group's own.
  static String? _ccy(Object? v) =>
      v is String && splitCurrencies.contains(v.toUpperCase())
      ? v.toUpperCase()
      : null;

  @override
  Future<void> apply(String table, String id, Map<String, Object?>? v) async {
    changed = true;
    switch (table) {
      case STable.group:
        if (v == null) return; // a group is left, never deleted remotely
        if (v['closed'] == true) {
          // Its maker deleted it for everyone: the service takes it off
          // this phone after the run.
          closedForAll = true;
          return;
        }
        await db
            .into(db.splitGroups)
            .insert(
              SplitGroupsCompanion.insert(
                id: _g,
                name: _str(v['name']) ?? 'Group',
                emoji: Value(_str(v['emoji']) ?? '👥'),
                kind: Value(_kind(v['kind']) ?? 'group'),
                currency: Value(_ccy(v['currency']) ?? 'AED'),
              ),
              onConflict: DoUpdate(
                (_) => SplitGroupsCompanion(
                  currency: _ccy(v['currency']) == null
                      ? const Value.absent()
                      : Value(_ccy(v['currency'])!),
                  kind: _kind(v['kind']) == null
                      ? const Value.absent()
                      : Value(_kind(v['kind'])!),
                  name: _str(v['name']) == null
                      ? const Value.absent()
                      : Value(_str(v['name'])!),
                  emoji: _str(v['emoji']) == null
                      ? const Value.absent()
                      : Value(_str(v['emoji'])!),
                ),
              ),
            );
      case STable.members:
        final where =
            db.splitMembers.groupId.equals(_g) & db.splitMembers.id.equals(id);
        if (v == null) {
          await (db.delete(db.splitMembers)..where((_) => where)).go();
          return;
        }
        // My own row keeps reading "You" on my phone.
        final name = id == 'me' ? 'You' : (_str(v['name']) ?? 'Friend');
        await db
            .into(db.splitMembers)
            .insert(
              SplitMembersCompanion.insert(
                groupId: _g,
                id: id,
                name: name,
                colorValue: _int(v['color']) ?? 0xFF7C8CF8,
                onPulse: Value(v['joined'] == true),
              ),
              onConflict: DoUpdate(
                (_) => SplitMembersCompanion(
                  name: id == 'me' ? const Value.absent() : Value(name),
                  colorValue: _int(v['color']) == null
                      ? const Value.absent()
                      : Value(_int(v['color'])!),
                  onPulse: v.containsKey('joined')
                      ? Value(v['joined'] == true)
                      : const Value.absent(),
                ),
                target: [db.splitMembers.groupId, db.splitMembers.id],
              ),
            );
      case STable.expenses:
        if (v == null) {
          final n = await (db.delete(
            db.splitExpenses,
          )..where((t) => t.id.equals(id) & t.groupId.equals(_g))).go();
          if (n > 0) removedExpenses.add(id);
          return;
        }
        final row = SplitExpensesCompanion.insert(
          id: id,
          groupId: _g,
          title: _str(v['title']) ?? 'Expense',
          paidBy: _str(v['paid_by']) ?? 'me',
          amountMinor: _int(v['amount_minor']) ?? 0,
          participants: _str(v['participants']) ?? '[]',
          shares: Value(_str(v['shares'])),
          date: _date(v['date_ms']) ?? AppClock.now().toUtc(),
          originalAmountMinor: Value(
            _ccy(v['orig_currency']) == null ? null : _int(v['orig_minor']),
          ),
          originalCurrency: Value(
            _int(v['orig_minor']) == null ? null : _ccy(v['orig_currency']),
          ),
        );
        await db
            .into(db.splitExpenses)
            .insert(
              row,
              // Keeps the local link to my own payment (never in the log).
              onConflict: DoUpdate(
                (_) => SplitExpensesCompanion(
                  title: row.title,
                  paidBy: row.paidBy,
                  amountMinor: row.amountMinor,
                  participants: row.participants,
                  shares: row.shares,
                  date: row.date,
                  originalAmountMinor: row.originalAmountMinor,
                  originalCurrency: row.originalCurrency,
                ),
              ),
            );
      case STable.settlements:
        if (v == null) {
          await (db.delete(
            db.splitSettlements,
          )..where((t) => t.id.equals(id) & t.groupId.equals(_g))).go();
          return;
        }
        await db
            .into(db.splitSettlements)
            .insertOnConflictUpdate(
              SplitSettlementsCompanion.insert(
                id: id,
                groupId: _g,
                fromMember: _str(v['from']) ?? 'me',
                toMember: _str(v['to']) ?? 'me',
                amountMinor: _int(v['amount_minor']) ?? 0,
                date: _date(v['date_ms']) ?? AppClock.now().toUtc(),
                status: Value(_str(v['status']) ?? 'confirmed'),
                method: Value(_str(v['method']) ?? 'aani'),
              ),
            );
    }
  }
}
