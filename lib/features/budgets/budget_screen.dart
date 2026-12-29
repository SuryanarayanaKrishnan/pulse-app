import '../../core/utils/plural.dart';
import '../../core/utils/app_clock.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/router/router.dart';
import '../../core/router/app_shell.dart' show AppShellItems;
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'export_action.dart';
import '../discover/feature_shortcuts.dart';
import '../household/joint_views.dart';
import '../../core/household/household_engine.dart' show NwScope;
import '../../household/household_providers.dart';
import 'budget_chart_pager.dart';
import 'budget_detail_screens.dart' show WhereItWent;
import 'budget_simple.dart';
import '../tour/tab_tip.dart';
import '../tour/tour_progress.dart';
import '../coach/coach.dart';

/// Budget: spent against plan, by category, and where it went.
class BudgetScreen extends ConsumerWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(budgetProvider);
    final joint = ref.watch(jointDataProvider).value;
    final scope = ref.watch(budgetScopeProvider);
    final showJoint = joint != null && scope == NwScope.joint;
    return CoachHost(
      screen: CoachScreen.budget,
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
                'Budget',
                subtitle: DateFormat('MMMM y').format(AppClock.now()),
              ),
              if (joint != null)
                ScopeToggle(
                  value: scope,
                  onChanged: (v) =>
                      ref.read(budgetScopeProvider.notifier).set(v),
                ),
              if (showJoint)
                JointBudgetView(joint)
              else
                AsyncView<BudgetOverview>(
                  value: b,
                  onRetry: () => ref.invalidate(budgetProvider),
                  loading: const SkeletonList(rows: 4, height: 96),
                  builder: (o) => (o.planned == 0 && o.spent == 0)
                      ? EmptyState(
                          icon: Icons.donut_small_outlined,
                          title: 'No spending or budget yet',
                          message:
                              'Once card alerts arrive, or you add a payment by '
                              'hand, spending shows up here. Set a monthly budget '
                              'to see how much is left.',
                          action: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PrimaryButton(
                                key: const Key('budget_build'),
                                label: 'Build my budget',
                                icon: Icons.auto_awesome_outlined,
                                expand: false,
                                onPressed: () =>
                                    context.push(Routes.budgetSetup),
                              ),
                              const SizedBox(height: Space.sm),
                              PrimaryButton(
                                key: const Key('budget_import'),
                                label: 'Import my sheet',
                                icon: Icons.upload_file_outlined,
                                secondary: true,
                                expand: false,
                                onPressed: () =>
                                    context.push(Routes.budgetImport),
                              ),
                            ],
                          ),
                        )
                      : _Body(o),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.o);
  final BudgetOverview o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final safe = ref.watch(safeToSpendProvider);
    final rules = ref.watch(rulesProvider).value;
    final statements = ref.watch(statementsProvider).value;
    final attention = statements?.where((s) => s.needsAttention).length ?? 0;
    final categories = o.lines.where((l) => l.planned > 0 || l.spent > 0);
    // The tab answers three questions: how much is left, what is on track,
    // what is over. Flex groups, charts and the rest sit one tap away.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TabTip(
          tab: TipTab.budget,
          child: FeatureShortcuts(ids: ['activity', 'recurring', 'reports']),
        ),
        CoachTarget(
          id: 'hero',
          // Home's number is on its way: hold the place rather than show
          // the plan's own figure for a moment.
          child: safe.isLoading && !safe.hasValue
              ? const Padding(
                  padding: screenPad,
                  child: Skeleton(height: 180, radius: Radii.md),
                )
              : BudgetSummaryCard(o, safe: safe.value),
        ),
        BudgetChartPager(o),
        CoachTarget(id: 'categories', child: BudgetCategoryList(o)),
        WhereItWent(o),
        const SectionHeader('More detail'),
        CoachTarget(
          id: 'manage',
          child: _ManageGroup(
            // With no budget yet, building or importing one is the whole point.
            initiallyOpen: o.planned == 0,
            primary: [
              SummaryTile.link(
                key: const Key('budget_more_plan'),
                icon: Icons.tune_rounded,
                label: 'Plan details',
                caption: 'Flex groups, rollover, move money',
                onTap: () => context.push(Routes.budgetPlan),
              ),
              SummaryTile.link(
                key: const Key('manage_recurring'),
                icon: Icons.event_repeat_rounded,
                label: 'Recurring',
                caption: 'Bills and subscriptions',
                onTap: () => context.push(Routes.recurring),
              ),
              SummaryTile.link(
                icon: Icons.fact_check_outlined,
                label: 'Check my statements',
                caption: statements == null
                    ? null
                    : (attention == 0
                          ? 'All statements match'
                          : '$attention need you'),
                captionColor: attention == 0 ? null : c.warning,
                onTap: () => context.push(Routes.statements),
              ),
            ],
            more: [
              SummaryTile.link(
                icon: Icons.category_outlined,
                label: 'Categories & budgets',
                caption: counted(categories.length, 'category', 'categories'),
                onTap: () => context.push(Routes.categories),
              ),
              SummaryTile.link(
                key: const Key('manage_reports'),
                icon: Icons.grid_view_rounded,
                label: 'Reports',
                caption: 'Month by month',
                onTap: () => context.push(Routes.reports),
              ),
              SummaryTile.link(
                key: const Key('manage_build'),
                icon: Icons.auto_awesome_outlined,
                label: 'Build my budget',
                caption: 'From a few answers',
                onTap: () => context.push(Routes.budgetSetup),
              ),
              SummaryTile.link(
                key: const Key('manage_import'),
                icon: Icons.upload_file_outlined,
                label: 'Import my sheet',
                caption: 'Excel, Sheets or CSV',
                onTap: () => context.push(Routes.budgetImport),
              ),
              SummaryTile.link(
                key: const Key('manage_export'),
                icon: Icons.ios_share_rounded,
                label: 'Export to Excel',
                caption: 'Budget and every payment',
                onTap: () => exportSpreadsheet(context, ref, ExportFormat.xlsx),
              ),
              SummaryTile.link(
                key: const Key('manage_export_csv'),
                icon: Icons.table_chart_outlined,
                label: 'Export as CSV',
                caption: 'For Google Sheets',
                onTap: () => exportSpreadsheet(context, ref, ExportFormat.csv),
              ),
              SummaryTile.link(
                icon: Icons.auto_mode_rounded,
                label: 'Auto-sort',
                caption: rules == null
                    ? null
                    : '${rules.length} ${rules.length == 1 ? 'rule' : 'rules'}',
                onTap: () => context.push(Routes.automations),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The tools under Budget, as tiles. The few used most are always there; the
/// rest sit behind "More tools" so the tab is not a long menu.
class _ManageGroup extends StatefulWidget {
  const _ManageGroup({
    required this.primary,
    required this.more,
    this.initiallyOpen = false,
  });
  final bool initiallyOpen;
  final List<Widget> primary;
  final List<Widget> more;
  @override
  State<_ManageGroup> createState() => _ManageGroupState();
}

class _ManageGroupState extends State<_ManageGroup> {
  late var _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) => SummaryGrid(
    tiles: [
      ...widget.primary,
      if (_open) ...widget.more,
      SummaryTile.link(
        key: const Key('manage_more'),
        icon: _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
        label: _open ? 'Fewer tools' : 'More tools',
        caption: _open ? null : 'Build, import, export, rules',
        onTap: () => setState(() => _open = !_open),
      ),
    ],
  );
}
