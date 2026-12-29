import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/card_scan.dart';
import '../../core/engine/catalog.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bank_mark.dart';
import '../../data/local/attachments.dart' show PhotoSource;
import '../../core/utils/money.dart';
import '../../core/utils/money_format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/vault_service.dart' show vaultTypeForAsset;
import '../vault/held_at.dart';
import 'holding_currency.dart';
import 'loan_terms.dart';
import '../cards/due_days_sheet.dart' show confirmDueDays;
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;

double? _parseAmount(String s) {
  return Money.parseTyped(s, allowZero: true);
}

int? _parseDay(String s) {
  final v = int.tryParse(s.trim());
  return v == null || v < 1 || v > 31 ? null : v;
}

void _fail(BuildContext context, Object e) {
  final msg = e is ApiException ? e.message : 'That did not work. Try again.';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// What can be added to the wallet, in one place. Everything stays on this
/// phone.
Future<void> showAddMenu(BuildContext context) async {
  if (demoTakesOver(context, DemoAction.cards)) return;
  return _showAddMenu(context);
}

Future<void> _showAddMenu(BuildContext context) => showPulseSheet<void>(
  context,
  builder: (sheet) => SheetScaffold(
    title: 'Add to Pulse',
    subtitle: 'Saved on this phone only.',
    child: RowGroup(
      padding: EdgeInsets.zero,
      children: [
        ListRow(
          leading: IconWell(Icons.credit_card_outlined, color: context.pc.calm),
          title: 'Credit card',
          subtitle: 'Rewards and due dates, from the card catalog',
          chevron: true,
          onTap: () {
            Navigator.of(sheet).pop();
            showPulseSheet<void>(
              context,
              builder: (_) => const AddCardSheet(),
              full: true,
            );
          },
        ),
        ListRow(
          leading: IconWell(
            Icons.account_balance_outlined,
            color: context.pc.calm,
          ),
          title: 'Bank account or wallet',
          subtitle: 'Balances move as alerts arrive',
          chevron: true,
          onTap: () {
            Navigator.of(sheet).pop();
            showPulseSheet<void>(
              context,
              builder: (_) => const AddAccountSheet(),
            );
          },
        ),
        ListRow(
          leading: IconWell(Icons.diamond_outlined, color: context.pc.calm),
          title: 'Asset or loan',
          subtitle: 'Property, gold, deposits, stocks, debts',
          chevron: true,
          onTap: () {
            Navigator.of(sheet).pop();
            showPulseSheet<void>(
              context,
              builder: (_) => const AddAssetSheet(),
            );
          },
        ),
      ],
    ),
  ),
);

/// Pick a card from the catalog, then say which one it is.
class AddCardSheet extends ConsumerStatefulWidget {
  const AddCardSheet({
    super.key,
    this.initial,
    this.startCustom = false,
    this.bank,
    this.last4,
  });

  /// Found on a statement: the list opens filtered to this bank and the
  /// last 4 digits are filled in.
  final String? bank;
  final String? last4;

  /// Open straight on the "add it yourself" form.
  final bool startCustom;

  /// A card already chosen (from the Discover list).
  final CreditCard? initial;
  @override
  ConsumerState<AddCardSheet> createState() => _AddCardSheetState();
}

class _AddCardSheetState extends ConsumerState<AddCardSheet> {
  late CreditCard? _picked = widget.initial;
  late final _last4 = TextEditingController(text: widget.last4 ?? '');
  final _limit = TextEditingController();
  final _owed = TextEditingController();
  final _statement = TextEditingController();
  final _due = TextEditingController();
  late String _query = (widget.bank ?? '').toLowerCase();
  late final _search = TextEditingController(text: widget.bank ?? '');
  bool _busy = false;
  bool _manual = false;
  String? _error;
  late bool _custom = widget.startCustom;
  final _customIssuer = TextEditingController();
  final _customName = TextEditingController();

  @override
  void dispose() {
    for (final c in [
      _last4,
      _limit,
      _owed,
      _statement,
      _due,
      _customIssuer,
      _customName,
      _search,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _scanned = false;

  /// Other catalogue cards the scanned front could be, best first, so a
  /// wrong match is one tap to fix. Catalogue cards only — nothing read
  /// off the card is kept here.
  List<CreditCard> _alternatives = const [];

  /// Issuer+catalogue+last4 the duplicate warning was already shown for;
  /// a second tap on Add card then means "different card, add it anyway".
  String? _duplicateWarnedFor;

  /// Scan/photo add (user, 2026-12-13): on-device OCR only, image deleted
  /// immediately after, parser keeps the catalogue match and last 4 only
  /// (never the number, expiry, name, OCR text or photo). Confirm/correct
  /// happens on the normal picked/custom form — scan never saves anything
  /// by itself.
  Future<void> _scan(PhotoSource source) async {
    final ocr = ref.read(ocrServiceProvider);
    if (!ocr.available || _busy) return;
    setState(() => _busy = true);
    String? path;
    try {
      path = await ref.read(photoPickerProvider).pick(source);
      if (path == null) return;
      final list = await ref.read(catalogProvider.future);
      // The OCR text lives only inside this expression: parsed straight
      // away, never assigned to state, logged or sent.
      final result = parseCardScan(
        await ocr.read(path),
        CardCatalog(
          version: 0,
          updatedOn: '',
          cards: [
            for (final k in list)
              CatalogCard(
                id: k.catalogId ?? k.id,
                issuer: k.issuer,
                name: k.name,
                network: null,
                annualFeeMinor: 0,
                minSalaryMinor: null,
                rewardStructure: const {},
                perks: const {},
              ),
          ],
        ),
      );
      if (!mounted) return;
      CreditCard? byId(String? id) {
        for (final k in list) {
          if ((k.catalogId ?? k.id) == id) return k;
        }
        return null;
      }

      setState(() {
        _scanned = true;
        _error = null;
        _duplicateWarnedFor = null;
        if (result.last4 != null) _last4.text = result.last4!;
        _alternatives = [for (final a in result.alternatives) ?byId(a.id)];
        final match = byId(result.catalogCard?.id);
        if (match != null) {
          _picked = match;
          _custom = false;
        } else if (_alternatives.isNotEmpty && result.issuerGuess == null) {
          _error =
              "We couldn't read the bank. Is it one of these? "
              'Or search below.';
        } else if (result.issuerGuess != null) {
          _customIssuer.text = result.issuerGuess!;
          _search.text = result.issuerGuess!;
          _query = result.issuerGuess!.toLowerCase();
          _error = _alternatives.isEmpty
              ? 'We read the bank but not the exact card. Pick it below, '
                    'or add it yourself.'
              : 'We read the bank but not the exact card. Is it one of '
                    'these? Or pick it below, or add it yourself.';
        } else {
          _error =
              "Couldn't read that card. Try the front in good light, "
              'or search below.';
        }
      });
    } on Object {
      if (mounted) {
        setState(() => _error = "Couldn't read that photo. Search below.");
      }
    } finally {
      if (path != null) {
        try {
          await File(path).delete();
        } on Object {
          // Temp picker file; OS reclaims it.
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A different match from the scan: the old one joins the alternatives
  /// so switching back is one tap too.
  void _pickFromScan(CreditCard k) => setState(() {
    final old = _picked;
    _alternatives = [
      ?old,
      for (final a in _alternatives)
        if (a.id != k.id) a,
    ];
    _picked = k;
    _custom = false;
    _error = null;
    _duplicateWarnedFor = null;
  });

  Future<void> _createCustom() async {
    setState(() => _busy = true);
    try {
      final card = await ref
          .read(repositoryProvider)
          .addCustomCatalogCard(
            issuer: _customIssuer.text,
            name: _customName.text,
          );
      if (mounted) setState(() => _picked = card);
    } on Object catch (e) {
      if (mounted) _fail(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final card = _picked;
    if (card == null) return;
    final digits = _last4.text.trim();
    if (digits.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(digits)) {
      setState(() => _error = 'Enter all four digits, or leave this empty.');
      return;
    }
    final day =
        (_statement.text.trim().isNotEmpty &&
            _parseDay(_statement.text) == null) ||
        (_due.text.trim().isNotEmpty && _parseDay(_due.text) == null);
    if (day) {
      setState(
        () => _error =
            'Statement day and due day are a day of the month, 1 to 31.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Duplicate guard (#394): same issuer/catalogue + last 4 already in
      // the wallet never adds silently. First tap warns; a second tap on
      // the same card+digits is the user saying it is a different card.
      final repo = ref.read(repositoryProvider);
      final existing = await repo.myCards();
      final duplicate = isDuplicateCard(
        issuer: card.issuer,
        catalogId: card.catalogId ?? card.id,
        last4: digits.isEmpty ? null : digits,
        existing: [
          for (final c in existing)
            (
              issuer: c.issuer,
              catalogId: c.catalogId,
              last4: c.last4 == '----' ? '' : c.last4,
            ),
        ],
      );
      final dupeKey = '${card.catalogId ?? card.id}:$digits';
      if (duplicate && _duplicateWarnedFor != dupeKey) {
        if (mounted) {
          setState(() {
            _duplicateWarnedFor = dupeKey;
            _error =
                'You already have a ${card.issuer} card ending $digits. '
                'Tap Add card again only if this is a different card.';
          });
        }
        return;
      }
      final created = await repo.addCard(
        catalogId: card.id,
        last4: digits,
        limit: _parseAmount(_limit.text),
        owed: _parseAmount(_owed.text) ?? 0,
        statementDay: _parseDay(_statement.text),
        dueDay: _parseDay(_due.text),
      );
      invalidateWallet(ref);
      if (mounted && _parseDay(_due.text) != null) {
        await confirmDueDays(context, ref, {created.id});
      }
      if (mounted) Navigator.of(context).pop(created.id);
    } on Object catch (e) {
      // Shown in the sheet: a snackbar would sit behind it and look like nothing happened.
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'That did not work. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked;
    if (picked == null && _custom) {
      return SheetScaffold(
        title: 'Add your card',
        subtitle: 'Pulse will track what you spend on it. It does not know this card\'s rewards.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('custom_card_issuer'),
              controller: _customIssuer,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'Bank, like HSBC'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('custom_card_name'),
              controller: _customName,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                hintText: 'Card name, like Platinum',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.lg),
            PrimaryButton(
              label: 'Continue',
              onPressed:
                  _busy ||
                      _customIssuer.text.trim().isEmpty ||
                      _customName.text.trim().isEmpty
                  ? null
                  : _createCustom,
            ),
            TextButton(
              onPressed: () => setState(() => _custom = false),
              child: const Text('Back to the list'),
            ),
          ],
        ),
      );
    }
    if (picked == null) {
      final catalog = ref.watch(catalogProvider);
      return SheetScaffold(
        title: 'Which card?',
        subtitle: 'Pulse works out rewards from its card list, which is not yet checked against the issuers.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ref.watch(ocrServiceProvider).available) ...[
              Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      key: const Key('scan_card'),
                      label: _busy ? 'Reading…' : 'Scan card front',
                      onPressed: _busy ? null : () => _scan(PhotoSource.camera),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('scan_card_photo'),
                      onPressed: _busy
                          ? null
                          : () => _scan(PhotoSource.gallery),
                      child: const Text('Use a photo'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text(
                'Scan the front only — never the back. Read on this phone '
                'only, and the photo is deleted straight after; only the '
                'bank, card and last 4 digits are kept. Your card number, '
                'expiry and name are never stored or sent.',
                key: const Key('scan_card_privacy'),
                style: context.tt.bodySmall,
              ),
              const SizedBox(height: Space.md),
            ],
            if (_error != null) ...[
              Text(
                _error!,
                style: context.tt.bodySmall!.copyWith(
                  color: context.pc.warning,
                ),
              ),
              const SizedBox(height: Space.md),
            ],
            if (_alternatives.isNotEmpty) ...[
              _ScanAlternatives(
                title: 'Closest matches',
                cards: _alternatives,
                onPick: _pickFromScan,
              ),
              const SizedBox(height: Space.md),
            ],
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                hintText: 'Search by bank or card',
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
            const SizedBox(height: Space.md),
            AsyncView<List<CreditCard>>(
              value: catalog,
              loading: const SkeletonList(rows: 4, height: 56),
              onRetry: () => ref.invalidate(catalogProvider),
              builder: (list) {
                final shown = [
                  for (final k in list)
                    if (_query.isEmpty ||
                        '${k.issuer} ${k.name}'.toLowerCase().contains(_query))
                      k,
                ];
                final cantFind = ListRow(
                  key: const Key('cant_find_card'),
                  leading: IconWell(
                    Icons.add_card_outlined,
                    color: context.pc.calm,
                  ),
                  title: "I can't find my card",
                  subtitle: 'Add it yourself',
                  chevron: true,
                  onTap: () => setState(() => _custom = true),
                );
                if (shown.isEmpty) {
                  return Column(
                    children: [
                      const EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No match',
                        message: 'Try the bank name, like "Mashreq".',
                      ),
                      RowGroup(padding: EdgeInsets.zero, children: [cantFind]),
                    ],
                  );
                }
                return RowGroup(
                  padding: EdgeInsets.zero,
                  indent: 56 + Space.md,
                  children: [
                    for (final k in shown)
                      ListRow(
                        leading: SizedBox(
                          width: 56,
                          child: CreditCardVisual(card: k, compact: true),
                        ),
                        title: '${k.issuer} ${k.name}',
                        subtitle: k.highlight,
                        chevron: true,
                        onTap: () => setState(() => _picked = k),
                      ),
                    cantFind,
                  ],
                );
              },
            ),
          ],
        ),
      );
    }
    return SheetScaffold(
      title: '${picked.issuer} ${picked.name}',
      subtitle: 'Only the last four digits are kept, and they are optional.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              BankMark(issuer: picked.issuer, size: 40),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  _scanned
                      ? 'Matched from the card front. Check this is your '
                            'card — correct anything below.'
                      : '${picked.issuer} ${picked.name}',
                  key: _scanned ? const Key('scan_match') : null,
                  style: context.tt.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('add_card_last4'),
            controller: _last4,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: const InputDecoration(
              labelText: 'Last 4 digits (optional)',
              hintText: '1234',
            ),
            onChanged: (_) => setState(() {
              _error = null;
              _duplicateWarnedFor = null;
            }),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('add_card_due_day'),
            controller: _due,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            decoration: const InputDecoration(
              labelText: 'Due day',
              hintText: '1 to 31',
              helperText: 'Optional. Pulse reminds you before the bill is due.',
              helperMaxLines: 4,
            ),
          ),
          if (_scanned && _alternatives.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            _ScanAlternatives(
              title: 'Not this card?',
              cards: _alternatives,
              onPick: _pickFromScan,
            ),
          ],
          const SizedBox(height: Space.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 18,
                color: context.pc.accent,
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  "We'll fill the credit limit, statement day and due day from your next statement. You can change them any time.",
                  style: context.tt.bodySmall,
                ),
              ),
            ],
          ),
          if (_manual) ...[
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('add_card_limit'),
              controller: _limit,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Credit limit',
                prefixIcon: CurrencyPrefix('AED'),
                prefixIconConstraints: kCurrencyPrefixConstraints,
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('add_card_owed'),
              controller: _owed,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Owed today',
                prefixIcon: CurrencyPrefix('AED'),
                prefixIconConstraints: kCurrencyPrefixConstraints,
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('add_card_statement_day'),
              controller: _statement,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              decoration: const InputDecoration(
                labelText: 'Statement day',
                hintText: '1 to 31',
              ),
            ),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('add_card_manual'),
                onPressed: () => setState(() => _manual = true),
                child: const Text('Enter limit and other details myself'),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: Space.md),
            Text(
              _error!,
              key: const Key('add_card_error'),
              style: context.tt.bodyMedium?.copyWith(
                color: context.pc.negative,
              ),
            ),
          ],
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('add_card_save'),
            label: 'Add card',
            loading: _busy,
            onPressed: _save,
          ),
          const SizedBox(height: Space.sm),
          PrimaryButton(
            label: 'Choose another',
            secondary: true,
            onPressed: () => setState(() {
              _picked = null;
              _duplicateWarnedFor = null;
              if (_scanned) {
                // Back to the list, filtered to the bank that was matched.
                _search.text = picked.issuer;
                _query = picked.issuer.toLowerCase();
              }
            }),
          ),
        ],
      ),
    );
  }
}

