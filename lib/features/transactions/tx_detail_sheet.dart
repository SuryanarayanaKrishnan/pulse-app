import 'dart:async';

import '../../core/engine/card_choice.dart';
import '../../core/learning/learning_controller.dart';
import '../../data/learning_hooks.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/merchants.dart' show guessCategorySlug;
import '../../core/engine/provenance.dart' show Sureness;
import '../../core/source/payment_source_provider.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/field_origins.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/local/remittance_store.dart';
import '../../data/remittance_providers.dart';
import '../../data/rules.dart';
import '../categories/category_picker.dart';
import '../household/ownership_widgets.dart';
import '../../data/splits_util.dart';
import '../splits/quick_split.dart';
import '../splits/tx_split_row.dart';
import '../../data/repository.dart' show cashAccountKey;
import 'edit_tx_sheet.dart';
import 'paid_with.dart';
import 'recategorise_sheet.dart';
import 'tx_impact.dart';
import 'payment_amount.dart';
import 'payment_currency.dart';

/// Transaction detail. Re-categorising offers to turn the choice into a rule.
class TxDetailSheet extends ConsumerStatefulWidget {
  const TxDetailSheet({super.key, required this.tx});
  final Transaction tx;

  @override
  ConsumerState<TxDetailSheet> createState() => _TxDetailSheetState();
}

class _TxDetailSheetState extends ConsumerState<TxDetailSheet> {
  late SpendCategory _cat = widget.tx.category;

  /// "Always categorise X as Y?" once the user re-categorises.
  AutomationRule? _suggestion;
  bool _ruleSaved = false;
  bool _saving = false;
  late final _note = TextEditingController(text: widget.tx.note ?? '');
  late final FocusNode _noteFocus = FocusNode()
    ..addListener(() {
      if (!_noteFocus.hasFocus) _saveNote();
    });
  late String _savedNote = widget.tx.note ?? '';

