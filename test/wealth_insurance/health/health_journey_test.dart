import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/vault/release.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/health_cover.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/attachments.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/local/vault_store.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/vault_service.dart';
import 'package:pulse/features/auth/session.dart';

/// 12:00 in Dubai on 22 Dec 2026.
final _now = DateTime.utc(2026, 12, 22, 8);

Transaction _credit(String id, double amount, DateTime at) => Transaction(
  id: id,
  merchant: 'Sample Insurer Payout',
  amount: amount,
  category: SpendCategory.defaults.first,
  date: at,
  source: TxSource.sms,
  cardId: 'acct',
  accountLabel: 'Current account',
  isIncome: true,
);

/// The demo ledger plus two synthetic credits: the real payback (AED 1,000)
/// and one that is not (AED 1,500).
class _Ledger extends MockPulseRepository {
  _Ledger() : super(latency: Duration.zero, now: _now);
  final extra = [
    _credit('payback', 1000, DateTime.utc(2026, 12, 22, 7)),
    _credit('salary-ish', 1500, DateTime.utc(2026, 12, 22, 7)),
  ];
  @override
  Future<List<Transaction>> transactions() async => [
    ...extra,
    ...await super.transactions(),
  ];
}

class _Rig {
  final store = MemoryInsuranceStore();
  final reminders = RecordingReminders();
  late final service = InsuranceService(
    store: store,
    reminders: reminders,
    clock: () => _now,
  );
}

