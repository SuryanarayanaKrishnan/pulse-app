import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/rewards.dart';
import 'package:pulse/core/engine/which_card.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/card_combos.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/checkout_view.dart';

final _catalog = CardCatalog.fromJson(
  jsonDecode(File('assets/catalog/cards.json').readAsStringSync())
      as Map<String, Object?>,
);

const _today = CalDate(2026, 11, 20);

(RankableCard, CardCapStatus) _own(
  String id,
  List<Spend> spends, {
  int order = 0,
}) {
  final c = _catalog.byId(id)!;
  final (a, b, basis) = resolveCycle(c.spec, _today, null);
  final title = '${c.issuer} ${c.name}';
  return (
    RankableCard(
      id: id,
      title: title,
      spec: c.spec,
      state: computeCycle(c.spec, spends),
      createdOrder: order,
    ),
    cardCapStatus(
      cardId: id,
      catalogId: id,
      title: title,
      spec: c.spec,
      spends: spends,
      cycleStart: a,
      cycleEnd: b,
      basis: basis,
    ),
  );
}

Future<void> _open(
  WidgetTester tester, {
  required List<(RankableCard, CardCapStatus)> cards,
  Widget view = const CheckoutView(),
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final combos = parseCombos(
    File('assets/catalog/combos.json').readAsStringSync(),
    now: DateTime(2026, 11, 28),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        capSnapshotProvider.overrideWith(
          (ref) async => CapSnapshot(
            today: _today,
            cards: [for (final c in cards) c.$2],
            held: [for (final c in cards) c.$1],
          ),
        ),
        myCardsProvider.overrideWith((ref) async => const <CreditCard>[]),
        cardCombosProvider.overrideWith((ref) async => combos),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(body: SingleChildScrollView(child: view)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('typing a merchant answers with the best card and its reason', (
    tester,
  ) async {
    await _open(
      tester,
      cards: [
        _own('sib-cashback', [const Spend(250000, 'shopping')]),
      ],
    );
    await tester.enterText(
      find.byKey(const Key('checkout_where')),
      'Carrefour',
    );
    await tester.enterText(find.byKey(const Key('checkout_amount')), '200');
    await tester.pumpAndSettle();
    expect(find.text('Carrefour counts as groceries'), findsOneWidget);
    expect(find.text('SIB Cashback Credit Card'), findsOneWidget);
    // Groceries are SIB's 0.5% rule: AED 1 on AED 200.
    expect(find.textContaining('Earns about AED 1 on AED 200'), findsOneWidget);
  });

  testWidgets('Tabby repaid by SIB is offered with its steps and caveat', (
    tester,
  ) async {
    await _open(
      tester,
      cards: [
        _own('sib-cashback', const []),
        _own('tabby-card', const [], order: 1),
      ],
    );
    await tester.enterText(find.byKey(const Key('checkout_amount')), '1000');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('checkout_chain')), findsOneWidget);
    expect(find.textContaining('Pay with Tabby'), findsOneWidget);
    expect(find.textContaining('community reports'), findsOneWidget);
    expect(
      find.textContaining('Earns about AED 90 on AED 1,000'),
      findsOneWidget,
    );
  });

  testWidgets('the deep-link screen pre-fills merchant, amount and channel', (
    tester,
  ) async {
    await _open(
      tester,
      cards: [_own('sib-cashback', const [])],
      view: const CheckoutView(
        merchant: 'Careem',
        amount: 50,
        channel: PayChannel.card,
      ),
    );
    final where = tester.widget<TextField>(
      find.byKey(const Key('checkout_where')),
    );
    expect(where.controller!.text, 'Careem');
    // Physical card: SIB falls back to its 1% base rate, AED 0.50 on AED 50.
    expect(
      find.textContaining('Earns about AED 0.50 on AED 50'),
      findsOneWidget,
    );
  });
}
