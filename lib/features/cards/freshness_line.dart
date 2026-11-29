import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/freshness.dart';
import '../../core/theme/tokens.dart';
import '../../data/providers.dart';
import '../../data/welcome_offers_providers.dart' show factsCatalogProvider;

/// One quiet line saying where a card fact comes from and how fresh it is,
/// in the warning colour (with a second line) when it needs a re-check.
class FreshnessLine extends StatelessWidget {
  const FreshnessLine(this.freshness, {super.key});
  final FactFreshness freshness;

  /// A bank-sourced fact of [cardId] ([issuer]).
  static Widget forCard({
    required String cardId,
    required String issuer,
    required String? sourceUrl,
    required DateTime? checkedOn,
  }) => Consumer(
    builder: (context, ref, _) => FreshnessLine(
      factFreshness(
        issuer: issuer,
        sourceUrl: sourceUrl,
        checkedOn: checkedOn,
        now: DateTime.now(),
        status: ref.watch(sourceStatusProvider)[cardId],
      ),
    ),
  );

  /// The freshness of the catalog facts behind a card the person holds
  /// ([catalogId] is its entry in the card catalog; null for a custom card).
  static Widget forCatalogId(
    String? catalogId, {
    EdgeInsets padding = const EdgeInsets.symmetric(
      horizontal: Space.gutter,
      vertical: Space.sm,
    ),
  }) {
    if (catalogId == null) return const SizedBox.shrink();
    return Consumer(
      builder: (context, ref, _) {
        final cards = ref.watch(factsCatalogProvider).value ?? const [];
        final card = cards.where((k) => k.id == catalogId).firstOrNull;
        if (card == null) return const SizedBox.shrink();
        return Padding(
          padding: padding,
          child: SizedBox(
            width: double.infinity,
            child: FreshnessLine(
              factFreshness(
                issuer: card.issuer,
                sourceUrl: card.source,
                checkedOn: card.verifiedOn,
                now: DateTime.now(),
                status: ref.watch(sourceStatusProvider)[card.id],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final ok = freshness.level == FreshnessLevel.fresh;
    final color = ok ? c.textSecondary : c.warning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          freshness.label,
          key: const Key('freshness-label'),
          style: context.tt.labelMedium!.copyWith(color: color),
        ),
        if (freshness.detail != null)
          Text(
            freshness.detail!,
            style: context.tt.bodySmall!.copyWith(color: c.warning),
          ),
      ],
    );
  }
}