Future<void> _open(
  WidgetTester tester,
  _Rig rig, {
  bool dark = false,
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  AppClock.source = () => _now;
  addTearDown(() => AppClock.source = DateTime.now);
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(_Ledger()),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
        insuranceStoreProvider.overrideWithValue(rig.store),
        remindersProvider.overrideWithValue(rig.reminders),
        attachmentStorageProvider.overrideWithValue(MemoryAttachmentStorage()),
        vaultServiceProvider.overrideWithValue(
          VaultService(
            store: MemoryVaultStore(),
            storage: MemoryAttachmentStorage(),
            relay: const UnavailableInactivityRelay(),
            sources: () async => const VaultSourceData(),
          ),
        ),
      ],
      child: const PulseApp(initialLocation: '/insurance'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    // Lazily built rows further down a long page (2x text).
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

Future<void> _pickRenewal(WidgetTester tester) async {
  await _tap(tester, find.byKey(const Key('policy-date')));
  await tester.tap(find.text('28'));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

InsurancePolicy _seedHealth({
  String insurer = 'Sample Health',
  int? limit,
  List<String> members = const [],
}) => InsurancePolicy(
  id: '',
  kind: PolicyKind.health,
  insurer: insurer,
  renewsOn: const CalDate(2027, 4, 1),
  members: members,
  details: HealthCover(annualLimitMinor: limit).writeTo(const {}),
);

void main() {
  testWidgets(
    'health policy with cover details, a claim approved, paid back and linked, then deleted',
    (tester) async {
      final rig = _Rig();
      await _open(tester, rig);
      expect(find.text('No policies yet'), findsOneWidget);

      // Add a health policy: insurer, renewal date, one person, cover details.
      await _tap(tester, find.byKey(const Key('insurance-empty-add')));
      await _type(tester, 'policy-insurer', 'Sample Health');
      await _pickRenewal(tester);
      expect(find.byKey(const Key('health-limit')), findsNothing);
      await _tap(tester, find.byKey(const Key('policy-more')));
      await _type(tester, 'policy-member', 'Person One');
      await _tap(tester, find.byKey(const Key('policy-cover')));
      await _type(tester, 'health-tier', 'Gold');
      await _type(tester, 'health-limit', '50000');
      await _type(tester, 'health-copay', '20');
      await _tap(tester, find.byKey(const Key('health-for-floater')));
      await _tap(tester, find.byKey(const Key('policy-save')));

      final policy = (await rig.store.policies()).single;
      final cover = HealthCover.of(policy);
      expect(cover.tier, 'Gold');
      expect(cover.annualLimitMinor, 5000000);
      expect(cover.copayPercent, 20);
      expect(cover.coverFor, HealthCoverFor.floater);
      expect(policy.members, ['Person One']);

      // Its details show the cover and an empty limit bar.
      await _tap(tester, find.byKey(Key('policy-row-${policy.id}')));
      expect(find.text('Cover details'), findsOneWidget);
      expect(find.text('AED 50,000'), findsOneWidget);
      expect(find.text('20%'), findsOneWidget);
      expect(find.text('Family floater'), findsOneWidget);
      expect(find.text('AED 0 of AED 50,000'), findsOneWidget);

      // Add a claim from the Claims screen.
      await _tap(tester, find.byKey(const Key('policy-claims')));
      expect(find.text('No claims yet'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('claims-empty-add')));
      final save = find.byKey(const Key('claim-save'));
      expect(tester.widget<PrimaryButton>(save).onPressed, isNull);
      await _type(tester, 'claim-amount', '1200');
      await _tap(tester, find.text('Person One').last);
      await _tap(tester, save);
      var claim = (await rig.store.claims()).single;
      expect(claim.amountClaimedMinor, 120000);
      expect(claim.member, 'Person One');
      expect(claim.claimedOn, const CalDate(2026, 12, 22));
      expect(claim.status, ClaimStatus.submitted);
      expect(find.text('Submitted'), findsOneWidget);
      var upcoming = await rig.service.upcoming();
      expect(
        upcoming.where((u) => u.kind == PolicyUpcomingKind.claim),
        hasLength(1),
      );

      // Approve it for AED 1,000: the limit bar moves.
      await _tap(tester, find.byKey(Key('claim-row-${claim.id}')));
      await _tap(tester, find.byKey(const Key('claim-status-approved')));
      await _type(tester, 'claim-approved', '1000');
      // Only the AED 1,000 credit is offered; nothing is linked yet.
      expect(find.byKey(const Key('claim-link-payback')), findsOneWidget);
      expect(find.byKey(const Key('claim-link-salary-ish')), findsNothing);
      await _tap(tester, save);
      claim = (await rig.store.claims()).single;
      expect(claim.status, ClaimStatus.approved);
      expect(claim.amountApprovedMinor, 100000);
      expect(claim.paidTxId, isNull);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('AED 1,000 of AED 50,000'), findsOneWidget);
      expect(
        (await rig.service.upcoming())
            .firstWhere((u) => u.kind == PolicyUpcomingKind.claim)
            .detail,
        contains('approved, not paid back yet'),
      );

      // Mark it paid back by linking the suggested credit.
      await _tap(tester, find.byKey(Key('claim-row-${claim.id}')));
      await _tap(tester, find.byKey(const Key('claim-link-payback')));
      expect(find.byKey(const Key('claim-linked')), findsOneWidget);
      await _tap(tester, save);
      claim = (await rig.store.claims()).single;
      expect(claim.status, ClaimStatus.paid);
      expect(claim.paidTxId, 'payback');
      expect(claim.amountPaidMinor, 100000);
      expect(find.text('Paid back'), findsOneWidget);
      expect(find.text('AED 1,000 of AED 50,000'), findsOneWidget);
      upcoming = await rig.service.upcoming();
      expect(
        upcoming.where((u) => u.kind == PolicyUpcomingKind.claim),
        isEmpty,
      );

      // Back on the policy, the bar shows the same.
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();
      expect(find.text('AED 1,000 of AED 50,000'), findsOneWidget);
      expect(find.text('1 paid back'), findsOneWidget);

      // Delete the claim from its sheet.
      await _tap(tester, find.byKey(const Key('policy-claims')));
      await _tap(tester, find.byKey(Key('claim-row-${claim.id}')));
      await _tap(tester, find.byKey(const Key('claim-delete')));
      await _tap(tester, find.byKey(const Key('claim-delete-confirm')));
      expect(await rig.store.claims(), isEmpty);
      expect(find.text('No claims yet'), findsOneWidget);
      expect(find.text('AED 0 of AED 50,000'), findsOneWidget);
    },
  );

  testWidgets('swipe deletes a claim after a confirm', (tester) async {
    final rig = _Rig();
    final p = await rig.service.savePolicy(_seedHealth(limit: 1000000));
    final c = await rig.service.saveClaim(
      InsuranceClaim(
        id: '',
        policyId: p.id,
        claimedOn: const CalDate(2026, 12, 1),
        amountClaimedMinor: 50000,
        status: ClaimStatus.approved,
      ),
    );
    await _open(tester, rig);
    await _tap(tester, find.byKey(Key('policy-row-${p.id}')));
    expect(find.text('AED 500 of AED 10,000'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('policy-claims')));
    await tester.drag(
      find.byKey(Key('claim-row-${c.id}')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('claim-delete-confirm')));
    expect(await rig.store.claims(), isEmpty);
    expect(find.text('AED 0 of AED 10,000'), findsOneWidget);
  });

  testWidgets('a top-up shows its base; deleting the base can keep it', (
    tester,
  ) async {
    final rig = _Rig();
    final base = await rig.service.savePolicy(_seedHealth());
    await _open(tester, rig);

    await _tap(tester, find.byKey(const Key('insurance-add')));
    await _type(tester, 'policy-insurer', 'Sample Top Up');
    await _pickRenewal(tester);
    await _tap(tester, find.byKey(const Key('policy-cover')));
    await _tap(tester, find.byKey(const Key('health-layer-super_top_up')));
    await _tap(tester, find.byKey(Key('health-base-${base.id}')));
    await _tap(tester, find.byKey(const Key('policy-save')));
    final top = (await rig.store.policies()).firstWhere((p) => p.id != base.id);
    expect(HealthCover.of(top).basePolicyId, base.id);
    expect(HealthCover.of(top).layer, HealthLayer.superTopUp);

    await _tap(tester, find.byKey(Key('policy-row-${top.id}')));
    expect(find.text('Super top-up on Sample Health health'), findsOneWidget);
    await tester.tap(find.byTooltip('Back').last);
    await tester.pumpAndSettle();

    // Delete the base: asked about the top-up; cancel first, then keep it.
    await _tap(tester, find.byKey(Key('policy-row-${base.id}')));
    await _tap(tester, find.byKey(const Key('policy-delete')));
    expect(
      find.textContaining('Sample Top Up health is a top-up'),
      findsOneWidget,
    );
    await _tap(tester, find.byKey(const Key('policy-delete-cancel')));
    expect(await rig.store.policies(), hasLength(2));
    await _tap(tester, find.byKey(const Key('policy-delete')));
    await _tap(tester, find.byKey(const Key('policy-delete-keep-topup')));
    final left = await rig.store.policies();
    expect(left.map((p) => p.id), [top.id]);
    expect(HealthCover.of(left.single).basePolicyId, isNull);

    await _tap(tester, find.byKey(Key('policy-row-${top.id}')));
    expect(
      find.text('Super top-up, not linked to a base policy'),
      findsOneWidget,
    );
  });

  testWidgets('deleting a base can delete its top-up too', (tester) async {
    final rig = _Rig();
    final base = await rig.service.savePolicy(_seedHealth());
    await rig.service.savePolicy(
      InsurancePolicy(
        id: '',
        kind: PolicyKind.health,
        insurer: 'Sample Top Up',
        renewsOn: const CalDate(2027, 4, 1),
        details: HealthCover(
          layer: HealthLayer.topUp,
          basePolicyId: base.id,
        ).writeTo(const {}),
      ),
    );
    await _open(tester, rig);
    await tester.drag(
      find.byKey(Key('policy-row-${base.id}')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('policy-delete-both')));
    expect(await rig.store.policies(), isEmpty);
    expect(find.text('No policies yet'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('fits at 2x text in ${dark ? 'dark' : 'light'} mode', (
      tester,
    ) async {
      final rig = _Rig();
      final p = await rig.service.savePolicy(
        InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Sample Health Insurer With A Long Name',
          planName: 'Enhanced Family Plan',
          renewsOn: const CalDate(2027, 4, 1),
          members: const ['Person One With Long Name', 'Person Two'],
          details: const HealthCover(
            tier: 'Platinum',
            network: 'Comprehensive network',
            annualLimitMinor: 100000000,
            copayPercent: 10,
            deductibleMinor: 50000,
            roomRent: 'Single private room with attendant',
            waitingPeriods:
                'Pre-existing conditions 24 months, maternity 12 months',
            noClaimBonusPercent: 25,
            coverFor: HealthCoverFor.floater,
          ).writeTo(const {}),
        ),
      );
      final c = await rig.service.saveClaim(
        InsuranceClaim(
          id: '',
          policyId: p.id,
          member: 'Person One With Long Name',
          claimedOn: const CalDate(2026, 12, 10),
          amountClaimedMinor: 12345600,
          amountApprovedMinor: 10000000,
          status: ClaimStatus.infoRequested,
        ),
      );
      await _open(tester, rig, dark: dark, textScale: 2);
      await _tap(tester, find.byKey(Key('policy-row-${p.id}')));
      expect(tester.takeException(), isNull);
      await _tap(tester, find.byKey(const Key('policy-claims')));
      expect(tester.takeException(), isNull);
      final row = find.byKey(Key('claim-row-${c.id}'));
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      expect(
        find.descendant(of: row, matching: find.text('More info asked')),
        findsOneWidget,
      );
      await _tap(tester, row);
      await _tap(tester, find.byKey(const Key('claim-status-approved')));
      expect(tester.takeException(), isNull);
      await _tap(tester, find.byKey(const Key('claim-more')));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the policy sheet cover details open and fit at 2x text', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.service.savePolicy(_seedHealth(insurer: 'Sample Base'));
    await _open(tester, rig, textScale: 2);
    await _tap(tester, find.byKey(const Key('insurance-add')));
    await _tap(tester, find.byKey(const Key('policy-cover')));
    await _tap(tester, find.byKey(const Key('health-layer-top_up')));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('health-waiting')), findsOneWidget);
    // Another kind hides the health fields.
    await _tap(tester, find.text(PolicyKind.motor.label));
    expect(find.byKey(const Key('policy-cover')), findsNothing);
    expect(find.byKey(const Key('health-limit')), findsNothing);
  });
}