/// Catalogue cards a scanned front could also be, each with its bank logo,
/// one tap to pick.
class _ScanAlternatives extends StatelessWidget {
  const _ScanAlternatives({
    required this.title,
    required this.cards,
    required this.onPick,
  });

  final String title;
  final List<CreditCard> cards;
  final ValueChanged<CreditCard> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('scan_alternatives'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: context.tt.labelLarge),
        const SizedBox(height: Space.sm),
        RowGroup(
          padding: EdgeInsets.zero,
          indent: 36 + Space.md,
          children: [
            for (final k in cards)
              ListRow(
                key: Key('scan_alt_${k.catalogId ?? k.id}'),
                leading: BankMark(issuer: k.issuer),
                title: '${k.issuer} ${k.name}',
                chevron: true,
                onTap: () => onPick(k),
              ),
          ],
        ),
      ],
    );
  }
}

/// One-tap banks; anything else is typed.
const _quickBanks = [
  'Emirates NBD',
  'Mashreq',
  'ADCB',
  'FAB',
  'DIB',
  'RAKBANK',
  'Wio',
  'Revolut',
];

class AddAccountSheet extends ConsumerStatefulWidget {
  const AddAccountSheet({super.key, this.bank, this.last4});

  /// Found on a statement: filled in.
  final String? bank;
  final String? last4;
  @override
  ConsumerState<AddAccountSheet> createState() => _AddAccountSheetState();
}

