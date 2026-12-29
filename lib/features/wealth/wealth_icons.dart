import 'package:material_ui/material_ui.dart';

import '../../core/icons/category_tint.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/category_icon.dart';
import '../../data/models.dart' show AssetKind, SpendCategory;

/// What a person can own or work toward, each with its own glyph and tint so
/// Goals, Gold, Funds, Stocks and Property never look alike on Wealth.
///
/// Glyphs come from the category icon family (`core/icons/glyphs.dart`).
/// Tints come from the chart palette so a tile's icon matches its slice in
/// the allocation chart: ochre for gold, blue for deposits, sky for cash,
/// orange for property, indigo and violet for things that grow or are saved
/// toward.
enum WealthKind {
  goal('savings', 'violet', 'Goal'),
  payDown('fees', 'indigo', 'Pay down'),
  gold('gold', 'yellow', 'Gold'),
  jewellery('jewellery', 'amber', 'Jewellery'),
  fund('fund', 'indigo', 'Mutual fund'),
  stock('chart', 'fuchsia', 'Stock or ETF'),
  investingRule('percent', 'violet', 'Investing rule'),
  property('property', 'orange', 'Property'),
  deposit('landmark', 'blue', 'Deposit'),
  cash('coins', 'sky', 'Cash'),
  vehicle('car', 'cyan', 'Vehicle'),
  bond('percent', 'teal', 'Bond'),
  retirement('savings', 'lime', 'Retirement'),
  insurance('umbrella', 'rose', 'Insurance'),
  loan('fees', 'rose', 'Loan'),
  other('wallet', 'stone', 'Other');

  const WealthKind(this.glyphKey, this.token, this.label);
  final String glyphKey;

  /// A hue name from `category_tint.dart`.
  final String token;
  final String label;

  static WealthKind forAsset(AssetKind k) => switch (k) {
    AssetKind.cash => WealthKind.cash,
    AssetKind.fixedDeposit => WealthKind.deposit,
    AssetKind.stocks => WealthKind.stock,
    AssetKind.funds => WealthKind.fund,
    AssetKind.gold => WealthKind.gold,
    AssetKind.realEstate => WealthKind.property,
    AssetKind.vehicle => WealthKind.vehicle,
    AssetKind.bonds => WealthKind.bond,
    AssetKind.retirement => WealthKind.retirement,
    AssetKind.insuranceValue => WealthKind.insurance,
    AssetKind.liability => WealthKind.loan,
    AssetKind.other => WealthKind.other,
  };

  Color tint({required bool dark}) => categoryTint(token, dark: dark);
}

/// The icon chip for a [WealthKind]: the same rounded tile as every category
/// icon, so lists and detail headers match.
class WealthIcon extends StatelessWidget {
  const WealthIcon(this.kind, {super.key, this.size = 40, this.glyphKey});
  final WealthKind kind;
  final double size;

  /// A goal's own picked glyph, drawn in the goal tint.
  final String? glyphKey;

  @override
  Widget build(BuildContext context) {
    final dark = context.pc.isDark;
    return CategoryIcon.well(
      SpendCategory.custom(
        'wealth_${kind.name}',
        kind.label,
        iconKey: glyphKey ?? kind.glyphKey,
      ),
      size: size,
      color: kind.tint(dark: dark),
    );
  }
}

/// Colours for the asset kinds one chart shows, biggest first: each wears its
/// [WealthKind] tint (so the slice matches the tile's icon), made distinct
/// within the chart.
Map<AssetKind, Color> assetKindColors(
  Iterable<AssetKind> kinds, {
  required bool dark,
}) => distinctColors([
  for (final k in kinds) (k, tokenSlot(WealthKind.forAsset(k).token)),
], dark: dark);
