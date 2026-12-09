import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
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
    children: [FlexBudgetSection(), OverrunSection()],
  );
}

/// Every chart, plus where the money went by merchant, card and account.
class BudgetChartsScreen extends ConsumerWidget {
  const BudgetChartsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(budgetProvider);
    return _DetailPage(
      title: 'Charts',
      subtitle: 'Trend, flow, forecast and pace',
      children: [
        AsyncView<BudgetOverview>(
          value: b,
          onRetry: () => ref.invalidate(budgetProvider),
          loading: const SkeletonList(rows: 3, height: 96),
          builder: (o) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [BudgetChartPager(o), WhereItWent(o)],
          ),
        ),
      ],
    );
  }
}

enum _By { merchants, cards, accounts }

/// Top merchants, cards and accounts for the month.
class WhereItWent extends StatefulWidget {
  const WhereItWent(this.o, {super.key});
  final BudgetOverview o;
  @override
  State<WhereItWent> createState() => _WhereItWentState();
}

class _WhereItWentState extends State<WhereItWent> {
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
            CategoryIcon.well(m.category),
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
                    Money.aed(r.$3, decimals: false),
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
    return [
      for (final x in e)
        (
          x.key,
          total == 0 ? null : '${(x.value / total * 100).round()}% of spend',
          x.value,
          icon,
        ),
    ];
  }
}
