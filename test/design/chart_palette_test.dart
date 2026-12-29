import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/icons/category_tint.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/data/models.dart' show AssetKind;
import 'package:pulse/features/wealth/wealth_icons.dart';

/// Guards the one chart palette (docs/COLOUR.md): every series colour is a
/// visible mark (>= 3:1) on the page and on surfaces in all four palettes,
/// green and red stay out of it (they mean good and bad money), the same
/// category always gets the same colour, and no two shapes in one chart
/// share a colour.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const palettes = <String, PulseColors>{
    'sageLight': PulseColors.sageLight,
    'sageDark': PulseColors.sageDark,
    'stoneLight': PulseColors.stoneLight,
    'stoneDark': PulseColors.stoneDark,
  };

  for (final MapEntry(key: name, value: c) in palettes.entries) {
    test('$name: series and Other are >= 3:1 on bg and surface', () {
      for (final s in [...c.series, c.seriesOther]) {
        for (final bg in [c.bg, c.surface]) {
          expect(
            _contrast(s, bg),
            greaterThanOrEqualTo(3.0),
            reason: '$s on $bg',
          );
        }
      }
    });
  }

  test('series has eight distinct colours, same in Sage and Stone', () {
    expect(PulseColors.seriesLight.toSet(), hasLength(8));
    expect(PulseColors.seriesDark.toSet(), hasLength(8));
    expect(PulseColors.sageLight.series, PulseColors.stoneLight.series);
    expect(PulseColors.sageDark.series, PulseColors.stoneDark.series);
  });

  test('no series colour is green or red', () {
    for (final s in [...PulseColors.seriesLight, ...PulseColors.seriesDark]) {
      final h = HSLColor.fromColor(s).hue;
      expect(h >= 90 && h <= 160, isFalse, reason: '$s reads green');
      expect(h <= 15 || h >= 352, isFalse, reason: '$s reads red');
    }
  });

  test('a category keeps its colour across charts', () {
    for (final dark in [false, true]) {
      final a = distinctCategoryColors(['dining', 'rent'], dark: dark);
      final b = distinctCategoryColors([
        'rent',
        'travel',
        'dining',
      ], dark: dark);
      expect(a['dining'], b['dining']);
      expect(a['dining'], categoryTint(categoryTokenFor('dining'), dark: dark));
    }
  });

  test('no two categories in one chart share a colour', () {
    for (final dark in [false, true]) {
      // groceries and travel both prefer teal; health and shopping plum.
      final ids = [
        'groceries',
        'travel',
        'health',
        'shopping',
        'rent',
        'dining',
        'transport',
        'utilities',
      ];
      final m = distinctCategoryColors(ids, dark: dark);
      expect(m.values.toSet(), hasLength(ids.length));
      // The bigger one keeps its own colour; the smaller one moves.
      expect(m['groceries'], categoryTint('green', dark: dark));
    }
  });

  test('asset kinds in one chart are distinct and match their icons', () {
    final kinds = AssetKind.values.where((k) => k != AssetKind.liability);
    final m = assetKindColors(kinds, dark: false);
    // The palette has eight series colours plus the neutral "Other" wears.
    // With eleven kinds (#542) the nine biggest are distinct and the rest
    // share the neutral, as distinctColors documents. The Wealth allocation
    // groups kinds so it never shows more than nine (#549).
    final first = kinds.take(9).map((k) => m[k]).toSet();
    expect(first, hasLength(9));
    final original = [
      AssetKind.cash,
      AssetKind.fixedDeposit,
      AssetKind.stocks,
      AssetKind.funds,
      AssetKind.gold,
      AssetKind.realEstate,
      AssetKind.other,
    ];
    final o = assetKindColors(original, dark: false);
    expect(o.values.toSet(), hasLength(original.length));
    expect(
      m[AssetKind.gold],
      WealthKind.forAsset(AssetKind.gold).tint(dark: false),
    );
  });
}
