import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/providers.dart' show kvStoreProvider;
import '../../core/utils/plural.dart';
import '../../core/engine/everything_found.dart';
import '../../core/logos/merchant_logos.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/everything_found_providers.dart';
import '../../data/last_month_offer.dart' show lastMonthSpendProvider;
import '../../data/models.dart';
import '../../data/providers.dart' show emailConnectionsProvider;
import '../../data/recurring_providers.dart' show recurringTodayProvider;
import '../auth/session.dart';
import '../reports/last_month_card.dart';
import '../statements/statement_actions.dart'
    show connectGmail, uploadStatement;
import '../transactions/tx_detail_sheet.dart';
import 'found_cards.dart';
import 'found_missed_tile.dart';
import '../../data/home_currency_providers.dart';

/// "Everything found": the first look at what Pulse read from the history
/// the person brought in (Gmail, a statement, a sheet). The last 30 days by
/// week, each payment with its merchant mark, category and every source that
/// saw it (one payment, several chips: dedupe made visible), what Pulse was
/// unsure about, renewals coming up and where most of the money went. Every
/// row opens the payment's own sheet, where it can be changed or removed.
class EverythingFoundScreen extends ConsumerStatefulWidget {
  const EverythingFoundScreen({super.key});

  @override
  ConsumerState<EverythingFoundScreen> createState() =>
      _EverythingFoundScreenState();
}

class _EverythingFoundScreenState extends ConsumerState<EverythingFoundScreen> {
  @override
  void initState() {
    super.initState();
    // Seen once with something in it: Home and the setup list offer the
    // way back for the next 30 days.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final v = await ref.read(everythingFoundProvider.future);
      if (!mounted || !v.hasFound) return;
      await markHistoryFound(
        ref.read(kvStoreProvider),
        ref.read(recurringTodayProvider),
      );
      ref.invalidate(foundOfferOpenProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final found = ref.watch(everythingFoundProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            Space.md,
          ),
          child: PrimaryButton(
            key: const Key('found-continue'),
            label: 'Continue',
            // Empty: Add a statement / Connect Gmail are the actions;
            // Continue must not compete as a second primary.
            secondary: found.value?.model.isEmpty ?? false,
            onPressed: () => context.popOrHome(),
          ),
        ),
      ),
      body: AsyncView<FoundView>(
        value: found,
        loading: const SkeletonList(rows: 6),
        onRetry: () => ref.invalidate(everythingFoundProvider),
        builder: (v) => _Body(v),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.view);
  final FoundView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = view.model;
    return ListView(
      key: const Key('found-list'),
      padding: const EdgeInsets.only(bottom: Space.xxl),
      children: [
        const ScreenHeader('Everything found'),
        if (m.isEmpty)
          EmptyState(
            key: const Key('found-empty'),
            icon: Icons.manage_search_rounded,
            title: 'Nothing found yet',
            message:
                'Payments from the last ${view.lookbackDays} days appear here '
                '${defaultTargetPlatform == TargetPlatform.iOS ? 'once Pulse reads a statement or your bank emails. Bank texts and Wallet taps only log from when you set them up, so they cannot fill the past.' : 'once Pulse reads a statement, your bank emails or your bank texts (the last 90 days of texts come in once). Wallet taps only log from when you set them up.'} '
                'All of it is read on this phone.',
            // No dead end: the two ways to bring history in, right here.
            // A statement read lands on this screen in place; Gmail lands
            // back here from its fill screen. A second mailbox (bank email
            // vs app email) is offered once one is connected.
            action: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PrimaryButton(
                  key: const Key('found-empty-statement'),
                  label: 'Add a statement',
                  icon: Icons.upload_file_rounded,
                  onPressed: () async {
                    final ok = await uploadStatement(context, ref);
                    if (ok) ref.invalidate(everythingFoundProvider);
                  },
                ),
                const SizedBox(height: Space.md),
                PrimaryButton(
                  key: const Key('found-empty-gmail'),
                  label:
                      (ref.watch(emailConnectionsProvider).value?.isNotEmpty ??
                          false)
                      ? 'Add another email'
                      : 'Connect Gmail',
                  icon: Icons.mail_rounded,
                  secondary: true,
                  onPressed: () => connectGmail(context, ref),
                ),
              ],
            ),
          )
        else ...[
          _Summary(view),
          // Delight before homework/consent: where money went and what
          // was missed first, questions and logo choice after.
          if (m.topMerchants.isNotEmpty) _TopMerchants(m.topMerchants),
          if (ref.watch(lastMonthSpendProvider).value case final last?)
            LastMonthCard(last),
          MissedCashbackTile(lookbackDays: view.lookbackDays),
          NeedsALookSection(view),
          const RenewalsCard(),
          for (final w in m.weeks) _WeekSection(w, view),
          const _ShopLogosPrompt(),
        ],
      ],
    );
  }
}

