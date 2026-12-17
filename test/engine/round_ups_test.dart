import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/round_ups.dart';

RoundUpLine _pay(String id, int minor, int day, {bool refund = false}) =>
    RoundUpLine(
      id: id,
      amountMinor: minor,
      on: CalDate(2026, 12, day),
      refund: refund,
    );

RoundUpTally _tally(
  List<RoundUpLine> lines, {
  int step = 500,
  int? cap,
  int moved = 0,
}) => tallyRoundUps(
  lines,
  start: const CalDate(2026, 12, 1),
  end: const CalDate(2027, 1, 1),
  stepMinor: step,
  capMinor: cap,
  movedMinor: moved,
);

void main() {
  group('roundUpOf', () {
    test('rounds up to the next step', () {
      expect(roundUpOf(2340, 500), 160); // AED 23.40 -> 25
      expect(roundUpOf(2340, 100), 60); // -> 24
      expect(roundUpOf(2340, 1000), 660); // -> 30
      expect(roundUpOf(1, 1000), 999);
    });
    test('a payment already on a step adds nothing', () {
      expect(roundUpOf(2000, 500), 0);
      expect(roundUpOf(3000, 1000), 0);
      expect(roundUpOf(0, 500), 0);
      expect(roundUpOf(-500, 500), 0);
    });
  });

  group('tallyRoundUps', () {
    test('synthetic spends tally exactly', () {
      final t = _tally([
        _pay('a', 2340, 2), // +160
        _pay('b', 1875, 5), // +125
        _pay('c', 4000, 6), // exact, +0
        _pay('d', 999, 9), // +1
      ]);
      expect(t.rawMinor, 286);
      expect(t.tallyMinor, 286);
      expect(t.payments, 3);
      expect(t.toMoveMinor, 286);
      expect(t.capReached, isFalse);
    });

    test('a refund reverses its payment round-up', () {
      final t = _tally([
        _pay('a', 2340, 2),
        _pay('b', 1875, 5),
        _pay('b-refund', 1875, 8, refund: true),
      ]);
      expect(t.tallyMinor, 160);
      expect(t.refunds, 1);
    });

    test('deduped captures never double count', () {
      final t = _tally([_pay('a', 2340, 2), _pay('a', 2340, 2)]);
      expect(t.tallyMinor, 160);
      expect(t.payments, 1);
    });

    test('only this month counts, and never below zero', () {
      final t = _tally([
        RoundUpLine(
          id: 'nov',
          amountMinor: 2340,
          on: const CalDate(2026, 11, 30),
        ),
        RoundUpLine(
          id: 'jan',
          amountMinor: 2340,
          on: const CalDate(2027, 1, 1),
        ),
        // A refund this month for a November payment.
        _pay('refund', 2340, 3, refund: true),
      ]);
      expect(t.rawMinor, 0);
      expect(t.tallyMinor, 0);
    });

    test('stops at the monthly cap', () {
      final lines = [for (var i = 0; i < 30; i++) _pay('p$i', 1001, 2)];
      final t = _tally(lines, cap: 10000); // 30 x AED 4.99
      expect(t.rawMinor, 30 * 499);
      expect(t.tallyMinor, 10000);
      expect(t.capReached, isTrue);
    });

    test('what was already moved is not suggested again', () {
      final t = _tally([_pay('a', 2340, 2), _pay('b', 1875, 5)], moved: 200);
      expect(t.toMoveMinor, 85);
      expect(_tally([_pay('a', 2340, 2)], moved: 500).toMoveMinor, 0);
    });
  });

  group('RoundUpPrefs', () {
    test('off by default', () {
      expect(const RoundUpPrefs().enabled, isFalse);
      expect(RoundUpPrefs.fromJson(null).enabled, isFalse);
      expect(RoundUpPrefs.fromJson('junk').stepMinor, 500);
    });
    test('survives a round trip, and drops bad values', () {
      const p = RoundUpPrefs(
        enabled: true,
        goalId: 'g1',
        stepMinor: 1000,
        capMinor: 25000,
        moved: {'2026-12-01': 450},
      );
      final back = RoundUpPrefs.fromJson(p.toJson());
      expect(back.enabled, isTrue);
      expect(back.goalId, 'g1');
      expect(back.stepMinor, 1000);
      expect(back.capMinor, 25000);
      expect(back.moved, {'2026-12-01': 450});
      final bad = RoundUpPrefs.fromJson({
        'enabled': true,
        'stepMinor': 300,
        'capMinor': -5,
        'moved': {'x': 'y'},
      });
      expect(bad.stepMinor, 500);
      expect(bad.capMinor, isNull);
      expect(bad.moved, isEmpty);
    });
  });
}
