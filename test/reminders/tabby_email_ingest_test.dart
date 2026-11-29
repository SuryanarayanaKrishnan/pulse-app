import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/tabby_instalments.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/card_due_reminders.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/local/tabby_instalments_store.dart';

void main() {
  String fx(String n) => File('test/fixtures/tabby/$n').readAsStringSync();
  final now = DateTime(2026, 10, 5, 12);
  late PulseDatabase db;
  late IngestPipeline pipeline;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    pipeline = IngestPipeline(db, clock: () => now);
    addTearDown(pipeline.dispose);
  });

  Future<IngestOutcome> send(String text, [DateTime? at]) => pipeline.ingest(
    IngestInput(
      channel: TxnSource.notification,
      rawText: text,
      receivedAt: at ?? now,
    ),
  );

  test('a schedule email becomes a plan; earlier payments are paid', () async {
    final out = await send(fx('payment_coming_up.txt'));
    expect(out.reason, 'tabby_instalments');
    final p = (await loadInstalmentPlans(db)).single;
    expect(p.merchant, 'Example Shop');
    expect(p.items.map((i) => i.paid), [true, true, false, false]);
    expect(p.remainingMinor, 5001);
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('the same email again does not add a second plan', () async {
    await send(fx('payment_coming_up.txt'));
    await pipeline.ingest(
      IngestInput(
        channel: TxnSource.notification,
        rawText: fx('payment_coming_up.txt'),
        externalId: 'again',
        receivedAt: now,
      ),
    );
    expect(await loadInstalmentPlans(db), hasLength(1));
  });

  test('a receipt marks that instalment paid', () async {
    await send(fx('payment_coming_up.txt'));
    await send(fx('payment_receipt.txt'), DateTime(2026, 10, 10, 9));
    final p = (await loadInstalmentPlans(db)).single;
    expect(p.items.map((i) => i.paid), [true, true, true, false]);
  });

  test('a receipt for something unknown changes nothing', () async {
    await send(fx('payment_receipt.txt'), DateTime(2026, 10, 10, 9));
    expect(await loadInstalmentPlans(db), isEmpty);
  });

  test('a schedule email schedules reminders for what is left', () async {
    await send(fx('payment_coming_up.txt'));
    final rec = RecordingReminders();
    final plan = await CardDueReminderService(
      db: db,
      reminders: rec,
      clock: () => now,
    ).reschedule();
    expect(plan, isEmpty);
    final msgs = rec.scheduled.values.map((v) => v.$2).toList()..sort();
    expect(msgs.length, 4); // 10 Oct and 10 Nov, day before + day of
    expect(msgs.first, contains('Example Shop'));
    expect(msgs.first, contains('payment 3 of 4'));
  });

  test('a moved schedule updates the plan and keeps paid ones', () async {
    await send(fx('payment_coming_up.txt'));
    final moved = fx('payment_coming_up.txt');
    // Same order seen again after paying instalment 3; the email now is about
    // the 10 Nov payment.
    await send(
      moved.replaceAll('is due in 5 days', 'is due in 4 days'),
      DateTime(2026, 11, 6),
    );
    final p = (await loadInstalmentPlans(db)).single;
    expect(p.items.map((i) => i.paid), [true, true, true, false]);
    expect(InstalmentPlan.fromJson(p.toJson())!.key, isNotNull);
  });
}
