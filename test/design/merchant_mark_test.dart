import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/merchant_monogram.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/merchant_mark.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// The merchant mark (#338): initials always drawn and readable (WCAG AA,
/// 4.5:1) on their tint in every palette, the colour stable per merchant.
void main() {
  setUpAll(() => PulseTheme.useGoogleFonts = false);

  const palettes = <String, PulseColors>{
    'sageLight': PulseColors.sageLight,
    'sageDark': PulseColors.sageDark,
    'stoneLight': PulseColors.stoneLight,
    'stoneDark': PulseColors.stoneDark,
  };

  for (final MapEntry(key: name, value: c) in palettes.entries) {
    test('$name: initials reach 4.5:1 on every tint and surface', () {
      for (var i = 0; i < MerchantMonogram.paletteSize; i++) {
        for (final on in [c.bg, c.surface, c.surfaceElevated]) {
          final (fill, ink) = MerchantMark.colours(
            c,
            MerchantMonogram('AB', i),
            on: on,
          );
          expect(
            _contrast(ink, fill),
            greaterThanOrEqualTo(4.5),
            reason: '$name colour $i',
          );
        }
      }
    });
  }

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: PulseTheme.light,
      home: Scaffold(body: Center(child: child)),
    ),
  );

  testWidgets('draws the initials and names the merchant', (tester) async {
    await pump(tester, const MerchantMark('Vox Cinemas'));
    expect(find.text('VC'), findsOneWidget);
    expect(find.bySemanticsLabel('Vox Cinemas'), findsOneWidget);
  });

  testWidgets('same merchant, same colour; empty name still a mark', (
    tester,
  ) async {
    Color fillOf(WidgetTester t) =>
        ((t.widget<Container>(
                  find.descendant(
                    of: find.byType(MerchantMark),
                    matching: find.byType(Container),
                  ),
                ).decoration!
                as BoxDecoration)
            .color!);
    await pump(tester, const MerchantMark('CARREFOUR MOE'));
    final a = fillOf(tester);
    await pump(tester, const MerchantMark('Carrefour'));
    expect(fillOf(tester), a);
    await pump(tester, const MerchantMark(''));
    expect(find.text('?'), findsOneWidget);
  });
}
