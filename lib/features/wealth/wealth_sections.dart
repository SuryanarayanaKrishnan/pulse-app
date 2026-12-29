import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/prices.dart';
import '../../core/engine/valuation.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import '../../data/wealth_service.dart';
import '../net_worth/wealth_screen.dart' show ago;
import '../../core/engine/live_quote.dart';
import '../../data/local/live_prices.dart';
import '../../data/insurance_service.dart' show PolicyUpcomingKind;
import '../insurance/claim_sheet.dart' show openClaimSheet;
import '../insurance/insurance_providers.dart';
import '../insurance/insurance_screen.dart' show addPolicy;
import '../insurance/policy_detail_screen.dart' show openPolicy;
import 'bond_providers.dart';
import 'bond_screens.dart';
import 'deposit_providers.dart';
import 'deposit_screens.dart';
import 'document_screens.dart';
import 'gratuity_providers.dart';
import 'gratuity_screens.dart';
import 'retirement_screens.dart';
import 'vehicle_screens.dart';
import 'live_widgets.dart';
import 'mail_wealth.dart';
import 'fund_screens.dart';
import 'investing_screens.dart';
import 'jewellery_screens.dart';
import 'wealth_icons.dart';
import 'wealth_widgets.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;
import '../../core/utils/app_clock.dart';

/// What can be added from Wealth.
Future<void> showWealthAddMenu(
  BuildContext context, {
  required Widget Function(BuildContext) assetSheet,
}) async {
  if (demoTakesOver(context, DemoAction.wealth)) return;
  return _showWealthAddMenu(context, assetSheet: assetSheet);
}

Future<void> _showWealthAddMenu(
  BuildContext context, {
  required Widget Function(BuildContext) assetSheet,
}) => showPulseSheet<void>(
  context,
  builder: (sheet) {
    final c = context.pc;
    void open(Widget Function(BuildContext) b, {bool full = true}) {
      Navigator.of(sheet).pop();
      showPulseSheet<void>(context, builder: b, full: full);
    }

    /// Closes this menu, then runs a flow that opens its own sheet.
    void then(Future<void> Function() flow) {
      Navigator.of(sheet).pop();
      flow();
    }

    Widget row(
      String key,
      Widget leading,
      String title,
      String subtitle,
      VoidCallback onTap,
    ) => ListRow(
      key: Key('wealth-add-$key'),
      leading: leading,
      title: title,
      subtitle: subtitle,
      chevron: true,
      onTap: onTap,
    );

    Widget group(String label, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AddGroupLabel(label),
        RowGroup(padding: EdgeInsets.zero, children: rows),
      ],
    );

    return SheetScaffold(
      title: 'Add to Wealth',
      subtitle: 'Saved on this phone only.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              row(
                'scan',
                IconWell(Icons.document_scanner_outlined, color: c.calm),
                'Scan a bill or portfolio',
                'Gold bill, stock or fund screenshot. Or just describe it',
                () => then(() async => openScan(context)),
              ),
            ],
          ),
          group('Cash and deposits', [
            row(
              'deposit',
              const WealthIcon(WealthKind.deposit, size: 32),
              'Fixed deposit',
              'Amount, rate and term. Reminds you before it matures',
              () => open((_) => const AddDepositSheet()),
            ),
          ]),
          group('Investments', [
            row(
              'stock',
              const WealthIcon(WealthKind.stock, size: 32),
              'Stock or ETF',
              'Live price and profit, in AED',
              () => open((_) => const AddHoldingSheet()),
            ),
            row(
              'fund',
              const WealthIcon(WealthKind.fund, size: 32),
              'Mutual fund',
              'Search by name or enter by hand',
              () => open((_) => const AddFundSheet()),
            ),
            row(
              'bond',
              const WealthIcon(WealthKind.bond, size: 32),
              'Bond or sukuk',
              'Corporate, government, gold bonds. Coupons and maturity',
              () => open((_) => const AddBondSheet()),
            ),
            row(
              'gold',
              const WealthIcon(WealthKind.gold, size: 32),
              'Gold or jewellery',
              'Photo, weight and karat. Valued from the gold price',
              () => open((_) => const AddJewellerySheet()),
            ),
            row(
              'rule',
              const WealthIcon(WealthKind.investingRule, size: 32),
              'Investing rule',
              'Like "buy \$200 of VOO monthly"',
              () => open((_) => const AddRuleSheet()),
            ),
          ]),
          group('Property and vehicles', [
            row(
              'vehicle',
              const WealthIcon(WealthKind.vehicle, size: 32),
              'Car or vehicle',
              'What you paid and when. Its value drops as it ages',
              () => then(() => openAddVehicle(context)),
            ),
            row(
              'other',
              const WealthIcon(WealthKind.property, size: 32),
              'Other asset or loan',
              'Property, bank balance, cash, debts',
              () => open(assetSheet, full: false),
            ),
          ]),
          group('Retirement', [
            row(
              'retirement',
              const WealthIcon(WealthKind.retirement, size: 32),
              'Retirement account',
              'PPF, EPF, NPS or Sukanya Samriddhi',
              () => then(() => openAddRetirement(context)),
            ),
            row(
              'gratuity',
              IconWell(Icons.work_outline_rounded, color: c.calm),
              'End of service gratuity',
              'An estimate from your basic pay and years at work',
              () => then(() async {
                final existing = await ProviderScope.containerOf(
                  context,
                  listen: false,
                ).read(gratuityHoldingProvider.future).catchError((_) => null);
                if (!context.mounted) return;
                await showGratuitySheet(context, existing: existing);
              }),
            ),
          ]),
          group('Insurance', [
            row(
              'policy',
              const WealthIcon(WealthKind.insurance, size: 32),
              'Insurance policy',
              'Health, life, car or home, with renewal reminders',
              () => then(() => addPolicy(context)),
            ),
            row(
              'document',
              IconWell(Icons.description_outlined, color: c.calm),
              'Document',
              'Title deed, FD certificate, policy, passport',
              () => open((_) => const AddDocumentSheet()),
            ),
          ]),
        ],
      ),
    );
  },
);

