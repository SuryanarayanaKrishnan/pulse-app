import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/card_planner.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/engine/welcome_offers.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/card_planner_providers.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/card_planner_section.dart';

ChurnPlan _plan() {
  final card = CatalogCard(
    id: 'x',
    issuer: 'Bank',
    name: 'Gold',
    network: 'visa',
    annualFeeMinor: 0,
    minSalaryMinor: null,
    rewardStructure: const {'unit': 'cashback', 'base_rate': 0.01, 'rules': []},
    perks: {
      'welcome_offer': {
        'text': 'AED 500 for AED 5,000 spend',
        'value_aed_est': 500,
        'min_spend_minor': 500000,
        'window_days': 45,
        'source_url': 'https://bank.example/x',
        'verified_on': '2026-11-28',
      },
    },
    verifiedOn: DateTime(2026, 11, 28),
    source: 'https://bank.example/x',
  );
  final offers = welcomeOffers([card], now: DateTime.now());
  return planChurn(
    offers: offers,
    monthlySpendMinor: 600000,
    now: DateTime.now(),
  );
}

void main() {
  PulseTheme.useGoogleFonts = false;
  Widget host(ChurnPlan? plan) => ProviderScope(
    overrides: [
      plannerInputProvider.overrideWith(
        (ref) async => PlannerInput(plan?.monthlySpendMinor, true),
      ),
      churnPlanProvider.overrideWith((ref) async => plan),
      // The month split above it has its own tests (min_spend_ui_test).
      nextBestProvider.overrideWith((ref) async => null),
      myCardsProvider.overrideWith((ref) async => const []),
    ],
    child: MaterialApp(
      theme: PulseTheme.light,
      home: const Scaffold(
        body: SingleChildScrollView(child: CardPlannerSection()),
      ),
    ),
  );

  testWidgets('without spend it asks for a figure', (t) async {
    await t.pumpWidget(host(null));
    await t.pumpAndSettle();
    final card = find.byKey(const Key('planner_needs_spend'));
    expect(card, findsOneWidget);
    // Lined up with the page gutter on both sides, not edge to edge.
    final r = t.getRect(card);
    final w = t.getSize(find.byType(Scaffold)).width;
    expect(r.left, Space.gutter);
    expect(w - r.right, Space.gutter);
  });

  testWidgets(
    'a plan lists the step and the sheet says cancel is unpublished',
    (t) async {
      await t.pumpWidget(host(_plan()));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('plan-step-x')), findsOneWidget);
      await t.tap(find.byKey(const Key('plan-step-x')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('plan_cancel')), findsOneWidget);
      expect(
        find.textContaining('does not publish a minimum holding'),
        findsOneWidget,
      );
    },
  );
}
