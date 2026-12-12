import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/models.dart';

// Synthetic merchant names only.
Widget _host(Widget child, {bool dark = false}) => MaterialApp(
  theme: dark ? PulseTheme.dark : PulseTheme.light,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  setUp(() => PulseTheme.useGoogleFonts = false);

  group('monogram letters meet WCAG AA on every series colour', () {
    for (final dark in [false, true]) {
      test(dark ? 'dark' : 'light', () {
        final c = dark ? PulseColors.dark : PulseColors.light;
        final series = dark ? PulseColors.seriesDark : PulseColors.seriesLight;
        for (final tint in series) {
          final fill = tint.withValues(alpha: dark ? 0.30 : 0.20);
          final ink = monogramInk(tint, fill, c);
          for (final ground in [c.surface, c.bg]) {
            expect(
              contrastRatio(ink, Color.alphaBlend(fill, ground)),
              greaterThanOrEqualTo(4.5),
              reason: '$tint on $ground',
            );
          }
        }
      });
    }
  });

  testWidgets('a merchant payment shows its initials, not the category', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const MerchantMark(
          merchant: 'Vox Cinemas',
          category: SpendCategory.entertainment,
        ),
      ),
    );
    expect(find.text('VC'), findsOneWidget);
    expect(find.byType(CategoryIcon), findsNothing);
  });

  testWidgets('card bills, own transfers and unnamed rows keep the icon', (
    tester,
  ) async {
    for (final mark in const [
      MerchantMark(
        merchant: 'Card payment',
        category: SpendCategory.cardPayments,
      ),
      MerchantMark(
        merchant: 'To savings',
        category: SpendCategory.savings,
        ownTransfer: true,
      ),
      MerchantMark(merchant: '', category: SpendCategory.other),
    ]) {
      await tester.pumpWidget(_host(mark));
      expect(find.byType(CategoryIcon), findsOneWidget);
      expect(find.byKey(const Key('merchant_mark')), findsNothing);
    }
  });

  testWidgets('the mark is silent; the row title says the name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const MerchantMark(
          merchant: 'Carrefour',
          category: SpendCategory.groceries,
        ),
      ),
    );
    expect(find.bySemanticsLabel('C'), findsNothing);
    handle.dispose();
  });

  testWidgets('letters stay inside the tile at the largest text size', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(3.1)),
          child: Scaffold(
            body: Center(
              child: MerchantMark(
                merchant: 'Mall Of Wonders Cafe',
                category: SpendCategory.dining,
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final tile = tester.getRect(find.byKey(const Key('merchant_mark')));
    final text = tester.getRect(find.text('WC'));
    expect(
      tile.contains(text.topLeft) && tile.contains(text.bottomRight),
      true,
    );
  });
}
