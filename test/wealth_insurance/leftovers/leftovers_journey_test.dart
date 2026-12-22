// Loose ends, end to end through the real app at /wealth (Dec 22): a policy
// marked as ended by hand and from the insurer's mail (#627), the "opened /
// rolled over" deposit advice asking new or renewal (#628), and field
// errors on the health cover and car sheets. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/health_cover.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/policy_detail_screen.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/mail_wealth.dart';

import '../../qa/harness.dart';
import '../gmail_plans/plan_support.dart';
import '../journeys/journey_kit.dart';

Future<InsurancePolicy> _seedPolicy(Journey j, InsurancePolicy p) => j.app.real(
  () => j.app.container.read(insuranceServiceProvider).savePolicy(p),
);

Future<InsurancePolicy> _policy(Journey j, String id) async =>
    (await j.app.real(
      () => j.app.container.read(insuranceServiceProvider).policies(),
    )).singleWhere((p) => p.id == id);

/// Hands [m] to the app's own mail reader, as the receipt scan does, on
/// [plan], then refreshes what a scan refreshes.
Future<bool> _read(
  Journey j,
  String from,
  String subject,
  String body, {
  MailAccess plan = MailAccess.plus,
  int daysAgo = 2,
}) async {
  final reader = j.app.container.read(mailWealthReaderProvider)
    ..scanPlan = plan;
  final took = await j.app.real(
    () => reader.read(
      ReceiptMessage(
        id: 'm-$subject',
        from: from,
        subject: subject,
        body: body,
        receivedAt: journeyNow.subtract(Duration(days: daysAgo)),
      ),
    ),
  );
  refreshAfterMailScan(j.app.container.invalidate);
  await j.settle();
  return took;
}

/// What Upcoming lists on Wealth, read fresh (the policies changed).
Future<Iterable<String>> _upcomingRefs(Journey j) async {
  j.app.container
    ..invalidate(policiesProvider)
    ..invalidate(policyUpcomingProvider);
  // On the Wealth tab, as the person would look.
  await j.upcomingOnWealth();
  return [for (final u in await j.upcoming()) u.refId];
}

List<int> _policyReminders(Journey j, String id) => [
  for (final n in InsuranceService.reminderIds(id))
    if (j.reminders.scheduled.containsKey(n)) n,
];

Future<String> _insuranceCard(Journey j) async {
  j.app.container
    ..invalidate(policiesProvider)
    ..invalidate(insuranceSummaryProvider);
  await j.app.go('/wealth-section/insuranceValue');
  await j.settle(4);
  final row = find.byKey(const Key('insurance-section'));
  await j.reveal(row);
  expect(row, findsOneWidget);
  return [
    for (final e
        in find.descendant(of: row, matching: find.byType(RichText)).evaluate())
      (e.widget as RichText).text.toPlainText(),
  ].join(' | ');
}

const _sbiFrom = 'SBI <donotreply.sbialerts@alerts.sbi.bank.in>';
const _sbiSubject = 'Fixed Deposit Advice';
const _sbiBody =
    'Dear Customer,\r\n'
    'A fixed deposit is successfully opened /rolled over with Account '
    'Number 40987654321 for INR 1,25,000.00 at SAMPLE BRANCH, KOCHI .\r\n'
    'Fixed Deposit Advice is attached as password protected PDF file '
    'for your information and record.\r\n'
    'THIS IS A SYSTEM GENERATED EMAIL. PLEASE DO NOT RESPOND.';

Future<ManualHolding> _seedDeposit(Journey j) => j.app.real(
  () => j.app.container
      .read(depositServiceProvider)
      .save(
        meta: const DepositMeta(
          bank: 'State Bank of India',
          principalMinor: 12500000,
          rateBps: 680,
          startOn: CalDate(2025, 12, 20),
          maturesOn: CalDate(2026, 12, 20),
        ),
        currency: 'INR',
      ),
);

