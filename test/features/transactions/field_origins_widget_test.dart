import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';

import '../household/household_widget_test.dart' show Rig, pumpWidgetUnderTest;

/// Each detail on a payment says where it came from and how sure Pulse is,
/// or that the person set it (#340). Synthetic payments only.
Transaction _tx({
  TxSource source = TxSource.sms,
  List<String> sources = const [],
  double confidence = 0.7,
  bool reviewed = false,
  bool edited = false,
  bool categoryByYou = false,
}) => Transaction(
  id: 'o1',
  merchant: 'Example Grocer',
  amount: 42,
  category: SpendCategory.groceries,
  date: DateTime(2026, 12, 4, 18),
  source: source,
  sources: sources,
  cardId: 'c',
  accountLabel: 'Card',
  confidence: confidence,
  reviewed: reviewed,
  edited: edited,
  categoryByYou: categoryByYou,
);

Future<void> _pump(WidgetTester tester, Transaction tx) => pumpWidgetUnderTest(
  tester,
  Rig(),
  Scaffold(
    body: SingleChildScrollView(child: TxDetailSheet(tx: tx)),
  ),
);

String? _subtitleOf(WidgetTester tester, String key) {
  final row = find.byKey(Key(key));
  expect(row, findsOneWidget);
  final texts = tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .map((t) => t.data)
      .toList();
  return texts.length > 1 ? texts[1] : null;
}

void main() {
  testWidgets('a bank text: details sure, an unsure category asks a check', (
    tester,
  ) async {
    await _pump(tester, _tx(confidence: 0.25));
    expect(_subtitleOf(tester, 'tx_edit'), 'From a bank text · sure');
    expect(_subtitleOf(tester, 'tx_category'), 'From a bank text · check this');
  });

  testWidgets('a payment seen twice names both, most trusted first', (
    tester,
  ) async {
    await _pump(tester, _tx(source: TxSource.email, sources: ['email', 'sms']));
    expect(
      _subtitleOf(tester, 'tx_edit'),
      'From a bank text and an email · sure',
    );
    expect(
      _subtitleOf(tester, 'tx_category'),
      'From a bank text and an email · fairly sure',
    );
  });

  testWidgets('once looked at, the category is sure', (tester) async {
    await _pump(tester, _tx(confidence: 0.25, reviewed: true));
    expect(_subtitleOf(tester, 'tx_category'), 'From a bank text · sure');
  });

  testWidgets('what the person changed says "You set this"', (tester) async {
    await _pump(tester, _tx(edited: true, categoryByYou: true));
    expect(_subtitleOf(tester, 'tx_edit'), 'You set this');
    expect(_subtitleOf(tester, 'tx_category'), 'You set this');
    expect(find.text('You set this'), findsNWidgets(2));
  });

  testWidgets('a typed payment is the person\'s, never a guess', (
    tester,
  ) async {
    await _pump(tester, _tx(source: TxSource.manual, confidence: 0.25));
    expect(_subtitleOf(tester, 'tx_edit'), 'Added by you');
    expect(_subtitleOf(tester, 'tx_category'), 'Added by you');
    expect(find.textContaining('check this'), findsNothing);
  });
}
