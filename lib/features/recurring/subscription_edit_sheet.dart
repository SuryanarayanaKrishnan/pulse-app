import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/recurring.dart';
import '../../core/engine/recurring_overrides.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../../data/repository.dart' show cashAccountKey;
import '../categories/category_picker.dart';
import '../transactions/paid_with.dart';
import 'recurring_screen.dart' show cadenceLabel;
import '../../data/home_currency_providers.dart';

/// The cadences a subscription can be set to by hand, in the order shown.
const editableCadences = [
  'weekly',
  'fortnightly',
  'monthly',
  'quarterly',
  'half_yearly',
  'yearly',
  'custom',
];

/// Add a subscription by hand ([series] null), or fix one: its name, price,
/// how often it bills, the next date, the card it is billed to and its
/// category. What Pulse found is a draft; what is saved here wins everywhere.
Future<bool?> showSubscriptionEditor(BuildContext context, {Series? series}) =>
    showPulseSheet<bool>(
      context,
      builder: (_) => SubscriptionEditSheet(series: series),
    );

class SubscriptionEditSheet extends ConsumerStatefulWidget {
  const SubscriptionEditSheet({super.key, this.series});
  final Series? series;

  @override
  ConsumerState<SubscriptionEditSheet> createState() =>
      _SubscriptionEditSheetState();
}

class _SubscriptionEditSheetState extends ConsumerState<SubscriptionEditSheet> {
  late final Series? _s = widget.series;
  late final _name = TextEditingController(text: _s?.merchant ?? '');
  late final _price = TextEditingController(
    text: _s == null ? '' : _typed(_s.typicalAmountMinor),
  );
  late String _cadence = _s == null
      ? 'monthly'
      : (customEveryDays(_s.cadence) != null ? 'custom' : _s.cadence);
  late final _every = TextEditingController(
    text: '${_s == null ? 30 : customEveryDays(_s.cadence) ?? 30}',
  );

  /// A new one starts today until another date is picked.
  late CalDate? _next = _s?.nextExpectedOn ?? ref.read(recurringTodayProvider);
  late String? _accountId = _s?.accountId;
  late String? _categoryId = _s?.categorySlug;
  bool _busy = false;

