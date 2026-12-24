import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/vault/release.dart';
import 'package:pulse/core/vault/vault_models.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/attachments.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/local/vault_store.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/vault_service.dart';
import 'package:pulse/features/insurance/insurance_screen.dart';
import 'package:pulse/features/insurance/policy_detail_screen.dart';
import 'package:pulse/features/insurance/policy_sheet.dart';

final _now = DateTime.utc(2026, 12, 22, 8);

class _Rig {
  final store = MemoryInsuranceStore();
  final reminders = RecordingReminders();
  final vaultStore = MemoryVaultStore();
  late final vault = VaultService(
    store: vaultStore,
    storage: MemoryAttachmentStorage(),
    relay: const UnavailableInactivityRelay(),
    sources: () async => const VaultSourceData(),
  );

  late final service = InsuranceService(
    store: store,
    reminders: reminders,
    clock: () => _now,
  );

  /// Seeds a policy through the service, so its reminders are set too.
  Future<InsurancePolicy> seed(InsurancePolicy p) => service.savePolicy(p);
}

InsurancePolicy _policy({
  PolicyKind kind = PolicyKind.health,
  String insurer = 'Sample Health',
  String number = '',
  CalDate renewsOn = const CalDate(2027, 2, 1),
  int? premiumMinor,
  String currency = 'AED',
}) => InsurancePolicy(
  id: '',
  kind: kind,
  insurer: insurer,
  policyNumber: number,
  renewsOn: renewsOn,
  premiumMinor: premiumMinor,
  currency: currency,
);

Future<void> _pump(
  WidgetTester tester,
  _Rig rig,
  Widget home, {
  bool dark = false,
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  AppClock.source = () => _now;
  addTearDown(() => AppClock.source = DateTime.now);
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        insuranceStoreProvider.overrideWithValue(rig.store),
        remindersProvider.overrideWithValue(rig.reminders),
        attachmentStorageProvider.overrideWithValue(MemoryAttachmentStorage()),
        vaultServiceProvider.overrideWithValue(rig.vault),
        priceBookProvider.overrideWith(
          (ref) async => PriceBook([
            PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: _now),
          ]),
        ),
      ],
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A plain page with a button that opens one policy, so the detail screen can
/// pop back after a delete.
Widget _launcher(String id) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: TextButton(
        key: const Key('open'),
        onPressed: () => openPolicy(context, id),
        child: const Text('Open'),
      ),
    ),
  ),
);

