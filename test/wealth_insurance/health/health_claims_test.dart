import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/valuation.dart';
import 'package:pulse/data/health_claims.dart';
import 'package:pulse/data/health_cover.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/models.dart';

InsurancePolicy _policy({
  String id = 'p1',
  CalDate? renewsOn = const CalDate(2027, 4, 1),
  CalDate? startOn,
  int? limit = 5000000,
  String currency = 'AED',
}) => InsurancePolicy(
  id: id,
  kind: PolicyKind.health,
  insurer: 'Sample Health',
  renewsOn: renewsOn,
  startOn: startOn,
  currency: currency,
  details: HealthCover(annualLimitMinor: limit).writeTo(const {}),
);

InsuranceClaim _claim(
  CalDate on,
  int claimed, {
  String id = '',
  ClaimStatus status = ClaimStatus.approved,
  int? approved,
  int? paid,
  String currency = 'AED',
  String policyId = 'p1',
}) => InsuranceClaim(
  id: id,
  policyId: policyId,
  claimedOn: on,
  currency: currency,
  amountClaimedMinor: claimed,
  amountApprovedMinor: approved,
  amountPaidMinor: paid,
  status: status,
);

Transaction _tx(
  String id,
  double amount,
  DateTime at, {
  bool income = true,
  String currency = 'AED',
}) => Transaction(
  id: id,
  merchant: 'Sample Insurer Payout',
  amount: amount,
  category: SpendCategory.defaults.first,
  date: at,
  source: TxSource.sms,
  cardId: 'acct',
  accountLabel: 'Current account',
  isIncome: income,
  currency: currency,
);

/// Noon in Dubai on that day.
DateTime _d(int y, int m, int d) => DateTime.utc(y, m, d, 8);