void main() {
  testWidgets('a policy marked as ended stops its reminders and leaves '
      'Upcoming and the totals, then comes back', (tester) async {
    await journey(tester, (j) async {
      final p = await _seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Sample Health',
          policyNumber: 'HX00011234',
          premiumMinor: 50000,
          premiumFrequency: PremiumFrequency.monthly,
          startOn: CalDate(2026, 1, 5),
          renewsOn: CalDate(2027, 1, 5),
        ),
      );
      expect(_policyReminders(j, p.id), isNotEmpty);
      expect(await _upcomingRefs(j), contains(p.id));
      expect(await _insuranceCard(j), contains('1 policy'));

      // Policy page: Mark as ended, pick what happened, save.
      await j.app.go(Routes.insurance);
      await j.tapKey('policy-row-${p.id}');
      expect(find.byType(PolicyDetailScreen), findsOneWidget);
      await j.tapKey('policy-end');
      expect(find.text('Mark as ended'), findsWidgets);
      PrimaryButton save() => tester.widget<PrimaryButton>(
        find.byKey(const Key('policy-end-save')),
      );
      expect(save().onPressed, isNull, reason: 'a reason first');
      await j.tapKey('policy-end-reason-cancelled');
      expect(save().onPressed, isNotNull);
      await j.tapKey('policy-end-save');

      final ended = await _policy(j, p.id);
      expect(ended.isEnded, isTrue);
      expect(ended.endReason, PolicyEndReason.cancelled);
      expect(ended.endedOn, journeyToday);
      expect(_policyReminders(j, p.id), isEmpty);
      // The page says so.
      await j.scrollToTop();
      expect(
        tester.widget<Text>(find.byKey(const Key('policy-countdown'))).data,
        'Ended',
      );
      expect(find.byKey(const Key('policy-status-ended')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('policy-status-ended'))).data,
        'Ended, cancelled, 22 Dec 2026',
      );
      await j.reveal(find.byKey(const Key('policy-reopen')));
      expect(find.byKey(const Key('policy-reopen')), findsOneWidget);
      expect(find.byKey(const Key('policy-end')), findsNothing);
      await j.back();

      // The list: under Ended, marked Ended.
      expect(find.text('Ended'), findsWidgets);
      expect(find.byKey(Key('policy-ended-${p.id}')), findsOneWidget);
      // Gone from Upcoming and the card's count and premium total.
      expect(await _upcomingRefs(j), isNot(contains(p.id)));
      final card = await _insuranceCard(j);
      expect(card, contains('No active policies'), reason: card);
      expect(card, contains('1 ended'), reason: card);
      expect(card, isNot(contains('a year')), reason: card);
      expect(find.byKey(const Key('insurance-yearly')), findsNothing);

      // Mark as active again: reminders and Upcoming are back.
      await j.app.go(Routes.insurance);
      await j.tapKey('policy-row-${p.id}');
      await j.tapKey('policy-reopen');
      expect((await _policy(j, p.id)).isEnded, isFalse);
      expect(_policyReminders(j, p.id), isNotEmpty);
      expect(await _upcomingRefs(j), contains(p.id));
      expect(await _insuranceCard(j), contains('1 policy'));
    });
  });

  testWidgets('the insurer says a savings plan was surrendered: Plus asks, '
      'and only the yes ends it and takes its value out of net worth', (
    tester,
  ) async {
    addTearDown(() => MailGate.current = MailAccess.free);
    final j = await Journey.open(tester, overrides: [plusPlan()]);
    await qaGuard(j.app, () async {
      final p = await _seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.lifeSavings,
          insurer: 'Acme Life',
          policyNumber: '55001234',
          currency: 'AED',
          cashValueMinor: 4000000,
          maturesOn: CalDate(2027, 1, 10),
        ),
      );
      final before = await j.total();
      expect(_policyReminders(j, p.id), isNotEmpty);

      const from = 'Acme Life <service@acmelife.example>';
      const subject = 'Surrender of Policy No. 55001234';
      const body =
          'Dear customer,\nYour surrender request has been processed and the '
          'surrender value of AED 40,000.00 has been credited to your '
          'bank account on 18/12/2026.\nPolicy No: 55001234';

      // On the free plan the mail is only kept out of spending.
      expect(
        await _read(j, from, subject, body, plan: MailAccess.free),
        isTrue,
      );
      expect((await _policy(j, p.id)).isEnded, isFalse);

      expect(await _read(j, from, subject, body), isTrue);
      // Never ended by itself.
      expect((await _policy(j, p.id)).isEnded, isFalse);
      expect(_policyReminders(j, p.id), isNotEmpty);

      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text('Mark Acme Life policy as surrendered?'),
      );
      expect(row, findsOneWidget);
      await j.tap(row);
      // The sheet comes with the reason picked from the mail.
      expect(find.text('Mark as ended'), findsWidgets);
      final pill = tester.widget<Pill>(
        find.byKey(const Key('policy-end-reason-surrendered')),
      );
      expect(pill.selected, isTrue);
      await j.tapKey('policy-end-save');

      final ended = await _policy(j, p.id);
      expect(ended.isEnded, isTrue);
      expect(ended.endReason, PolicyEndReason.surrendered);
      expect(ended.endedOn, const CalDate(2026, 12, 20));
      expect(ended.details[PolicyEndKeys.cashValueAtEnd], 4000000);
      expect(_policyReminders(j, p.id), isEmpty);
      expect(await j.total(), aedClose(before - 40000));
      expect(
        (await j.assets()).where((a) => a.id == 'policy:${p.id}'),
        isEmpty,
      );
      await j.upcomingOnWealth();
      expect(find.text('Mark Acme Life policy as surrendered?'), findsNothing);
      // Read again: the offer never comes back.
      await _read(j, from, subject, body);
      await j.upcomingOnWealth();
      expect(find.text('Mark Acme Life policy as surrendered?'), findsNothing);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('"opened / rolled over" asks new or renewal; a renewal rolls '
      'the saved deposit to its new term', (tester) async {
    addTearDown(() => MailGate.current = MailAccess.free);
    final j = await Journey.open(tester, overrides: [plusPlan()]);
    await qaGuard(j.app, () async {
      final fd = await _seedDeposit(j);
      expect(await _read(j, _sbiFrom, _sbiSubject, _sbiBody), isTrue);
      expect((await j.holdings('fd')).single.id, fd.id, reason: 'no add');

      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text(
          'State Bank of India fixed deposit opened or renewed',
        ),
      );
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: list,
          matching: find.textContaining(
            'New deposit or a renewal of one you have?',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('Add this fixed deposit?'), findsNothing);

      await j.tap(row);
      expect(find.text('New deposit or a renewal of one you have?'), findsOne);
      await j.tapKey('deposit-choice-renew-${fd.id}');
      expect(find.text('Edit fixed deposit'), findsOneWidget);
      await j.tapKey('fd_save');

      final all = await j.holdings('fd');
      expect(all, hasLength(1), reason: 'the same deposit, renewed');
      final m = all.single.deposit!;
      expect(all.single.id, fd.id);
      expect(m.principalMinor, 12500000);
      expect(m.rateBps, 680, reason: 'the mail gave no rate');
      expect(m.startOn, const CalDate(2026, 12, 20));
      expect(m.maturesOn, const CalDate(2027, 12, 20));
      for (final dd in depositReminderDays) {
        final r = j.reminders.scheduled[depositNotificationId(fd.id, dd)];
        expect(r, isNotNull);
        expect(r!.$3.year, 2027);
      }
      final keys = await j.app.real(
        () => j.app.container.read(mailSuggestionStoreProvider).depositKeys(),
      );
      expect(keys, {'state bank of india|4321': fd.id});
      await j.upcomingOnWealth();
      expect(
        find.text('State Bank of India fixed deposit opened or renewed'),
        findsNothing,
      );
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('"opened / rolled over" picked as new adds a second deposit', (
    tester,
  ) async {
    addTearDown(() => MailGate.current = MailAccess.free);
    final j = await Journey.open(tester, overrides: [plusPlan()]);
    await qaGuard(j.app, () async {
      final fd = await _seedDeposit(j);
      await _read(j, _sbiFrom, _sbiSubject, _sbiBody);
      final list = await j.upcomingOnWealth();
      await j.tap(
        find.descendant(
          of: list,
          matching: find.text(
            'State Bank of India fixed deposit opened or renewed',
          ),
        ),
      );
      await j.tapKey('deposit-choice-new');
      expect(find.text('Add a fixed deposit'), findsOneWidget);
      // The mail gave no rate: the sheet asks for it.
      await j.type('fd_rate', '7.1');
      await j.tapKey('fd_save');
      final all = await j.holdings('fd');
      expect(all, hasLength(2));
      final added = all.singleWhere((h) => h.id != fd.id).deposit!;
      expect(added.principalMinor, 12500000);
      expect(added.rateBps, 710);
      expect(
        (await j.holdings('fd'))
            .singleWhere((h) => h.id == fd.id)
            .deposit!
            .maturesOn,
        const CalDate(2026, 12, 20),
        reason: 'the old one is untouched',
      );
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('health cover and car amounts say why they cannot be saved', (
    tester,
  ) async {
    await journey(tester, (j) async {
      await j.addFromWealth('policy');
      expect(find.text('Add a policy'), findsOneWidget);
      await j.tap(find.text(PolicyKind.health.label));
      await j.type('policy-insurer', 'Sample Health');
      await j.tapKey('policy-date');
      await j.pickDate(const CalDate(2027, 6, 1));
      await j.tapKey('policy-cover');
      PrimaryButton save() =>
          tester.widget<PrimaryButton>(find.byKey(const Key('policy-save')));
      expect(save().onPressed, isNotNull);

      await j.reveal(find.byKey(const Key('health-limit')));
      await j.type('health-limit', '-5000');
      expect(find.text('Enter an amount of zero or more'), findsOneWidget);
      expect(save().onPressed, isNull);
      await j.type('health-limit', '99999999999999999999');
      expect(find.text('That amount is too big'), findsOneWidget);
      expect(save().onPressed, isNull);
      await j.type('health-limit', '250000');
      await j.settle();
      expect(find.text('That amount is too big'), findsNothing);
      await j.type('health-copay', '150');
      expect(find.text('Enter a percent from 0 to 100'), findsOneWidget);
      expect(save().onPressed, isNull);
      await j.type('health-copay', '20');
      await j.type('health-deductible', '-1');
      expect(find.text('Enter an amount of zero or more'), findsOneWidget);
      await j.type('health-deductible', '500');
      expect(save().onPressed, isNotNull);
      await j.tapKey('policy-save');
      final saved = (await j.app.real(
        () => j.app.container.read(insuranceServiceProvider).policies(),
      )).single;
      final cover = HealthCover.of(saved);
      expect(cover.annualLimitMinor, 25000000);
      expect(cover.deductibleMinor, 50000);
      expect(cover.copayPercent, 20);

      // The car sheet's price.
      await j.addFromWealth('vehicle');
      await j.type('vehicle-name', 'Sample Sedan');
      await j.type('vehicle-price', '99999999999999999999');
      expect(find.text('That amount is too big'), findsOneWidget);
      await j.type('vehicle-price', '-85000');
      expect(find.text('Enter an amount more than zero'), findsOneWidget);
      await j.type('vehicle-price', '85000');
      await j.settle();
      expect(find.text('Enter an amount more than zero'), findsNothing);
      expect(find.text('That amount is too big'), findsNothing);
    });
  });

  testWidgets('ended policy page and list read at 2x text in dark mode', (
    tester,
  ) async {
    await journey(tester, dark: true, textScale: 2, (j) async {
      final p = await _seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.lifeSavings,
          insurer: 'Sample Life Assurance Company',
          planName: 'Long Savings Plan',
          currency: 'INR',
          cashValueMinor: 18430000,
          maturesOn: CalDate(2035, 3, 1),
        ),
      );
      await j.app.real(
        () => j.app.container
            .read(insuranceServiceProvider)
            .endPolicy(
              p.id,
              reason: PolicyEndReason.surrendered,
              on: const CalDate(2026, 12, 18),
            ),
      );
      j.app.container.invalidate(policiesProvider);
      await j.app.go(Routes.insurance);
      expect(find.byKey(Key('policy-ended-${p.id}')), findsOneWidget);
      await j.tapKey('policy-row-${p.id}');
      expect(find.textContaining('Surrendered on 18 Dec 2026'), findsOneWidget);
      await j.reveal(find.text('Cash value when it ended'));
      expect(find.text('Cash value when it ended'), findsOneWidget);
      await j.reveal(find.byKey(const Key('policy-reopen')));
      expect(find.byKey(const Key('policy-reopen')), findsOneWidget);
    });
  });
}