class _AddAccountSheetState extends ConsumerState<AddAccountSheet> {
  BankAccountKind _kind = BankAccountKind.current;
  late final _bank = TextEditingController(text: widget.bank ?? '');
  final _name = TextEditingController();
  late final _last4 = TextEditingController(text: widget.last4 ?? '');
  final _balance = TextEditingController();

  /// The account's own currency (#632): the home currency unless picked.
  late String _currency = ref.read(homeCurrencyProvider).code;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_bank, _name, _last4, _balance]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isCash => _kind == BankAccountKind.cash;

  Future<void> _save() async {
    final bank = _isCash ? 'Cash' : _bank.text.trim();
    if (bank.isEmpty) return;
    setState(() => _busy = true);
    try {
      final created = await ref
          .read(repositoryProvider)
          .addBankAccount(
            bank: _isCash ? '' : bank,
            name: _name.text.trim().isEmpty ? _kind.label : _name.text.trim(),
            kind: _kind,
            last4: _last4.text.trim().isEmpty ? null : _last4.text.trim(),
            balance:
                double.tryParse(_balance.text.trim().replaceAll(',', '')) ?? 0,
            currency: _currency,
          );
      invalidateWallet(ref);
      if (mounted) Navigator.of(context).pop(created.id);
    } on Object catch (e) {
      if (mounted) _fail(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'Add an account',
    subtitle: 'Its balance moves as alerts arrive.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<BankAccountKind>(
          segments: const {
            BankAccountKind.current: 'Current',
            BankAccountKind.savings: 'Savings',
            BankAccountKind.wallet: 'Wallet',
            BankAccountKind.cash: 'Cash',
          },
          value: _kind,
          onChanged: (k) => setState(() => _kind = k),
        ),
        const SizedBox(height: Space.lg),
        if (!_isCash) ...[
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final b in _quickBanks)
                ChoiceChip(
                  label: Text(b),
                  selected: _bank.text == b,
                  onSelected: (_) => setState(() => _bank.text = b),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('add_account_bank'),
            controller: _bank,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'Bank or provider, like Emirates NBD',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _last4,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: const InputDecoration(
              hintText: 'Last 4 digits (optional, matches alerts)',
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        TextField(
          key: const Key('add_account_balance'),
          controller: _balance,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          decoration: InputDecoration(
            hintText: 'Balance today',
            prefixIcon: HoldingCurrencyPrefix(
              key: const Key('account_currency'),
              value: _currency,
              onChanged: (c) => setState(() => _currency = c),
            ),
            prefixIconConstraints: kCurrencyPrefixConstraints,
          ),
        ),
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('add_account_save'),
          label: 'Add account',
          loading: _busy,
          onPressed: (_isCash || _bank.text.trim().isNotEmpty) ? _save : null,
        ),
      ],
    ),
  );
}

