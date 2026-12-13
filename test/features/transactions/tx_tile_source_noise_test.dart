import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/transactions/tx_tile.dart';

// Synthetic merchants only. Designer audit: Activity rows repeated
// "· Manual" on every hand-entered payment — noise, not provenance.
Transaction _tx(TxSource source) => Transaction(
  id: 't-${source.name}',
  merchant: 'Zed Corner Shop',
  amount: 40,
  category: SpendCategory.groceries,
  date: DateTime(2026, 11, 1, 9),
  source: source,
  cardId: 'c',
  accountLabel: 'Card',
);

Future<void> _pump(WidgetTester t, Transaction tx) async {
  PulseTheme.useGoogleFonts = false;
  await t.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(body: TxTile(tx)),
      ),
    ),
  );
}

void main() {
  testWidgets('manual row shows category only, no Manual noise', (t) async {
    await _pump(t, _tx(TxSource.manual));
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.textContaining('Manual'), findsNothing);
  });

  testWidgets('automatic capture keeps its provenance', (t) async {
    await _pump(t, _tx(TxSource.sms));
    expect(find.text('Groceries · SMS'), findsOneWidget);
  });
}
