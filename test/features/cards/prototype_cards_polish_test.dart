import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/card_face_summary.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/card_face_strip.dart';
import 'package:pulse/features/cards/card_glance_section.dart';

import 'cards_panes_test.dart' show pumpCards;

/// Prototype polish: due/min/cap hierarchy and benefit qualification must
/// be readable words, not an unexplained dot or a bare ring percentage.
CreditCard _card({
  required String id,
  double balance = 0,
  double minDue = 0,
  bool hasDueDate = true,
}) => CreditCard(
  id: id,
  issuer: 'Mashreq',
  name: 'Cashback Card',
  last4: '0937',
  network: CardNetwork.mastercard,
  gradient: const [Color(0xFF5A2A18), Color(0xFF8C4A2B)],
  limit: 25000,
  balance: balance,
  dueDate: DateTime(2026, 12, 20),
  minDue: minDue,
  statementBalance: balance,
  hasDueDate: hasDueDate,
  rewardsLabel: 'Cashback',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: {SpendCategory.groceries: 5},
);

Future<void> _pumpGlance(WidgetTester tester, List<CreditCard> cards) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        capSnapshotProvider.overrideWith(
          (ref) async => const CapSnapshot(today: CalDate(2026, 12, 14)),
        ),
        bestByCategoryProvider.overrideWith((ref) async => const []),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(body: CardGlanceSection(cards: cards)),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('glance row: minimum sits under the full amount due', (
    tester,
  ) async {
    await pumpCards(tester);
    final mashreq = find.byKey(const Key('card_glance_mashreq-cb'));
    await tester.scrollUntilVisible(
      mashreq,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final min = find.byKey(const Key('card_glance_min_mashreq-cb'));
    expect(min, findsOneWidget);
    expect(tester.widget<Text>(min).data, 'Min AED 160');
    expect(tester.takeException(), isNull);
  });

  testWidgets('glance row: paid up and no due day say so, no fake countdown', (
    tester,
  ) async {
    await _pumpGlance(tester, [
      _card(id: 'paid'),
      _card(id: 'nodue', balance: 900, hasDueDate: false),
      _card(id: 'owing', balance: 2000),
    ]);
    expect(find.text('Paid up'), findsOneWidget);
    expect(find.text('Add due day'), findsOneWidget);
    // Owing with no statement minimum yet: honest, never "Min AED 0".
    final min = find.byKey(const Key('card_glance_min_owing'));
    expect(tester.widget<Text>(min).data, 'Min on statement');
    expect(tester.takeException(), isNull);
  });

  testWidgets('expanded face: cap ring and benefit dot are explained', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(320 * 3, 400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: const CardFaceStrip(
              issuer: 'Mashreq',
              product: 'Cashback Card',
              expanded: true,
              summary: CardFaceSummary(
                state: CardDueState.dueSoon,
                dueChip: 'Due in 4d · AED 3,190',
                minLabel: 'Min AED 160',
                capRing: 0.82,
                capLabel: 'AED 89 cap left',
                utilisation: 0.13,
                bestFor: ['Groceries', 'Transport'],
                benefitReady: true,
                semantics: 'Mashreq Cashback Card',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('card_face_benefit_ready')), findsOneWidget);
    expect(find.textContaining('Benefit ready'), findsOneWidget);
    expect(find.textContaining('AED 89 cap left'), findsOneWidget);
    expect(find.textContaining('Utilisation 13%'), findsOneWidget);
    // Pills wrap instead of overlapping or truncating at large text.
    final due = tester.getRect(find.byKey(const Key('card_face_due_chip')));
    final expanded = tester.getRect(
      find.byKey(const Key('card_face_expanded')),
    );
    expect(expanded.overlaps(due), isFalse);
    expect(tester.takeException(), isNull);
  });
}