class AddAssetSheet extends ConsumerStatefulWidget {
  const AddAssetSheet({super.key});
  @override
  ConsumerState<AddAssetSheet> createState() => _AddAssetSheetState();
}

class _AddAssetSheetState extends ConsumerState<AddAssetSheet> {
  AssetKind _kind = AssetKind.realEstate;
  final _name = TextEditingController();
  final _value = TextEditingController();
  final _heldAt = TextEditingController();
  final _terms = LoanTermsDraft();
  bool _showTerms = false;
  bool _busy = false;

  /// What the value is typed in (#543). Starts in the last one used; a loan
  /// or debt is always AED.
  String _currency = 'AED';

  @override
  void initState() {
    super.initState();
    lastHoldingCurrency(ref).then((c) {
      if (mounted) setState(() => _currency = c);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    _heldAt.dispose();
    _terms.dispose();
    super.dispose();
  }

  bool get _withTerms => _kind == AssetKind.liability && _showTerms;

  String get _valueCurrency => _kind == AssetKind.liability ? 'AED' : _currency;

  /// The name is optional: "Gold" or "Loan or debt" is enough to start.
  String get _kindName =>
      _kind == AssetKind.liability ? 'Loan or debt' : _kind.label;

  Future<void> _save() async {
    final v = _parseAmount(_value.text);
    if (v == null) return;
    final termsProblem = _withTerms ? _terms.problem : null;
    if (termsProblem != null) {
      _fail(context, ApiException(message: termsProblem));
      return;
    }
    setState(() => _busy = true);
    try {
      final repo = ref.read(repositoryProvider);
      final currency = _valueCurrency;
      final a = await repo.addAsset(
        name: _name.text.trim().isEmpty ? _kindName : _name.text.trim(),
        kind: _kind,
        value: v,
        currency: currency,
      );
      if (_kind != AssetKind.liability) {
        await rememberHoldingCurrency(ref, currency);
      }
      if (_withTerms) await repo.saveLoanDetails(a.id, _terms.toDetails());
      final problem = await saveHeldAt(
        ref,
        sourceRef:
            '${_kind == AssetKind.liability ? 'liability' : 'asset'}:${a.id}',
        type: vaultTypeForAsset(_kind),
        where: _heldAt.text,
        title: a.name,
      );
      if (problem != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(problem)));
      }
      ref.invalidate(assetsProvider);
      ref.invalidate(netWorthProvider);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) _fail(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'Add what you own or owe',
    subtitle: 'You set the value; update it whenever it changes.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final k in AssetKind.values.where(_plainAssetKind))
              ChoiceChip(
                label: Text(
                  k == AssetKind.liability ? 'Loan or debt' : k.label,
                ),
                selected: _kind == k,
                onSelected: (_) => setState(() => _kind = k),
              ),
          ],
        ),
        const SizedBox(height: Space.lg),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            hintText: 'Name (optional), like "Marina apartment"',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          controller: _value,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: _kind == AssetKind.liability
                ? 'Amount owed'
                : 'Value today',
            prefixIcon: _kind == AssetKind.liability
                ? const CurrencyPrefix('AED')
                : HoldingCurrencyPrefix(
                    value: _currency,
                    onChanged: (c) => setState(() => _currency = c),
                  ),
            prefixIconConstraints: kCurrencyPrefixConstraints,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        HeldAtField(
          controller: _heldAt,
          hint: switch (_kind) {
            AssetKind.realEstate =>
              'Papers at, e.g. title deed in locker, agent, DLD',
            AssetKind.liability => 'Owed to, e.g. bank or person',
            AssetKind.gold => 'Kept at, e.g. bank locker, home safe',
            _ => 'Held at, e.g. bank or platform',
          },
        ),
        if (_kind == AssetKind.liability) ...[
          const SizedBox(height: Space.md),
          if (_showTerms)
            LoanTermsFields(_terms)
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('add_loan_terms'),
                onPressed: () => setState(() => _showTerms = true),
                child: const Text('Add rate, monthly payment and dates'),
              ),
            ),
        ],
        const SizedBox(height: Space.xl),
        PrimaryButton(
          label: 'Add',
          loading: _busy,
          onPressed: _parseAmount(_value.text) != null ? _save : null,
        ),
        if (_parseAmount(_value.text) != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            formatMoney(
              (_parseAmount(_value.text)! * 100).round(),
              _valueCurrency,
            ),
            style: context.tt.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    ),
  );
}