/// A small group label inside the Add to Wealth sheet.
class _AddGroupLabel extends StatelessWidget {
  const _AddGroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.lg, bottom: Space.xs),
    child: Semantics(
      header: true,
      child: Text(
        text.toUpperCase(),
        style: context.tt.labelSmall!.copyWith(
          color: context.pc.textTertiary,
          letterSpacing: 0.8,
        ),
      ),
    ),
  );
}

/// "Live · updated 3 min ago" / "Saved prices · updated 2 days ago" /
/// "Demo prices" plus a refresh button when a price service is configured.
class PriceStatusLine extends ConsumerStatefulWidget {
  const PriceStatusLine({super.key});
  @override
  ConsumerState<PriceStatusLine> createState() => _PriceStatusLineState();
}

class _PriceStatusLineState extends ConsumerState<PriceStatusLine> {
  bool _busy = false;

  Future<void> _refresh() async {
    setState(() => _busy = true);
    final svc = ref.read(wealthServiceProvider);
    await svc.prices.refresh(force: true);
    await svc.refreshNavs();
    final live = await ref.read(livePriceServiceProvider).refresh(force: true);
    await svc.recordValuations();
    if (mounted) invalidateWealth(ref);
    if (mounted) {
      setState(() => _busy = false);
      if (svc.prices.lastError != null || live.errors.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Offline. Showing the last saved prices.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final book = ref.watch(priceBookProvider).value;
    if (book == null) return const SizedBox.shrink();
    final at = book.fetchedAt;
    // Funds and stocks refresh from public sources on the phone, so there is
    // always something to refresh.
    const canFetch = true;
    // The app's clock, so a test's fixed time (and a device's) agree (#583).
    final now = AppClock.now();
    final fresh = at != null && now.difference(at) < const Duration(hours: 1);
    final (label, color) = book.origin == PriceOrigin.bundled
        ? (
            'Gold price is an estimate for now · funds and stocks update from public sources',
            c.warning,
          )
        : fresh
        ? ('Live · updated ${ago(at, now: now)}', c.positive)
        : ('Saved prices · updated ${ago(at!, now: now)}', c.warning);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xs, Space.sm, 0),
      child: Row(
        children: [
          Dot(color, size: 6),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              key: const Key('price-status'),
              style: context.tt.bodySmall,
            ),
          ),
          if (canFetch)
            IconButton(
              tooltip: 'Refresh prices',
              visualDensity: VisualDensity.compact,
              onPressed: _busy ? null : _refresh,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.refresh_rounded,
                      size: 20,
                      color: c.textSecondary,
                    ),
            ),
        ],
      ),
    );
  }
}