/// Count, spend, provenance and the reassurance line.
class _Summary extends ConsumerWidget {
  const _Summary(this.view);
  final FoundView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    final m = view.model;
    final pct = (m.categorisedShare * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            m.totalFound == 1
                ? '1 payment in the last ${view.lookbackDays} days'
                : '${m.totalFound} payments in the last '
                      '${view.lookbackDays} days',
            key: const Key('found-count'),
            style: context.tt.titleMedium,
          ),
          const SizedBox(height: Space.xs),
          Text(
            '${Money.fmt(m.spendMinor / 100, ccy, decimals: false)} spent · '
            '$pct% sorted into categories',
            style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
          ),
          if (m.sourceCounts.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final MapEntry(key: s, value: n) in m.sourceCounts.entries)
                  SourceChip(s, count: n),
              ],
            ),
          ],
          if (m.dedupedCount > 0) ...[
            const SizedBox(height: Space.sm),
            Text(
              m.dedupedCount == 1
                  ? '1 payment was seen by more than one source and counted '
                        'once.'
                  : '${m.dedupedCount} payments were seen by more than one '
                        'source and counted once.',
              key: const Key('found-deduped'),
              style: context.tt.bodySmall,
            ),
          ],
          const SizedBox(height: Space.md),
          Row(
            children: [
              Icon(Icons.edit_note_rounded, size: 20, color: c.accent),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'You can change or remove anything here.',
                  key: const Key('found-reassure'),
                  style: context.tt.bodyMedium,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

IconData foundSourceIcon(FoundSource s) => switch (s) {
  FoundSource.email => Icons.mail_rounded,
  FoundSource.receipt => Icons.receipt_long_rounded,
  FoundSource.sms => Icons.sms_rounded,
  FoundSource.wallet => Icons.account_balance_wallet_rounded,
  FoundSource.voice => Icons.mic_rounded,
  FoundSource.statement => Icons.description_rounded,
  FoundSource.manual => Icons.edit_rounded,
  FoundSource.imported => Icons.table_chart_rounded,
};

/// A provenance chip: the source's glyph and its name (never colour-only),
/// with a count in the summary.
class SourceChip extends StatelessWidget {
  const SourceChip(this.source, {super.key, this.count});
  final FoundSource source;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final label = count == null ? source.label : '${source.label} $count';
    return Container(
      key: Key('source-${source.name}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(foundSourceIcon(source), size: 12, color: c.textSecondary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.labelSmall!.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Where you spent most": the top three merchants.
class _TopMerchants extends ConsumerWidget {
  const _TopMerchants(this.top);
  final List<TopMerchant> top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    return Column(
      key: const Key('found-top'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Where you spent most'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: LayoutBuilder(
            builder: (context, box) {
              // Three tiles side by side when they fit; a list at large
              // text or on a narrow screen, so nothing is cut off.
              final tiles =
                  !context.largeText &&
                  top.length > 1 &&
                  (box.maxWidth - Space.sm * (top.length - 1)) / top.length >=
                      100;
              if (!tiles) {
                return Column(
                  children: [
                    for (var i = 0; i < top.length; i++) ...[
                      if (i > 0) const Hairline(indent: ListRow.leadingInset),
                      ListRow(
                        key: Key('top-${top[i].merchant}'),
                        leading: MerchantMark(
                          merchant: top[i].merchant,
                          category: _categoryOf(top[i].categoryId, ''),
                        ),
                        title: top[i].merchant,
                        subtitle: _share(top[i]),
                        stackTrailingOnLargeText: true,
                        trailing: Text(
                          Money.fmt(
                            top[i].totalMinor / 100,
                            ccy,
                            decimals: false,
                          ),
                          style: PulseTheme.amount(context.pc.textPrimary),
                        ),
                      ),
                    ],
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < top.length; i++) ...[
                      if (i > 0) const SizedBox(width: Space.sm),
                      Expanded(child: _TopTile(top[i])),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A category by id: a default, else a custom one under its own label.
SpendCategory _categoryOf(String id, String label) =>
    SpendCategory.byId(id) ??
    SpendCategory.custom(id, label.isEmpty ? id : label);

String _share(TopMerchant t) {
  final pct = (t.shareBps / 100).round();
  final n = t.count == 1 ? '1 payment' : '${t.count} payments';
  return '$n · $pct% of spend';
}

class _TopTile extends ConsumerWidget {
  const _TopTile(this.t);
  final TopMerchant t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    return SurfaceCard(
      key: Key('top-${t.merchant}'),
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MerchantMark(
            merchant: t.merchant,
            category: _categoryOf(t.categoryId, ''),
            size: 36,
          ),
          const SizedBox(height: Space.sm),
          Text(
            t.merchant,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.tt.titleSmall,
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.fmt(t.totalMinor / 100, ccy, decimals: false),
              style: PulseTheme.amount(c.textPrimary, size: 16),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${(t.shareBps / 100).round()}% of spend',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.tt.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// One week: label and total, category counts, then its payments.
class _WeekSection extends ConsumerWidget {
  const _WeekSection(this.week, this.view);
  final FoundWeek week;
  final FoundView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    return Column(
      key: Key('week-${week.weekStart.toIso()}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.section,
            Space.gutter,
            Space.xs,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(week.label, style: context.tt.titleLarge),
                ),
              ),
              const SizedBox(width: Space.md),
              Flexible(
                flex: 0,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    Money.fmt(week.spendMinor / 100, ccy, decimals: false),
                    key: Key('week-total-${week.weekStart.toIso()}'),
                    style: PulseTheme.amount(c.textPrimary),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (week.categories.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.xs,
              Space.gutter,
              Space.xs,
            ),
            child: Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                for (final cat in week.categories)
                  _CategoryCount(cat, key: Key('cat-${cat.categoryId}')),
              ],
            ),
          ),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final e in week.entries)
              FoundRow(e, tx: view.txById[e.id], key: Key('found-row-${e.id}')),
          ],
        ),
      ],
    );
  }
}

class _CategoryCount extends StatelessWidget {
  const _CategoryCount(this.cat, {super.key});
  final FoundCategoryCount cat;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final category = _categoryOf(cat.categoryId, cat.categoryLabel);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CategoryIcon(category, size: 14),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${cat.categoryLabel} · ${cat.count == 1 ? '1 payment' : '${cat.count} payments'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.labelMedium!.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// One found payment: mark, merchant, category and day, every source that
/// saw it, and the amount. Opens the payment's own sheet (change, remove).
class FoundRow extends StatelessWidget {
  const FoundRow(this.entry, {super.key, this.tx});
  final FoundEntry entry;
  final Transaction? tx;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final t = tx;
    final signed = t?.signed ?? -entry.amountMinor / 100;
    final amount = Text(
      Money.aed(signed, sign: true),
      style: PulseTheme.amount(
        entry.excluded
            ? c.textTertiary
            : (entry.isIncome ? c.positive : c.textPrimary),
      ),
    );
    final stacked = context.largeText;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            tx != null
                ? MerchantMark.forTx(tx!)
                : MerchantMark(
                    merchant: entry.merchant,
                    category: _categoryOf(
                      entry.categoryId,
                      entry.categoryLabel,
                    ),
                  ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.merchant,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.bodyLarge!.copyWith(
                      color: entry.excluded ? c.textTertiary : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      entry.categoryLabel,
                      foundDay(entry.date),
                      if (entry.excluded) 'Not counted',
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.bodySmall,
                  ),
                  const SizedBox(height: Space.xs),
                  Wrap(
                    spacing: Space.xs,
                    runSpacing: Space.xs,
                    children: [
                      for (final s in entry.sourceChips) SourceChip(s),
                    ],
                  ),
                  if (stacked) ...[const SizedBox(height: Space.xs), amount],
                ],
              ),
            ),
            if (!stacked) ...[
              const SizedBox(width: Space.md),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: amount,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (t == null) return row;
    return Semantics(
      button: true,
      child: Pressable(
        onTap: () {
          Haptics.tap();
          showPulseSheet<void>(context, builder: (_) => TxDetailSheet(tx: t));
        },
        child: row,
      ),
    );
  }
}

/// The way back to "Everything found" during the first 30 days, once Pulse
/// has found something it read (not only what was typed): on Home, with a
/// Hide, and at the top of the setup list.
class EverythingFoundLink extends ConsumerWidget {
  const EverythingFoundLink({super.key, this.onHome = true});

  /// On Home it can be hidden; on the setup list it stays.
  final bool onHome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider).demo) return const SizedBox.shrink();
    final open = ref.watch(foundOfferOpenProvider).value ?? false;
    final hidden = onHome && (ref.watch(foundHomeHiddenProvider).value ?? true);
    final view = ref.watch(everythingFoundProvider).value;
    if (!open || hidden || view == null || !view.hasFound) {
      return const SizedBox.shrink();
    }
    final c = context.pc;
    final n = view.model.totalFound;
    final look = view.model.needsALook.length;
    return Padding(
      padding: onHome
          ? const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0)
          : const EdgeInsets.only(bottom: Space.lg),
      child: SurfaceCard(
        key: Key(onHome ? 'home-found-link' : 'setup-found-link'),
        padding: const EdgeInsets.fromLTRB(
          Space.lg,
          Space.md,
          Space.md,
          Space.md,
        ),
        onTap: () {
          Haptics.tap();
          context.push(Routes.everythingFound);
        },
        child: Row(
          children: [
            IconWell(Icons.manage_search_rounded, color: c.accent),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('See everything found', style: context.tt.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    [
                      // The figure is for a window that moves with the day,
                      // so it says which one: old payments leave it.
                      '${counted(n, 'payment')} in the last '
                          '${view.lookbackDays} days',
                      if (look > 0) '$look to look at',
                    ].join(' · '),
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (onHome)
              TextAction(
                'Hide',
                key: const Key('home-found-hide'),
                color: c.textSecondary,
                onTap: () => hideFoundOnHome(ref),
              ),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}

/// One-tap shop-logo switch where the logos would first be seen. Logos are on
/// by default now, so this shows only when they are off and the person has
/// not answered before. Only the shop's website is sent to Logo.dev, never
/// amounts/dates/cards/messages. Settings keeps the switch.
class _ShopLogosPrompt extends StatelessWidget {
  const _ShopLogosPrompt();

  @override
  Widget build(BuildContext context) {
    final logos = MerchantLogos.instance;
    return ListenableBuilder(
      listenable: logos,
      builder: (context, _) {
        if (!logos.showPrompt) return const SizedBox.shrink();
        final c = context.pc;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.lg,
            Space.gutter,
            0,
          ),
          child: SurfaceCard(
            key: const Key('found-shop-logos-prompt'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.storefront_rounded, size: 22, color: c.accent),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(
                        'Show shop logos?',
                        style: context.tt.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.sm),
                Text(
                  'Real logos for well-known shops, instead of initials. '
                  'Only the shop\'s website is sent, to Logo.dev — never '
                  'amounts, dates or cards. Change it any time in Settings.',
                  style: context.tt.bodyMedium!.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(
                      child: PrimaryButton(
                        key: const Key('found-shop-logos-on'),
                        label: 'Turn on logos',
                        onPressed: () => logos.setEnabled(true),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: PrimaryButton(
                        key: const Key('found-shop-logos-not-now'),
                        label: 'Not now',
                        secondary: true,
                        onPressed: logos.dismissPrompt,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