/// Edits or deletes something the user typed in: a manual asset, a loan or an
/// account balance. [onOwnership] adds a "Who owns this" link for households.
Future<void> showEditAssetSheet(
  BuildContext context,
  Asset asset, {
  VoidCallback? onOwnership,
}) => showPulseSheet<void>(
  context,
  builder: (_) => EditAssetSheet(asset, onOwnership: onOwnership),
);

/// Asks before deleting [asset]; returns true when it was deleted.
/// [title], [message], [confirm] and [done] (the note with Undo) replace the
/// wording for things that are not assets, like a spotted card.
Future<bool> confirmDeleteAsset(
  BuildContext context,
  WidgetRef ref,
  Asset asset, {
  String? title,
  String? message,
  String? confirm,
  String? done,
}) async {
  final sure = await confirmAction(
    context,
    title: title ?? 'Delete ${asset.name}?',
    message:
        message ??
        (asset.id.startsWith('account:')
            ? 'It is taken out of your total. Its transactions stay in Activity.'
            : 'It is taken out of your total.'),
    cancel: 'Keep',
    confirm: confirm ?? 'Delete',
    confirmKey: const Key('confirm_delete_asset'),
  );
  if (sure != true || !context.mounted) return false;
  final repo = ref.read(repositoryProvider);
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await repo.deleteAsset(asset.id);
    ref.invalidate(assetsProvider);
    ref.invalidate(netWorthProvider);
    if (asset.id.startsWith('account:')) invalidateWallet(ref);
  } on Object catch (e) {
    if (context.mounted) _fail(context, e);
    return false;
  }
  showRestoreSnack(
    messenger,
    done ?? '${asset.name} deleted',
    undo: () async {
      await repo.restoreAsset(asset.id);
      container
        ..invalidate(assetsProvider)
        ..invalidate(netWorthProvider);
      if (asset.id.startsWith('account:')) invalidateWalletIn(container);
    },
  );
  return true;
}