/// Everything coming up on Wealth, soonest first: document dates, fund SIPs
/// and planned buys, FD maturities, bond coupons and maturities, and policy
/// renewals and premiums (#549). One source failing never hides the rest.
final wealthUpcomingProvider = FutureProvider<List<UpcomingItem>>((ref) async {
  Future<List<T>> safe<T>(Future<List<T>> f) =>
      f.then((v) => v, onError: (Object _) => <T>[]);
  final base = safe(ref.watch(upcomingProvider.future));
  final fds = safe(ref.watch(depositUpcomingProvider.future));
  final bonds = safe(ref.watch(bondUpcomingProvider.future));
  final policies = safe(ref.watch(policyUpcomingProvider.future));
  final out = <UpcomingItem>[
    ...await base,
    for (final d in await fds)
      UpcomingItem(
        kind: UpcomingKind.deposit,
        refId: d.holdingId,
        title: d.title,
        detail: d.detail,
        date: d.date,
        status: d.status,
      ),
    for (final b in await bonds)
      UpcomingItem(
        kind: UpcomingKind.bond,
        refId: b.refId,
        title: b.title,
        detail: b.detail,
        date: b.date,
        status: b.status,
      ),
    for (final p in await policies)
      UpcomingItem(
        kind: UpcomingKind.policy,
        // A claim line opens its claim, so it carries the claim's id too.
        refId: p.kind == PolicyUpcomingKind.claim && p.claimId != null
            ? claimUpcomingRef(p.policyId, p.claimId!)
            : p.policyId,
        title: p.title,
        detail: p.detail,
        date: p.date,
        status: p.status,
      ),
  ];
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
});

const _claimRefSep = '#claim#';

/// The Upcoming ref of an open claim on [policyId].
String claimUpcomingRef(String policyId, String claimId) =>
    '$policyId$_claimRefSep$claimId';

/// Opens the claim behind a claim line, or the policy when the claim is
/// gone.
Future<void> _openClaim(BuildContext context, String ref) async {
  final i = ref.indexOf(_claimRefSep);
  final policyId = ref.substring(0, i);
  final claimId = ref.substring(i + _claimRefSep.length);
  final svc = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(insuranceServiceProvider);
  final policy = await svc.policy(policyId);
  final claim = (await svc.claims(policyId: policyId))
      .where((c) => c.id == claimId)
      .firstOrNull;
  if (!context.mounted || policy == null) return;
  if (claim == null) return openPolicy(context, policyId);
  await openClaimSheet(context, policy, claim: claim);
}

IconData _upcomingIcon(UpcomingKind k) => switch (k) {
  UpcomingKind.document => Icons.event_available_outlined,
  UpcomingKind.sip || UpcomingKind.buy => Icons.autorenew_rounded,
  UpcomingKind.deposit => Icons.savings_outlined,
  UpcomingKind.bond => Icons.receipt_long_outlined,
  UpcomingKind.policy => Icons.shield_outlined,
};

/// Opens the page behind an Upcoming line; null when there is none.
VoidCallback? _upcomingTap(BuildContext context, UpcomingItem u) =>
    switch (u.kind) {
      UpcomingKind.buy => null,
      UpcomingKind.sip => () => context.push('${Routes.fund}/${u.refId}'),
      UpcomingKind.document => () => context.push(
        '${Routes.document}/${u.refId}',
      ),
      UpcomingKind.deposit => () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DepositDetailScreen(depositId: u.refId),
        ),
      ),
      UpcomingKind.bond => () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BondDetailScreen(holdingId: u.refId),
        ),
      ),
      UpcomingKind.policy =>
        u.refId.contains(_claimRefSep)
            ? () => _openClaim(context, u.refId)
            : () => openPolicy(context, u.refId),
    };

/// How many Upcoming lines the Wealth tab shows before "See all".
const upcomingShown = 6;

/// How many mail suggestions show at the top of Upcoming before "See all".
const mailSuggestionsShown = 3;

Widget _upcomingRow(BuildContext context, UpcomingItem u, Key key) {
  final c = context.pc;
  return ListRow(
    key: key,
    dense: true,
    leading: IconWell(
      _upcomingIcon(u.kind),
      color: statusColor(context, u.status),
    ),
    title: u.title,
    subtitle: u.detail,
    subtitleColor: u.status == DueStatus.upcoming
        ? null
        : statusColor(context, u.status),
    subtitleMaxLines: 2,
    stackTrailingOnLargeText: true,
    trailing: Text(
      formatDate(u.date),
      style: PulseTheme.amount(c.textSecondary, size: 13),
    ),
    chevron: u.kind != UpcomingKind.buy,
    onTap: _upcomingTap(context, u),
  );
}