void main() {
  group('policy year', () {
    test('runs between renewal anniversaries', () {
      final p = _policy(renewsOn: const CalDate(2027, 4, 1));
      expect(
        policyYearOf(p, const CalDate(2026, 12, 22)),
        const PolicyYear(CalDate(2026, 4, 1), CalDate(2027, 4, 1)),
      );
      expect(
        policyYearOf(p, const CalDate(2027, 4, 1)),
        const PolicyYear(CalDate(2027, 4, 1), CalDate(2028, 4, 1)),
      );
      expect(
        policyYearOf(p, const CalDate(2026, 3, 31)),
        const PolicyYear(CalDate(2025, 4, 1), CalDate(2026, 4, 1)),
      );
    });

    test('uses the start date without a renewal date, else the calendar', () {
      final s = _policy(renewsOn: null, startOn: const CalDate(2024, 2, 29));
      expect(
        policyYearOf(s, const CalDate(2026, 3, 10)),
        const PolicyYear(CalDate(2026, 2, 28), CalDate(2027, 2, 28)),
      );
      final none = _policy(renewsOn: null);
      expect(
        policyYearOf(none, const CalDate(2026, 6, 1)),
        const PolicyYear(CalDate(2026, 1, 1), CalDate(2027, 1, 1)),
      );
    });
  });

  group('limit used', () {
    final p = _policy();

    test('counts approved and paid claims in this policy year only', () {
      final claims = [
        // Last policy year: not counted.
        _claim(const CalDate(2026, 3, 20), 400000, approved: 400000),
        // This year, approved for less than claimed.
        _claim(const CalDate(2026, 5, 2), 120000, approved: 100000),
        // This year, paid back with no approved amount typed.
        _claim(
          const CalDate(2026, 11, 1),
          90000,
          status: ClaimStatus.paid,
          paid: 80000,
        ),
        // Approved with nothing else typed: the claimed amount counts.
        _claim(const CalDate(2026, 12, 1), 30000),
        // Waiting, asked for more, rejected: none count.
        _claim(
          const CalDate(2026, 12, 2),
          50000,
          status: ClaimStatus.submitted,
        ),
        _claim(
          const CalDate(2026, 12, 3),
          50000,
          status: ClaimStatus.infoRequested,
        ),
        _claim(
          const CalDate(2026, 12, 4),
          50000,
          status: ClaimStatus.rejected,
          approved: 50000,
        ),
        // Another currency or another policy: not counted.
        _claim(const CalDate(2026, 12, 5), 50000, currency: 'INR'),
        _claim(const CalDate(2026, 12, 6), 50000, policyId: 'p2'),
      ];
      final use = limitUsed(p, claims, const CalDate(2026, 12, 22));
      expect(use.usedMinor, 100000 + 80000 + 30000);
      expect(use.claimsCounted, 3);
      expect(use.limitMinor, 5000000);
      expect(use.leftMinor, 5000000 - 210000);
      expect(use.fraction, closeTo(210000 / 5000000, 1e-9));
    });

    test('a new policy year starts from zero', () {
      final claims = [_claim(const CalDate(2027, 3, 31), 100000)];
      expect(
        limitUsed(p, claims, const CalDate(2027, 3, 31)).usedMinor,
        100000,
      );
      expect(limitUsed(p, claims, const CalDate(2027, 4, 1)).usedMinor, 0);
    });

    test('caps the bar at full and has no fraction without a limit', () {
      final over = [_claim(const CalDate(2026, 6, 1), 6000000)];
      final use = limitUsed(p, over, const CalDate(2026, 12, 22));
      expect(use.fraction, 1);
      expect(use.leftMinor, 0);
      expect(
        limitUsed(
          _policy(limit: null),
          over,
          const CalDate(2026, 12, 22),
        ).fraction,
        isNull,
      );
    });
  });

  group('reimbursement suggestions', () {
    final claim = _claim(
      const CalDate(2026, 11, 1),
      120000,
      id: 'c1',
      approved: 100000,
    );

    test('suggests credits within 3% and 60 days, closest first', () {
      final ledger = [
        _tx('exact', 1000.00, _d(2026, 11, 20)),
        _tx('near', 1025.00, _d(2026, 11, 5)),
        _tx('low', 975.00, _d(2026, 12, 31)), // day 60
        _tx('sameday', 1001.00, _d(2026, 11, 1)),
      ];
      final s = reimbursementSuggestions(claim, ledger);
      expect(s.map((t) => t.id), ['exact', 'sameday', 'near', 'low']);
    });

    test('leaves out what is not the payback', () {
      final ledger = [
        _tx('too-much', 1031.00, _d(2026, 11, 10)), // over 3%
        _tx('too-little', 969.00, _d(2026, 11, 10)), // under 3%
        _tx('before', 1000.00, _d(2026, 10, 31)), // before the claim
        _tx('late', 1000.00, _d(2027, 1, 1)), // day 61
        _tx('spend', 1000.00, _d(2026, 11, 10), income: false), // a debit
        _tx('inr', 1000.00, _d(2026, 11, 10), currency: 'INR'),
        _tx('taken', 1000.00, _d(2026, 11, 10)), // linked to another claim
      ];
      expect(
        reimbursementSuggestions(claim, ledger, linkedElsewhere: {'taken'}),
        isEmpty,
      );
    });

    test('uses the claimed amount until an approved one is typed', () {
      final pending = _claim(
        const CalDate(2026, 11, 1),
        120000,
        status: ClaimStatus.submitted,
      );
      final s = reimbursementSuggestions(pending, [
        _tx('a', 1200.00, _d(2026, 11, 9)),
        _tx('b', 1000.00, _d(2026, 11, 9)),
      ]);
      expect(s.map((t) => t.id), ['a']);
    });

    test('linking marks it paid and keeps a typed paid amount', () {
      final t = _tx('exact', 998.50, _d(2026, 11, 20));
      final linked = linkReimbursement(claim, t);
      expect(linked.paidTxId, 'exact');
      expect(linked.status, ClaimStatus.paid);
      expect(linked.amountPaidMinor, 99850);
      final typed = linkReimbursement(
        claim.copyWith(amountPaidMinor: 99000),
        t,
      );
      expect(typed.amountPaidMinor, 99000);
      expect(unlinkReimbursement(linked).paidTxId, isNull);
      expect(unlinkReimbursement(linked).status, ClaimStatus.paid);
    });
  });

  group('service', () {
    late MemoryInsuranceStore store;
    late InsuranceService svc;
    setUp(() {
      store = MemoryInsuranceStore();
      svc = InsuranceService(
        store: store,
        reminders: RecordingReminders(),
        clock: () => DateTime.utc(2026, 12, 22, 8),
      );
    });

    test('open claims show in Upcoming until paid back or rejected', () async {
      final p = await svc.savePolicy(
        _policy(id: '', renewsOn: const CalDate(2027, 9, 1)),
      );
      final c = await svc.saveClaim(
        InsuranceClaim(
          id: '',
          policyId: p.id,
          member: 'Person One',
          claimedOn: const CalDate(2026, 12, 1),
          amountClaimedMinor: 120000,
        ),
      );
      var up = await svc.upcoming();
      expect(up.single.kind, PolicyUpcomingKind.claim);
      expect(up.single.claimId, c.id);
      expect(up.single.detail, contains('AED 1,200 for Person One'));
      expect(up.single.status, DueStatus.upcoming);

      await svc.saveClaim(c.copyWith(status: ClaimStatus.infoRequested));
      up = await svc.upcoming();
      expect(up.single.detail, contains('more info asked'));
      expect(up.single.status, DueStatus.dueSoon);

      await svc.saveClaim(c.copyWith(status: ClaimStatus.approved));
      expect((await svc.upcoming()).single.kind, PolicyUpcomingKind.claim);

      await svc.saveClaim(c.copyWith(status: ClaimStatus.paid));
      expect(await svc.upcoming(), isEmpty);
      await svc.saveClaim(c.copyWith(status: ClaimStatus.rejected));
      expect(await svc.upcoming(), isEmpty);
    });

    test('a claim is kept in its policy currency', () async {
      final p = await svc.savePolicy(_policy(id: '', currency: 'INR'));
      final c = await svc.saveClaim(
        _claim(const CalDate(2026, 12, 1), 500000, policyId: p.id),
      );
      expect(c.currency, 'INR');
    });

    test('deleting a base keeps its top-up unlinked, or deletes it', () async {
      final base = await svc.savePolicy(_policy(id: ''));
      Future<InsurancePolicy> topUp() => svc.savePolicy(
        InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Sample Top Up',
          renewsOn: const CalDate(2027, 4, 1),
          details: HealthCover(
            layer: HealthLayer.topUp,
            basePolicyId: base.id,
            deductibleMinor: 1000000,
          ).writeTo(const {}),
        ),
      );
      final t1 = await topUp();
      await svc.deletePolicy(base.id);
      final kept = (await svc.policies()).single;
      expect(kept.id, t1.id);
      final cover = HealthCover.of(kept);
      expect(cover.basePolicyId, isNull);
      expect(cover.layer, HealthLayer.topUp);
      expect(cover.deductibleMinor, 1000000);

      final base2 = await svc.savePolicy(_policy(id: ''));
      await svc.savePolicy(
        kept.copyWith(
          details: HealthCover(
            layer: HealthLayer.topUp,
            basePolicyId: base2.id,
          ).writeTo(kept.details),
        ),
      );
      await svc.deletePolicy(base2.id, deleteTopUps: true);
      expect(await svc.policies(), isEmpty);
    });
  });
}