/// "X deleted · Undo": the note after something is taken out, whose Undo
/// puts it back. [messenger] is read before the sheet or page closes.
void showRestoreSnack(
  ScaffoldMessengerState? messenger,
  String message, {
  required Future<void> Function() undo,
}) {
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // An action would keep it up for good: let it go like any other.
        persist: false,
        content: Text(message),
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
}

class EditAssetSheet extends ConsumerStatefulWidget {
  const EditAssetSheet(this.asset, {super.key, this.onOwnership});
  final Asset asset;
  final VoidCallback? onOwnership;
  @override
  ConsumerState<EditAssetSheet> createState() => _EditAssetSheetState();
}

class _EditAssetSheetState extends ConsumerState<EditAssetSheet> {
  late final _name = TextEditingController(text: widget.asset.name);

  /// A holding kept in INR edits in INR: its original amount, not the AED
  /// it converts to (#543).
  late String _currency = widget.asset.originalCurrency ?? 'AED';
  late final _value = TextEditingController(
    text: _plain(
      widget.asset.originalMinor != null &&
              widget.asset.originalCurrency != null
          ? widget.asset.originalMinor! / 100
          : widget.asset.value,
    ),
  );
  bool _busy = false;

  /// A manual holding or an account balance (#632) can be in AED or INR; a
  /// loan is in AED.
  bool get _hasCurrency => !widget.asset.isLiability;

  bool get _isAccount => widget.asset.id.startsWith('account:');

  /// A loan's terms, once read (null for anything else).
  LoanTermsDraft? _terms;

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    if (widget.asset.isLiability) _loadTerms();
  }

  Future<void> _loadTerms() async {
    try {
      final d = await ref.read(repositoryProvider).loanDetails(widget.asset.id);
      if (d != null && mounted) setState(() => _terms = LoanTermsDraft(d));
    } on Object {
      // No terms to show; the name and amount still edit.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    _terms?.dispose();
    super.dispose();
  }

  bool get _valid =>
      _name.text.trim().isNotEmpty && _parseAmount(_value.text) != null;

  Future<void> _save() async {
    final terms = _terms;
    final problem = terms?.problem;
    if (problem != null) {
      _fail(context, ApiException(message: problem));
      return;
    }
    setState(() => _busy = true);
    try {
      final repo = ref.read(repositoryProvider);
      await repo.updateAsset(
        widget.asset.id,
        name: _name.text.trim(),
        value: _parseAmount(_value.text)!,
        currency: _hasCurrency ? _currency : 'AED',
      );
      if (_hasCurrency && !_isAccount) {
        await rememberHoldingCurrency(ref, _currency);
      }
      if (_isAccount) invalidateWallet(ref);
      if (terms != null) {
        await repo.saveLoanDetails(widget.asset.id, terms.toDetails());
      }
      ref.invalidate(assetsProvider);
      ref.invalidate(netWorthProvider);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) _fail(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    if (await confirmDeleteAsset(context, ref, widget.asset)) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final isAccount = widget.asset.id.startsWith('account:');
    final owed = widget.asset.isLiability;
    return SheetScaffold(
      title: 'Edit ${widget.asset.name}',
      subtitle: isAccount
          ? 'Set today\'s balance; it moves with your transactions from here.'
          : 'Update the value whenever it changes.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('edit_asset_name'),
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('edit_asset_value'),
            controller: _value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: owed
                  ? 'Amount owed'
                  : (isAccount ? 'Balance today' : 'Value today'),
              prefixIcon: _hasCurrency
                  ? HoldingCurrencyPrefix(
                      value: _currency,
                      onChanged: (c) => setState(() => _currency = c),
                    )
                  : const CurrencyPrefix('AED'),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (_terms != null) ...[
            const SizedBox(height: Space.lg),
            LoanTermsFields(_terms!),
          ],
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('edit_asset_save'),
            label: 'Save',
            loading: _busy,
            onPressed: _valid ? _save : null,
          ),
          const SizedBox(height: Space.sm),
          if (widget.onOwnership != null)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onOwnership!();
              },
              child: const Text('Who owns this'),
            ),
          TextButton(
            key: const Key('edit_asset_delete'),
            onPressed: _delete,
            child: Text('Delete', style: TextStyle(color: context.pc.negative)),
          ),
        ],
      ),
    );
  }
}

