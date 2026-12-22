import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/router.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'icon_picker.dart';
import '../coach/coach.dart';
import '../../data/home_currency_providers.dart';

/// Categories taken out of the pickers; listed at the end so they can come
/// back.
final hiddenCategoriesProvider = FutureProvider<List<SpendCategory>>(
  (ref) => ref.watch(repositoryProvider).hiddenCategories(),
);

/// Refreshes every list a category's name or visibility shows in.
void _invalidateCategories(ProviderContainer c) => c
  ..invalidate(categoriesProvider)
  ..invalidate(hiddenCategoriesProvider)
  ..invalidate(transactionsProvider)
  ..invalidate(budgetProvider);

/// Hides [category] from every picker (or brings it back), with Undo.
Future<void> setCategoryHidden(
  BuildContext context,
  SpendCategory category, {
  required bool hidden,
}) => _applyHidden(
  ProviderScope.containerOf(context),
  ScaffoldMessenger.maybeOf(context),
  category,
  hidden: hidden,
);

Future<void> _applyHidden(
  ProviderContainer container,
  ScaffoldMessengerState? messenger,
  SpendCategory category, {
  required bool hidden,
}) async {
  final repo = container.read(repositoryProvider);
  try {
    await repo.setCategoryHidden(category.id, hidden);
  } on ApiException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    return;
  }
  _invalidateCategories(container);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(
          hidden
              ? '${category.label} hidden. Past payments keep it.'
              : '${category.label} is back in the pickers',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            await repo.setCategoryHidden(category.id, !hidden);
            _invalidateCategories(container);
          },
        ),
      ),
    );
}

