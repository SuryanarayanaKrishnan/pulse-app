import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring_plan.dart' show RecChoice;
import 'package:pulse/core/engine/subscriptions.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart' show PrimaryButton;
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/data/setup_prefill.dart';
import 'package:pulse/features/auth/session.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// Synthetic only. Setup's salary step, filled in from history Pulse read
/// (#337): confirm, not type. Nothing is saved until the person saves.
void main() {
  const found = DetectedSalary(
    amountMinor: 1500000,
    day: 25,
    lastPaid: CalDate(2026, 11, 25),
    employer: 'Example Co',
  );
  SubItem sub(String key, String merchant, int minor, int day) => SubItem(
    key: key,
    merchant: merchant,
    cadence: 'monthly',
    amountMinor: minor,
    nextOn: CalDate(2026, 12, day),
    flags: const [SubFlag.newSub],
    confirmed: false,
  );
  final subs = [
    sub('stream-1', 'Test Stream', 3699, 18),
    sub('gym-1', 'Test Gym', 25000, 20),
  ];

  Future<QaApp> open(
    WidgetTester tester, {
    DetectedSalary? salary = found,
    List<SubItem>? foundSubs,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 19);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      session: SessionController(
        onboarded: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      ),
      location: '/connect',
      overrides: [
        detectedSalaryProvider.overrideWith((ref) async => salary),
        setupSubscriptionsProvider.overrideWith(
          (ref) async => foundSubs ?? subs,
        ),
      ],
    );
    // History and cards lead setup now (#430); open salary from its row.
    final salaryRow = find.byKey(const Key('setup-step-salary'));
    await tester.ensureVisible(salaryRow);
    await app.settle(2);
    await tester.tap(salaryRow);
    await app.settle(8);
    return app;
  }

  Future<void> tapKey(QaApp app, String key, {int settle = 6}) async {
    final f = find.byKey(Key(key));
    await app.tester.ensureVisible(f);
    await app.settle(2);
    await app.tester.tap(f);
    await app.settle(settle);
  }

  testWidgets('"We found salary of AED 15,000 on the 25th. Right?" one tap '
      'fills it in, still editable; subscriptions keep or remove; saved '
      'only on save', (tester) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      expect(
        find.text('We found salary of AED 15,000 on the 25th. Right?'),
        findsOneWidget,
      );
      // Nothing to type while asked: the questions wait for the answer.
      expect(find.byKey(const Key('setup-money-salary')), findsNothing);
      expect(find.byKey(const Key('setup-money-calendar')), findsNothing);
      expect(
        tester
            .widget<PrimaryButton>(find.byKey(const Key('setup-money-save')))
            .onPressed,
        isNull,
      );
      expect(find.text('Test Stream'), findsOneWidget);
      expect(find.text('Test Gym'), findsOneWidget);
      // Nothing saved yet.
      expect(await app.container.read(manualSalaryProvider.future), isNull);

      await tapKey(app, 'setup-money-found-yes');
      expect(find.byKey(const Key('setup-money-found-used')), findsOneWidget);
      final salary = tester.widget<TextField>(
        find.byKey(const Key('setup-money-salary')),
      );
      expect(salary.controller!.text, '15000');
      expect(
        find.textContaining('Your month runs 25 Nov to 24 Dec'),
        findsOneWidget,
      );
      // Editable: the amount can still be changed.
      await tester.enterText(
        find.byKey(const Key('setup-money-salary')),
        '15500',
      );
      await tester.enterText(
        find.byKey(const Key('setup-money-balance')),
        '6000',
      );
      await app.settle(2);
      // Remove the gym: it is not a subscription the person pays for.
      await tester.dragUntilVisible(
        find.byKey(const Key('setup-sub-gym-1')),
        find.byKey(const Key('setup-money-list')),
        const Offset(0, -300),
      );
      await tapKey(app, 'setup-sub-gym-1', settle: 2);
      expect(find.textContaining('· removed'), findsOneWidget);
      expect(
        await app.container.read(recurringChoicesProvider.future),
        isEmpty,
        reason: 'nothing saved before the save button',
      );

      await tapKey(app, 'setup-money-save', settle: 10);
      final saved = (await app.container.read(manualSalaryProvider.future))!;
      expect(saved.amountMinor, 1550000);
      expect(saved.day, 25);
      expect(saved.employer, 'Example Co');
      final choices = await app.container.read(recurringChoicesProvider.future);
      expect(choices['stream-1'], RecChoice.confirmed);
      expect(choices['gym-1'], RecChoice.ignored);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('"No": the questions to type, empty; back saves nothing', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await tapKey(app, 'setup-money-found-no');
      expect(find.byKey(const Key('setup-money-found')), findsNothing);
      final salary = tester.widget<TextField>(
        find.byKey(const Key('setup-money-salary')),
      );
      expect(salary.controller!.text, isEmpty);
      expect(find.text('1. Your monthly salary'), findsOneWidget);
      expect(find.text('3. When did it last come in?'), findsOneWidget);
      await tapKey(app, 'setup-money-back');
      expect(await app.container.read(manualSalaryProvider.future), isNull);
      expect(await app.container.read(recurringChoicesProvider.future), {});
    });
    await shutDown(tester);
  });

  testWidgets('nothing found: the step is the plain three questions', (
    tester,
  ) async {
    final app = await open(tester, salary: null, foundSubs: const []);
    await qaGuard(app, () async {
      expect(find.byKey(const Key('setup-money-found')), findsNothing);
      expect(find.byKey(const Key('setup-money-subs')), findsNothing);
      expect(find.text('1. Your monthly salary'), findsOneWidget);
      expect(find.text('2. Money in your bank right now'), findsOneWidget);
    });
    await shutDown(tester);
  });
}
