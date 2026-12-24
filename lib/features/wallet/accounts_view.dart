import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/bank_mark.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/splits_util.dart' show toHomeWith;
import '../../data/why_number.dart' show whyAccountBalance;
import '../why/why_sheet.dart' show showWhyTreeSheet;
import 'add_sheets.dart';
import 'wallet_sections.dart';
import 'wallet_stack.dart';
import '../../data/home_currency_providers.dart';

/// Bank accounts as a wallet: the total, money in and out, then the stack.
///
/// Home is the Cards tab (Wallet pane, under your cards), where you check what
/// you can pay from. [compact] is that version: no hero number or chart, just
/// balance, in and out, and the stack. Wealth's "Bank and cash" tile opens the
/// full version of this same widget, so there is one list, never a copy.
class AccountsView extends ConsumerWidget {
  const AccountsView({super.key, this.compact = false});

  /// The Cards tab version: a section under your cards, not a page of its own.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final accounts = ref.watch(bankAccountsProvider);
    final cf = ref.watch(cashflowProvider).value;
    return AsyncView<List<BankAccount>>(
      value: accounts,
      loading: const SkeletonList(rows: 3, height: 120),
      onRetry: () => ref.invalidate(bankAccountsProvider),
      builder: (list) {
        if (list.isEmpty && compact) {
          return Column(
            key: const Key('cards-accounts'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Your accounts'),
              RowGroup(
                children: [
                  ListRow(
                    key: const Key('cards-add-account'),
                    leading: const Icon(Icons.account_balance_outlined),
                    title: 'Add a bank account',
                    subtitle: 'See balances and money in and out',
                    chevron: true,
                    onTap: () => showPulseSheet<void>(
                      context,
                      builder: (_) => const AddAccountSheet(),
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.account_balance_outlined,
            title: 'No accounts yet',
            message:
                'Add your bank accounts so balances and safe-to-spend are '
                'real. Alerts then keep them current.',
            action: PrimaryButton(
              label: 'Add an account',
              expand: false,
              onPressed: () => showPulseSheet<void>(
                context,
                builder: (_) => const AddAccountSheet(),
              ),
            ),
          );
        }
        // Each account's balance stays in its own currency (AED or INR,
        // #632), as the bank holds it; the totals across accounts read in
        // the home currency (#583), each converted at the cached rate. An
        // account with no rate is left out of the totals, never added as if
        // it were in another currency.
        final hm = ref.watch(homeMoneyProvider);
        final toHome = toHomeWith(hm);
        double sum(double Function(BankAccount) f) =>
            list.fold<double>(0, (a, k) => a + (toHome(f(k), k.currency) ?? 0));
        final total = sum((k) => k.balance);
        final inflow = sum((k) => k.monthIn);
        final outflow = sum((k) => k.monthOut);
        final net = inflow - outflow;
        void why() => showWhyTreeSheet(
          context,
          (ref) => whyAccountBalance(
            ref.watch(bankAccountsProvider).value ?? list,
            toHome: toHome,
            unit: hm.code,
          ),
        );
        final stack = WalletStack(
          count: list.length,
          faceBuilder: (_, i) =>
              AccountCardVisual(account: list[i], elevated: true),
          heroTag: (i) => 'account-${list[i].id}',
          semanticLabel: (i) => list[i].label,
          onTap: (i) => openAccountDetail(context, list, i),
        );
        if (compact) {
          return Column(
            key: const Key('cards-accounts'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Your accounts'),
              SummaryGrid(
                tiles: [
                  SummaryTile(
                    key: const Key('cards-accounts-balance'),
                    icon: Icons.account_balance_outlined,
                    label: 'Balance',
                    value: hm.fmt(total, decimals: false),
                    caption:
                        '${list.length} ${list.length == 1 ? 'account' : 'accounts'}',
                    onTap: why,
                  ),
                  SummaryTile(
                    icon: Icons.south_west_rounded,
                    label: 'In this month',
                    value: hm.fmt(inflow, decimals: false),
                  ),
                  SummaryTile(
                    icon: Icons.north_east_rounded,
                    label: 'Out',
                    value: hm.fmt(outflow, decimals: false),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              stack,
              RowGroup(
                indent: ListRow.leadingInset,
                children: [
                  for (var i = 0; i < list.length; i++)
                    ListRow(
                      key: Key('account-row-${list[i].id}'),
                      leading: BankMark(issuer: list[i].bank),
                      title: list[i].label,
                      subtitle: list[i].last4 == null
                          ? list[i].kind.label
                          : '${list[i].kind.label} · •• ${list[i].last4}',
                      trailing: Text(
                        Money.fmt(
                          list[i].balance,
                          list[i].currency,
                          decimals: false,
                        ),
                        style: context.tt.titleSmall,
                      ),
                      chevron: true,
                      onTap: () => openAccountDetail(context, list, i),
                    ),
                ],
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HeroNumber(
              label: 'Total balance',
              value: total,
              currency: hm.code,
              onTap: why,
              caption:
                  'Across ${list.length} ${list.length == 1 ? 'account' : 'accounts'}',
            ),
            SummaryGrid(
              tiles: [
                SummaryTile(
                  icon: Icons.south_west_rounded,
                  label: 'In this month',
                  value: hm.fmt(inflow, decimals: false),
                ),
                SummaryTile(
                  icon: Icons.north_east_rounded,
                  label: 'Out',
                  value: hm.fmt(outflow, decimals: false),
                ),
                SummaryTile(
                  icon: Icons.swap_vert_rounded,
                  label: 'Net',
                  value:
                      '${net >= 0 ? '+' : '−'}${hm.fmt(net.abs(), decimals: false)}',
                  valueColor: net >= 0 ? c.positive : c.negative,
                ),
              ],
            ),
            const SectionHeader('Your accounts'),
            const SizedBox(height: Space.sm),
            stack,
            RowGroup(
              indent: ListRow.leadingInset,
              children: [
                for (var i = 0; i < list.length; i++)
                  ListRow(
                    key: Key('account-row-${list[i].id}'),
                    leading: BankMark(issuer: list[i].bank),
                    title: list[i].label,
                    subtitle: list[i].last4 == null
                        ? list[i].kind.label
                        : '${list[i].kind.label} · •• ${list[i].last4}',
                    trailing: Text(
                      Money.fmt(
                        list[i].balance,
                        list[i].currency,
                        decimals: false,
                      ),
                      style: context.tt.titleSmall,
                    ),
                    chevron: true,
                    onTap: () => openAccountDetail(context, list, i),
                  ),
              ],
            ),
            if (cf != null && cf.months.isNotEmpty) ...[
              const SectionHeader('Money in and out'),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: GroupedBarChart(
                  height: 120,
                  // Cash flow is in the home currency (#579, #583).
                  format: (v) => hm.fmt(v, decimals: false),
                  labels: [for (final m in cf.months) m.label],
                  title: (i) => i == cf.months.length - 1
                      ? '${cf.months[i].label} so far'
                      : cf.months[i].label,
                  series: [
                    ChartSeries('In', [
                      for (final m in cf.months) m.income,
                    ], c.seriesAt(0)),
                    ChartSeries('Out', [
                      for (final m in cf.months) m.spend,
                    ], c.seriesAt(1)),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