/// Categories and their monthly budgets. Defaults plus your own.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final cats = ref.watch(categoriesProvider);
    final hidden = ref.watch(hiddenCategoriesProvider).value ?? const [];
    final budget = ref.watch(budgetProvider).value;
    final planned = {
      for (final l in budget?.lines ?? const <BudgetLine>[])
        if (l.planned > 0) l.category: l.planned,
    };
    return CoachHost(
      screen: CoachScreen.categories,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Categories'),
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => context.popOrHome(),
          ),
          actions: [
            CoachTarget(
              id: 'new',
              child: IconButton(
                tooltip: 'New category',
                icon: const Icon(Icons.add_rounded),
                onPressed: () => showPulseSheet<void>(
                  context,
                  builder: (_) => const NewCategorySheet(),
                ),
              ),
            ),
          ],
        ),
        body: AsyncView<List<SpendCategory>>(
          value: cats,
          onRetry: () => ref.invalidate(categoriesProvider),
          builder: (list) {
            final total = planned.values.fold(0.0, (a, b) => a + b);
            Widget row(SpendCategory x, {bool budgetable = true}) => ListRow(
              leading: CategoryIcon.well(x),
              title: x.label,
              subtitle: [
                if (x.custom) 'Custom',
                if (budgetable)
                  planned[x] == null
                      ? 'No budget'
                      : '${Money.fmt(planned[x]!, ccy, decimals: false)} a month',
              ].join(' · '),
              chevron: true,
              onTap: () => showPulseSheet<void>(
                context,
                builder: (_) => BudgetSheet(
                  category: x,
                  current: planned[x],
                  budgetable: budgetable,
                ),
              ),
            );
            return ListView(
              padding: const EdgeInsets.only(bottom: Space.xxxl),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.sm,
                    Space.gutter,
                    0,
                  ),
                  child: Text(
                    'Monthly budgets total ${Money.fmt(total, ccy, decimals: false)}. '
                    'Tap a category to change its budget.',
                    style: context.tt.bodyMedium,
                  ),
                ),
                const SectionHeader('Spending'),
                CoachTarget(
                  id: 'list',
                  child: RowGroup(
                    indent: ListRow.leadingInset,
                    children: [
                      for (final x in list)
                        if (x.kind == CategoryKind.expense) row(x),
                      ListRow(
                        key: const Key('category_new_row'),
                        leading: const IconWell(Icons.add_rounded),
                        title: 'New category',
                        subtitle: 'Your own name, icon and monthly budget',
                        onTap: () => showPulseSheet<void>(
                          context,
                          builder: (_) => const NewCategorySheet(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SectionHeader('Income and transfers'),
                RowGroup(
                  indent: ListRow.leadingInset,
                  children: [
                    for (final x in list)
                      if (x.kind != CategoryKind.expense)
                        row(x, budgetable: false),
                  ],
                ),
                if (hidden.isNotEmpty) ...[
                  const SectionHeader('Hidden'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.gutter,
                      0,
                      Space.gutter,
                      Space.sm,
                    ),
                    child: Text(
                      'Not offered when you pick a category. Payments already '
                      'in them keep them.',
                      style: context.tt.bodySmall,
                    ),
                  ),
                  RowGroup(
                    key: const Key('hidden_categories'),
                    indent: ListRow.leadingInset,
                    children: [
                      for (final x in hidden)
                        ListRow(
                          leading: CategoryIcon.well(x),
                          title: x.label,
                          trailing: TextButton(
                            key: Key('category_show_${x.id}'),
                            onPressed: () =>
                                setCategoryHidden(context, x, hidden: false),
                            child: const Text('Show'),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

double? _parseAed(String s) => Money.parseTyped(s, allowZero: true);

/// Set or clear the monthly budget of one category. Your own categories are
/// renamed and get a new icon here too, and any category but Other can be
/// hidden from the pickers. [budgetable] false (income, transfers) has no
/// budget field.
class BudgetSheet extends ConsumerStatefulWidget {
  const BudgetSheet({
    super.key,
    required this.category,
    this.current,
    this.budgetable = true,
  });
  final SpendCategory category;
  final double? current;
  final bool budgetable;
  @override
  ConsumerState<BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends ConsumerState<BudgetSheet> {
  late final _amount = TextEditingController(
    text: widget.current == null ? '' : Money.number(widget.current!),
  );
  late final _name = TextEditingController(text: widget.category.label);
  bool _busy = false;
  late String? _iconKey = widget.category.iconKey;

  bool get _canHide => widget.category.id != SpendCategory.other.id;

  /// Saves a new name for a custom category; false when it did not save.
  Future<bool> _rename() async {
    final name = _name.text.trim();
    if (!widget.category.custom || name == widget.category.label) return true;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Give the category a name.')),
      );
      return false;
    }
    final container = ProviderScope.containerOf(context);
    await ref.read(repositoryProvider).renameCategory(widget.category, name);
    _invalidateCategories(container);
    return true;
  }

  Future<void> _hide() async {
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    await _applyHidden(container, messenger, widget.category, hidden: true);
  }

  Future<void> _pickIcon(String key) async {
    setState(() => _iconKey = key);
    await ref.read(repositoryProvider).setCategoryIcon(widget.category, key);
    ref.invalidate(categoriesProvider);
  }

  @override
  void dispose() {
    _amount.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(double? value) async {
    setState(() => _busy = true);
    try {
      if (!await _rename()) return;
      if (value == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      await ref.read(repositoryProvider).setBudget(widget.category, value);
      ref.read(analyticsProvider).track(AnalyticsEvent.budgetCreated);
      ref.read(analyticsProvider).track(AnalyticsEvent.firstBudgetSet);
      ref.invalidate(budgetProvider);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: widget.category.label,
    subtitle: widget.budgetable
        ? 'Monthly budget, from this month on.'
        : (widget.category.custom
              ? 'Your category: rename it, change its icon or hide it.'
              : 'Hide it if you never use it. Past payments keep it.'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.category.custom) ...[
          TextField(
            key: const Key('category_name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: Space.md),
        ],
        if (widget.budgetable)
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: '0',
              prefixIcon: CurrencyPrefix(
                ref.watch(homeCurrencyProvider).symbol,
              ),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
          ),
        if (widget.category.custom) ...[
          const SizedBox(height: Space.lg),
          Text('Icon', style: context.tt.labelMedium),
          const SizedBox(height: Space.sm),
          CategoryIconPicker(selected: _iconKey, onChanged: _pickIcon),
        ],
        if (widget.budgetable || widget.category.custom) ...[
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('category_save'),
            label: 'Save',
            loading: _busy,
            onPressed: () {
              final v = widget.budgetable ? _parseAed(_amount.text) : null;
              if (v != null && v >= 0) {
                _save(v);
              } else if (widget.category.custom &&
                  _amount.text.trim().isEmpty) {
                // A rename on its own: the budget stays as it is.
                _save(null);
              }
            },
          ),
        ],
        if (widget.current != null) ...[
          const SizedBox(height: Space.sm),
          PrimaryButton(
            label: 'Remove budget',
            secondary: true,
            destructive: true,
            onPressed: () => _save(0),
          ),
        ],
        if (_canHide) ...[
          SizedBox(height: widget.budgetable ? Space.sm : Space.xl),
          TextButton(
            key: const Key('category_hide'),
            onPressed: _busy ? null : _hide,
            child: const Text('Hide from pickers'),
          ),
        ],
      ],
    ),
  );
}

/// Create a custom category, optionally with a budget.
class NewCategorySheet extends ConsumerStatefulWidget {
  const NewCategorySheet({super.key});
  @override
  ConsumerState<NewCategorySheet> createState() => _NewCategorySheetState();
}

class _NewCategorySheetState extends ConsumerState<NewCategorySheet> {
  final _name = TextEditingController();
  final _budget = TextEditingController();
  CategoryKind _kind = CategoryKind.expense;
  String? _iconKey;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _busy = true);
    final repo = ref.read(repositoryProvider);
    try {
      final cat = await repo.createCategory(
        name: name,
        kind: _kind,
        iconKey: _iconKey,
      );
      final b = _parseAed(_budget.text);
      if (_kind == CategoryKind.expense && b != null && b > 0) {
        await repo.setBudget(cat, b);
      }
      ref.invalidate(categoriesProvider);
      ref.invalidate(budgetProvider);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'New category',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<CategoryKind>(
          segments: const {
            CategoryKind.expense: 'Spending',
            CategoryKind.income: 'Income',
          },
          value: _kind,
          onChanged: (k) => setState(() => _kind = k),
        ),
        const SizedBox(height: Space.lg),
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Name'),
        ),
        AnimatedSize(
          duration: Motion.base,
          curve: Motion.curve,
          child: _kind == CategoryKind.expense
              ? Padding(
                  padding: const EdgeInsets.only(top: Space.md),
                  child: TextField(
                    controller: _budget,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Monthly budget (optional)',
                      prefixIcon: CurrencyPrefix(
                        ref.watch(homeCurrencyProvider).symbol,
                      ),
                      prefixIconConstraints: kCurrencyPrefixConstraints,
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: Space.lg),
        Text('Icon', style: context.tt.labelMedium),
        const SizedBox(height: Space.sm),
        CategoryIconPicker(
          selected: _iconKey,
          onChanged: (k) => setState(() => _iconKey = k),
        ),
        const SizedBox(height: Space.xl),
        PrimaryButton(label: 'Create', loading: _busy, onPressed: _save),
      ],
    ),
  );
}
