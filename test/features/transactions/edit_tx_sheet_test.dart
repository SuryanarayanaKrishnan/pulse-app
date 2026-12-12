import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/transactions/edit_tx_sheet.dart';

void main() {
  Future<MockPulseRepository> pump(WidgetTester tester, Transaction tx) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockPulseRepository(latency: Duration.zero)
      ..seedTransaction(tx);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: Scaffold(body: EditTxSheet(tx: tx)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    return repo;
  }

  Transaction tx({ForeignAmount? foreign}) => Transaction(
    id: 'tx-edit-1',
    merchant: 'Example Cafe',
    amount: 25,
    category: SpendCategory.dining,
    date: DateTime(2026, 3, 3, 18, 30),
    source: TxSource.manual,
    cardId: 'cash',
    accountLabel: 'Cash',
    foreign: foreign,
  );

  testWidgets('it opens on what was captured', (tester) async {
    await pump(tester, tx());
    expect(find.text('Example Cafe'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.text('Tue 3 Mar 2026'), findsOneWidget);
    expect(find.byKey(const Key('tx_edit_fx_note')), findsNothing);
  });

  testWidgets('Save needs a name and an amount', (tester) async {
    await pump(tester, tx());
    PrimaryButton save() =>
        tester.widget<PrimaryButton>(find.byKey(const Key('tx_edit_save')));
    await tester.enterText(find.byKey(const Key('tx_edit_merchant')), '  ');
    await tester.pump();
    expect(save().onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('tx_edit_merchant')),
      'Example Bistro',
    );
    await tester.enterText(find.byKey(const Key('tx_edit_amount')), '');
    await tester.pump();
    expect(save().onPressed, isNull);
    await tester.enterText(find.byKey(const Key('tx_edit_amount')), '30');
    await tester.pump();
    expect(save().onPressed, isNotNull);
  });

  testWidgets('a payment in another currency says the new amount is AED', (
    tester,
  ) async {
    await pump(
      tester,
      tx(foreign: const ForeignAmount('GBP', 5, approximate: false)),
    );
    expect(find.byKey(const Key('tx_edit_fx_note')), findsOneWidget);
    expect(find.textContaining('GBP 5'), findsOneWidget);
  });

  testWidgets('saving writes only what changed', (tester) async {
    final repo = await pump(tester, tx());
    await tester.enterText(find.byKey(const Key('tx_edit_amount')), '26.5');
    await tester.pump();
    await tester.tap(find.byKey(const Key('tx_edit_save')));
    await tester.pump(const Duration(milliseconds: 300));
    final now = (await repo.transactions()).firstWhere(
      (t) => t.id == 'tx-edit-1',
    );
    expect(now.amount, 26.5);
    expect(now.merchant, 'Example Cafe');
    expect(now.date, DateTime(2026, 3, 3, 18, 30));
    expect(now.edited, isTrue);
  });
}
