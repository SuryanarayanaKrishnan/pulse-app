import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/premium_service.dart' show linkedPremiumIds;
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/claim_sheet.dart' show ClaimSheet;
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/premium_providers.dart';
import 'package:pulse/features/insurance/policy_detail_screen.dart';
import 'package:pulse/features/wealth/wealth_sections.dart'
    show claimUpcomingRef, wealthUpcomingProvider;

import '../../qa/harness.dart';
import '../journeys/journey_kit.dart';

/// The insurance pieces wired in with the mail work (#552, #551): the
/// premium card on a policy's page, unlinking a wrong premium, and an open
/// claim in Upcoming that opens the claim.
void main() {
  testWidgets('an open claim in Upcoming opens the claim', (tester) async {
    final j = await Journey.open(tester);
    await qaGuard(j.app, () async {
      final svc = j.app.container.read(insuranceServiceProvider);
      final p = await j.app.real(
        () => svc.savePolicy(
          const InsurancePolicy(
            id: '',
            kind: PolicyKind.health,
            insurer: 'Sample Health',
            renewsOn: CalDate(2027, 6, 1),
          ),
        ),
      );
      final c = await j.app.real(
        () => svc.saveClaim(
          InsuranceClaim(
            id: '',
            policyId: p.id,
            claimedOn: journeyToday.addDays(-3),
            amountClaimedMinor: 45000,
          ),
        ),
      );
      j.app.container
        ..invalidate(policyUpcomingProvider)
        ..invalidate(wealthUpcomingProvider);
      final up = await j.upcoming();
      expect(up.map((u) => u.refId), contains(claimUpcomingRef(p.id, c.id)));

      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'upcoming-policy-${claimUpcomingRef(p.id, c.id)}',
              ),
        ),
      );
      expect(row, findsOneWidget);
      await j.tap(row);
      expect(find.byType(ClaimSheet), findsOneWidget);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('the premium card sits on the policy page and unlinks', (
    tester,
  ) async {
    // The cached price book, as the app has it after its first refresh.
    final j = await Journey.open(
      tester,
      overrides: [
        priceBookProvider.overrideWith(
          (ref) async => PriceBook([
            PriceQuote(
              symbol: 'FX_INR_AED',
              price: 0.044,
              fetchedAt: journeyNow,
            ),
          ]),
        ),
      ],
    );
    await qaGuard(j.app, () async {
      final c = j.app.container;
      final p = await j.app.real(
        () => c
            .read(insuranceServiceProvider)
            .savePolicy(
              const InsurancePolicy(
                id: '',
                kind: PolicyKind.home,
                insurer: 'Sample Insurance',
                premiumMinor: 120000,
                startOn: CalDate(2025, 12, 18),
                renewsOn: CalDate(2026, 12, 18),
              ),
            ),
      );
      final txId = await j.app.real(() async {
        final repo = c.read(repositoryProvider);
        final cats = await repo.categories();
        final t = await repo.addManualTransaction(
          amount: 1200,
          merchant: 'SAMPLE INSURANCE',
          category: cats.firstWhere((x) => !x.isIncome && !x.isTransfer),
          date: DateTime(2026, 12, 18, 12),
        );
        return t.id;
      });

      // Saved straight to the store, so the lists are told, as a sheet does.
      c.invalidate(policiesProvider);
      unawaited(openPolicy(tester.element(find.byType(Scaffold).first), p.id));
      await j.settle();
      await j.app.real(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await j.settle();
      expect(find.byType(PolicyDetailScreen), findsOneWidget);
      // The card loads from the ledger (real database work).
      Future<void> load() async {
        await j.app.real(() => c.read(policiesProvider.future));
        await j.app.real(() => c.read(premiumStateProvider(p.id).future));
        await j.settle();
      }

      await load();
      await j.reveal(find.byKey(const Key('premium-confirm')));
      expect(find.byKey(const Key('premium-card')), findsOneWidget);
      await j.tapKey('premium-confirm');
      await j.app.real(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await load();
      Future<List<String>> linked() async => linkedPremiumIds(
        (await j.app.real(() => c.read(insuranceServiceProvider).policies()))
            .single,
      );
      expect(await linked(), [txId]);

      await j.reveal(find.byKey(Key('premium-linked-$txId')));
      await j.tapKey('premium-linked-$txId');
      await j.confirm('Unlink');
      await j.app.real(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await load();
      expect(await linked(), isEmpty);
      expect(find.byKey(Key('premium-linked-$txId')), findsNothing);
      // Not linked again by itself, and still one payment on the ledger.
      expect(find.byKey(const Key('premium-suggestion')), findsNothing);
      final db = j.app.db!;
      expect(
        await j.app.real(() => db.select(db.transactions).get()),
        hasLength(1),
      );
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });
}