  static String _typed(int minor) =>
      minor % 100 == 0 ? '${minor ~/ 100}' : (minor / 100).toStringAsFixed(2);

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _every.dispose();
    super.dispose();
  }

  int? get _priceMinor {
    final p = Money.parseTyped(_price.text);
    return p == null ? null : (p * 100).round();
  }

  int? get _everyDays {
    final n = int.tryParse(_every.text.trim());
    return n == null || n < 1 || n > 3660 ? null : n;
  }

  /// The cadence as stored: a [detect] name or `custom:<days>`.
  String? get _cadenceValue => _cadence == 'custom'
      ? (_everyDays == null ? null : customCadence(_everyDays!))
      : _cadence;

  bool get _ok =>
      _name.text.trim().isNotEmpty &&
      (_priceMinor ?? 0) > 0 &&
      _cadenceValue != null &&
      _next != null;

  Future<void> _pickNext() async {
    final today = ref.read(recurringTodayProvider);
    final now = DateTime(today.year, today.month, today.day);
    final cur = _next;
    final initial = cur == null ? now : DateTime(cur.year, cur.month, cur.day);
    final first = DateTime(now.year - 1, now.month, now.day);
    final last = DateTime(now.year + 3, now.month, now.day);
    final d = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first)
          ? first
          : (initial.isAfter(last) ? last : initial),
      firstDate: first,
      lastDate: last,
    );
    if (d != null && mounted) {
      // A day the person picked is already a calendar day.
      setState(() => _next = CalDate(d.year, d.month, d.day)); // local
    }
  }

  Future<void> _pickCard() async {
    final id = await pickPaidWith(
      context,
      current: _accountId ?? cashAccountKey,
      amount: _priceMinor == null ? null : _priceMinor! / 100,
    );
    if (id != null && mounted) setState(() => _accountId = id);
  }

  Future<void> _pickCategory() async {
    final cats = ref.read(categoriesProvider).value ?? SpendCategory.defaults;
    final c = await pickCategory(
      context,
      selected: _category(cats),
      includeIncome: false,
    );
    if (c != null && mounted) setState(() => _categoryId = c.id);
  }

  SpendCategory? _category(List<SpendCategory> cats) =>
      cats.where((c) => c.id == _categoryId).firstOrNull ??
      SpendCategory.byId(_categoryId);

  Future<void> _save() async {
    if (!_ok || _busy) return;
    setState(() => _busy = true);
    final notifier = ref.read(recurringOverridesProvider.notifier);
    final name = _name.text.trim();
    final price = _priceMinor!;
    final cadence = _cadenceValue!;
    final next = _next!;
    try {
      final s = _s;
      final RecOverride o;
      if (s == null) {
        o = RecOverride(
          key: await notifier.keyFor(name),
          manual: true,
          name: name,
          amountMinor: price,
          cadence: cadence,
          nextOn: next,
          accountId: _accountId,
          categoryId: _categoryId,
        );
      } else {
        final saved = (await ref.read(recurringOverridesProvider.future))
            .where((x) => x.key == s.key)
            .firstOrNull;
        final base = saved ?? RecOverride(key: s.key, manual: s.manual);
        // Only what was changed here is the user's: the rest keeps following
        // what Pulse finds. A hand-added one keeps everything.
        bool changed<T>(T now, T was) => s.manual || now != was;
        o = base.copyWith(
          name: changed(name, s.merchant) ? name : null,
          amountMinor: changed(price, s.typicalAmountMinor) ? price : null,
          cadence: changed(cadence, s.cadence) ? cadence : null,
          nextOn: changed(next, s.nextExpectedOn) ? next : null,
          accountId: changed(_accountId, s.accountId) ? _accountId : null,
          categoryId: changed(_categoryId, s.categorySlug) ? _categoryId : null,
        );
      }
      await notifier.save(o);
      await ref.read(rescheduleSubscriptionRemindersProvider)();
      Haptics.success();
      if (mounted) Navigator.of(context).pop(true);
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not save it. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final cats = ref.watch(categoriesProvider).value ?? SpendCategory.defaults;
    final cat = _category(cats);
    final next = _next;
    return SheetScaffold(
      title: _s == null ? 'Add a subscription' : 'Edit subscription',
      subtitle: _s == null
          ? 'For one Pulse has not found yet. It counts in your bills and '
                'reminders straight away.'
          : 'Your changes stay, whatever Pulse finds later.',
      footer: PrimaryButton(
        key: const Key('sub_edit_save'),
        label: 'Save',
        loading: _busy,
        onPressed: _ok ? _save : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('sub_edit_name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Name, like Netflix'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('sub_edit_price'),
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: 'Price each time',
              prefixIcon: CurrencyPrefix(Money.symbolFor(ccy)),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          Text('How often', style: context.tt.bodySmall),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final c in editableCadences)
                ChoiceChip(
                  key: Key('sub_edit_cadence_$c'),
                  label: Text(c == 'custom' ? 'Custom' : cadenceLabel(c)),
                  selected: _cadence == c,
                  onSelected: (_) => setState(() => _cadence = c),
                ),
            ],
          ),
          if (_cadence == 'custom') ...[
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('sub_edit_every'),
              controller: _every,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: 'Every how many days',
                suffixText: 'days',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: Space.md),
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              ListRow(
                key: const Key('sub_edit_next'),
                dense: true,
                title: 'Next charge',
                trailing: Text(
                  next == null
                      ? 'Pick a date'
                      : DateFormat('EEE d MMM yyyy')
                            .format(DateTime(next.year, next.month, next.day)),
                  style: context.tt.bodyMedium,
                ),
                chevron: true,
                onTap: _pickNext,
              ),
              ListRow(
                key: const Key('sub_edit_card'),
                dense: true,
                title: 'Billed to',
                trailing: Text(
                  _accountId == null
                      ? 'Not set'
                      : paidWithLabel(ref, _accountId),
                  style: context.tt.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                ),
                chevron: true,
                onTap: _pickCard,
              ),
              ListRow(
                key: const Key('sub_edit_category'),
                dense: true,
                title: 'Category',
                trailing: Text(
                  cat?.label ?? 'Not set',
                  style: context.tt.bodyMedium,
                ),
                chevron: true,
                onTap: _pickCategory,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