  @override
  void dispose() {
    _note.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  Future<void> _saveNote() async {
    final text = _note.text.trim();
    if (text == _savedNote.trim() || !mounted) return;
    _savedNote = text;
    try {
      await ref.read(repositoryProvider).setTransactionNote(widget.tx.id, text);
      if (mounted) invalidateLedger(ref);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Could not save the note.')),
        );
      }
    }
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: 'Delete this payment?',
      message: 'It is removed from your totals and budgets.',
      cancel: 'Keep',
      confirm: 'Delete',
      confirmKey: const Key('tx_delete_confirm'),
    );
    if (ok != true || !mounted) return;
    try {
      final repo = ref.read(repositoryProvider);
      final container = ProviderScope.containerOf(context);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final id = widget.tx.id;
      await repo.deleteTransaction(id);
      invalidateLedger(ref);
      if (mounted) Navigator.of(context).pop();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            // An action would keep it up for good (and queue every later
            // note behind it): let it go like any other.
            persist: false,
            content: const Text('Payment deleted'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                await repo.restoreTransaction(id);
                invalidateLedgerIn(container);
              },
            ),
          ),
        );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Could not delete that payment.')),
        );
      }
    }
  }

  /// Fix the name, amount or day. Like delete, the sheet then closes and the
  /// list shows the fix, with Undo (a note under an open sheet is hidden).
  Future<void> _edit() async {
    final result = await showPulseSheet<TxEditResult>(
      context,
      builder: (_) => EditTxSheet(tx: widget.tx),
    );
    if (result == null || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    invalidateLedger(ref);
    Navigator.of(context).pop();
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          content: Text('Updated ${result.tx.merchant}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              await repo.undoTransactionEdit(result.undo);
              invalidateLedgerIn(container);
            },
          ),
        ),
      );
  }

  bool _forgot = false;

  /// Stops Pulse using this choice for future payments from the merchant.
  /// This payment keeps its category; change it above if that is wrong.
  Future<void> _forget() async {
    await ref.read(merchantMemoryProvider).forget(widget.tx.merchant);
    if (!mounted) return;
    setState(() => _forgot = true);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          'Forgotten. Future ${widget.tx.merchant} will be sorted by default.',
        ),
      ),
    );
  }

  String? _cashback;
  String? _paidWithId;

  /// Who it was paid to, for the card questions. A payment marked as sent
  /// home or moved between own accounts reads as a transfer whatever it is
  /// called.
  String get _merchantForCards {
    final tx = widget.tx;
    final sent =
        ref.read(remittancesProvider).value?.any((e) => e.id == tx.id) ?? false;
    return sent || tx.isOwnTransfer ? 'transfer' : tx.merchant;
  }

  /// Optional: which card (or account, or cash) this was paid with. The
  /// payment moves there and counts toward that card's cashback.
  Future<void> _setPaidWith() async {
    final tx = widget.tx;
    final id = await pickPaidWith(
      context,
      current: tx.cardId,
      amount: tx.amount,
      category: tx.isIncome ? null : _cat,
      merchant: _merchantForCards,
    );
    if (id == null || id == tx.cardId || !mounted) return;
    try {
      await ref.read(repositoryProvider).setPaymentsCard([tx.id], id);
      final card = (ref.read(myCardsProvider).value ?? const <CreditCard>[])
          .where((c) => c.id == id)
          .firstOrNull;
      setState(() {
        _paidWithId = id;
        _cashback = card == null || tx.isIncome
            ? null
            : cashbackLine(card, _cat, tx.amount, merchant: _merchantForCards);
      });
      invalidateLedger(ref);
      ref.invalidate(myCardsProvider);
      Haptics.success();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Could not change the card. Try again.'),
          ),
        );
      }
    }
  }

  Future<void> _pick() async {
    final picked = await pickCategory(context, selected: _cat);
    if (picked == null || picked == _cat || !mounted) return;
    final from = _cat;
    setState(() {
      _cat = picked;
      _suggestion = null;
      _ruleSaved = false;
    });
    // Repositories that can scope the change ask how far it should reach.
    if (await recategoriseWithScope(context, ref, tx: widget.tx, to: picked)) {
      return;
    }
    await ref.read(repositoryProvider).recategorise(widget.tx.id, picked);
    unawaited(
      recordConfirmedCategory(
        ref.read(learningControllerProvider),
        widget.tx,
        picked,
      ),
    );
    unawaited(
      rememberCategoryChoice(
        ref.read(merchantMemoryProvider),
        widget.tx,
        picked,
        fix: true,
      ),
    );
    ref
        .read(analyticsProvider)
        .track(
          AnalyticsEvent.transactionRecategorized(
            from: from.name,
            to: picked.name,
          ),
        );
    invalidateLedger(ref);
    final rules = await ref
        .read(rulesProvider.future)
        .catchError((_) => <AutomationRule>[]);
    if (!mounted) return;
    if (!hasMerchantRule(rules, widget.tx.merchant, picked)) {
      setState(() => _suggestion = suggestMerchantRule(widget.tx, picked));
    }
  }

  Future<void> _createRule() async {
    final rule = _suggestion;
    if (rule == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(repositoryProvider).saveRule(rule);
      ref.invalidate(rulesProvider);
      invalidateLedger(ref);
      Haptics.success();
      if (mounted) setState(() => _ruleSaved = true);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.tx;
    final c = context.pc;
    final details = txDetailsOrigin(tx);
    final category = txCategoryOrigin(tx, changedHere: _cat != tx.category);
    return SheetScaffold(
      title: tx.merchant,
      subtitle: DateFormat('EEEE d MMMM, HH:mm').format(tx.date),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Identity first, same hero mark as Review (#388): the shop's
          // logo when logos are on, its monogram otherwise.
          Align(
            alignment: Alignment.centerLeft,
            child: MerchantMark.forTx(tx, size: 48),
          ),
          const SizedBox(height: Space.md),
          AmountText(
            // In the payment's own currency (#583); AED as before.
            paymentAmount(tx).$1,
            currency: paymentAmount(tx).$2,
            size: 40,
            weight: FontWeight.w700,
            decimals: true,
            signed: tx.isIncome,
            color: tx.isIncome ? c.positive : null,
          ),
          // Paid in another currency than shown (#633): "Paid ₹500.00".
          if (paidAsText(tx) case final paid?) ...[
            const SizedBox(height: Space.xs),
            Text(
              tx.foreign?.approximate == true
                  ? '$paid · at today\'s rate'
                  : paid,
              key: const Key('tx_paid_as'),
              style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
          const SizedBox(height: Space.lg),
          _ImpactCard(
            tx: tx,
            category: _cat,
            paidWithId: _paidWithId ?? tx.cardId,
          ),
          const SizedBox(height: Space.lg),
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              ListRow(
                key: const Key('tx_edit'),
                dense: true,
                leading: Icon(
                  Icons.edit_outlined,
                  size: 22,
                  color: c.textSecondary,
                ),
                title: 'Name, amount or date',
                subtitle: details.words,
                subtitleColor: details.byYou ? c.accent : null,
                trailing: Text('Edit', style: context.tt.bodyMedium),
                chevron: true,
                onTap: _edit,
              ),
              ListRow(
                key: const Key('tx_category'),
                dense: true,
                leading: CategoryIcon(_cat, size: 22),
                title: 'Category',
                subtitle: category.words,
                subtitleColor: category.byYou
                    ? c.accent
                    : category.sureness == Sureness.check
                    ? c.warning
                    : null,
                trailing: Text(_cat.label, style: context.tt.bodyLarge),
                chevron: true,
                onTap: _pick,
              ),
              ListRow(
                key: const Key('tx_paid_with'),
                dense: true,
                title: tx.isIncome ? 'Paid into' : 'Paid with',
                subtitle: _cashback,
                // The one resolver names it (#512); after a change here the
                // new account shows at once.
                trailing: Text(
                  _paidWithId == null
                      ? sourceOfTx(ref, tx).label
                      : paidWithLabel(ref, _paidWithId),
                  style: context.tt.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                ),
                chevron: true,
                onTap: _setPaidWith,
              ),
              if (tx.learned && !_forgot && _cat == tx.category)
                ListRow(
                  key: const Key('tx_learned_row'),
                  dense: true,
                  leading: Icon(
                    Icons.auto_awesome_outlined,
                    size: 22,
                    color: c.accent,
                  ),
                  title: 'Learned from your choice',
                  subtitle:
                      'You put ${tx.merchant} here before. Only on this phone.',
                  trailing: TextButton(
                    key: const Key('tx_learned_forget'),
                    onPressed: _forget,
                    child: const Text('Forget'),
                  ),
                ),
              TxSplitRow(tx: tx),
              if (!tx.isIncome && !tx.isOwnTransfer) _SentHomeRow(tx.id),
              OwnerRow(table: 'transactions', id: tx.id, title: tx.merchant),
              ListRow(
                dense: true,
                title: 'Came from',
                trailing: Text(
                  // Every channel that saw it, so merged sightings read
                  // as one payment seen twice, not a single source.
                  tx.sources.length > 1
                      ? tx.sources
                            .map(
                              (w) => switch (w) {
                                'sms' => 'SMS',
                                'email' => 'Email',
                                'email_receipt' => 'Receipt email',
                                'statement' => 'Statement',
                                'wallet' => 'Wallet',
                                _ => w,
                              },
                            )
                            .join(' + ')
                      : tx.source.automatic
                      ? tx.source.label
                      : 'Manual entry',
                  style: context.tt.bodyMedium,
                ),
              ),
              if (tx.description != tx.merchant)
                ListRow(
                  dense: true,
                  title: 'Original text',
                  subtitle: tx.description,
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('tx_note'),
            controller: _note,
            focusNode: _noteFocus,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: 'Add a note'),
            onSubmitted: (_) => _saveNote(),
          ),
          if (tx.receiptNotes != null || tx.receiptRef != null) ...[
            const SizedBox(height: Space.xl),
            SurfaceCard(
              key: const Key('tx_receipt_card'),
              color: c.isDark ? c.surfaceElevated : c.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.receipt_long_outlined,
                        size: 18,
                        color: c.textSecondary,
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text(
                          'From your email receipt',
                          style: context.tt.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  if (tx.receiptNotes != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(
                      tx.receiptNotes!,
                      key: const Key('tx_receipt_notes'),
                      style: context.tt.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: Space.sm),
                  Text(
                    'Matched on this phone. The amount and date are still your bank\'s.',
                    style: context.tt.bodySmall,
                  ),
                ],
              ),
            ),
          ],
          AnimatedSize(
            duration: Motion.base,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: _suggestion == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: Space.xl),
                    child: SurfaceCard(
                      color: c.isDark ? c.surfaceElevated : c.surface,
                      child: AnimatedSwitcher(
                        duration: Motion.base,
                        child: _ruleSaved
                            ? Row(
                                key: const ValueKey('done'),
                                children: [
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: c.positive,
                                    size: 20,
                                  ),
                                  const SizedBox(width: Space.sm),
                                  Expanded(
                                    child: Text(
                                      'Rule created. Future ${tx.merchant} '
                                      'transactions go to ${_cat.label}.',
                                      style: context.tt.bodyMedium,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                key: const ValueKey('ask'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Always put ${tx.merchant} under '
                                    '${_cat.label}?',
                                    style: context.tt.titleSmall,
                                  ),
                                  const SizedBox(height: Space.xs),
                                  Text(
                                    'Pulse does this for past and future '
                                    'payments.',
                                    style: context.tt.bodySmall,
                                  ),
                                  const SizedBox(height: Space.md),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: PrimaryButton(
                                          label: 'Create rule',
                                          loading: _saving,
                                          onPressed: _createRule,
                                        ),
                                      ),
                                      const SizedBox(width: Space.md),
                                      TextAction(
                                        'Not now',
                                        color: c.textSecondary,
                                        onTap: () =>
                                            setState(() => _suggestion = null),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            label: 'Done',
            secondary: true,
            onPressed: () async {
              await _saveNote();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: Space.sm),
          Center(
            child: TextAction(
              'Delete payment',
              key: const Key('tx_delete'),
              color: c.negative,
              onTap: _delete,
            ),
          ),
        ],
      ),
    );
  }
}

/// Add a payment by hand: an expense or income, on any day, with a note.
class AddManualTxSheet extends ConsumerStatefulWidget {
  const AddManualTxSheet({
    super.key,
    this.initialAmount,
    this.initialMerchant,
    this.initialCategory,
    this.initialNote,
    this.initialPaidWith,
    this.initialDate,
    this.onSaved,
    this.initialCurrency,
  });

  /// Filled in from a spoken payment that needs a look (another currency,
  /// or no amount heard).
  final double? initialAmount;

  /// The currency [initialAmount] was said in (#633), when it is one a
  /// payment can be typed in (AED or INR). Null starts in the home currency.
  final String? initialCurrency;
  final String? initialMerchant;
  final SpendCategory? initialCategory;
  final String? initialNote;

  /// Card/account id it was paid with (a scanned receipt's last4 match).
  /// Null preselects the last-used/best card for an expense, named in the
  /// row; Cash is one tap away and never a silent default (#427).
  final String? initialPaidWith;
  final DateTime? initialDate;

  /// Called once the payment is saved (a scanned receipt tells the intros,
  /// #662).
  final VoidCallback? onSaved;

  @override
  ConsumerState<AddManualTxSheet> createState() => _AddManualTxSheetState();
}

class _AddManualTxSheetState extends ConsumerState<AddManualTxSheet> {
  final _merchant = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  SpendCategory _cat = SpendCategory.dining;
  bool _income = false;
  DateTime _date = DateTime.now();
  bool _busy = false;

  /// The card it was paid with. Null saves it as cash.
  String? _paidWith;

  /// The currency picked on the switch (#633). Null until the person taps
  /// it: the form then follows [AddManualTxSheet.initialCurrency], else the
  /// home currency.
  String? _pickedCurrency;

  String get _currency {
    final picked = _pickedCurrency;
    if (picked != null) return picked;
    final said = widget.initialCurrency?.trim().toUpperCase();
    if (isTypedCurrency(said)) return said!;
    // Read, not watched: build watches the home currency itself.
    return ref.read(homeCurrencyProvider).code;
  }

  /// [amount] (in [_currency]) in [to] at today's rate, or null with no rate.
  double? _in(double? amount, String to) => amount == null
      ? null
      : convertPaid(amount, _currency, to, ref.read(homeMoneyProvider).book);

  /// True once the person picks Paid with themselves (Cash included):
  /// preselection never overrides their choice.
  bool _paidWithTouched = false;

  /// True once the person taps a category: merchant suggestion stops.
  bool _catTouched = false;

  /// "Split with": the friend this payment is shared with, half each. Null
  /// when it is all yours. [_newPerson] is on when typing a new name.
  SplitPerson? _splitWith;
  bool _newPerson = false;
  final _personName = TextEditingController();

  /// One-tap categories for everyday spending; "More" opens the full list.
  static const _quick = [
    SpendCategory.dining,
    SpendCategory.groceries,
    SpendCategory.transport,
    SpendCategory.shopping,
    SpendCategory.health,
  ];

  @override
  void initState() {
    super.initState();
    final a = widget.initialAmount;
    if (a != null) {
      _amount.text = a == a.roundToDouble() ? '${a.round()}' : '$a';
    }
    _merchant.text = widget.initialMerchant ?? '';
    _note.text = widget.initialNote ?? '';
    final cat = widget.initialCategory;
    if (cat != null) {
      _cat = cat;
      _income = cat.isIncome;
      _catTouched = true;
    }
    _paidWith = widget.initialPaidWith;
    _paidWithTouched = widget.initialPaidWith != null;
    final d = widget.initialDate;
    if (d != null && !d.isAfter(DateTime.now())) _date = d;
  }

  /// Merchant-first (#427): a known shop sets its category (and the mark
  /// beside the field shows its logo/monogram) until the person picks a
  /// category themselves.
  void _merchantChanged(String v) {
    if (!_income && !_catTouched) {
      final slug = guessCategorySlug(v.trim());
      final suggested = SpendCategory.byId(slug);
      if (suggested != null && !suggested.isIncome) _cat = suggested;
    }
    setState(() {});
  }

  /// Preselect last-used/best card once cards arrive, named in the row.
  void _preselect(List<CreditCard> cards, List<Transaction> txs) {
    if (_income || _paidWithTouched) return;
    if (!isCardPurchase(category: _cat.id, merchant: _merchant.text)) {
      // It turned into a transfer or cash out: take back the card Pulse
      // picked, a card you picked stays.
      if (_paidWith == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_paidWithTouched) setState(() => _paidWith = null);
      });
      return;
    }
    if (_paidWith != null) return;
    final id = preselectedPaidWith(cards, txs, _cat);
    if (id != null) {
      // Build-time call: schedule, never setState mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_paidWithTouched && _paidWith == null) {
          setState(() => _paidWith = id);
        }
      });
    }
  }

  @override
  void dispose() {
    _merchant.dispose();
    _amount.dispose();
    _note.dispose();
    _personName.dispose();
    super.dispose();
  }

  double? get _parsed {
    return Money.parseTyped(_amount.text);
  }

  void _setIncome(bool income) {
    if (income == _income) return;
    setState(() {
      _income = income;
      _cat = income ? SpendCategory.salary : SpendCategory.dining;
      _catTouched = false;
      if (income && !_paidWithTouched) _paidWith = null;
      _splitWith = null;
      _newPerson = false;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    final amt = _parsed;
    if (amt == null || _busy) return;
    final currency = _currency;
    final home = ref.read(homeCurrencyProvider).code;
    setState(() => _busy = true);
    try {
      final now = DateTime.now();
      final today =
          _date.year == now.year &&
          _date.month == now.month &&
          _date.day == now.day;
      final repo = ref.read(repositoryProvider);
      final container = ProviderScope.containerOf(context);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final added = await repo.addManualTransaction(
        // The name is optional: the category names the payment.
        merchant: _merchant.text.trim().isEmpty
            ? _cat.label
            : _merchant.text.trim(),
        amount: amt,
        category: _cat,
        date: today ? null : DateTime(_date.year, _date.month, _date.day, 12),
        note: _note.text,
        accountId: _paidWith,
        // Null is the home currency: only another one is sent.
        currency: currency == home ? null : currency,
      );
      final card = _card(ref.read(myCardsProvider).value);
      // Cards bill in AED: the cashback is on the AED charge.
      final aed = _in(amt, 'AED');
      final back = card == null || _income || aed == null
          ? null
          : cashbackLine(card, _cat, aed, merchant: _merchant.text);
      ref
          .read(analyticsProvider)
          .track(AnalyticsEvent.manualTransactionAdded(category: _cat.name));
      widget.onSaved?.call();
      // Split with a friend: same save, one more step. Only your half then
      // counts in your budget. A failed split keeps the payment (it is real)
      // and says so.
      String? splitNote;
      // Splits are kept in the home currency: the picker is only offered
      // for a payment in it.
      if (!_income && currency == home) {
        try {
          var person = _splitWith;
          final typed = _personName.text.trim();
          if (_newPerson && typed.isNotEmpty) {
            person = await addSplitPerson(repo, typed);
          }
          if (person != null) {
            await splitHalfWith(repo, added, person);
            ref.read(analyticsProvider).track(AnalyticsEvent.splitExpenseAdded);
            splitNote = shareLine(added.amount, added.amount / 2, person.name);
          }
        } on Object {
          splitNote = 'Saved, but could not split it. Open it to try again.';
        }
      }
      invalidateLedger(ref);
      if (mounted) Navigator.of(context).pop();
      // Forgiving: a wrong amount is one tap to take back.
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            // An action would keep it up for good (and queue every later
            // note behind it): let it go like any other.
            persist: false,
            content: Text(
              ['Added ${added.merchant}', ?back, ?splitNote].join(' · '),
            ),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                await repo.deleteTransaction(added.id);
                invalidateLedgerIn(container);
              },
            ),
          ),
        );
    } on Object {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Could not save that payment. Try again.'),
          ),
        );
      }
    }
  }

  CreditCard? _card(List<CreditCard>? cards) =>
      cards?.where((c) => c.id == _paidWith).firstOrNull;

  Future<void> _pickPaidWith() async {
    final id = await pickPaidWith(
      context,
      current: _paidWith ?? cashAccountKey,
      amount: _in(_parsed, 'AED'),
      merchant: _merchant.text,
      category: _income ? null : _cat,
    );
    if (id != null && mounted) {
      setState(() {
        _paidWithTouched = true;
        _paidWith = id == cashAccountKey ? null : id;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final inQuick = _quick.any((q) => q.id == _cat.id);
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    _preselect(cards, ref.watch(transactionsProvider).value ?? const []);
    final card = _card(cards);
    final amt = _parsed;
    final home = ref.watch(homeCurrencyProvider).code;
    final book = ref.watch(homeMoneyProvider).book;
    final currency = _currency;
    // Cards bill in AED (#633): cashback and the charge are on that figure.
    final aed = _in(amt, 'AED');
    final back = card == null || aed == null || _income
        ? null
        : cashbackLine(card, _cat, aed, merchant: _merchant.text);
    final fxLine = paidCurrencyLine(
      amount: amt,
      currency: currency,
      home: home,
      book: book,
      cardBills: card == null || _income ? null : 'AED',
    );
    final merchant = _merchant.text.trim();
    return SheetScaffold(
      title: 'Add a payment',
      subtitle: 'Cash, or anything Pulse missed.',
      // Always in reach, also when "Split with" makes the form taller.
      footer: PrimaryButton(
        label: 'Save',
        loading: _busy,
        onPressed: _parsed == null ? null : _save,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.sm,
            children: [
              ChoiceChip(
                label: const Text('Expense'),
                selected: !_income,
                onSelected: (_) => _setIncome(false),
              ),
              ChoiceChip(
                label: const Text('Income'),
                selected: _income,
                onSelected: (_) => _setIncome(true),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          // Merchant first (#427): typing a known shop shows its mark and
          // sets the category below, before any chip is tapped.
          TextField(
            key: const Key('manual_merchant'),
            controller: _merchant,
            autofocus: widget.initialMerchant == null,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: _income ? 'From (optional)' : 'Paid to',
              prefixIcon: merchant.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.all(8),
                      child: MerchantMark(
                        merchant: merchant,
                        category: _cat,
                        size: 28,
                      ),
                    ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 44,
                minHeight: 44,
              ),
            ),
            onChanged: _merchantChanged,
          ),
          const SizedBox(height: Space.md),
          // The amount is the hero number, not a plain field, with its
          // currency one tap away (#633).
          AmountWithCurrency(
            currency: currency,
            keyPrefix: 'manual_currency',
            onCurrency: (c) => setState(() => _pickedCurrency = c),
            field: TextField(
              key: const Key('manual_amount'),
              controller: _amount,
              autofocus: widget.initialMerchant != null,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
              style: context.tt.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                hintText: '0',
                // In the currency on the switch beside it (#633).
                prefixIcon: CurrencyPrefix(Money.symbolFor(currency)),
                prefixIconConstraints: kCurrencyPrefixConstraints,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: Space.md,
                  vertical: Space.md,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (fxLine != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              fxLine,
              key: const Key('manual_fx_line'),
              style: context.tt.bodySmall,
            ),
          ],
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (_income)
                ChoiceChip(
                  label: Text(SpendCategory.salary.label),
                  selected: _cat.id == SpendCategory.salary.id,
                  onSelected: (_) => setState(() {
                    _catTouched = true;
                    _cat = SpendCategory.salary;
                  }),
                )
              else
                for (final q in [..._quick, if (!inQuick) _cat])
                  ChoiceChip(
                    label: Text(q.label),
                    selected: _cat.id == q.id,
                    onSelected: (_) => setState(() {
                      _catTouched = true;
                      _cat = q;
                    }),
                  ),
              if (_income && _cat.id != SpendCategory.salary.id)
                ChoiceChip(
                  label: Text(_cat.label),
                  selected: true,
                  onSelected: (_) {},
                ),
              ActionChip(
                label: const Text('More'),
                onPressed: () async {
                  final c = await pickCategory(
                    context,
                    selected: _cat,
                    includeIncome: _income,
                  );
                  if (c != null) {
                    setState(() {
                      _catTouched = true;
                      _cat = c;
                    });
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          ListRow(
            key: const Key('manual_paid_with'),
            dense: true,
            title: _income ? 'Paid into' : 'Paid with',
            subtitle: back ?? (_paidWith == null ? null : 'Tap to change'),
            trailing: Text(
              paidWithLabel(ref, _paidWith),
              style: context.tt.bodyMedium,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              maxLines: 1,
            ),
            chevron: true,
            onTap: _pickPaidWith,
          ),
          if (addImpactLine(
                // The budget is in the home currency, the card's reward
                // on its AED charge (#633).
                amount: _in(amt, home),
                cardAmount: aed,
                category: _cat,
                income: _income,
                date: _date,
                budget: ref.watch(budgetProvider).value,
                card: card,
                merchant: _merchant.text,
                now: DateTime.now(),
                home: ref.watch(homeCurrencyProvider).code,
              )
              case final impact?)
            Padding(
              key: const Key('manual_impact'),
              padding: const EdgeInsets.only(top: Space.xs, bottom: Space.sm),
              child: Row(
                children: [
                  Icon(Icons.bolt_outlined, size: 16, color: context.pc.accent),
                  const SizedBox(width: Space.sm),
                  Expanded(child: Text(impact, style: context.tt.bodySmall)),
                ],
              ),
            ),
          ListRow(
            key: const Key('manual_date'),
            dense: true,
            title: 'Date',
            trailing: Text(
              DateFormat('EEE d MMM yyyy').format(_date),
              style: context.tt.bodyMedium,
            ),
            chevron: true,
            onTap: _pickDate,
          ),
          const SizedBox(height: Space.sm),
          TextField(
            key: const Key('manual_note'),
            controller: _note,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: 'Note (optional)'),
            onSubmitted: (_) => _save(),
          ),
          if (!_income && currency == home) ...[
            const SizedBox(height: Space.lg),
            _SplitPicker(
              amount: _parsed,
              selected: _splitWith,
              newPerson: _newPerson,
              nameField: _personName,
              onPick: (p) => setState(() {
                if (p == null) {
                  _newPerson = !_newPerson;
                  _splitWith = null;
                } else {
                  _newPerson = false;
                  _splitWith = _splitWith?.name == p.name ? null : p;
                }
              }),
              onNameChanged: () => setState(() {}),
            ),
          ],
        ],
      ),
    );
  }
}

/// "What this changed": budget/card/provenance consequences directly
/// under the amount, before the edit rows. Lines come from
/// [txImpactLines], so nothing is claimed without data behind it; the
/// card re-answers at once when the category or paid-with card changes.
class _ImpactCard extends ConsumerWidget {
  const _ImpactCard({
    required this.tx,
    required this.category,
    required this.paidWithId,
  });
  final Transaction tx;
  final SpendCategory category;
  final String paidWithId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final card = (ref.watch(myCardsProvider).value ?? const <CreditCard>[])
        .where((k) => k.id == paidWithId)
        .firstOrNull;
    // Marked as sent home: a transfer, so no card line.
    final sent =
        ref.watch(remittancesProvider).value?.any((e) => e.id == tx.id) ??
        false;
    final lines = txImpactLines(
      tx,
      category: category,
      budget: ref.watch(budgetProvider).value,
      card: sent ? null : card,
      now: DateTime.now(),
      home: ref.watch(homeCurrencyProvider).code,
    );
    if (lines.isEmpty) return const SizedBox.shrink();
    IconData icon(TxImpactKind k) => switch (k) {
      TxImpactKind.budget => Icons.pie_chart_outline_rounded,
      TxImpactKind.card => Icons.credit_card_outlined,
      TxImpactKind.provenance => Icons.merge_type_rounded,
      TxImpactKind.excluded => Icons.visibility_off_outlined,
    };
    return SurfaceCard(
      key: const Key('tx_impact_card'),
      color: c.isDark ? c.surfaceElevated : c.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What this changed', style: context.tt.titleSmall),
          const SizedBox(height: Space.sm),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon(line.kind), size: 18, color: c.accent),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(line.text, style: context.tt.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// "Split with" on Add a payment: one tap on a friend splits it half and
/// half; the line below says what is yours and what they owe.
class _SplitPicker extends ConsumerWidget {
  const _SplitPicker({
    required this.amount,
    required this.selected,
    required this.newPerson,
    required this.nameField,
    required this.onPick,
    required this.onNameChanged,
  });
  final double? amount;
  final SplitPerson? selected;
  final bool newPerson;
  final TextEditingController nameField;
  final void Function(SplitPerson?) onPick;
  final VoidCallback onNameChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(splitGroupsProvider).value ?? const [];
    final people = splitPeople(groups);
    final who = newPerson ? nameField.text.trim() : selected?.name;
    final a = amount;
    return Column(
      key: const Key('manual_split'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Split half with (optional)', style: context.tt.bodySmall),
        const SizedBox(height: Space.sm),
        SplitWithChips(
          people: people,
          selected: selected?.name,
          newLabel: people.isEmpty ? 'A friend' : 'Someone new',
          onPick: onPick,
        ),
        if (newPerson) ...[
          const SizedBox(height: Space.sm),
          TextField(
            key: const Key('manual_split_name'),
            controller: nameField,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: "Friend's name"),
            onChanged: (_) => onNameChanged(),
          ),
        ],
        if (who != null && who.isNotEmpty && a != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            shareLine(a, a / 2, who),
            key: const Key('manual_split_line'),
            style: context.tt.bodyMedium!.copyWith(color: context.pc.positive),
          ),
        ],
      ],
    );
  }
}

/// One row: send this payment to the Sent home tracker, or take it back out.
class _SentHomeRow extends ConsumerWidget {
  const _SentHomeRow(this.txId);
  final String txId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flagged =
        ref.watch(remittancesProvider).value?.any((e) => e.id == txId) ?? false;
    Future<void> toggle() async {
      final db = ref.read(localDatabaseProvider);
      if (db == null) return;
      if (flagged) {
        await unflagRemittance(db, txId);
      } else {
        await flagRemittance(db, txId);
      }
      ref.invalidate(remittancesProvider);
    }

    return ListRow(
      key: const Key('tx_sent_home'),
      dense: true,
      leading: const Icon(Icons.flight_takeoff_rounded, size: 22),
      title: flagged ? 'Counted as sent home' : 'Mark as sent home',
      subtitle: flagged ? 'Shows in Sent home. Budgets are unchanged.' : null,
      trailing: flagged ? const Text('Undo') : null,
      onTap: toggle,
    );
  }
}