/// Change a card's last four digits, limit, statement day and due day. Empty
/// fields are filled from the next statement.
class EditCardSheet extends ConsumerStatefulWidget {
  const EditCardSheet({super.key, required this.card});
  final CreditCard card;
  @override
  ConsumerState<EditCardSheet> createState() => _EditCardSheetState();
}

/// What [EditCardSheet] pops with when the card was taken out of the wallet,
/// so the detail page behind it closes too.
const editCardRemoved = 'removed';

class _EditCardSheetState extends ConsumerState<EditCardSheet> {
  late final _nickname = TextEditingController(text: widget.card.nickname);
  late final _last4 = TextEditingController(
    text: widget.card.last4 == '----' ? '' : widget.card.last4,
  );
  late final _limit = TextEditingController(
    text: widget.card.limit > 0 ? widget.card.limit.toStringAsFixed(0) : '',
  );
  late final _statement = TextEditingController(
    text: widget.card.statementDay?.toString() ?? '',
  );
  late final _due = TextEditingController(
    text: widget.card.dueDay?.toString() ?? '',
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_nickname, _last4, _limit, _statement, _due]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _product => '${widget.card.issuer} ${widget.card.name}';

  Future<void> _remove() async {
    final sure = await confirmAction(
      context,
      title: 'Remove $_product?',
      message:
          'It leaves your wallet and its dues and rewards stop. Its payments '
          'stay in Activity.',
      cancel: 'Keep',
      confirm: 'Remove',
      confirmKey: const Key('confirm_remove_card'),
    );
    if (sure != true || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final id = widget.card.id;
    setState(() => _busy = true);
    try {
      await repo.removeCard(id);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ApiException
              ? e.message
              : 'That did not work. Try again.';
        });
      }
      return;
    }
    invalidateWallet(ref);
    if (mounted) Navigator.of(context).pop(editCardRemoved);
    showRestoreSnack(
      messenger,
      '$_product removed',
      undo: () async {
        await repo.restoreCard(id);
        invalidateWalletIn(container);
      },
    );
  }

  Future<void> _save() async {
    final digits = _last4.text.trim();
    if (digits.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(digits)) {
      setState(() => _error = 'Enter all four digits, or leave this empty.');
      return;
    }
    if ((_statement.text.trim().isNotEmpty &&
            _parseDay(_statement.text) == null) ||
        (_due.text.trim().isNotEmpty && _parseDay(_due.text) == null)) {
      setState(
        () => _error =
            'Statement day and due day are a day of the month, 1 to 31.',
      );
      return;
    }
    if (_limit.text.trim().isNotEmpty && _parseAmount(_limit.text) == null) {
      setState(() => _error = 'Enter the credit limit as a number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(repositoryProvider);
      await repo.updateCardDetails(
        widget.card.id,
        last4: digits,
        limit: _parseAmount(_limit.text),
        statementDay: _parseDay(_statement.text),
        dueDay: _parseDay(_due.text),
      );
      final nick = _nickname.text.trim();
      if (nick != (widget.card.nickname?.trim() ?? '')) {
        await repo.setCardNickname(widget.card.id, nick);
      }
      invalidateWallet(ref);
      final day = _parseDay(_due.text);
      if (mounted && day != null && day != widget.card.dueDay) {
        await confirmDueDays(context, ref, {widget.card.id});
      }
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted)
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'That did not work. Try again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'Edit ${widget.card.issuer} ${widget.card.name}',
    subtitle: 'Leave a field empty and your next statement will fill it.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('edit_card_nickname'),
          controller: _nickname,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(40)],
          decoration: InputDecoration(
            labelText: 'Your name for it (optional)',
            hintText: _product,
          ),
        ),
        const SizedBox(height: Space.md),
        if (widget.card.expiryLabel != null) ...[
          Text(
            'Expires ${widget.card.expiryLabel}',
            key: const Key('edit_card_expiry'),
            style: context.tt.bodyMedium,
          ),
          const SizedBox(height: Space.md),
        ],
        TextField(
          key: const Key('edit_card_last4'),
          controller: _last4,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          decoration: const InputDecoration(
            labelText: 'Last 4 digits',
            hintText: '1234',
          ),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const Key('edit_card_limit'),
          controller: _limit,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Credit limit',
            prefixIcon: CurrencyPrefix('AED'),
            prefixIconConstraints: kCurrencyPrefixConstraints,
          ),
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('edit_card_statement_day'),
                controller: _statement,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: const InputDecoration(
                  labelText: 'Statement day',
                  hintText: '1 to 31',
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: TextField(
                key: const Key('edit_card_due_day'),
                controller: _due,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: const InputDecoration(
                  labelText: 'Due day',
                  hintText: '1 to 31',
                ),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.md),
          Text(
            _error!,
            key: const Key('edit_card_error'),
            style: context.tt.bodyMedium?.copyWith(color: context.pc.negative),
          ),
        ],
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('edit_card_save'),
          label: 'Save',
          loading: _busy,
          onPressed: _save,
        ),
        const SizedBox(height: Space.sm),
        TextButton(
          key: const Key('edit_card_remove'),
          onPressed: _busy ? null : _remove,
          child: Text(
            'Remove card',
            style: TextStyle(color: context.pc.negative),
          ),
        ),
      ],
    ),
  );
}

