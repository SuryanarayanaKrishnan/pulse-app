import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/benefits_wallet.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/benefits_providers.dart';
import 'package:pulse/features/cards/benefits_wallet_section.dart';

/// #393: use-it-or-lose-it leads the Benefits wallet, rows are not
/// repeated in Ready, and known value at risk is stated as a floor.
/// Synthetic items only.
void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 12, 13, 10));
  tearDown(() => AppClock.source = DateTime.now);

  final items = [
    BenefitItem(
      id: 'voucher',
      cardKey: 'k',
      cardLabel: 'Example Bank Travel',
      kind: BenefitKind.voucher,
      title: 'AED 100 dining voucher',
      detail: 'synthetic',
      source: BenefitSource.user,
      expiresOn: DateTime(2026, 12, 18),
      valueMinor: 10000,
    ),
    const BenefitItem(
      id: 'lounge',
      cardKey: 'k',
      cardLabel: 'Example Bank Travel',
      kind: BenefitKind.lounge,
      title: 'Airport lounge',
      detail: '4 visits/yr',
      source: BenefitSource.user,
      countTotal: 4,
      countUsed: 3,
      countPeriod: 'year',
    ),
  ];

  Future<void> pump(WidgetTester tester, {bool dark = false}) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [benefitsItemsProvider.overrideWith((ref) async => items)],
        child: MaterialApp(
          theme: dark ? PulseTheme.dark : PulseTheme.light,
          home: const Scaffold(
            body: SingleChildScrollView(child: BenefitsWalletSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('expiring shelf leads, no duplicate row in Ready', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Use it or lose it'), findsOneWidget);
    expect(find.textContaining('At least AED 100'), findsOneWidget);
    expect(find.text('Ready to use'), findsOneWidget);
    // Voucher once (expiring shelf), lounge once (ready). The by-card
    // disclosure is collapsed, so its rows are not built.
    expect(find.text('AED 100 dining voucher'), findsOneWidget);
    expect(find.text('Airport lounge'), findsOneWidget);
    expect(find.textContaining('expires in 5 days'), findsOneWidget);
  });

  testWidgets('dark, large text: no overflow', (tester) async {
    await pump(tester, dark: true);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Use it or lose it'), findsOneWidget);
  });
}
