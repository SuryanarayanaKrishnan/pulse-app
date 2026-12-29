import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/deposits.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/valuation.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';

// Dubai 22 Dec 2026, 10:00.
DateTime _now() => DateTime.utc(2026, 12, 22, 6);

DepositMeta _fd({
  CalDate start = const CalDate(2026, 6, 22),
  CalDate end = const CalDate(2027, 6, 22),
  DepositPayout payout = DepositPayout.cumulative,
  int principal = 5000000,
}) => DepositMeta(
  bank: 'Test Bank',
  principalMinor: principal,
  rateBps: 500,
  startOn: start,
  maturesOn: end,
  payout: payout,
);

void main() {
  late MemoryHoldingStore store;
  late RecordingReminders reminders;
  late DepositService svc;

  setUp(() {
    store = MemoryHoldingStore();
    reminders = RecordingReminders();
    svc = DepositService(store: store, reminders: reminders, clock: _now);
  });

  test(
    'saving writes today\'s computed value and schedules two reminders',
    () async {
      final m = _fd();
      final h = await svc.save(meta: m, currency: 'AED');
      expect(h.kind, 'fd');
      expect(h.valueMinor, depositValueMinor(m, const CalDate(2026, 12, 22)));
      expect(h.valueMinor, greaterThan(5000000));
      final ids = {
        depositNotificationId(h.id, 7),
        depositNotificationId(h.id, 1),
      };
      expect(reminders.scheduled.keys.toSet(), ids);
      expect(ids.length, 2);
      expect(
        reminders.scheduled[depositNotificationId(h.id, 7)]!.$3,
        DateTime(2027, 6, 15, 9),
      );
      expect(
        reminders.scheduled[depositNotificationId(h.id, 1)]!.$3,
        DateTime(2027, 6, 21, 9),
      );
      expect(
        reminders.scheduled[depositNotificationId(h.id, 1)]!.$1,
        contains('tomorrow'),
      );
    },
  );

  test('editing reschedules to the new maturity', () async {
    final h = await svc.save(meta: _fd(), currency: 'AED');
    await svc.save(
      id: h.id,
      meta: _fd(end: const CalDate(2027, 12, 22)),
      currency: 'AED',
    );
    expect(reminders.scheduled.length, 2);
    expect(
      reminders.scheduled[depositNotificationId(h.id, 7)]!.$3,
      DateTime(2027, 12, 15, 9),
    );
    expect((await store.holdings(kind: 'fd')).length, 1);
  });

  test('deleting cancels the reminders', () async {
    final a = await svc.save(meta: _fd(), currency: 'AED');
    final b = await svc.save(meta: _fd(), currency: 'INR');
    await svc.delete(a.id);
    expect(await store.holdings(kind: 'fd'), hasLength(1));
    expect(reminders.scheduled.keys.toSet(), {
      depositNotificationId(b.id, 7),
      depositNotificationId(b.id, 1),
    });
  });

  test('a deposit maturing in 3 days gets only the 1 day reminder', () async {
    final h = await svc.save(
      meta: _fd(end: const CalDate(2026, 12, 25)),
      currency: 'AED',
    );
    expect(reminders.scheduled.keys, [depositNotificationId(h.id, 1)]);
  });

  test('a matured deposit schedules nothing', () async {
    await svc.save(
      meta: _fd(
        start: const CalDate(2025, 12, 1),
        end: const CalDate(2026, 12, 1),
      ),
      currency: 'AED',
    );
    expect(reminders.scheduled, isEmpty);
  });

  test('rescheduleDepositReminders re-registers every deposit', () async {
    final a = await svc.save(meta: _fd(), currency: 'AED');
    reminders.scheduled.clear();
    await rescheduleDepositReminders(store, reminders, clock: _now);
    expect(reminders.scheduled.keys.toSet(), {
      depositNotificationId(a.id, 7),
      depositNotificationId(a.id, 1),
    });
  });

  test('renew rolls a cumulative deposit over at its maturity value', () async {
    final old = _fd(
      start: const CalDate(2025, 12, 1),
      end: const CalDate(2026, 12, 1),
    );
    final h = await svc.save(meta: old, currency: 'AED');
    final v = (await svc.deposits()).single;
    final renewed = await svc.renew(v);
    final m = renewed.deposit!;
    expect(renewed.id, h.id);
    expect(m.startOn, const CalDate(2026, 12, 1));
    expect(m.maturesOn, const CalDate(2027, 12, 1));
    expect(m.principalMinor, depositMaturityValueMinor(old));
    expect(m.rateBps, 500);
    expect(reminders.scheduled.length, 2);
  });

  test('renew keeps the principal for a periodic payout deposit', () async {
    final old = _fd(
      start: const CalDate(2025, 12, 1),
      end: const CalDate(2026, 12, 1),
      payout: DepositPayout.periodic,
    );
    await svc.save(meta: old, currency: 'INR');
    final renewed = await svc.renew((await svc.deposits()).single);
    expect(renewed.deposit!.principalMinor, 5000000);
    expect(renewed.valueMinor, 5000000);
  });

  test(
    'upcoming lists maturities within the window and matured ones',
    () async {
      await svc.save(meta: _fd(), currency: 'AED'); // June 2027, too far
      final soon = await svc.save(
        meta: _fd(end: const CalDate(2027, 1, 10)),
        currency: 'AED',
      );
      final done = await svc.save(
        meta: _fd(
          start: const CalDate(2025, 12, 1),
          end: const CalDate(2026, 12, 1),
        ),
        currency: 'INR',
      );
      final up = await depositUpcoming(
        store,
        today: const CalDate(2026, 12, 22),
        withinDays: 30,
      );
      expect(up.map((u) => u.holdingId), [done.id, soon.id]);
      expect(up.first.detail, 'Matured. Renewed or paid out?');
      expect(up.first.status, DueStatus.overdue);
      expect(up.last.title, 'Test Bank fixed deposit');
      expect(up.last.detail, startsWith('Matures in 19 days'));
    },
  );

  test(
    'a deposit view splits interest so far and this financial year',
    () async {
      final m = _fd(
        start: const CalDate(2026, 1, 1),
        end: const CalDate(2028, 1, 1),
      );
      final v = DepositView(
        holding: ManualHolding(
          id: 'x',
          kind: 'fd',
          name: 'Test Bank',
          currency: 'INR',
          valueMinor: 0,
          meta: m.toJson(),
        ),
        meta: m,
        today: const CalDate(2026, 12, 22),
      );
      expect(v.interestSoFarMinor, v.valueMinor - 5000000);
      expect(
        v.interestThisFyMinor,
        interestEarnedMinor(
          m,
          const CalDate(2026, 4, 1),
          const CalDate(2027, 4, 1),
        ),
      );
      expect(v.daysToMaturity, 375);
      expect(v.matured, isFalse);
    },
  );
}
