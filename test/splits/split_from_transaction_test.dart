import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/splits/split_from_transaction_sheet.dart';
import 'package:pulse/features/splits/splits_screen.dart';

Transaction _tx(
  String id,
  String merchant,
  DateTime d, {
  double amount = 50,
  bool excluded = false,
  String? transfer,
}) => Transaction(
  id: id,
  merchant: merchant,
  amount: amount,
  category: SpendCategory.groceries,
  date: d,
  source: TxSource.manual,
  cardId: '',
  accountLabel: 'Cash',
  excluded: excluded,
  transferKind: transfer,
);

void main() {
  test('splittable lists newest spending, not transfers or excluded', () {
    final all = [
      _tx('old', 'Old shop', DateTime(2026, 1, 1)),
      _tx('new', 'New shop', DateTime(2026, 2, 1)),
      _tx('ex', 'Excluded', DateTime(2026, 3, 1), excluded: true),
      _tx('tr', 'Transfer', DateTime(2026, 3, 2), transfer: 'card_bill'),
    ];
    expect(splittable(all, const []).map((t) => t.id), ['new', 'old']);
    expect(splittable(all, const [], query: 'old').map((t) => t.id), ['old']);
  });

  testWidgets('Splits page opens the picker and Split prefills the sheet', (
    t,
  ) async {
    PulseTheme.useGoogleFonts = false;
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final repo = MockPulseRepository(latency: Duration.zero);
    repo.seedTransaction(_tx('s1', 'Zed Cafe', DateTime(2026, 11, 28)));
    await t.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(theme: PulseTheme.light, home: const SplitsScreen()),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('splits-from-transaction')));
    await t.pumpAndSettle();
    expect(find.text('Split from a transaction'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('split-tx-s1')));
    await t.pumpAndSettle();
    expect(find.text('Add expense'), findsWidgets);
    expect(find.text('Zed Cafe'), findsWidgets);
  });
}
