import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/due_reminders.dart';

void main() {
  final now = DateTime(2026, 11, 29, 10);
  const due = CalDate(2026, 12, 3);

  DueCardInput card({
    int? total = 239013,
    int? min = 234175,
    int paid = 0,
    int? dueDay,
    CalDate dueOn = due,
    bool snap = true,
  }) => DueCardInput(
    accountId: 'c1',
    label: 'Tabby Card',
    dueDay: dueDay,
    paidMinor: paid,
    snapshot: snap
        ? DueSnapshot(dueOn: dueOn, totalMinor: total, minMinor: min)
        : null,
  );

  test('three reminders with the exact amount and the interest wording', () {
    final r = planDueReminders([card()], now);
    expect(r.map((x) => x.offset), [3, 1, 0]);
    expect(r.first.at, DateTime(2026, 11, 30, 9));
    expect(r.first.title, 'Tabby Card is due in 3 days');
    expect(r[1].title, 'Tabby Card is due tomorrow');
    expect(r[2].title, 'Tabby Card is due today');
    expect(
      r.first.body,
      'Pay AED 2,390.13 in full by 3 Dec to avoid interest. '
      'The minimum AED 2,341.75 only avoids the late fee.',
    );
  });

  test('reminders whose moment has passed are skipped', () {
    final r = planDueReminders([card()], DateTime(2026, 12, 2, 12));
    expect(r.map((x) => x.offset), [0]);
  });

  test('a bill paid in full gets nothing', () {
    expect(planDueReminders([card(paid: 239013)], now), isEmpty);
    expect(planDueReminders([card(paid: 300000)], now), isEmpty);
  });

  test('a part payment shows what is still to pay', () {
    final r = planDueReminders([card(paid: 100000)], now);
    expect(
      r.first.body,
      'Pay AED 1,390.13 more by 3 Dec to avoid interest '
      '(AED 2,390.13 statement, part already paid). '
      'The minimum AED 1,341.75 only avoids the late fee.',
    );
  });

  test('minimum already covered is said so', () {
    final r = planDueReminders([card(paid: 240000, total: 500000)], now);
    expect(r.first.body, contains('The minimum is already covered.'));
  });

  test('no amount known: asks for the statement, never invents one', () {
    final r = planDueReminders([card(total: null, min: null)], now);
    expect(r.first.body, contains('Add the statement'));
    expect(r.first.body, isNot(contains('AED')));
  });

  test('an old statement falls back to the due day without amounts', () {
    final r = planDueReminders([
      card(dueOn: const CalDate(2026, 11, 3), dueDay: 3),
    ], now);
    expect(r.first.at, DateTime(2026, 11, 30, 9));
    expect(r.first.body, contains('Add the statement'));
  });

  test('past bill and no due day: nothing', () {
    expect(
      planDueReminders([card(dueOn: const CalDate(2026, 11, 3))], now),
      isEmpty,
    );
    expect(planDueReminders([card(snap: false)], now), isEmpty);
  });

  test('snapshot survives a json round trip', () {
    final s = DueSnapshot.fromJson(
      const DueSnapshot(
        dueOn: due,
        totalMinor: 1,
        minMinor: 2,
        statementOn: CalDate(2026, 11, 23),
        source: 'email',
      ).toJson(),
    )!;
    expect(s.dueOn, due);
    expect(s.statementOn, const CalDate(2026, 11, 23));
    expect(s.source, 'email');
  });
}
