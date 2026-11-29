import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/remittance.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/remittance_providers.dart';
import 'package:pulse/features/remittance/remittance_screen.dart';

Future<void> pump(WidgetTester tester, List<RemitEntry> entries) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [remittancesProvider.overrideWith((ref) async => entries)],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: const RemittanceScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

RemitEntry e(
  String id,
  int aed,
  String provider, {
  String? ccy,
  int? dest,
  int? fee,
  double? mid,
  int month = 3,
}) => RemitEntry(
  id: id,
  date: DateTime.utc(2026, month, 9),
  aedMinor: aed,
  providerId: provider,
  currency: ccy,
  destMinor: dest,
  feeMinor: fee,
  midAedPerUnit: mid,
);

void main() {
  testWidgets('nothing sent yet says how it will show up', (tester) async {
    await pump(tester, const []);
    expect(find.text('Nothing sent home yet'), findsOneWidget);
  });

  testWidgets('totals, countries and the cost line', (tester) async {
    await pump(tester, [
      e(
        'a',
        121500,
        'al_ansari',
        ccy: 'INR',
        dest: 2750000,
        fee: 1500,
        mid: 0.0425,
      ),
      e('b', 50000, 'wise', ccy: 'PHP', month: 4),
    ]);
    expect(find.byKey(const Key('remit_total')), findsOneWidget);
    expect(find.text('AED 1,715'), findsOneWidget);
    expect(find.byKey(const Key('remit_country_INR')), findsOneWidget);
    expect(find.byKey(const Key('remit_country_PHP')), findsOneWidget);
    expect(find.byKey(const Key('remit_cost_summary')), findsOneWidget);
    expect(find.textContaining('against the mid-market rate'), findsOneWidget);
    expect(find.textContaining('Add what arrived'), findsOneWidget);

    // Tapping a country narrows the list to it.
    await tester.tap(find.byKey(const Key('remit_country_PHP')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('remit_a')), findsNothing);
    expect(find.byKey(const Key('remit_b')), findsOneWidget);
  });
}
