import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../data/card_util.dart';
import '../../data/models.dart';

/// The best rate a card pays on any category, or its base rate.
double topRate(CreditCard k) {
  var best = k.baseRate;
  for (final r in k.categoryRates.values) {
    if (r > best) best = r;
  }
  return best;
}

String _fee(CreditCard k, {required bool short}) => k.annualFee <= 0
    ? (short ? 'No fee' : 'No annual fee')
    : '${Money.aed(k.annualFee, decimals: false)} a year';

/// One short line that tells two look-alike cards apart while picking:
/// the best rate and what the card costs a year. Fits under a grid tile.
String cardPickLine(CreditCard k) {
  final r = topRate(k);
  final fee = _fee(k, short: true);
  if (r <= 0) return fee;
  return 'Up to ${formatRate(r)} · $fee';
}

/// The longer line for a list row: where the best rate applies, and the fee.
String cardPickDetail(CreditCard k) {
  final fee = _fee(k, short: false);
  if (k.highlight.isEmpty) return cardPickLine(k);
  return '${k.highlight} · $fee';
}

/// Banks in the catalog, the ones with the most cards first, then by name.
List<String> issuersByCount(Iterable<CreditCard> cards) {
  final n = <String, int>{};
  for (final k in cards) {
    n[k.issuer] = (n[k.issuer] ?? 0) + 1;
  }
  final out = n.keys.toList()
    ..sort((a, b) {
      final d = n[b]!.compareTo(n[a]!);
      return d != 0 ? d : a.toLowerCase().compareTo(b.toLowerCase());
    });
  return out;
}

/// Cards that match the search text and the chosen bank (null means all).
List<CreditCard> filterCatalog(
  Iterable<CreditCard> cards, {
  required String query,
  required String? issuer,
}) => [
  for (final k in cards)
    if ((issuer == null || k.issuer == issuer) &&
        (query.isEmpty ||
            '${k.issuer} ${k.name}'.toLowerCase().contains(query)))
      k,
];

/// A row of bank chips above the card list, so one tap narrows 198 cards to
/// the few a bank issues. "All banks" comes first.
class IssuerChips extends StatelessWidget {
  const IssuerChips({
    super.key,
    required this.issuers,
    required this.selected,
    required this.onSelected,
  });

  final List<String> issuers;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        key: const Key('issuer-chips'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        children: [
          for (final b in [null, ...issuers])
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: ChoiceChip(
                key: Key('issuer-chip-${b ?? 'all'}'),
                label: Text(b ?? 'All banks'),
                selected: selected == b,
                onSelected: (_) => onSelected(selected == b ? null : b),
              ),
            ),
        ],
      ),
    );
  }
}
