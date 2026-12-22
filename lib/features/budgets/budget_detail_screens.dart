import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/source/payment_source_provider.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import 'budget_chart_pager.dart';
import 'flex_budget_section.dart';
import 'overrun_section.dart';

/// The pages behind the Budget tab's "More detail" tiles. The tab itself
/// answers "how am I doing"; these are for people who want the workings.
class _DetailPage extends StatelessWidget {
  const _DetailPage({
    required this.title,
    required this.subtitle,
    required this.children,
  });
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        onPressed: () => context.popOrHome(Routes.budget),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        ScreenHeader(title, subtitle: subtitle),
        ...children,
      ],
    ),
  );
}

/// Flex groups (fixed, flexible, non-monthly), rollover, Move money, and
/// where you went over and why.
class BudgetPlanScreen extends StatelessWidget {
  const BudgetPlanScreen({super.key});

  @override
  Widget build(BuildContext context) => const _DetailPage(
    title: 'Plan details',
    subtitle: 'Groups, rollover and moving money',
    children: [
      FlexBudgetSection(),
      SectionHeader('Spent by group'),
      SizedBox(height: Space.md),
      FlexVsFixedChart(),
      OverrunSection(),
    ],
  );
}

enum _By { merchants, cards, accounts }

/// Top merchants, cards and accounts for the month.
class WhereItWent extends ConsumerStatefulWidget {
  const WhereItWent(this.o, {super.key});
  final BudgetOverview o;
  @override
  ConsumerState<WhereItWent> createState() => _WhereItWentState();
}

class _WhereItWentState extends ConsumerState<WhereItWent> {
  _By _by = _By.merchants;

  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    final c = context.pc;
    final rows = switch (_by) {
      _By.merchants => [
        for (final m in o.topMerchants)
          (
            m.merchant,
            '${m.count} ${m.count == 1 ? 'payment' : 'payments'}',
            m.total,
            MerchantMark(merchant: m.merchant, category: m.category),
          ),
      ],
      _By.cards => _entries(
        o.byCard,
        const IconWell(Icons.credit_card_outlined),
      ),
      _By.accounts => _entries(
        o.byAccount,
        const IconWell(Icons.account_balance_outlined),
      ),
    };
    return Column(
      key: const Key('where_it_went'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Where it went'),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.md,
            Space.gutter,
            Space.xs,
          ),
          child: Segmented<_By>(
            segments: const {
              _By.merchants: 'Merchants',
              _By.cards: 'Cards',
              _By.accounts: 'Accounts',
            },
            value: _by,
            onChanged: (v) => setState(() => _by = v),
          ),
        ),
        PulseSwitcher(
          child: RowGroup(
            key: ValueKey(_by),
            indent: ListRow.leadingInset,
            children: [
              for (final r in rows)
                ListRow(
                  leading: r.$4,
                  title: r.$1,
                  subtitle: r.$2,
                  trailing: Text(
                    // In the home currency (#579); exactly Money.aed for AED.
                    Money.fmt(
                      r.$3,
                      ref.watch(homeCurrencyProvider).code,
                      decimals: false,
                    ),
                    style: PulseTheme.amount(c.textPrimary),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<(String, String?, double, Widget)> _entries(
    Map<String, double> m,
    Widget icon,
  ) {
    final total = m.values.fold(0.0, (a, b) => a + b);
    final e = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    // Keys are account ids, named by the one resolver (#512).
    final sources = ref.watch(paymentSourcesProvider);
    return [
      for (final x in e)
        (
          sources
              .account(x.key, captured: widget.o.sourceLabels[x.key] ?? '')
              .label,
          total == 0 ? null : '${(x.value / total * 100).round()}% of spend',
          x.value,
          icon,
        ),
    ];
  }
}
