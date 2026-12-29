/// Which saved items have reminders on the phone (#600, #601). The OS keeps
/// scheduled reminders even when the app is killed, but it cannot list them
/// back to us, so this small ledger sits in the database next to the items:
///
/// * an item is marked [LedgerMark.scheduled] once it is saved and before
///   its reminders are scheduled;
/// * a delete marks it [LedgerMark.deleting] before anything else, then
///   cancels its reminders, then deletes the row, then drops the mark.
///
/// On every app start [sweepReminderLedger] cancels the reminders of any
/// marked item that is no longer saved, and finishes a delete that was cut
/// off half way, so a killed delete never leaves "matures in 7 days" behind.
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'database.dart';

enum LedgerMark { scheduled, deleting }

abstract class ReminderLedger {
  /// Every marked item of [group] ('fd', 'bond', 'policy') by id.
  Future<Map<String, LedgerMark>> entries(String group);
  Future<void> mark(String group, String id, LedgerMark mark);
  Future<void> drop(String group, String id);
}

/// Demo data, web builds and tests without a database.
class MemoryReminderLedger implements ReminderLedger {
  final _rows = <String, Map<String, LedgerMark>>{};

  @override
  Future<Map<String, LedgerMark>> entries(String group) async => {
    ...?_rows[group],
  };

  @override
  Future<void> mark(String group, String id, LedgerMark mark) async =>
      (_rows[group] ??= {})[id] = mark;

  @override
  Future<void> drop(String group, String id) async => _rows[group]?.remove(id);
}

/// One `app_settings` row per item (`reminders:<group>:<id>`), so two saves
/// at once never overwrite each other's marks.
class DbReminderLedger implements ReminderLedger {
  DbReminderLedger(this.db);
  final PulseDatabase db;

  static String _prefix(String group) => 'reminders:$group:';

  @override
  Future<Map<String, LedgerMark>> entries(String group) async {
    final prefix = _prefix(group);
    final rows = await (db.select(
      db.appSettings,
    )..where((t) => t.key.like('$prefix%'))).get();
    return {
      for (final r in rows)
        if (r.key.startsWith(prefix))
          r.key.substring(prefix.length): r.value == LedgerMark.deleting.name
              ? LedgerMark.deleting
              : LedgerMark.scheduled,
    };
  }

  @override
  Future<void> mark(String group, String id, LedgerMark mark) =>
      db.putSetting('${_prefix(group)}$id', mark.name);

  @override
  Future<void> drop(String group, String id) => (db.delete(
    db.appSettings,
  )..where((t) => t.key.equals('${_prefix(group)}$id'))).go();
}

final reminderLedgerProvider = Provider<ReminderLedger>((ref) {
  final db = ref.watch(localDatabaseProvider);
  return db == null ? MemoryReminderLedger() : DbReminderLedger(db);
});

/// What app start does for one [group]: an item whose delete was cut off is
/// cancelled and deleted ([finishDelete], only when it is still [live]); an
/// item that is gone has its reminders cancelled; both marks are dropped.
/// Live items without a mark are marked, so the next sweep knows them.
/// Returns the ids that are still live afterwards.
Future<Set<String>> sweepReminderLedger({
  required ReminderLedger ledger,
  required String group,
  required Set<String> live,
  required Future<void> Function(String id) cancel,
  required Future<void> Function(String id) finishDelete,
}) async {
  final marks = await ledger.entries(group);
  final still = {...live};
  for (final MapEntry(key: id, value: m) in marks.entries) {
    if (m == LedgerMark.deleting) {
      await cancel(id);
      if (still.remove(id)) await finishDelete(id);
      await ledger.drop(group, id);
    } else if (!still.contains(id)) {
      await cancel(id);
      await ledger.drop(group, id);
    }
  }
  for (final id in still) {
    if (marks[id] != LedgerMark.scheduled) {
      await ledger.mark(group, id, LedgerMark.scheduled);
    }
  }
  return still;
}
