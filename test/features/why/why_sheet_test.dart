import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/why_number.dart';
import 'package:pulse/features/cards/cap_watch_card.dart';
import 'package:pulse/features/why/why_sheet.dart';

Transaction _tx(String id, double amount, TxSource source) => Transaction(
  id: id,
  merchant: 'Shop $id',
  amount: amount,
  category: SpendCategory.shopping,
  date: DateTime.utc(2026, 11, 10, 8),
  source: source,
  cardId: 'sib',
  accountLabel: 'SIB',
);

final _txs = [_tx('1', 2000, TxSource.sms), _tx('2', 500, TxSource.manual)];

Future<void> _pump(WidgetTester tester, Widget home) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(360 * 3, 800 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        transactionsProvider.overrideWith((ref) async => _txs),
        capNotifyProvider.overrideWith((ref) async {}),
        nextBestProvider.overrideWith((ref) async => null),
        capWatchProvider.overrideWith(
          (ref) async => [
            CardCapStatus(
              cardId: 'sib',
              title: 'SIB Cashback',
              cycleStart: const CalDate(2026, 11, 1),
              cycleEnd: const CalDate(2026, 11, 30),
              basis: CycleBasis.calendar,
              spendAed: 2500,
              earnedAed: 250,
              meters: [
                CapMeter(
                  id: 'online',
                  label: 'Online',
                  isTotal: false,
                  capAed: 300,
                  earnedAed: 250,
                  rate: 0.1,
                  spentAed: 2500,
                  categories: const {'shopping'},
                  approxSpend: false,
                  isCashback: true,
                ),
              ],
            ),
          ],
        ),
      ],
      child: MaterialApp(theme: PulseTheme.light, home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('tapping a cap shows the payments, their source and cashback', (
    tester,
  ) async {
    await _pump(
      tester,
      Scaffold(body: ListView(children: const [CapWatchCard()])),
    );
    await tester.tap(find.byKey(const Key('cap_why_sib')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('why_sheet')), findsOneWidget);
    expect(find.byKey(const Key('why_total')), findsOneWidget);
    expect(find.text('About AED 250.00'), findsOneWidget);
    expect(find.text('Shop 1'), findsOneWidget);
    expect(find.textContaining('Bank text message'), findsOneWidget);
    expect(find.textContaining('Typed in by you'), findsOneWidget);
    expect(find.byKey(const Key('why_gap')), findsNothing);
  });

  testWidgets('a spend figure shows its payments, sources and a gap', (
    tester,
  ) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: HeroNumber(
            label: 'Spent this month',
            value: 2600,
            onTap: () => showWhySheet(
              context,
              (all) => whySpent(
                all,
                today: const CalDate(2026, 11, 20),
                total: 2600,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('AED 2,600'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('why_sheet')), findsOneWidget);
    expect(find.text('Where it came from'), findsOneWidget);
    // 2,500 listed against 2,600 shown: the AED 100 is called out.
    expect(find.byKey(const Key('why_gap')), findsOneWidget);
    expect(find.byKey(const Key('why_auto')), findsOneWidget);
  });
}
