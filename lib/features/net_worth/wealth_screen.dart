import '../tour/wealth_intro.dart';
import '../wealth/wealth_icons.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/router.dart';
import '../../core/router/app_shell.dart' show AppShellItems;
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/money_format.dart';
import '../../core/widgets/widgets.dart';
import '../../core/engine/valuation.dart' show FundValue;
import '../../data/goal_models.dart' show GoalView;
import '../../data/investing_service.dart' show StockView;
import '../../data/models.dart';
import '../../data/why_number.dart';
import '../why/why_sheet.dart';
import '../../data/wealth_service.dart' show FundView;
import '../../data/providers.dart';
import '../../data/home_currency_providers.dart';
import '../../core/household/household_engine.dart' show NwScope;
import '../../household/household_providers.dart';
import '../goals/goals_screen.dart' show GoalsSection;
import 'net_worth_history.dart';
import '../../data/household_service.dart' show JointData;
import '../household/household_common.dart';
import '../household/joint_views.dart';
import '../household/ownership_widgets.dart';
import '../wallet/add_sheets.dart';
import '../wallet/accounts_view.dart';
import '../wealth/investing_screens.dart';
import '../wealth/wealth_sections.dart';
import '../wealth/allocation.dart';
import '../insurance/insurance_providers.dart' show policiesProvider;
import '../insurance/insurance_screen.dart' show InsuranceSection;
import '../insurance/policy_detail_screen.dart' show openPolicy;
import '../wealth/bond_providers.dart' show bondsProvider;
import '../wealth/bond_screens.dart' show BondSection;
import '../wealth/deposit_providers.dart' show depositsProvider;
import '../wealth/deposit_screens.dart' show DepositSection;
import '../wealth/gratuity_providers.dart' show gratuityHoldingProvider;
import '../wealth/gratuity_screens.dart' show GratuityCard;
import '../wealth/retirement_providers.dart' show retirementHoldingsProvider;
import '../wealth/retirement_screens.dart' show RetirementSection;
import '../wealth/vehicle_providers.dart' show vehiclesProvider;
import '../wealth/vehicle_screens.dart' show VehicleSection;
import '../tour/tab_tip.dart';
import '../tour/tour_progress.dart';
import '../coach/coach.dart';

/// "12 min ago", "3 h ago", "6 days ago".
/// "Why this number" for net worth: holdings, debts, prices used.
void showNetWorthWhy(BuildContext context) => showWhyTreeSheet(context, (ref) {
  final nw = ref.watch(netWorthProvider).value;
  final assets = ref.watch(assetsProvider).value;
  return nw == null || assets == null ? null : whyNetWorth(assets, nw);
});

String ago(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  final days = d.inDays;
  return '$days ${days == 1 ? 'day' : 'days'} ago';
}

/// Own/owe consequence under the net-worth hero, from the same asset list
/// the tiles use, in [currency] (the home currency the values are in).
/// Null when there is nothing to explain yet.
String? wealthOwnOweLine(List<Asset> list, {String currency = 'AED'}) {
  if (list.isEmpty) return null;
  var own = 0.0, owe = 0.0;
  var ownApprox = false, oweApprox = false;
  for (final a in list) {
    if (a.isLiability) {
      owe += a.value;
      oweApprox |= a.fxApprox;
    } else {
      own += a.value;
      ownApprox |= a.fxApprox;
    }
  }
  if (own <= 0 && owe <= 0) return null;
  // A total that includes an amount converted at a rate that is not live
  // says "about" (#607).
  String m(double v, bool approx) =>
      '${approx ? 'about ' : ''}${Money.fmt(v, currency, compact: true)}';
  final base =
      'You own ${m(own, ownApprox)} · You owe ${m(owe, oweApprox && owe > 0)}';
  if (owe > 0 && own > 0) {
    return '$base · debt is ${(owe / own * 100).round()}% of what you own';
  }
  return owe <= 0 ? '$base · nothing owed' : base;
}

/// True when some holding in [list] was converted at a rate that is not
/// live (bundled, stale or saved days ago), so a total over it is about.
bool wealthTotalApprox(List<Asset>? list) =>
    list?.any((a) => a.fxApprox) ?? false;

