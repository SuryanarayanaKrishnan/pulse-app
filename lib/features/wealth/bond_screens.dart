/// Bonds on the Wealth tab (#546): corporate bonds and NCDs, sukuk,
/// government bonds and gold bonds, with coupons, maturity, accrued interest
/// and yield. Everything is worked out and kept on this phone.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/utils/app_clock.dart';
import '../../core/engine/holdings/bonds.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import 'bond_providers.dart';
import 'wealth_icons.dart';
import 'wealth_widgets.dart';

/// "AED 1,234" or "INR 1,234.50".
String bondMoney(String currency, int minor, {bool decimals = false}) =>
    '$currency ${Money.number(minor / 100, decimals: decimals)}';

String bondTypeLabel(BondType t) => switch (t) {
  BondType.corporate => 'Corporate or NCD',
  BondType.sukuk => 'Sukuk',
  BondType.government => 'Government',
  BondType.goldLinked => 'Gold bond',
};

String couponsLabel(int perYear) => switch (perYear) {
  0 => 'No coupons',
  1 => 'Yearly',
  2 => 'Twice a year',
  4 => 'Every quarter',
  12 => 'Monthly',
  _ => '$perYear a year',
};

const _couponChoices = [1, 2, 4, 12, 0];
const _currencies = ['AED', 'INR'];

String _pct(double p) {
  final s = p.toStringAsFixed(2);
  return '${s.endsWith('.00') ? s.substring(0, s.length - 3) : s}%';
}

void _openDetail(BuildContext context, String id) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => BondDetailScreen(holdingId: id)),
);

Future<void> _openSheet(BuildContext context, {BondView? initial}) =>
    showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => AddBondSheet(initial: initial),
    );

Future<bool> _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  BondView b,
) async {
  final ok = await confirmAction(
    context,
    title: 'Delete ${b.name}?',
    message: 'Its details and maturity reminder are removed from this phone.',
    confirm: 'Delete',
  );
  if (ok != true) return false;
  await ref.read(bondServiceProvider).delete(b.id);
  invalidateBonds(ref);
  return true;
}

/// The Bonds block on Wealth: each bond's value and next coupon, Add, and a
/// short explanation when there are none yet.
class BondSection extends ConsumerWidget {
  const BondSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final list = ref.watch(bondsProvider).value ?? const <BondView>[];
    final header = SectionHeader(
      'Bonds',
      action: 'Add',
      onAction: () => _openSheet(context),
    );
    if (list.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Add a corporate bond, NCD, sukuk, government or gold bond. '
              'Pulse works out its coupons, interest earned and maturity, on this phone.',
              key: const Key('bond-empty'),
              style: context.tt.bodySmall,
            ),
          ),
        ],
      );
    }
    final totals = <String, int>{};
    for (final b in list) {
      totals[b.currency] = (totals[b.currency] ?? 0) + b.valueMinor;
    }
    // Held in more than the home currency: the total in it as well (#582).
    final home = ref.watch(homeMoneyProvider);
    String? inHome;
    if (totals.keys.any((k) => k.toUpperCase() != home.code)) {
      var sum = 0;
      for (final e in totals.entries) {
        final m = home.minorFrom(e.value, e.key);
        if (m == null) {
          sum = -1;
          break;
        }
        sum += m;
      }
      if (sum >= 0) inHome = 'about ${home.fmtMinor(sum, decimals: false)}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        RowGroup(
          children: [
            for (final b in list)
              Dismissible(
                key: Key('bond-swipe-${b.id}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: c.negative,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: Space.gutter),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.white,
                  ),
                ),
                confirmDismiss: (_) => _confirmDelete(context, ref, b),
                child: _BondRow(
                  key: Key('bond-row-${b.id}'),
                  title: b.name,
                  subtitle: _rowSubtitle(b),
                  amount: bondMoney(b.currency, b.valueMinor),
                  onTap: () => _openDetail(context, b.id),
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
            '${list.length} ${list.length == 1 ? 'bond' : 'bonds'} · '
            '${[for (final e in totals.entries) bondMoney(e.key, e.value)].join(' + ')}'
            '${inHome == null ? '' : ' · $inHome'}',
            style: context.tt.bodySmall,
          ),
        ),
      ],
    );
  }

  static String _rowSubtitle(BondView b) {
    final rate = _pct(b.meta.couponRateBps / 100);
    if (b.matured) return 'Matured ${formatDate(b.meta.maturesOn)}';
    final next = b.nextCouponOn;
    final amount = b.nextCouponMinor;
    if (next != null && amount != null && amount > 0) {
      return '$rate · Next coupon ${formatDate(next)}, ${bondMoney(b.currency, amount)}';
    }
    return '${b.meta.couponsPerYear == 0 ? 'No coupons' : rate} · '
        'Matures ${formatDate(b.meta.maturesOn)}';
  }
}

