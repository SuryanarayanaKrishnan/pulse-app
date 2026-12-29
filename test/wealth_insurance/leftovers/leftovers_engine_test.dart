// Loose ends from the fix workers (Dec 22): "opened / rolled over" deposit
// advice (#628), ended policies (#627), bond coupons counted from today,
// field errors for health cover and car amounts, the 'fund' asset kind.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/holdings/bonds.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/core/engine/mail_wealth.dart';
import 'package:pulse/core/engine/premium_match.dart' show paysPremium;
import 'package:pulse/data/api/dto.dart';
import 'package:pulse/data/health_cover.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/mail_suggestions.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/insurance/health_details.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/vehicle_screens.dart'
    show vehicleAmountError;

const d = CalDate.new;

ManualHolding _fd(
  String id, {
  String bank = 'State Bank of India',
  String currency = 'INR',
  int principal = 12500000,
  CalDate start = const CalDate(2025, 12, 10),
  CalDate matures = const CalDate(2026, 12, 10),
  int rate = 680,
}) => ManualHolding(
  id: id,
  kind: DepositMeta.kind,
  name: bank,
  currency: currency,
  meta: DepositMeta(
    bank: bank,
    principalMinor: principal,
    rateBps: rate,
    startOn: start,
    maturesOn: matures,
  ).toJson(),
);

/// The SBI style one-line advice: opened or rolled over, no rate, no dates.
DepositAdvice _oneLine({int principal = 12500000, String last4 = '4321'}) =>
    DepositAdvice(
      kind: DepositAdviceKind.opened,
      bank: 'State Bank of India',
      country: 'IN',
      currency: 'INR',
      principalMinor: principal,
      last4: last4,
      openedOrRenewed: true,
    );