class WealthScreen extends ConsumerWidget {
  const WealthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final assets = ref.watch(assetsProvider);
    final nw = ref.watch(netWorthProvider).value;
    final joint = ref.watch(jointDataProvider).value;
    final scope = ref.watch(wealthScopeProvider);
    final showJoint = joint != null && scope == NwScope.joint;
    // Every total here is in the home currency (#582).
    final home = ref.watch(homeMoneyProvider);
    return CoachHost(
      screen: CoachScreen.wealth,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.only(
              bottom: AppShellItems.scrollClearance(context),
            ),
            children: [
              ScreenHeader(
                showSettings: true,
                'Wealth',
                subtitle: 'What you own and owe',
                trailing: [
                  CoachTarget(
                    id: 'add',
                    child: TabTip(
                      tab: TipTab.wealth,
                      child: RoundIconButton(
                        icon: Icons.add_rounded,
                        label: 'Add an asset or loan',
                        onTap: () => showWealthAddMenu(
                          context,
                          assetSheet: (_) => const AddAssetSheet(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (joint != null)
                ScopeToggle(
                  value: scope,
                  onChanged: (v) =>
                      ref.read(wealthScopeProvider.notifier).set(v),
                ),
              // Introduces cars, deposits, bonds, retirement and insurance
              // once (and once more after 30 days if none was added) (#556).
              if (!showJoint) const WealthIntroMoment(),
              if (showJoint)
                JointNetWorthView(joint)
              else ...[
                if (nw != null) ...[
                  CoachTarget(
                    id: 'hero',
                    // Total worth sits in the forest card, the same family
                    // as Home, Budget, Cards and Activity; its colours come
                    // from the card.
                    child: ForestCard(
                      key: const Key('wealth_hero'),
                      padding: const EdgeInsets.symmetric(
                        vertical: Space.lg + 2,
                      ),
                      child: Builder(
                        builder: (context) {
                          final c = context.pc;
                          return HeroNumber(
                            // Includes an amount converted at a rate that is
                            // not live: the total is about (#607).
                            label: wealthTotalApprox(assets.value)
                                ? 'Total worth (about)'
                                : 'Total worth',
                            value: nw.total,
                            currency: nw.currency,
                            onTap: () => showNetWorthWhy(context),
                            caption: nw.changePct.abs() < 0.05
                                ? 'No change this month'
                                : '${nw.changePct > 0 ? '+' : ''}${nw.changePct.toStringAsFixed(1)}% this month',
                            captionColor: nw.changePct.abs() < 0.05
                                ? c.textSecondary
                                : nw.changePct > 0
                                ? c.positive
                                : c.negative,
                            footer: switch (wealthOwnOweLine(
                              assets.value ?? const [],
                              currency: nw.currency,
                            )) {
                              final line? => Text(
                                line,
                                key: const Key('wealth_own_owe'),
                                style: context.tt.bodyMedium!.copyWith(
                                  color: c.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              null => null,
                            },
                          );
                        },
                      ),
                    ),
                  ),
                  // No gold, funds or stocks yet: a price-estimate line
                  // and refresh button under "AED 0" explain nothing.
                  if (assets.value?.isNotEmpty ?? false)
                    const PriceStatusLine(),
                ],
                // How the total moved sits right under the total, so the
                // number and its trend read together.
                // No assets yet: a flat "AED 0" history chart is noise
                // above the empty state that actually helps.
                if (nw != null && (assets.value?.isNotEmpty ?? false)) ...[
                  NetWorthHistorySection(
                    title: 'Over time',
                    fallback:
                        nw.labels.length == nw.series.length &&
                            nw.series.length > 1
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Space.gutter,
                              Space.xl,
                              Space.gutter,
                              0,
                            ),
                            child: _WithConvertedNote(
                              show: nw.pastConverted,
                              child: InspectLineChart(
                                labels: [
                                  for (final (i, l) in nw.labels.indexed)
                                    i.isEven || i == nw.labels.length - 1
                                        ? l
                                        : '',
                                ],
                                title: (i) => nw.labels[i],
                                fill: true,
                                height: 140,
                                format: (v) => home.fmt(v, compact: true),
                                series: [
                                  ChartSeries(
                                    'Total worth',
                                    nw.series,
                                    c.accent,
                                  ),
                                ],
                              ),
                            ),
                          )
                        : null,
                  ),
                ],
                AsyncView<List<Asset>>(
                  value: assets,
                  loading: const SkeletonList(rows: 4),
                  onRetry: () => ref.invalidate(assetsProvider),
                  builder: (list) => list.isEmpty
                      ? Column(
                          children: [
                            EmptyState(
                              compact: true,
                              icon: Icons.account_balance_wallet_outlined,
                              title: 'Nothing here yet',
                              message:
                                  'Add what you own and owe: accounts, property, gold, '
                                  'deposits, loans. Your total is worked out on this phone, nothing is sent away.',
                              action: PrimaryButton(
                                label: 'Add to Wealth',
                                expand: false,
                                onPressed: () => showWealthAddMenu(
                                  context,
                                  assetSheet: (_) => const AddAssetSheet(),
                                ),
                              ),
                            ),
                            const WealthSections(),
                          ],
                        )
                      : _Body(list),
                ),
                if (nw != null) _LiveValues(nw),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// [child] with the one line that says past values were converted (#582).
class _WithConvertedNote extends StatelessWidget {
  const _WithConvertedNote({required this.show, required this.child});
  final bool show;
  final Widget child;

  @override
  Widget build(BuildContext context) => show
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            child,
            const SizedBox(height: Space.sm),
            const PastConvertedNote(),
          ],
        )
      : child;
}

/// Jewellery and funds have their own sections with photos, gain and detail
/// pages, so the plain per-kind list leaves them out (they still count in the
/// allocation and the totals).
bool _inSections(Asset a) =>
    a.id.startsWith('jewel:') ||
    a.id.startsWith('fund:') ||
    a.id.startsWith('stock:');

/// Goals, then upcoming dates, jewellery, funds, stocks, the investing plan
/// and documents. Before anything is added the six holdings sections sit
/// behind one summary row (#399): "Add to Wealth" above already adds every
/// one of them, and each section's own Add is one tap away inside.
class WealthSections extends ConsumerWidget {
  const WealthSections({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    int count<T>(AsyncValue<List<T>> v) => (v.value ?? const []).length;
    final docs = count(ref.watch(documentsProvider));
    final rules = count(ref.watch(ruleViewsProvider));
    final hasGratuity = ref.watch(gratuityHoldingProvider).value != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const GoalsSection(),
        // What is coming up stays in view, never behind the row below; it
        // draws nothing when nothing is due (#549).
        const UpcomingSection(),
        const SizedBox(height: Space.md),
        DisclosureSection(
          key: const Key('wealth_more_sections'),
          storageKey: 'wealth.more',
          headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          leading: const IconWell(Icons.add_chart_rounded),
          title: 'More you can track',
          summary: wealthMoreSummary(
            rules: rules,
            docs: docs,
            cars: count(ref.watch(vehiclesProvider)),
            deposits: count(ref.watch(depositsProvider)),
            bonds: count(ref.watch(bondsProvider)),
            retirement:
                count(ref.watch(retirementHoldingsProvider)) +
                (hasGratuity ? 1 : 0),
            policies: count(ref.watch(policiesProvider)),
          ),
          children: const [
            VehicleSection(),
            DepositSection(),
            BondSection(),
            RetirementSection(),
            GratuityCard(),
            InsuranceSection(),
            JewellerySection(),
            FundsSection(),
            InvestmentsSection(),
            InvestingPlanSection(),
            DocumentsSection(),
          ],
        ),
      ],
    );
  }
}

/// What sits inside "More you can track", with counts where there are any.
/// Cars, deposits, bonds, retirement and insurance lead when something is in
/// them ("Cars (1), deposits (2), gold, funds, stocks, ..."), so the two
/// lines the row shows name what is there first.
String wealthMoreSummary({
  int upcoming = 0,
  required int rules,
  required int docs,
  int cars = 0,
  int deposits = 0,
  int bonds = 0,
  int retirement = 0,
  int policies = 0,
}) {
  String n(String label, int count) => count > 0 ? '$label ($count)' : label;
  final tracked = <(String, int)>[
    ('cars', cars),
    ('deposits', deposits),
    ('bonds', bonds),
    ('retirement', retirement),
    ('insurance', policies),
  ];
  final text = [
    for (final (l, c) in tracked)
      if (c > 0) n(l, c),
    'gold, funds, stocks',
    n('investing plan', rules),
    n('papers', docs),
    for (final (l, c) in tracked)
      if (c <= 0) l,
  ].join(', ');
  final kinds = '${text[0].toUpperCase()}${text.substring(1)}';
  return upcoming > 0 ? '$upcoming coming up · $kinds' : kinds;
}

/// Wealth overview: how the money is split, then a grid of tiles. Each tile
/// is one thing you own with its value and how it moved; tap it for the list.
class _Body extends ConsumerWidget {
  const _Body(this.list);
  final List<Asset> list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final home = ref.watch(homeMoneyProvider);
    final byKind = <AssetKind, List<Asset>>{};
    for (final a in list) {
      byKind.putIfAbsent(a.kind, () => []).add(a);
    }
    double sum(AssetKind k) =>
        (byKind[k] ?? []).fold(0.0, (a, e) => a + e.value);
    // A kind with an amount converted at a rate that is not live (#607).
    bool approx(AssetKind k) => wealthTotalApprox(byKind[k]);
    final kinds =
        AssetKind.values
            .where((k) => k != AssetKind.liability && byKind.containsKey(k))
            .toList()
          ..sort((a, b) => sum(b).compareTo(sum(a)));
    final totalAssets = kinds.fold(0.0, (a, k) => a + sum(k));
    final anyApprox = kinds.any(approx);
    // At most nine slices, so each keeps a colour of its own; each kind
    // wears its own palette colour, the one its tile icon wears, never a
    // shade picked by rank (a fading shade fell below 3:1).
    final allocated = wealthAllocation({for (final k in kinds) k: sum(k)});
    final tints = allocationColors(allocated, dark: c.isDark);
    String share(AllocationSlice s) =>
        '${s.label} ${(s.value / totalAssets * 100).round()}%';

    // Gain per kind, from the views that know what was paid.
    final gold = ref.watch(jewelleryProvider).value ?? const [];
    // Gold gain over every piece whose cost is known; bars or pieces without
    // a cost stay out of the percentage rather than skewing it.
    var goldPaid = 0, goldNow = 0;
    for (final v in gold) {
      // Paid and worth both in the home currency (#582).
      final p = v.value.purchasePriceMinor;
      if (p == null || p <= 0) continue;
      goldPaid += p;
      goldNow += v.value.valueMinor;
    }
    final double? goldGain = goldPaid <= 0
        ? null
        : (goldNow - goldPaid) / goldPaid * 100;
    double? fundGain(Iterable<FundValue> vs) {
      var cost = 0, gain = 0;
      for (final v in vs) {
        final cst = v.costAedMinor, g = v.gainAedMinor;
        if (cst == null || g == null || cst <= 0) continue;
        cost += cst;
        gain += g;
      }
      return cost <= 0 ? null : gain / cost * 100;
    }

    final fundsGain = fundGain([
      for (final v in ref.watch(fundsProvider).value ?? const <FundView>[])
        v.value,
    ]);
    final stocksGain = fundGain([
      for (final v
          in ref.watch(stockViewsProvider).value ?? const <StockView>[])
        v.value,
    ]);
    final goals = (ref.watch(goalsProvider).value ?? const <GoalView>[])
        .where((g) => !g.state.done)
        .length;
    final docs = (ref.watch(documentsProvider).value ?? const []).length;
    final rules = (ref.watch(ruleViewsProvider).value ?? const []).length;

    double? gainFor(AssetKind k) => switch (k) {
      AssetKind.gold => goldGain,
      AssetKind.funds => fundsGain,
      AssetKind.stocks => stocksGain,
      _ => null,
    };
    String countOf(AssetKind k) {
      final n = byKind[k]!.length;
      return '$n ${n == 1 ? 'item' : 'items'}';
    }

    void open(String id) => context.push('${Routes.wealthSection}/$id');
    final owned = [
      ...kinds,
      if (byKind.containsKey(AssetKind.liability)) AssetKind.liability,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The grid includes the "You owe" tile, so it cannot sit under
        // "What you own"; the own/owe split has its own header below.
        if (allocated.isNotEmpty) ...[
          const SectionHeader('Where it sits'),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              Space.sm,
            ),
            child: StackedBar(
              key: const Key('wealth_allocation_glance'),
              height: 10,
              slices: [
                for (final k in allocated)
                  ChartSlice(k.label, k.value, tints[k]!),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Wrap(
              spacing: Space.md,
              runSpacing: 4,
              children: [
                for (final k in allocated)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Dot(tints[k]!, size: 8),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(share(k), style: context.tt.bodySmall),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
        const SectionHeader('Your money by type'),
        SummaryGrid(
          key: const Key('wealth-grid'),
          tiles: [
            for (final k in owned)
              SummaryTile(
                key: Key('wealth-tile-${k.name}'),
                icon: k.icon,
                label: k.label,
                value:
                    '${approx(k) ? 'about ' : ''}${home.fmt(sum(k), compact: true)}',
                caption: totalAssets > 0 && k != AssetKind.liability
                    ? '${(sum(k) / totalAssets * 100).round()}% of assets'
                    : countOf(k),
                deltaPct: gainFor(k),
                onTap: () => open(k.name),
              ),
          ],
        ),
        // Maturities, coupons, renewals and document dates: nothing at all
        // when none is coming up (#549).
        const UpcomingSection(),
        AssetsVsLiabilities(list, currency: home.code),
        const SizedBox(height: Space.lg),
        // The split is secondary to the tiles above, which already show each
        // kind's share: one summary row, the chart one tap away (#399).
        DisclosureSection(
          key: const Key('wealth_allocation'),
          storageKey: 'wealth.allocation',
          headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          leading: const IconWell(Icons.donut_large_rounded),
          title: 'Allocation',
          summary: allocated.isEmpty
              ? 'Nothing to split yet'
              : [
                  for (final k in allocated.take(3)) share(k),
                  if (allocated.length > 3) '${allocated.length - 3} more',
                ].join(' · '),
          children: [
            if (allocated.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  Space.lg,
                ),
                child: Center(
                  child: Semantics(
                    label:
                        'Allocation of ${anyApprox ? 'about ' : ''}${home.fmt(totalAssets, decimals: false)} in assets',
                    child: DonutChart(
                      size: 160,
                      thickness: 18,
                      slices: [
                        for (var i = 0; i < allocated.length; i++)
                          ChartSlice(
                            allocated[i].label,
                            allocated[i].value,
                            tints[allocated[i]]!,
                          ),
                      ],
                      // Inside the ring, shrunk to fit at large text
                      // ("You own about" is one line wider).
                      center: SizedBox.square(
                        dimension: 160 - 2 * 18 - Space.sm * 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                anyApprox ? 'You own about' : 'You own',
                                style: context.tt.bodySmall,
                                maxLines: 1,
                              ),
                              Text(
                                home.fmt(totalAssets, compact: true),
                                style: PulseTheme.amount(
                                  c.textPrimary,
                                  size: 22,
                                ),
                                maxLines: 1,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // A key, so a colour never has to carry the name alone.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.lg,
                ),
                child: Wrap(
                  key: const Key('allocation_legend'),
                  alignment: WrapAlignment.center,
                  spacing: Space.md,
                  runSpacing: 4,
                  children: [
                    for (final k in allocated)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Dot(tints[k]!, size: 8),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(share(k), style: context.tt.bodySmall),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.lg,
                  Space.gutter,
                  Space.lg,
                ),
                child: Text(
                  'Add an asset or an account balance to see how your money is split.',
                  style: context.tt.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
        const SectionHeader('Plans and papers'),
        SummaryGrid(
          key: const Key('wealth-grid-plans'),
          tiles: [
            SummaryTile(
              key: const Key('wealth-tile-goals'),
              icon: Icons.flag_outlined,
              label: 'Goals',
              value: '$goals',
              caption: goals == 0 ? 'Set a goal' : 'in progress',
              onTap: () => open('goals'),
            ),
            SummaryTile(
              key: const Key('wealth-tile-plan'),
              icon: Icons.autorenew_rounded,
              label: 'Investing plan',
              value: '$rules',
              caption: rules == 0 ? 'Add a rule' : 'rules',
              onTap: () => open('plan'),
            ),
            SummaryTile(
              key: const Key('wealth-tile-papers'),
              icon: Icons.description_outlined,
              label: 'Papers',
              value: '$docs',
              caption: docs == 0 ? 'Add a document' : 'documents',
              onTap: () => open('papers'),
            ),
          ],
        ),
      ],
    );
  }
}

/// The page behind a Wealth tile: everything in one kind of holding.
class WealthSectionScreen extends ConsumerWidget {
  const WealthSectionScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = switch (id) {
      'goals' => ('Goals', const <Widget>[GoalsSection()]),
      'plan' => ('Investing plan', const <Widget>[InvestingPlanSection()]),
      'papers' => (
        'Papers',
        const <Widget>[UpcomingSection(), DocumentsSection()],
      ),
      _ => null,
    };
    final kind = AssetKind.values.where((k) => k.name == id).firstOrNull;
    final title = plan?.$1 ?? kind?.label ?? 'Wealth';
    final joint = ref.watch(jointDataProvider).value;
    final home = ref.watch(homeMoneyProvider);
    // Holdings that their own section above already lists (cars, deposits
    // with details, bonds, retirement accounts, gratuity).
    final shown = _shownInSections(ref, kind);
    // Bank accounts show as the same wallet stack as on Cards, not as rows.
    final assets = (ref.watch(assetsProvider).value ?? const <Asset>[])
        .where(
          (a) =>
              a.kind == kind &&
              !_inSections(a) &&
              !shown.contains(a.id) &&
              !(kind == AssetKind.cash && a.id.startsWith('account:')),
        )
        .toList();
    final top = switch (kind) {
      AssetKind.gold => const <Widget>[JewellerySection()],
      AssetKind.funds => const <Widget>[FundsSection()],
      AssetKind.stocks => const <Widget>[InvestmentsSection()],
      AssetKind.cash => const <Widget>[AccountsView()],
      AssetKind.vehicle => const <Widget>[VehicleSection()],
      AssetKind.fixedDeposit => const <Widget>[DepositSection()],
      AssetKind.bonds => const <Widget>[BondSection()],
      AssetKind.retirement => const <Widget>[
        RetirementSection(),
        GratuityCard(),
      ],
      AssetKind.insuranceValue => const <Widget>[InsuranceSection()],
      _ => const <Widget>[],
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.wealth),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          ...?plan?.$2,
          ...top,
          if (assets.isNotEmpty) ...[
            if (top.isNotEmpty) SectionHeader('Other ${title.toLowerCase()}'),
            RowGroup(
              children: [
                for (final a in assets)
                  _swipeToDelete(
                    context,
                    ref,
                    a,
                    ListRow(
                      key: Key('asset_${a.id}'),
                      leading: WealthIcon(
                        WealthKind.forAsset(a.kind),
                        size: 36,
                      ),
                      title: a.name,
                      subtitle: _subtitle(joint, a, home.code),
                      // Held in another currency: its own amount, what it
                      // comes to here and the note need a third line at
                      // 320 pt (#617).
                      subtitleMaxLines: a.originalCurrency != null ? 3 : 2,
                      onTap: a.id.startsWith('policy:')
                          ? () => openPolicy(
                              context,
                              a.id.substring('policy:'.length),
                            )
                          : a.editable
                          ? () => showEditAssetSheet(
                              context,
                              a,
                              onOwnership: joint == null
                                  ? null
                                  : () => showOwnershipSheet(
                                      context,
                                      table: 'lines',
                                      id: a.id,
                                      title: a.name,
                                    ),
                            )
                          : (joint == null
                                ? null
                                : () => showOwnershipSheet(
                                    context,
                                    table: 'lines',
                                    id: a.id,
                                    title: a.name,
                                  )),
                      trailing: Text(
                        home.fmt(
                          a.isLiability ? -a.value : a.value,
                          decimals: false,
                        ),
                        style: PulseTheme.amount(context.pc.textPrimary),
                      ),
                    ),
                  ),
              ],
            ),
          ] else if (plan == null && top.isEmpty)
            const EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Nothing here yet',
              message: 'Add one from the plus on Wealth.',
            ),
        ],
      ),
    );
  }

  /// Ids of the holdings that [kind]'s own section lists, so they are not
  /// listed twice under it.
  static Set<String> _shownInSections(WidgetRef ref, AssetKind? kind) =>
      switch (kind) {
        AssetKind.vehicle => {
          for (final v in ref.watch(vehiclesProvider).value ?? const []) v.id,
        },
        AssetKind.fixedDeposit => {
          for (final v in ref.watch(depositsProvider).value ?? const []) v.id,
        },
        AssetKind.bonds => {
          for (final v in ref.watch(bondsProvider).value ?? const []) v.id,
        },
        AssetKind.retirement => {
          for (final h
              in ref.watch(retirementHoldingsProvider).value ?? const [])
            h.id,
          ?ref.watch(gratuityHoldingProvider).value?.id,
        },
        _ => const {},
      };

  /// The note, plus how the row is shared when there is a household. A
  /// holding kept in another currency leads with its own amount and what it
  /// comes to in the home currency [home], "about" when the rate is not live
  /// (#543, #582).
  static String? _subtitle(JointData? j, Asset a, String home) {
    final share = j == null ? null : lineCaption(j, a.id);
    final held = a.originalMinor, code = a.originalCurrency;
    // With no rate the value is 0 and the note says so ("No XYZ rate yet").
    final noRate = a.value == 0 && a.note.isNotEmpty;
    final parts = [
      // Held in the home currency: [value] says it all.
      if (held != null && code != null && code.toUpperCase() != home) ...[
        formatMoney(held, code),
        if (!noRate)
          '${a.fxApprox ? 'about ' : ''}${Money.fmt(a.value, home, decimals: false)}',
      ],
      if (a.note.isNotEmpty) a.note,
      ?share,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// The prices Pulse values things with.
class _LiveValues extends StatelessWidget {
  const _LiveValues(this.nw);
  final NetWorth nw;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    if (nw.prices.isEmpty) return const SizedBox.shrink();
    final newest = nw.prices
        .map((p) => p.updatedAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final names = [for (final p in nw.prices.take(2)) p.name];
    final more = nw.prices.length - names.length;
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      // Reference prices, not something to act on: one summary row that
      // names them and how fresh they are, the list one tap away (#399).
      child: DisclosureSection(
        key: const Key('wealth_live_values'),
        storageKey: 'wealth.live_values',
        headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        leading: const IconWell(Icons.show_chart_rounded),
        title: 'Live values',
        summary:
            '${names.join(', ')}${more > 0 ? ' and $more more' : ''}'
            ' · updated ${ago(newest)}',
        children: [
          RowGroup(
            children: [
              for (final p in nw.prices)
                ListRow(
                  dense: true,
                  title: p.name,
                  subtitle: '${p.source} · ${ago(p.updatedAt)}',
                  trailing: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        p.value,
                        style: PulseTheme.amount(c.textPrimary, size: 15),
                      ),
                      if (p.changePct != 0)
                        Text(
                          '${p.changePct > 0 ? '+' : '−'}${p.changePct.abs().toStringAsFixed(1)}%',
                          style: context.tt.bodySmall!.copyWith(
                            color: p.changePct > 0 ? c.positive : c.negative,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Text(
              'Gold, property and foreign holdings revalue themselves as these move.',
              style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Swipe left to delete a row the user typed in; priced holdings and cards
/// are managed on their own screens and do not swipe.
Widget _swipeToDelete(
  BuildContext context,
  WidgetRef ref,
  Asset a,
  Widget row,
) {
  if (!a.editable) return row;
  final c = context.pc;
  return Dismissible(
    key: Key('swipe_${a.id}'),
    direction: DismissDirection.endToStart,
    background: Container(
      color: c.negative,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: Space.gutter),
      child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
    ),
    confirmDismiss: (_) => confirmDeleteAsset(context, ref, a),
    child: row,
  );
}
