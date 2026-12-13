import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/packs/card_news.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';

final _day = DateFormat('d MMM');

/// Offer changes and bonuses from the `card_news` pack, newest first. The
/// backend refreshes it daily, so new items arrive without an app update.
/// Welcome offers about to end are left out here because the welcome offers
/// list below already shows every deadline.
class CardNewsSection extends ConsumerWidget {
  const CardNewsSection({super.key, this.limit = 4, this.disclosure = false});

  /// Rows shown before "See all".
  final int limit;

  /// On the Offers pane news is secondary to the planner: one summary row
  /// that says how many items and how new, opened in one tap (#399).
  final bool disclosure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [
      for (final n in ref.watch(cardNewsProvider))
        if (!n.isEnding) n,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    final shown = items.take(limit).toList();
    final rows = RowGroup(
      children: [
        for (final n in shown) CardNewsRow(n),
        if (items.length > shown.length)
          ListRow(
            key: const Key('card_news_all'),
            title: 'See all ${items.length}',
            chevron: true,
            onTap: () => showPulseSheet<void>(
              context,
              builder: (_) => SheetScaffold(
                title: 'Card news',
                child: RowGroup(
                  children: [for (final n in items) CardNewsRow(n)],
                ),
              ),
            ),
          ),
      ],
    );
    if (disclosure) {
      return Padding(
        key: const Key('card_news_section'),
        padding: const EdgeInsets.only(top: Space.sm),
        child: DisclosureSection(
          key: const Key('card_news_disclosure'),
          storageKey: 'cards.offers.news',
          headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          leading: const IconWell(Icons.campaign_outlined),
          title: 'Card news',
          summary: cardNewsSummary(items),
          children: [rows],
        ),
      );
    }
    return Column(
      key: const Key('card_news_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const SectionHeader('Card news'), rows],
    );
  }
}

/// "3 offer changes and bonuses · newest 12 Dec".
String cardNewsSummary(List<CardNewsItem> items) {
  final n = items.length;
  final dates = [
    for (final i in items)
      if (i.date != null) i.date!,
  ]..sort();
  return [
    '$n offer ${n == 1 ? 'change or bonus' : 'changes and bonuses'}',
    if (dates.isNotEmpty) 'newest ${_day.format(dates.last)}',
  ].join(' · ');
}

String cardNewsSubtitle(CardNewsItem n) {
  final when = n.date == null ? null : _day.format(n.date!);
  return [?when, n.confidenceLabel].join(' · ');
}

class CardNewsRow extends StatelessWidget {
  const CardNewsRow(this.item, {super.key});
  final CardNewsItem item;

  @override
  Widget build(BuildContext context) => ListRow(
    key: Key('card_news_${item.id}'),
    leading: IconWell(
      item.kind == 'bonus'
          ? Icons.card_giftcard_outlined
          : Icons.campaign_outlined,
    ),
    title: item.title,
    subtitle: cardNewsSubtitle(item),
    chevron: true,
    onTap: () =>
        showPulseSheet<void>(context, builder: (_) => CardNewsSheet(item)),
  );
}

/// The full item with its source.
class CardNewsSheet extends StatelessWidget {
  const CardNewsSheet(this.item, {super.key});
  final CardNewsItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SheetScaffold(
      title: item.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(item.body, style: context.tt.bodyLarge),
          const SizedBox(height: Space.md),
          Text(
            cardNewsSubtitle(item),
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
          if (item.validUntil != null)
            Text(
              'Until ${DateFormat('d MMM yyyy').format(item.validUntil!)}',
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
          const SizedBox(height: Space.md),
          if (item.url != null)
            TextAction(
              'Open the source',
              onTap: () => launchUrl(
                Uri.parse(item.url!),
                mode: LaunchMode.externalApplication,
              ),
            ),
        ],
      ),
    );
  }
}