void main() {
  group('opened or rolled over advice (#628)', () {
    const received = CalDate(2026, 12, 12);

    test('the reader marks the SBI wording', () {
      final a = detectDepositAdvice(
        from: 'alerts@sbi.co.in',
        subject: 'Term Deposit Advice',
        body:
            'Dear Customer, Your Term Deposit is opened / rolled over with A/c '
            'Number 40987654321 for INR 1,25,000.00 at SAMPLE BRANCH.',
      );
      expect(a!.openedOrRenewed, isTrue);
    });

    test('no deposit at that bank: a plain new suggestion', () {
      final a = planDepositAdvice(
        _oneLine(),
        [_fd('other', bank: 'HDFC Bank')],
        const {},
        received: received,
      );
      final s = a as DepositSuggestion;
      expect(s.askRenewal, isFalse);
      expect(s.renewalCandidates, isEmpty);
    });

    test('deposits at that bank: asks, likeliest first, never a blind add', () {
      final a = planDepositAdvice(
        _oneLine(principal: 20000000),
        [
          _fd('far', matures: d(2027, 9, 1)),
          _fd('same-amount', principal: 20000000, matures: d(2027, 6, 1)),
          _fd('near', matures: d(2026, 12, 11)),
          _fd('usd', currency: 'USD'),
          _fd('hdfc', bank: 'HDFC Bank'),
        ],
        const {},
        received: received,
      );
      final s = a as DepositSuggestion;
      expect(s.askRenewal, isTrue);
      // The same amount first, then by how near its maturity is to the mail.
      expect(s.renewalCandidates, ['same-amount', 'near', 'far']);
      expect(s.knownStart, isNull);
      expect(s.knownMaturity, isNull);
      expect(s.complete, isFalse);
    });

    test('a deposit held under another number is not offered', () {
      final a = planDepositAdvice(
        _oneLine(last4: '4321'),
        [_fd('mine'), _fd('other-number')],
        const {'state bank of india|9999': 'other-number'},
        received: received,
      );
      expect((a as DepositSuggestion).renewalCandidates, ['mine']);
    });

    test('the same advice for the deposit it already names: nothing', () {
      final a = planDepositAdvice(
        _oneLine(),
        [_fd('mine')],
        const {'state bank of india|4321': 'mine'},
        received: received,
      );
      expect(a, isA<NoDepositAction>());
    });

    test('a later term on the matched deposit still asks, never rolls', () {
      final advice = DepositAdvice(
        kind: DepositAdviceKind.opened,
        bank: 'State Bank of India',
        country: 'IN',
        currency: 'INR',
        principalMinor: 12500000,
        rateBps: 700,
        startOn: d(2026, 12, 10),
        maturesOn: d(2027, 12, 10),
        last4: '4321',
        openedOrRenewed: true,
      );
      final a = planDepositAdvice(
        advice,
        [_fd('x', principal: 99), _fd('mine')],
        const {'state bank of india|4321': 'mine'},
        received: received,
      );
      final s = a as DepositSuggestion;
      expect(s.renewalCandidates.first, 'mine');
      expect(s.complete, isTrue);
      expect(s.knownStart, d(2026, 12, 10));
      expect(s.knownMaturity, d(2027, 12, 10));
    });

    test('a plain booking for a deposit already held stays quiet', () {
      final booked = DepositAdvice(
        kind: DepositAdviceKind.opened,
        bank: 'State Bank of India',
        country: 'IN',
        currency: 'INR',
        principalMinor: 12500000,
      );
      expect(
        planDepositAdvice(booked, [_fd('mine')], const {}, received: received),
        isA<NoDepositAction>(),
      );
    });

    test('renewal prefill carries the old term on', () {
      final old = _fd('mine').deposit!;
      final m = depositRenewalPrefill(old, principalMinor: 13000000);
      expect(m.startOn, d(2026, 12, 10));
      expect(m.maturesOn, d(2027, 12, 10));
      expect(m.rateBps, 680);
      expect(m.principalMinor, 13000000);
      expect(m.bank, 'State Bank of India');
    });

    test('renewal prefill takes what the mail gave', () {
      final old = _fd('mine').deposit!;
      final m = depositRenewalPrefill(
        old,
        principalMinor: 13000000,
        rateBps: 715,
        startOn: d(2026, 12, 11),
        maturesOn: d(2028, 12, 11),
      );
      expect(m.rateBps, 715);
      expect(m.startOn, d(2026, 12, 11));
      expect(m.maturesOn, d(2028, 12, 11));
    });

    test('a deposit counted in days renews for as many days', () {
      final old = _fd(
        'days',
        start: d(2026, 1, 1),
        matures: d(2026, 4, 11),
      ).deposit!;
      final m = depositRenewalPrefill(old, principalMinor: 100);
      expect(m.startOn, d(2026, 4, 11));
      expect(m.maturesOn.daysSince(m.startOn), 100);
    });
  });

  group('ended policies (#627)', () {
    final now = DateTime.utc(2026, 12, 22, 6);
    const today = CalDate(2026, 12, 22);

    InsuranceService rig(RecordingReminders r, MemoryInsuranceStore s) =>
        InsuranceService(store: s, reminders: r, clock: () => now);

    const health = InsurancePolicy(
      id: '',
      kind: PolicyKind.health,
      insurer: 'Sample Health',
      policyNumber: 'HX00011234',
      premiumMinor: 50000,
      premiumFrequency: PremiumFrequency.monthly,
      startOn: CalDate(2026, 1, 5),
      renewsOn: CalDate(2027, 1, 5),
    );

    test('reasons read and write', () {
      expect(PolicyEndReason.lapsed.label, 'Lapsed');
      expect(
        PolicyEndReason.fromWire('surrendered'),
        PolicyEndReason.surrendered,
      );
      expect(PolicyEndReason.fromWire('nope'), isNull);
      expect(health.isEnded, isFalse);
    });

    test('ending stops reminders, Upcoming, premiums and the totals', () async {
      final r = RecordingReminders();
      final store = MemoryInsuranceStore();
      final svc = rig(r, store);
      final p = await svc.savePolicy(health);
      final other = await svc.savePolicy(
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.motor,
          insurer: 'Sample Motor',
          premiumMinor: 120000,
          renewsOn: CalDate(2027, 1, 10),
        ),
      );
      await svc.saveClaim(
        InsuranceClaim(
          id: '',
          policyId: p.id,
          claimedOn: d(2026, 12, 1),
          amountClaimedMinor: 30000,
        ),
      );
      expect(
        InsuranceService.reminderIds(p.id).where(r.scheduled.containsKey),
        isNotEmpty,
      );
      expect((await svc.upcoming()).where((u) => u.policyId == p.id).length, 3);

      final ended = await svc.endPolicy(
        p.id,
        reason: PolicyEndReason.cancelled,
        on: d(2026, 12, 20),
      );
      expect(ended!.isEnded, isTrue);
      expect(ended.endedOn, d(2026, 12, 20));
      expect(ended.endReason, PolicyEndReason.cancelled);
      expect(
        InsuranceService.reminderIds(p.id).where(r.scheduled.containsKey),
        isEmpty,
      );
      expect(nextPremiumDate(ended, today), isNull);
      expect(paysPremium(ended), isFalse);
      // Only its open claim stays: the insurer still owes the answer.
      final up = (await svc.upcoming()).where((u) => u.policyId == p.id);
      expect(up.map((u) => u.kind), [PolicyUpcomingKind.claim]);
      // Totals and the count leave it out.
      final sum = svc.summarise(await svc.policies(), null);
      expect(sum.count, 1);
      expect(sum.ended, 1);
      expect(sum.nextPolicy?.id, other.id);
      expect(sum.yearlyPremiumMinor, 120000);
      // A restart never brings its reminders back.
      await svc.rescheduleAll();
      expect(
        InsuranceService.reminderIds(p.id).where(r.scheduled.containsKey),
        isEmpty,
      );
      // Editing it keeps it ended.
      final edited = await svc.savePolicy(ended.copyWith(notes: 'Closed'));
      expect(edited.isEnded, isTrue);
      expect(
        InsuranceService.reminderIds(p.id).where(r.scheduled.containsKey),
        isEmpty,
      );

      final back = await svc.reopenPolicy(p.id);
      expect(back!.isEnded, isFalse);
      expect(back.details.containsKey(PolicyEndKeys.endReason), isFalse);
      expect(
        InsuranceService.reminderIds(p.id).where(r.scheduled.containsKey),
        isNotEmpty,
      );
      expect(svc.summarise(await svc.policies(), null).count, 2);
    });

    test('a savings plan keeps its cash value aside while ended', () async {
      final svc = rig(RecordingReminders(), MemoryInsuranceStore());
      final p = await svc.savePolicy(
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.lifeSavings,
          insurer: 'Sample Life',
          currency: 'INR',
          cashValueMinor: 18430000,
          maturesOn: CalDate(2035, 3, 1),
        ),
      );
      final ended = await svc.endPolicy(
        p.id,
        reason: PolicyEndReason.surrendered,
      );
      expect(ended!.cashValueMinor, isNull);
      expect(ended.details[PolicyEndKeys.cashValueAtEnd], 18430000);
      expect(ended.endedOn, today);
      final back = await svc.reopenPolicy(p.id);
      expect(back!.cashValueMinor, 18430000);
      expect(back.details.containsKey(PolicyEndKeys.cashValueAtEnd), isFalse);
    });

    test('mail never changes an ended policy', () {
      final ended = health.copyWith(
        details: {
          PolicyEndKeys.endedOn: '2026-12-01',
          PolicyEndKeys.endReason: 'lapsed',
        },
      );
      final saved = InsurancePolicy(
        id: 'p1',
        kind: ended.kind,
        insurer: ended.insurer,
        policyNumber: ended.policyNumber,
        renewsOn: ended.renewsOn,
        premiumMinor: ended.premiumMinor,
        details: ended.details,
      );
      InsuranceMailResult mail(InsuranceMailKind k) => InsuranceMailResult(
        kind: k,
        insurer: 'Sample Health',
        policyKind: PolicyKind.health,
        confidence: 0.9,
        policyRefLast4: '1234',
        renewsOn: d(2028, 1, 5),
        premiumMinor: 50000,
        endReason: PolicyEndReason.cancelled,
      );
      for (final k in [
        InsuranceMailKind.policyEnded,
        InsuranceMailKind.renewalDue,
        InsuranceMailKind.premiumPaid,
      ]) {
        expect(
          planInsuranceMail(mail(k), [saved], received: today).runtimeType,
          NoInsuranceAction,
          reason: k.name,
        );
      }
      // The same policy still running gets the offer.
      final live = InsurancePolicy(
        id: 'p1',
        kind: PolicyKind.health,
        insurer: 'Sample Health',
        policyNumber: 'HX00011234',
      );
      final o = planInsuranceMail(mail(InsuranceMailKind.policyEnded), [
        live,
      ], received: today);
      expect(o, isA<PolicyEndOffer>());
      expect(
        (o as PolicyEndOffer).title,
        'Mark Sample Health policy as cancelled?',
      );
    });

    test('resolveRef clears only that kind for that policy', () async {
      final store = MailSuggestionStore(MemoryMailSuggestionKv());
      MailSuggestion s(String id, MailSuggestionKind k, String ref) =>
          MailSuggestion(
            id: id,
            kind: k,
            title: id,
            detail: '',
            date: today,
            seenOn: today,
            refId: ref,
          );
      await store.add(s('end-a', MailSuggestionKind.endPolicy, 'a'));
      await store.add(s('end-b', MailSuggestionKind.endPolicy, 'b'));
      await store.add(s('note-a', MailSuggestionKind.policyRenewed, 'a'));
      await store.resolveRef('a', MailSuggestionKind.endPolicy);
      final left = (await store.all(today: today)).map((x) => x.id);
      expect(left, unorderedEquals(['end-b', 'note-a']));
      // Resolved for good: the same mail read again does not bring it back.
      expect(
        await store.add(s('end-a', MailSuggestionKind.endPolicy, 'a')),
        isFalse,
      );
    });
  });

  group('bond coupons from today', () {
    BondMeta bond({
      int perYear = 2,
      CalDate? issued,
      CalDate matures = const CalDate(2031, 1, 15),
    }) => BondMeta(
      faceValueMinor: 100000,
      units: 10,
      couponRateBps: 800,
      couponsPerYear: perYear,
      issuedOn: issued,
      maturesOn: matures,
    );

    final bonds = [
      bond(issued: d(2024, 1, 15)),
      bond(perYear: 1),
      bond(perYear: 4, matures: d(2096, 6, 30)),
      bond(perYear: 12, issued: d(2026, 12, 1), matures: d(2027, 3, 1)),
      bond(perYear: 2, issued: d(2026, 12, 20), matures: d(2027, 12, 22)),
      bond(perYear: 0),
      bond(perYear: 2, matures: d(2026, 12, 22)),
      bond(perYear: 2, matures: d(2026, 1, 15)),
    ];

    for (final on in [d(2026, 12, 22), d(2028, 2, 29), d(2030, 7, 15)]) {
      test('next year on ${on.toIso()} matches the full schedule', () {
        for (final m in bonds) {
          final v = BondView(
            ManualHolding(id: 'b', kind: BondMeta.kind, name: 'Bond'),
            m,
            on,
          );
          final end = CalDate(
            on.year + 1,
            on.month,
            on.day == 29 ? 28 : on.day,
          );
          final want = [
            for (final x in couponDates(m))
              if (x >= on && x <= end) x,
          ];
          expect([for (final (x, _) in v.nextYearCoupons) x], want);
        }
      });
    }

    test('Upcoming lists the same coupons as the full schedule', () {
      const today = CalDate(2026, 12, 22);
      final views = [
        for (var i = 0; i < bonds.length; i++)
          BondView(
            ManualHolding(id: 'b$i', kind: BondMeta.kind, name: 'Bond $i'),
            bonds[i],
            today,
          ),
      ];
      final got = bondUpcoming(views, today, days: 120)
          .where((u) => u.kind == BondEventKind.coupon)
          .map((u) => '${u.refId} ${u.date.toIso()}')
          .toList();
      final want = <String>[];
      for (final v in views) {
        for (final x in couponDates(v.meta)) {
          if (x >= today &&
              x <= today.addDays(120) &&
              couponOnMinor(v.meta, x) > 0) {
            want.add('${v.id} ${x.toIso()}');
          }
        }
      }
      expect(got..sort(), want..sort());
    });
  });

  group('amount field errors', () {
    test('health cover money and percent fields say why', () {
      final f = HealthCoverForm(const HealthCover());
      addTearDown(f.dispose);
      expect(f.amountsOk, isTrue);
      f.limit.text = '-500';
      expect(
        HealthCoverForm.moneyError(f.limit),
        'Enter an amount of zero or more',
      );
      expect(f.amountsOk, isFalse);
      f.limit.text = '99999999999999999999';
      expect(HealthCoverForm.moneyError(f.limit), 'That amount is too big');
      f.limit.text = '250,000';
      expect(HealthCoverForm.moneyError(f.limit), isNull);
      f.deductible.text = '-1';
      expect(HealthCoverForm.moneyError(f.deductible), isNotNull);
      f.deductible.text = '';
      f.copay.text = '120';
      expect(
        HealthCoverForm.percentError(f.copay),
        'Enter a percent from 0 to 100',
      );
      f.copay.text = '-5';
      expect(HealthCoverForm.percentError(f.copay), isNotNull);
      f.copay.text = '20';
      expect(f.amountsOk, isTrue);
      expect(f.toCover().annualLimitMinor, 25000000);
      expect(f.toCover().copayPercent, 20);
    });

    test('car amounts say why', () {
      expect(vehicleAmountError('', allowZero: false), isNull);
      expect(vehicleAmountError('85,000', allowZero: false), isNull);
      expect(
        vehicleAmountError('99999999999999999999', allowZero: false),
        'That amount is too big',
      );
      expect(
        vehicleAmountError('-5000', allowZero: false),
        'Enter an amount more than zero',
      );
      expect(
        vehicleAmountError('0', allowZero: false),
        'Enter an amount more than zero',
      );
      expect(vehicleAmountError('0', allowZero: true), isNull);
      expect(
        vehicleAmountError('-1', allowZero: true),
        'Enter an amount of zero or more',
      );
    });
  });

  test("the API's 'fund' asset is a mutual fund", () {
    final a = AssetDto.fromJson({
      'id': 'f1',
      'kind': 'fund',
      'name': 'Sample Index Fund',
      'manual_value_minor': 1234500,
    }).toDomain();
    expect(a.kind, AssetKind.funds);
    expect(a.value, 12345);
  });
}