Future<void> _openDetail(WidgetTester tester, _Rig rig, String id) async {
  await _pump(tester, rig, _launcher(id));
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('adds a policy with only type, insurer and renewal date', (
    tester,
  ) async {
    final rig = _Rig();
    await _pump(tester, rig, const InsuranceScreen());
    expect(find.text('No policies yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('insurance-empty-add')));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('policy-save'));
    expect(tester.widget<PrimaryButton>(save).onPressed, isNull);

    await tester.tap(find.text('Motor'));
    await tester.enterText(
      find.byKey(const Key('policy-insurer')),
      'Sample Motor Co',
    );
    await tester.pump();
    // Still no date: cannot save.
    expect(tester.widget<PrimaryButton>(save).onPressed, isNull);

    await tester.tap(find.byKey(const Key('policy-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('28'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.widget<PrimaryButton>(save).onPressed, isNotNull);

    await tester.tap(save);
    await tester.pumpAndSettle();

    final all = await rig.store.policies();
    expect(all, hasLength(1));
    final p = all.single;
    expect(p.kind, PolicyKind.motor);
    expect(p.insurer, 'Sample Motor Co');
    expect(p.renewsOn?.day, 28);
    expect(p.maturesOn, isNull);
    expect(p.premiumMinor, isNull);
    expect(find.text('Motor'), findsOneWidget);
    expect(find.text('Sample Motor Co motor'), findsOneWidget);
  });

  testWidgets('a savings plan asks for its maturity date', (tester) async {
    final rig = _Rig();
    await _pump(tester, rig, const Scaffold(body: PolicySheet()));
    expect(find.text('Renewal date'), findsOneWidget);
    await tester.tap(find.text(PolicyKind.lifeSavings.label));
    await tester.pump();
    expect(find.text('Maturity date'), findsOneWidget);
    await tester.tap(find.byKey(const Key('policy-more')));
    await tester.pump();
    expect(find.byKey(const Key('policy-cash')), findsOneWidget);
    await tester.tap(find.text(PolicyKind.health.label));
    await tester.pump();
    expect(find.byKey(const Key('policy-cash')), findsNothing);
  });

  testWidgets('employer cover hides the premium', (tester) async {
    final rig = _Rig();
    await _pump(tester, rig, const Scaffold(body: PolicySheet()));
    await tester.tap(find.byKey(const Key('policy-more')));
    await tester.pump();
    expect(find.byKey(const Key('policy-premium')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('policy-employer')));
    await tester.tap(find.byKey(const Key('policy-employer')));
    await tester.pump();
    expect(find.byKey(const Key('policy-premium')), findsNothing);
  });

  testWidgets('edits a policy and moves its reminders', (tester) async {
    final rig = _Rig();
    final p = await rig.seed(_policy(premiumMinor: 120000));
    final ids = InsuranceService.reminderIds(p.id);
    final before = rig.reminders.scheduled[ids[0]]!.$3;
    await _openDetail(tester, rig, p.id);
    expect(find.text('AED 1,200'), findsOneWidget);

    await tester.tap(find.byKey(const Key('policy-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Edit policy'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('policy-insurer')),
      'Sample Care',
    );
    await tester.tap(find.byKey(const Key('policy-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('policy-save')));
    await tester.pumpAndSettle();

    final saved = (await rig.store.policies()).single;
    expect(saved.insurer, 'Sample Care');
    expect(saved.renewsOn, const CalDate(2027, 2, 15));
    expect(saved.premiumMinor, 120000);
    expect(find.text('Sample Care'), findsWidgets);
    expect(rig.reminders.scheduled.keys.toSet(), ids.toSet());
    expect(rig.reminders.scheduled[ids[0]]!.$3, isNot(before));
    expect(rig.reminders.scheduled[ids[0]]!.$3, DateTime(2027, 1, 16, 9));
    // The premium card on the page reloads after the save.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('deletes a policy after a confirm', (tester) async {
    final rig = _Rig();
    final p = await rig.seed(_policy());
    expect(rig.reminders.scheduled, hasLength(3));
    await _openDetail(tester, rig, p.id);

    await tester.ensureVisible(find.byKey(const Key('policy-delete')));
    await tester.tap(find.byKey(const Key('policy-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await rig.store.policies(), hasLength(1));

    await tester.tap(find.byKey(const Key('policy-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('policy-delete-confirm')));
    await tester.pumpAndSettle();
    expect(await rig.store.policies(), isEmpty);
    expect(rig.reminders.scheduled, isEmpty);
    expect(find.byKey(const Key('open')), findsOneWidget);
  });

  testWidgets('swipe to delete on the list asks first', (tester) async {
    final rig = _Rig();
    final p = await rig.seed(_policy());
    await _pump(tester, rig, const InsuranceScreen());
    await tester.drag(
      find.byKey(Key('policy-row-${p.id}')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('policy-delete-confirm')));
    await tester.pumpAndSettle();
    expect(await rig.store.policies(), isEmpty);
    expect(find.text('No policies yet'), findsOneWidget);
  });

  testWidgets('the policy number is masked outside its edit field', (
    tester,
  ) async {
    final rig = _Rig();
    final p = await rig.seed(_policy(number: 'TEST55667788'));
    await _pump(tester, rig, const InsuranceScreen());
    expect(find.textContaining('TEST55667788'), findsNothing);
    expect(find.textContaining('•••• 7788'), findsOneWidget);

    await tester.tap(find.byKey(Key('policy-row-${p.id}')));
    await tester.pumpAndSettle();
    expect(find.textContaining('TEST55667788'), findsNothing);
    expect(find.byKey(const Key('policy-number-masked')), findsOneWidget);
    expect(find.text('•••• 7788'), findsOneWidget);

    await tester.tap(find.byKey(const Key('policy-edit')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('policy-number')),
    );
    expect(field.controller!.text, 'TEST55667788');
  });

  testWidgets('adds to the family vault once', (tester) async {
    final rig = _Rig();
    final p = await rig.seed(_policy(number: 'TEST11112222'));
    await _openDetail(tester, rig, p.id);
    final button = find.byKey(const Key('policy-vault'));
    await tester.ensureVisible(button);
    expect(find.text('Add to family vault'), findsOneWidget);
    await tester.tap(button);
    await _settle(tester);
    await tester.pumpAndSettle();

    final entries = await rig.vault.entries();
    expect(entries, hasLength(1));
    expect(entries.single.type, VaultType.insurance);
    expect(entries.single.sourceRef, 'policy:${p.id}');
    expect(find.text('In your family vault'), findsOneWidget);
    expect(tester.widget<PrimaryButton>(button).onPressed, isNull);

    // A second add from anywhere does not make a copy.
    final (_, created) = await addPolicyToVault(rig.vault, p);
    expect(created, isFalse);
    expect(await rig.vault.entries(), hasLength(1));
  });

  testWidgets('the Wealth card shows count, next renewal and AED total', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.seed(
      _policy(
        insurer: 'Sample Health',
        renewsOn: const CalDate(2027, 1, 5),
        premiumMinor: 100000,
      ),
    );
    await rig.seed(
      _policy(
        kind: PolicyKind.lifeTerm,
        insurer: 'Sample Life',
        renewsOn: const CalDate(2027, 6, 1),
        premiumMinor: 1000000,
        currency: 'INR',
      ),
    );
    await _pump(
      tester,
      rig,
      const Scaffold(body: SingleChildScrollView(child: InsuranceSection())),
    );
    expect(find.text('2 policies'), findsOneWidget);
    expect(find.textContaining('Sample Health'), findsOneWidget);
    expect(find.textContaining('in 14 days'), findsOneWidget);
    expect(find.text('AED 1,440 a year'), findsOneWidget);
    expect(find.textContaining('INR premiums shown in AED'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('fits at 2x text in ${dark ? 'dark' : 'light'} mode', (
      tester,
    ) async {
      final rig = _Rig();
      final p = await rig.seed(
        InsurancePolicy(
          id: '',
          kind: PolicyKind.lifeSavings,
          insurer: 'Sample Assurance With A Long Name',
          planName: 'Long Savings Plan Name',
          policyNumber: 'TEST99990000',
          holder: 'Sample Holder',
          members: const ['Person One', 'Person Two'],
          sumInsuredMinor: 50000000,
          premiumMinor: 1200000,
          premiumFrequency: PremiumFrequency.halfYearly,
          maturesOn: const CalDate(2040, 1, 1),
          cashValueMinor: 3000000,
          nominee: 'Sample Nominee',
          notes: 'Synthetic notes for a layout test.',
        ),
      );
      await _pump(
        tester,
        rig,
        const InsuranceScreen(),
        dark: dark,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(Key('policy-row-${p.id}')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('policy-edit')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('policy-cash')), findsOneWidget);
    });
  }
}
