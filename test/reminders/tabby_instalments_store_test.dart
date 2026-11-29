import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/tabby_instalments.dart';
import 'package:pulse/data/local/card_due_reminders.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ids.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/local/tabby_instalments_store.dart';

void main() {
  final now = DateTime(2026, 11, 20, 10);
  late PulseDatabase db;
  late RecordingReminders rec;
  late CardDueReminderService svc;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    rec = RecordingReminders();
    svc = CardDueReminderService(db: db, reminders: rec, clock: () => now);
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'sib',
            type: 'credit_card',
            name: 'SIB Card',
          ),
        );
  });

  Future<void> debit(String merchant, int minor, DateTime at) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          id: newId(),
          accountId: 'sib',
          amountMinor: minor,
          direction: 'debit',
          merchantRaw: Value(merchant),
          postedAt: at,
          source: 'sms',
        ),
      );

  Future<InstalmentPlan> add() => addInstalmentPlan(
    db,
    merchant: 'Noon',
    totalMinor: 40000,
    first: const CalDate(2026, 11, 29),
  );

  test('adding a plan schedules reminders for the coming payments', () async {
    final p = await add();
    await svc.reschedule();
    expect(rec.scheduled.length, 8);
    expect(
      rec.scheduled[instalmentNotificationId(p.id, 0, 1)]!.$1,
      'Tabby instalment due tomorrow',
    );
  });

  test(
    'a captured payment to Tabby marks it paid and drops its reminders',
    () async {
      final p = await add();
      await svc.reschedule();
      await debit('TABBY', 10000, DateTime(2026, 11, 29, 8));
      await svc.reschedule();
      final saved = (await loadInstalmentPlans(db)).single;
      expect(saved.items[0].paid, isTrue);
      expect(saved.items[1].paid, isFalse);
      expect(
        rec.scheduled.containsKey(instalmentNotificationId(p.id, 0, 0)),
        isFalse,
      );
      expect(
        rec.scheduled.containsKey(instalmentNotificationId(p.id, 1, 0)),
        isTrue,
      );
    },
  );

  test('a same-amount payment to someone else is not matched', () async {
    await add();
    await debit('CARREFOUR', 10000, DateTime(2026, 11, 29, 8));
    await svc.reschedule();
    expect(
      (await loadInstalmentPlans(db)).single.items.any((i) => i.paid),
      isFalse,
    );
  });

  test('mark paid by hand, undo, and remove cancels reminders', () async {
    final p = await add();
    await setInstalmentPaid(
      db,
      p.id,
      1,
      paid: true,
      today: const CalDate(2026, 11, 20),
    );
    expect((await loadInstalmentPlans(db)).single.items[1].paid, isTrue);
    await setInstalmentPaid(
      db,
      p.id,
      1,
      paid: false,
      today: const CalDate(2026, 11, 20),
    );
    expect((await loadInstalmentPlans(db)).single.items[1].paid, isFalse);

    await svc.reschedule();
    expect(rec.scheduled, isNotEmpty);
    await svc.deletePlan((await loadInstalmentPlans(db)).single);
    expect(rec.scheduled, isEmpty);
    expect(await loadInstalmentPlans(db), isEmpty);
  });
}