/// What is coming up, soonest first (see [wealthUpcomingProvider]). The tab
/// shows the soonest [upcomingShown] lines and [mailSuggestionsShown] mail
/// suggestions; "See all" opens [UpcomingAllScreen] with the rest (#619).
class UpcomingSection extends ConsumerWidget {
  const UpcomingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(wealthUpcomingProvider).value ?? const [];
    final fromMail = ref.watch(mailSuggestionsProvider).value ?? const [];
    if (items.isEmpty && fromMail.isEmpty) return const SizedBox.shrink();
    final more =
        items.length > upcomingShown || fromMail.length > mailSuggestionsShown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Upcoming',
          action: more ? 'See all' : null,
          onAction: more
              ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const UpcomingAllScreen(),
                  ),
                )
              : null,
        ),
        // Policies and deposits read from mail (#554, #555), Plus only.
        if (fromMail.isNotEmpty) ...[
          const MailSuggestionRows(limit: mailSuggestionsShown),
          if (items.isNotEmpty) const SizedBox(height: Space.sm),
        ],
        if (items.isNotEmpty)
          RowGroup(
            children: [
              for (final (i, u) in items.take(upcomingShown).indexed)
                _upcomingRow(
                  context,
                  u,
                  Key('upcoming-${u.kind.name}-${u.refId}-$i'),
                ),
            ],
          ),
      ],
    );
  }
}