/// What [EditAccountSheet] pops with when the account was deleted, so the
/// detail page behind it closes too.
const editAccountRemoved = 'removed';

/// Change an account's bank, kind and last four digits after it was added, or
/// delete it (with Undo). Its balance and name are edited from Wealth.
class EditAccountSheet extends ConsumerStatefulWidget {
  const EditAccountSheet({super.key, required this.account});
  final BankAccount account;
  @override
  ConsumerState<EditAccountSheet> createState() => _EditAccountSheetState();
}

class _EditAccountSheetState extends ConsumerState<EditAccountSheet> {
  late BankAccountKind _kind = widget.account.kind;
  late final _bank = TextEditingController(
    text: widget.account.kind == BankAccountKind.cash
        ? ''
        : widget.account.bank,
  );
  late final _last4 = TextEditingController(text: widget.account.last4 ?? '');

  /// The account's currency (#632). Changing it fixes the label: the
  /// balance keeps its number.
  late String _currency = widget.account.currency;
  bool _busy = false;
  String? _error;

  bool get _isCash => _kind == BankAccountKind.cash;

  @override
  void dispose() {
    _bank.dispose();
    _last4.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final digits = _last4.text.trim();
    if (!_isCash && digits.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(digits)) {
      setState(() => _error = 'Enter all four digits, or leave this empty.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(repositoryProvider)
          .updateBankAccount(
            widget.account.id,
            bank: _isCash ? '' : _bank.text.trim(),
            kind: _kind,
            last4: _isCash ? null : digits,
            currency: _currency == widget.account.currency ? null : _currency,
          );
      invalidateWallet(ref);
      ref.invalidate(assetsProvider);
      ref.invalidate(netWorthProvider);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'That did not work. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    final a = widget.account;
    final deleted = await confirmDeleteAsset(
      context,
      ref,
      Asset(
        id: 'account:${a.id}',
        name: a.label,
        kind: AssetKind.cash,
        value: a.balance,
        editable: true,
        originalMinor: (a.balance * 100).round(),
        originalCurrency: a.currency,
      ),
    );
    if (deleted) navigator.pop(editAccountRemoved);
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'Edit ${widget.account.label}',
    subtitle: 'Fix what Pulse or you got wrong. Its payments stay put.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<BankAccountKind>(
          key: const Key('edit_account_kind'),
          segments: const {
            BankAccountKind.current: 'Current',
            BankAccountKind.savings: 'Savings',
            BankAccountKind.wallet: 'Wallet',
            BankAccountKind.cash: 'Cash',
          },
          value: _kind,
          onChanged: (k) => setState(() => _kind = k),
        ),
        const SizedBox(height: Space.lg),
        if (!_isCash) ...[
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final b in _quickBanks)
                ChoiceChip(
                  label: Text(b),
                  selected: _bank.text == b,
                  onSelected: (_) => setState(() => _bank.text = b),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('edit_account_bank'),
            controller: _bank,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Bank or provider',
              hintText: 'Like Emirates NBD',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('edit_account_last4'),
            controller: _last4,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: const InputDecoration(
              labelText: 'Last 4 digits (optional, matches alerts)',
              hintText: '1234',
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
        ],
        const SizedBox(height: Space.lg),
        Text('Currency', style: context.tt.bodySmall),
        const SizedBox(height: Space.sm),
        Segmented<String>(
          key: const Key('edit_account_currency'),
          segments: const {'AED': 'Dirhams (AED)', 'INR': 'Rupees (₹)'},
          segmentKey: (c) => ValueKey('edit_account_currency_$c'),
          value: _currency,
          onChanged: (c) => setState(() => _currency = c),
        ),
        if (_currency != widget.account.currency) ...[
          const SizedBox(height: Space.sm),
          Text(
            'Only the label changes: '
            '${Money.fmt(widget.account.balance, widget.account.currency)} '
            'reads ${Money.fmt(widget.account.balance, _currency)}. '
            'Its payments keep their own currency.',
            key: const Key('edit_account_currency_note'),
            style: context.tt.bodySmall?.copyWith(color: context.pc.warning),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: Space.md),
          Text(
            _error!,
            key: const Key('edit_account_error'),
            style: context.tt.bodyMedium?.copyWith(color: context.pc.negative),
          ),
        ],
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('edit_account_save'),
          label: 'Save',
          loading: _busy,
          onPressed: _isCash || _bank.text.trim().isNotEmpty ? _save : null,
        ),
        const SizedBox(height: Space.sm),
        TextButton(
          key: const Key('edit_account_delete'),
          onPressed: _busy ? null : _delete,
          child: Text(
            'Delete account',
            style: TextStyle(color: context.pc.negative),
          ),
        ),
      ],
    ),
  );
}

/// Kinds the plain "add an asset" sheet offers. Funds have their own flow;
/// cars, bonds, retirement accounts and policy values have their own sheets
/// with details (#544, #546, #547, #550).
bool _plainAssetKind(AssetKind k) => !const {
  AssetKind.funds,
  AssetKind.vehicle,
  AssetKind.bonds,
  AssetKind.retirement,
  AssetKind.insuranceValue,
}.contains(k);
