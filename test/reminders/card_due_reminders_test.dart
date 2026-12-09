import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/due_reminders.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/card_due_reminders.dart';
import 'package:pulse/data/local/card_dues_store.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ids.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/reminders.dart';

void main() {
  final now = DateTime(2026, 11, 29, 10);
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
            id: 'tabby',
            type: 'credit_card',
            name: 'Tabby Card',
            institution: const Value('Tabby'),
          ),
        );
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'enbd',
            type: 'credit_card',
            name: 'Duo',
            institution: const Value('Emirates NBD'),
            last4: const Value('4321'),
            dueDay: const Value(20),
          ),
        );
  });

  Future<void> payment(
    String account,
    int minor,
    DateTime at, {
    bool bill = true,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          id: newId(),
          accountId: account,
          amountMinor: minor,
          direction: 'credit',
          postedAt: at,
          source: 'notification',
          tags: Value(jsonEncode(bill ? ['own_transfer', 'card_bill'] : [])),
        ),
      );

  const tabbyEmail =
      'Your Tabby Card payment is due in 9 days 24 Oct - 23 Nov . Due on 3 '
      'December A no-fee minimum amount of 2,341.75 will be automatically '
      'deducted. 2,390.13 statement amount';

  test('a Tabby due email schedules reminders with its amounts', () async {
    expect(
      await recordDueNotice(db, tabbyEmail, DateTime(2026, 11, 24)),
      isTrue,
    );
    final plan = await svc.reschedule();
    final tabby = plan.where((r) => r.accountId == 'tabby').toList();
    expect(tabby.map((r) => r.offset), [3, 1, 0]);
    expect(tabby.first.body, contains('AED 2,390.13'));
    expect(rec.scheduled[tabby.first.notificationId]!.$1, contains('Tabby'));
    // The bank card has a due day but no statement yet: date only.
    final enbd = plan.firstWhere((r) => r.accountId == 'enbd');
    expect(enbd.body, contains('Add the statement'));
  });

  test(
    'a detected card payment clears the bill and cancels reminders',
    () async {
      await recordDueNotice(db, tabbyEmail, DateTime(2026, 11, 24));
      await svc.reschedule();
      final id = dueNotificationId('tabby', 3);
      expect(rec.scheduled.containsKey(id), isTrue);

      await payment('tabby', 239013, DateTime(2026, 11, 28));
      await svc.reschedule();
      expect(rec.scheduled.containsKey(id), isFalse);
    },
  );

  test('a payment that is not a card bill does not count (a refund)', () async {
    await recordDueNotice(db, tabbyEmail, DateTime(2026, 11, 24));
    await payment('tabby', 239013, DateTime(2026, 11, 28), bill: false);
    final plan = await svc.reschedule();
    expect(plan.any((r) => r.accountId == 'tabby'), isTrue);
  });

  test(
    'a payment before the statement closed counts for the old bill',
    () async {
      final p = ParsedStatement(StatementKind.creditCard)
        ..last4 = '4321'
        ..statementDate = const CalDate(2026, 11, 10)
        ..dueDate = const CalDate(2026, 12, 5)
        ..closingMinor = 500000
        ..minDueMinor = 25000;
      await recordStatementDue(db, p, 'enbd');
      await payment('enbd', 500000, DateTime(2026, 11, 5));
      final plan = await svc.reschedule();
      expect(
        plan.firstWhere((r) => r.accountId == 'enbd').body,
        contains('AED 5,000.00'),
      );
      await payment('enbd', 500000, DateTime(2026, 11, 20));
      expect(
        (await svc.reschedule()).where((r) => r.accountId == 'enbd'),
        isEmpty,
      );
    },
  );

  test(
    'statement data replaces the earlier bill, never an older one',
    () async {
      ParsedStatement st(CalDate due, int total) =>
          ParsedStatement(StatementKind.creditCard)
            ..last4 = '4321'
            ..dueDate = due
            ..closingMinor = total;
      await recordStatementDue(
        db,
        st(const CalDate(2026, 12, 20), 100000),
        'enbd',
      );
      await recordStatementDue(
        db,
        st(const CalDate(2026, 11, 20), 999900),
        'enbd',
      );
      final plan = await svc.reschedule();
      final b = plan.firstWhere((r) => r.accountId == 'enbd').body;
      expect(b, contains('AED 1,000.00'));
      expect(b, contains('20 Dec'));
    },
  );

  test('the pipeline keeps a Tabby due email out of transactions', () async {
    final pipeline = IngestPipeline(db, clock: () => now);
    addTearDown(pipeline.dispose);
    var changes = 0;
    pipeline.cardDueChanges.listen((_) => changes++);
    final out = await pipeline.ingest(
      IngestInput(
        channel: TxnSource.notification,
        rawText: tabbyEmail,
        receivedAt: DateTime(2026, 11, 24),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(out.reason, 'card_due');
    expect(changes, 1);
    expect(await db.select(db.transactions).get(), isEmpty);
    expect((await svc.reschedule()).any((r) => r.accountId == 'tabby'), isTrue);
  });

  test('never pops the phone\'s permission prompt by itself', () async {
    // QA run 2 (2026-12-09): iOS asked out of nowhere right after setup.
    // The plain in-app question (reminder_lead_in.dart) asks instead.
    var asked = 0;
    final r = _Asking(() => asked++);
    final s = CardDueReminderService(db: db, reminders: r, clock: () => now);
    await recordDueNotice(db, tabbyEmail, DateTime(2026, 11, 24));
    final plan = await s.reschedule();
    await s.reschedule();
    expect(asked, 0);
    expect(r.scheduled, isNotEmpty, reason: 'still scheduled, shown once allowed');
    expect(plan, isNotEmpty);
  });
}

class _Asking extends RecordingReminders {
  _Asking(this.onAsk);
  final void Function() onAsk;
  @override
  Future<bool> requestPermission() async {
    onAsk();
    return true;
  }
}