/// A bond on the Bonds page. The value sits on the right like any row, but
/// when it is too wide (a 13 digit amount) it moves under the subtitle, as
/// rows do at large text, so it never squeezes the next coupon line until
/// it is cut (#616).
class _BondRow extends StatelessWidget {
  const _BondRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.onTap,
  });
  final String title, subtitle, amount;
  final VoidCallback onTap;

  /// Share of the row's width the value may take on the right.
  static const _maxShare = 0.28;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final style = PulseTheme.amount(c.textPrimary, size: 15);
    final value = Text(amount, style: style);
    return LayoutBuilder(
      builder: (context, box) {
        final tp = TextPainter(
          text: TextSpan(text: amount, style: style),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final wide = tp.width > box.maxWidth * _maxShare;
        tp.dispose();
        if (!wide) {
          return ListRow(
            leading: const WealthIcon(WealthKind.bond),
            title: title,
            subtitle: subtitle,
            chevron: true,
            stackTrailingOnLargeText: true,
            onTap: onTap,
            trailing: value,
          );
        }
        final large = context.largeText;
        return Pressable(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Row(
                children: [
                  const WealthIcon(WealthKind.bond),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: context.tt.bodyLarge,
                          maxLines: large ? null : 2,
                          overflow: large
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: context.tt.bodySmall,
                          maxLines: large ? null : 3,
                          overflow: large
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: Space.xs),
                        // Still shrinks rather than overflow on a tiny
                        // screen.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: value,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: c.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Add or edit a bond. The required details come first; the rest sit under
/// More details.
class AddBondSheet extends ConsumerStatefulWidget {
  const AddBondSheet({super.key, this.initial});
  final BondView? initial;

  @override
  ConsumerState<AddBondSheet> createState() => _AddBondSheetState();
}

class _AddBondSheetState extends ConsumerState<AddBondSheet> {
  BondMeta? get _m => widget.initial?.meta;

  static String _num(num? v) {
    if (v == null) return '';
    final d = v.toDouble();
    return d == d.roundToDouble()
        ? d.toStringAsFixed(0)
        : fmtNum(d, maxDecimals: 4).replaceAll(',', '');
  }

  static String _minor(int? v) => v == null ? '' : _num(v / 100);

  late final _issuer = TextEditingController(text: widget.initial?.name);
  late final _face = TextEditingController(text: _minor(_m?.faceValueMinor));
  late final _units = TextEditingController(text: _num(_m?.units));
  late final _rate = TextEditingController(
    text: _m == null ? '' : _num(_m!.couponRateBps / 100),
  );
  late final _isin = TextEditingController(text: _m?.isin);
  late final _price = TextEditingController(
    text: _minor(_m?.purchasePriceMinor),
  );
  late final _market = TextEditingController(
    text: _minor(_m?.marketPriceMinor),
  );
  late final _grams = TextEditingController(text: _num(_m?.gramsPerUnit));
  late BondType _type = _m?.type ?? BondType.corporate;
  late int _perYear = _m?.couponsPerYear ?? 1;
  late CalDate? _matures = _m?.maturesOn;
  late CalDate? _issued = _m?.issuedOn;
  late CalDate? _bought = _m?.purchasedOn;
  late String _currency = widget.initial?.currency ?? 'AED';
  late bool _remind = widget.initial?.remindMaturity ?? true;
  late bool _more =
      _m != null &&
      (_m!.isin.isNotEmpty ||
          _m!.issuedOn != null ||
          _m!.purchasePriceMinor != null ||
          _m!.marketPriceMinor != null ||
          _m!.gramsPerUnit != null);
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [
      _issuer,
      _face,
      _units,
      _rate,
      _isin,
      _price,
      _market,
      _grams,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _positive(TextEditingController c) {
    final v = parseNumber(c.text);
    return v == null || v <= 0 ? null : v;
  }

  /// A positive amount no bigger than a money field takes (#611).
  double? _money(TextEditingController c) {
    final v = _positive(c);
    return v == null || v > maxMoneyMajor ? null : v;
  }

  int? get _faceMinor {
    final v = _money(_face);
    return v == null ? null : (v * 100).round();
  }

  int? get _rateBps {
    final t = _rate.text.trim();
    if (t.isEmpty) return _perYear == 0 ? 0 : null;
    final v = parseNumber(t.replaceAll('%', ''));
    if (v == null || v < 0 || v > 100) return null;
    return (v * 100).round();
  }

  bool _moneyTooBig(TextEditingController c) =>
      moneyTooBigError(c.text) != null;

  bool get _datesOk {
    final m = _matures;
    if (m == null) return false;
    if (_issued != null && _issued! >= m) return false;
    return true;
  }

  BondMeta? get _meta {
    final face = _faceMinor, units = _positive(_units), bps = _rateBps;
    if (face == null || units == null || bps == null || !_datesOk) {
      return null;
    }
    if (_perYear > 0 && bps <= 0) return null;
    // The whole holding must still be an amount the app can store.
    if (face / 100 * units > maxMoneyMajor) return null;
    if (_moneyTooBig(_price) || _moneyTooBig(_market)) return null;
    final price = _positive(_price), market = _positive(_market);
    return BondMeta(
      type: _type,
      issuer: _issuer.text.trim(),
      isin: _isin.text.trim().toUpperCase(),
      faceValueMinor: face,
      units: units,
      couponRateBps: _perYear == 0 ? 0 : bps,
      couponsPerYear: _perYear,
      issuedOn: _issued,
      maturesOn: _matures!,
      purchasePriceMinor: price == null ? null : (price * 100).round(),
      purchasedOn: _bought,
      marketPriceMinor: market == null ? null : (market * 100).round(),
      gramsPerUnit: _type == BondType.goldLinked ? _positive(_grams) : null,
    );
  }

  bool get _valid => _issuer.text.trim().isNotEmpty && _meta != null;

  double? _gold() =>
      bondGoldPerGram(ref.read(priceBookProvider).value, _currency);

  Future<void> _save() async {
    final meta = _meta;
    if (meta == null || !_valid) return;
    setState(() => _busy = true);
    try {
      final svc = ref.read(bondServiceProvider);
      if (_remind) await svc.requestReminderPermission();
      final old = widget.initial?.holding;
      await svc.save(
        id: old?.id ?? '',
        name: _issuer.text,
        currency: _currency,
        meta: meta,
        remindMaturity: _remind,
        goldPerGram: _gold(),
        owner: old?.owner ?? 'me',
        isPrivate: old?.isPrivate ?? false,
      );
      invalidateBonds(ref);
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That did not save. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    String key,
    TextEditingController c,
    String hint, {
    bool money = false,
    String? suffix,
    bool text = false,
  }) => TextField(
    key: Key(key),
    controller: c,
    keyboardType: text
        ? TextInputType.text
        : const TextInputType.numberWithOptions(decimal: true),
    textCapitalization: text
        ? TextCapitalization.words
        : TextCapitalization.none,
    decoration: InputDecoration(
      hintText: hint,
      suffixText: suffix,
      prefixIcon: money ? CurrencyPrefix(_currency) : null,
      prefixIconConstraints: money ? kCurrencyPrefixConstraints : null,
      errorText: money ? moneyTooBigError(c.text) : null,
      errorMaxLines: 2,
    ),
    onChanged: (_) => setState(() {}),
  );

  Widget _dateButton(
    String key,
    String empty,
    CalDate? value,
    ValueChanged<CalDate?> set, {
    bool future = false,
    bool clearable = true,
  }) => Row(
    children: [
      Expanded(
        child: PrimaryButton(
          key: Key(key),
          label: value == null ? empty : '$empty: ${formatDate(value)}',
          icon: Icons.event_outlined,
          secondary: true,
          onPressed: () async {
            final d = await pickDate(context, initial: value, future: future);
            if (d != null) set(d);
          },
        ),
      ),
      if (clearable && value != null) ...[
        const SizedBox(width: Space.sm),
        IconButton(
          tooltip: 'Clear date',
          onPressed: () => set(null),
          icon: Icon(Icons.close_rounded, color: context.pc.textTertiary),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final editing = widget.initial != null;
    ref.watch(priceBookProvider);
    final meta = _meta;
    final today = toDubaiDate(AppClock.now());
    final value = meta == null
        ? null
        : bondValueMinor(meta, today, gold24PerGram: _gold());
    final issueAfterMaturity =
        _matures != null && _issued != null && _issued! >= _matures!;
    return SheetScaffold(
      title: editing ? 'Edit bond' : 'Add a bond',
      subtitle: 'Coupons, interest and maturity are worked out on this phone.',
      footer: PrimaryButton(
        key: const Key('bond-save'),
        label: editing ? 'Save changes' : 'Add bond',
        loading: _busy,
        onPressed: _valid ? _save : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('Type'),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final t in BondType.values)
                Pill(
                  bondTypeLabel(t),
                  selected: _type == t,
                  onTap: () => setState(() {
                    _type = t;
                    if (t == BondType.goldLinked && _grams.text.isEmpty) {
                      _grams.text = '1';
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: Space.lg),
          _field(
            'bond-issuer',
            _issuer,
            'Issuer, like "Example Finance"',
            text: true,
          ),
          const SizedBox(height: Space.md),
          _field('bond-face', _face, 'Face value of one unit', money: true),
          const SizedBox(height: Space.md),
          _field('bond-units', _units, 'Units you hold'),
          const FieldLabel('Coupons'),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final n in _couponChoices)
                Pill(
                  couponsLabel(n),
                  selected: _perYear == n,
                  onTap: () => setState(() => _perYear = n),
                ),
            ],
          ),
          if (_perYear > 0) ...[
            const SizedBox(height: Space.md),
            _field('bond-rate', _rate, 'Coupon rate a year', suffix: '%'),
          ],
          const SizedBox(height: Space.md),
          _dateButton(
            'bond-maturity',
            'Maturity date',
            _matures,
            (d) => setState(() => _matures = d),
            future: true,
            clearable: false,
          ),
          if (issueAfterMaturity)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Text(
                'The issue date has to be before the maturity date.',
                style: context.tt.bodySmall!.copyWith(color: c.negative),
              ),
            ),
          const SizedBox(height: Space.md),
          _Preview(
            currency: _currency,
            valueMinor: value,
            meta: meta,
            today: today,
          ),
          const SizedBox(height: Space.sm),
          InkWell(
            key: const Key('bond-more'),
            onTap: () => setState(() => _more = !_more),
            borderRadius: BorderRadius.circular(Radii.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Row(
                children: [
                  Expanded(
                    child: Text('More details', style: context.tt.labelLarge),
                  ),
                  Icon(
                    _more
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: c.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_more) ...[
            const FieldLabel('Currency'),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final cur in _currencies)
                  Pill(
                    cur,
                    selected: _currency == cur,
                    onTap: () => setState(() => _currency = cur),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            _field('bond-isin', _isin, 'ISIN (optional)', text: true),
            const SizedBox(height: Space.md),
            _dateButton(
              'bond-issued',
              'Issue date',
              _issued,
              (d) => setState(() => _issued = d),
            ),
            const SizedBox(height: Space.md),
            _field(
              'bond-price',
              _price,
              'Price you paid for one unit',
              money: true,
            ),
            const SizedBox(height: Space.md),
            _dateButton(
              'bond-bought',
              'Purchase date',
              _bought,
              (d) => setState(() => _bought = d),
            ),
            const SizedBox(height: Space.md),
            _field(
              'bond-market',
              _market,
              'Market price of one unit today',
              money: true,
            ),
            if (_type == BondType.goldLinked) ...[
              const SizedBox(height: Space.md),
              _field('bond-grams', _grams, 'Gold in one unit', suffix: 'g'),
            ],
            const SizedBox(height: Space.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Remind me a week before it matures',
                    style: context.tt.bodyMedium,
                  ),
                ),
                Switch.adaptive(
                  key: const Key('bond-remind'),
                  value: _remind,
                  onChanged: (v) => setState(() => _remind = v),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.currency,
    required this.valueMinor,
    required this.meta,
    required this.today,
  });
  final String currency;
  final int? valueMinor;
  final BondMeta? meta;
  final CalDate today;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final m = meta;
    final next = m == null ? null : nextCoupon(m, today);
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Worth today', style: context.tt.labelMedium),
          const SizedBox(height: Space.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valueMinor == null ? 'Not yet' : bondMoney(currency, valueMinor!),
              key: const Key('bond-preview-value'),
              style: PulseTheme.amount(c.textPrimary, size: 24),
            ),
          ),
          const SizedBox(height: Space.xs),
          Text(
            m == null
                ? 'Fill in the details above to see its value and coupons.'
                : next == null
                ? 'Matures ${formatDate(m.maturesOn)}.'
                : 'Next coupon ${formatDate(next)}: ${bondMoney(currency, couponOnMinor(m, next))}.',
            style: context.tt.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// One bond: value with interest earned, coupons ahead, yield and details.
class BondDetailScreen extends ConsumerWidget {
  const BondDetailScreen({super.key, required this.holdingId});
  final String holdingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(bondsProvider);
    final view = list.value?.where((b) => b.id == holdingId).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const WealthIcon(WealthKind.bond, size: 28),
            const SizedBox(width: Space.sm),
            Flexible(
              child: Text(view?.name ?? '', overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (view != null)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _openSheet(context, initial: view),
            ),
        ],
      ),
      body: view == null
          ? (list.isLoading
                ? const SkeletonList(rows: 4)
                : const EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'Bond not found',
                    message: 'It may have been deleted.',
                  ))
          : _BondDetailBody(view),
    );
  }
}

class _BondDetailBody extends ConsumerWidget {
  const _BondDetailBody(this.b);
  final BondView b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final m = b.meta;
    String money(int v, {bool decimals = false}) =>
        bondMoney(b.currency, v, decimals: decimals);
    final caption = b.matured
        ? 'Matured on ${formatDate(m.maturesOn)} and paid back.'
        : b.accruedMinor > 0
        ? 'Includes ${money(b.accruedMinor, decimals: true)} of interest earned since the last coupon.'
        : null;
    final coupons = b.matured ? const <(CalDate, int)>[] : b.nextYearCoupons;
    final ytm = b.ytm;
    return ListView(
      padding: const EdgeInsets.only(bottom: 60),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Worth today', style: context.tt.bodyMedium),
              const SizedBox(height: Space.xs),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  money(b.valueMinor),
                  key: const Key('bond-detail-value'),
                  style: PulseTheme.amount(c.textPrimary, size: 32),
                ),
              ),
              if (caption != null) ...[
                const SizedBox(height: Space.xs),
                Text(caption, style: context.tt.bodySmall),
              ],
              if (m.type == BondType.goldLinked) ...[
                const SizedBox(height: Space.xs),
                Text(
                  b.goldPriced
                      ? 'Gold: ${fmtNum(m.units * m.gramsPerUnit!, maxDecimals: 2)} g at '
                            '${b.currency} ${Money.number(b.goldPerGram!, decimals: true)} per gram of 24K.'
                      : 'No gold price yet, so it is shown at face value.',
                  style: context.tt.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (!b.matured) ...[
          const SectionHeader('Coupons'),
          RowGroup(
            children: [
              if (b.nextCouponOn != null)
                _kv(
                  context,
                  'Next coupon',
                  '${formatDate(b.nextCouponOn!)} · ${money(b.nextCouponMinor ?? 0)}',
                  key: const Key('bond-next-coupon'),
                ),
              _kv(
                context,
                'Interest still to come',
                money(b.incomeLeftMinor),
                key: const Key('bond-income-left'),
              ),
              if (ytm != null)
                _kv(
                  context,
                  'Yield to maturity',
                  _pct(ytm),
                  key: const Key('bond-ytm'),
                ),
              _kv(context, 'Paid back at maturity', money(_faceTotal(m))),
            ],
          ),
          if (coupons.isNotEmpty) ...[
            const SectionHeader('Next 12 months'),
            RowGroup(
              children: [
                for (final (d, amount) in coupons)
                  _kv(context, formatDate(d), money(amount)),
              ],
            ),
          ],
        ],
        const SectionHeader('Details'),
        RowGroup(
          children: [
            _kv(context, 'Type', bondTypeLabel(m.type)),
            if (m.isin.isNotEmpty) _kv(context, 'ISIN', m.isin),
            _kv(context, 'Face value', money(m.faceValueMinor)),
            _kv(context, 'Units', fmtNum(m.units)),
            if (m.couponsPerYear > 0)
              _kv(context, 'Coupon rate', _pct(m.couponRateBps / 100)),
            _kv(context, 'Coupons', couponsLabel(m.couponsPerYear)),
            if (m.issuedOn != null)
              _kv(context, 'Issued', formatDate(m.issuedOn!)),
            _kv(context, 'Matures', formatDate(m.maturesOn)),
            if (m.purchasePriceMinor != null)
              _kv(
                context,
                'Paid for one unit',
                money(m.purchasePriceMinor!, decimals: true),
              ),
            if (m.purchasedOn != null)
              _kv(context, 'Bought', formatDate(m.purchasedOn!)),
            if (m.marketPriceMinor != null)
              _kv(
                context,
                'Market price of one unit',
                money(m.marketPriceMinor!, decimals: true),
              ),
            if (m.gramsPerUnit != null)
              _kv(context, 'Gold in one unit', '${fmtNum(m.gramsPerUnit!)} g'),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.md,
            Space.gutter,
            0,
          ),
          child: Text(
            'Interest earned is an estimate on a 30/360 day count, so your '
            'statement may differ slightly. Coupon dates count back from the maturity date.',
            style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
          ),
        ),
        const SizedBox(height: Space.xl),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: PrimaryButton(
            key: const Key('bond-delete'),
            label: 'Delete this bond',
            destructive: true,
            secondary: true,
            onPressed: () async {
              final done = await _confirmDelete(context, ref, b);
              if (done && context.mounted) Navigator.of(context).maybePop();
            },
          ),
        ),
      ],
    );
  }

  static int _faceTotal(BondMeta m) => (m.faceValueMinor * m.units).round();

  Widget _kv(BuildContext context, String k, String v, {Key? key}) => ListRow(
    key: key,
    dense: true,
    title: k,
    stackTrailingOnLargeText: true,
    trailing: Text(
      v,
      style: PulseTheme.amount(context.pc.textPrimary, size: 15),
    ),
  );
}