/// Everything in Upcoming: every mail suggestion, then every coming date,
/// soonest first. Opened from "See all" on the Wealth tab.
class UpcomingAllScreen extends ConsumerWidget {
  const UpcomingAllScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(wealthUpcomingProvider).value ?? const [];
    final fromMail = ref.watch(mailSuggestionsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Upcoming'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: items.isEmpty && fromMail.isEmpty
          ? const EmptyState(
              icon: Icons.event_available_outlined,
              title: 'Nothing coming up',
              message: 'Renewals, coupons and maturities show here.',
            )
          : ListView(
              key: const Key('upcoming-all-list'),
              padding: const EdgeInsets.only(bottom: 60),
              children: [
                if (fromMail.isNotEmpty) ...[
                  const SectionHeader('From your mail', top: Space.md),
                  const MailSuggestionRows(),
                ],
                if (items.isNotEmpty) ...[
                  SectionHeader(
                    '${items.length} coming up',
                    top: fromMail.isEmpty ? Space.md : Space.section,
                  ),
                  RowGroup(
                    children: [
                      for (final (i, u) in items.indexed)
                        _upcomingRow(
                          context,
                          u,
                          Key('upcoming_all-${u.kind.name}-${u.refId}-$i'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

class JewellerySection extends ConsumerWidget {
  const JewellerySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final list = ref.watch(jewelleryProvider).value ?? const [];
    if (list.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Gold and jewellery',
            action: 'Add',
            onAction: () => showPulseSheet<void>(
              context,
              full: true,
              builder: (_) => const AddJewellerySheet(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Add a piece with a photo, its weight and karat. Pulse values it from the gold price, on this phone.',
              style: context.tt.bodySmall,
            ),
          ),
        ],
      );
    }
    // Valued and paid both in the home currency (#582).
    final home = ref.watch(homeMoneyProvider);
    final total = list.fold<int>(0, (a, v) => a + v.value.valueMinor);
    final paid = list.every((v) => v.value.purchasePriceMinor != null)
        ? list.fold<int>(0, (a, v) => a + v.value.purchasePriceMinor!)
        : null;
    final grams = list.fold<double>(0, (a, v) => a + v.item.weightGrams);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Gold and jewellery',
          action: 'Add',
          onAction: () => showPulseSheet<void>(
            context,
            full: true,
            builder: (_) => const AddJewellerySheet(),
          ),
        ),
        RowGroup(
          children: [
            for (final v in list)
              ListRow(
                leading: _Thumb(
                  v.item.photoPaths.firstOrNull,
                  const WealthIcon(WealthKind.jewellery),
                ),
                title: v.item.name,
                subtitle:
                    '${v.item.approximate ? '~' : ''}${v.item.weightGrams.toStringAsFixed(v.item.weightGrams == v.item.weightGrams.roundToDouble() ? 0 : 1)} g · ${v.item.purityLabel}${v.item.approximate ? ' · approximate' : ''}',
                chevron: true,
                onTap: () => context.push('${Routes.jewellery}/${v.item.id}'),
                trailing: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${v.item.approximate ? '~' : ''}${home.fmtMinor(v.value.valueMinor, decimals: false)}',
                      style: PulseTheme.amount(c.textPrimary, size: 15),
                    ),
                    if (v.value.gainPct != null)
                      Text(
                        pctText(v.value.gainPct!),
                        style: context.tt.bodySmall!.copyWith(
                          color: v.value.gainPct! >= 0
                              ? c.positive
                              : c.negative,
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
            '${list.length} ${list.length == 1 ? 'piece' : 'pieces'} · ${grams.toStringAsFixed(1)} g · ${home.fmtMinor(total, decimals: false)}'
            '${paid == null || paid <= 0 ? '' : ' · ${pctText((total - paid) / paid * 100)} vs paid'}',
            style: context.tt.bodySmall,
          ),
        ),
      ],
    );
  }
}

class FundsSection extends ConsumerWidget {
  const FundsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final home = ref.watch(homeMoneyProvider);
    final list = ref.watch(fundsProvider).value ?? const [];
    final quotes = ref.watch(liveQuotesProvider).value ?? const {};
    final today = DateTime.now();
    void add() => showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => const AddFundSheet(),
    );
    if (list.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader('Mutual funds', action: 'Add', onAction: add),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Search an Indian fund by name or enter any fund by hand. Units and cost stay on this phone.',
              style: context.tt.bodySmall,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Mutual funds', action: 'Add', onAction: add),
        RowGroup(
          children: [
            for (final v in list)
              ListRow(
                leading: const WealthIcon(WealthKind.fund),
                title: v.holding.name,
                subtitle:
                    '${_units(v.holding.units)} units · NAV ${v.holding.currency} ${v.holding.nav.toStringAsFixed(2)}'
                    '${v.holding.hasSip ? ' · SIP' : ''}'
                    '${v.holding.isIndian ? '\n${asOfLabel(v.holding.navDate, today, fund: true)}' : ''}',
                chevron: true,
                onTap: () => context.push('${Routes.fund}/${v.holding.id}'),
                trailing: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      v.value.valueAedMinor == null
                          ? '–'
                          : home.fmtMinor(
                              v.value.valueAedMinor!,
                              decimals: false,
                            ),
                      style: PulseTheme.amount(c.textPrimary, size: 15),
                    ),
                    if (v.value.gainPct != null)
                      Text(
                        pctText(v.value.gainPct!),
                        style: context.tt.bodySmall!.copyWith(
                          color: v.value.gainPct! >= 0
                              ? c.positive
                              : c.negative,
                        ),
                      ),
                    if (v.holding.schemeCode != null)
                      DayChangeText(
                        quote:
                            quotes[LivePriceService.fundKey(
                              v.holding.schemeCode!,
                            )],
                        quantity: v.holding.units,
                        currency: v.holding.currency,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  static String _units(double u) => fmtNum(u, maxDecimals: 2);
}

class DocumentsSection extends ConsumerWidget {
  const DocumentsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final docs = ref.watch(documentsProvider).value ?? const [];
    void add() => showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => const AddDocumentSheet(),
    );
    final today = ref.watch(wealthServiceProvider).today;
    if (docs.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader('Documents', action: 'Add', onAction: add),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Keep photos of title deeds, certificates and policies on this phone, with reminders before they expire.',
              style: context.tt.bodySmall,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Documents', action: 'Add', onAction: add),
        RowGroup(
          children: [
            for (final d in docs)
              ListRow(
                dense: true,
                leading: _Thumb(
                  d.filePaths.firstOrNull,
                  IconWell(docIcon(d.category), color: c.calm, size: 40),
                  document: true,
                ),
                title: d.title,
                subtitle: d.dueOn == null
                    ? (d.title == d.category.label
                          ? 'Photo on this phone'
                          : d.category.label)
                    : '${d.title == d.category.label ? '' : '${d.category.label} · '}${d.dueLabel} ${dueText(d.dueOn!, today)}',
                subtitleColor: d.dueOn == null
                    ? null
                    : (dueStatus(d.dueOn!, today) == DueStatus.upcoming
                          ? null
                          : statusColor(context, dueStatus(d.dueOn!, today))),
                chevron: true,
                onTap: () => context.push('${Routes.document}/${d.id}'),
              ),
          ],
        ),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.path, this.fallback, {this.document = false});
  final String? path;
  final Widget fallback;
  final bool document;

  @override
  Widget build(BuildContext context) => path == null
      ? fallback
      : ClipRRect(
          borderRadius: BorderRadius.circular(Radii.sm),
          child: SizedBox(
            width: 40,
            height: 40,
            child: AttachmentImage(path!, document: document),
          ),
        );
}
