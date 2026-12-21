import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/cap_providers.dart' show partnerCapCatalogsProvider;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../household/household_providers.dart' show jointDataProvider;
import '../cards/card_widgets.dart' show cardName;
import '../wallet/wallet_sections.dart' show openCardDetail, partnerSwitchTitle;

/// Household > Cards you share: how a card's cashback cap counts when two
/// people spend on it, one plain line per setup. Pulse counts a cap per
/// card, so a card you both use already counts once; only a supplementary
/// on the other person's own phone needs the card-page switch.
class HouseholdCardsSection extends ConsumerWidget {
  const HouseholdCardsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    final joint = ref.watch(jointDataProvider).value;
    final hasPartner = joint != null && joint.memberIds.length > 1;
    final partner =
        ref.watch(partnerCapCatalogsProvider).value ?? const <String>{};
    // The switch shows only on catalogue cards (it pools by product).
    final eligible = [
      for (final k in cards)
        if (k.catalogId != null) k,
    ];
    final onFor = [
      for (final k in eligible)
        if (partner.contains(k.catalogId)) cardName(k),
    ];
    final supplementary = onFor.isNotEmpty
        ? 'On for ${onFor.join(', ')}. Their spend counts toward that cap.'
        : hasPartner
        ? 'On their own phone: turn on "$partnerSwitchTitle" on that card. Both of you do.'
        : 'On their own phone: once they join, turn on "$partnerSwitchTitle" on that card. Both of you do.';
    return Column(
      key: const Key('household_cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Cards you share'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            ListRow(
              key: const Key('household_card_one'),
              leading: IconWell(Icons.credit_card_rounded, color: c.calm),
              title: 'One card, both of you use it',
              subtitle: 'Nothing to do. Every payment on it counts toward its one cashback cap, even ones you mark as theirs.',
              subtitleMaxLines: 3,
            ),
            ListRow(
              key: const Key('household_card_supplementary'),
              leading: IconWell(Icons.family_restroom_rounded, color: c.calm),
              title: 'They hold a supplementary',
              subtitle: supplementary,
              subtitleMaxLines: 3,
              chevron: true,
              onTap: () => _openCard(context, cards, eligible, partner),
            ),
            ListRow(
              key: const Key('household_card_separate'),
              leading: IconWell(Icons.style_outlined, color: c.calm),
              title: 'Separate cards',
              subtitle: 'Each card keeps its own cap. Nothing to do.',
            ),
          ],
        ),
      ],
    );
  }

  /// Straight to the card's page where the switch is; a short pick first
  /// when more than one card could be the one they hold.
  Future<void> _openCard(
    BuildContext context,
    List<CreditCard> cards,
    List<CreditCard> eligible,
    Set<String> partner,
  ) async {
    if (eligible.isEmpty) {
      context.go(Routes.cards);
      return;
    }
    if (eligible.length == 1) {
      await openCardDetail(context, cards, cards.indexOf(eligible.single));
      return;
    }
    final picked = await showPulseSheet<CreditCard>(
      context,
      builder: (sheet) => SheetScaffold(
        title: 'Which card?',
        subtitle: 'The card they hold a supplementary of.',
        child: RowGroup(
          padding: EdgeInsets.zero,
          indent: ListRow.leadingInset,
          children: [
            for (final k in eligible)
              ListRow(
                key: Key('household_card_pick_${k.id}'),
                leading: IconWell(
                  Icons.credit_card_rounded,
                  color: sheet.pc.calm,
                ),
                title: cardName(k),
                subtitle: partner.contains(k.catalogId)
                    ? 'Switch is on'
                    : (k.last4 == '----' ? null : '••${k.last4}'),
                chevron: true,
                onTap: () => Navigator.of(sheet).pop(k),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    await openCardDetail(context, cards, cards.indexOf(picked));
  }
}
