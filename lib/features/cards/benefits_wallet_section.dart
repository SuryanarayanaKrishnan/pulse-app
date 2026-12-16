import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/benefits_wallet.dart';
import '../../core/source/payment_source.dart' show cardSourceName;
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/bank_mark.dart';
import '../../core/widgets/widgets.dart';
import '../../data/benefits_providers.dart';
import '../../data/providers.dart';

final _day = DateFormat('d MMM yyyy');

IconData benefitIcon(BenefitKind kind) => switch (kind) {
  BenefitKind.lounge => Icons.flight_takeoff_rounded,
  BenefitKind.voucher => Icons.confirmation_number_outlined,
  BenefitKind.cinema => Icons.movie_outlined,
  BenefitKind.golf => Icons.sports_golf_outlined,
  BenefitKind.valet => Icons.local_parking_outlined,
  BenefitKind.dining => Icons.restaurant_outlined,
  BenefitKind.insurance => Icons.shield_outlined,
  BenefitKind.points => Icons.stars_outlined,
  BenefitKind.cashback => Icons.savings_outlined,
  BenefitKind.welcome => Icons.card_giftcard_outlined,
  BenefitKind.deal => Icons.local_offer_outlined,
  BenefitKind.other => Icons.redeem_outlined,
};

/// The one-line status under a benefit: counts left, AED to unlock, or
/// expiry — only what is actually known.
String benefitStatus(BenefitItem b, DateTime now) {
  final parts = <String>[b.cardLabel];
  final left = b.countLeft;
  if (left != null) {
    parts.add(
      '$left of ${b.countTotal} left this ${b.countPeriod ?? 'period'}',
    );
  } else if (b.countTotal != null) {
    parts.add('${b.countTotal} per ${b.countPeriod ?? 'period'}');
  }
  final capLeft = b.capLeftMinor;
  if (capLeft != null) {
    parts.add(
      'AED ${(capLeft / 100).round()} of '
      'AED ${(b.capLimitMinor! / 100).round()} cap left',
    );
  }
  final spendLeft = b.spendLeftMinor;
  if (spendLeft != null && spendLeft > 0 && b.kind != BenefitKind.cashback) {
    parts.add('AED ${(spendLeft / 100).round()} more to unlock');
  }
  final days = b.daysLeft(now);
  if (days != null) {
    parts.add(
      days < 0
          ? 'expired'
          : days == 0
          ? 'expires today'
          : days == 1
          ? 'expires tomorrow'
          : 'expires in $days days',
    );
  }
  if (b.isStale(now)) parts.add('check with your bank');
  return parts.join(' · ');
}

/// Benefits wallet: everything the held cards give, in one place.
/// Ready to use and close to unlocking lead; lounge, vouchers and
/// points/cap get their own shelves; the full list groups by card
/// behind disclosure so the screen stays calm. With [cardKey] set it
/// shows one card's benefits (card detail).
class BenefitsWalletSection extends ConsumerWidget {
  const BenefitsWalletSection({super.key, this.cardKeys, this.cardLabel});

  /// Catalog/held-card ids to filter to; null = all cards.
  final Set<String>? cardKeys;
  final String? cardLabel;
  bool get _single => cardKeys != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(benefitsItemsProvider).value;
    if (items == null) return const SizedBox.shrink();
    final mine = [
      for (final b in items)
        if (!_single ||
            cardKeys!.contains(b.cardKey) ||
            b.cardLabel == cardLabel)
          b,
    ];
    final now = AppClock.now();
    final wallet = benefitsWallet(mine, now: now);
    if (wallet.isEmpty && _single) return const SizedBox.shrink();
    return Column(
      key: const Key('benefits_wallet_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          _single ? 'Benefits' : 'Benefits wallet',
          action: 'Add voucher',
          onAction: () => showAddBenefitSheet(context, ref),
        ),
        if (wallet.isEmpty)
          const EmptyState(
            icon: Icons.redeem_outlined,
            title: 'No benefits yet',
            message:
                'Lounge visits, vouchers and card perks will live here. '
                'Add a voucher you already have to start.',
          )
        else ...[
          // Use-it-or-lose-it leads, and its rows are not repeated in
          // Ready/Close below: one benefit, one row, calmest first read.
          if (wallet.expiringSoon.isNotEmpty) ...[
            const SectionHeader('Use it or lose it'),
            if (wallet.valueAtRiskMinor > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.xs,
                ),
                child: Text(
                  'At least AED ${(wallet.valueAtRiskMinor / 100).round()} '
                  'of known value expires in the next $expiringSoonDays days.',
                  style: context.tt.bodySmall?.copyWith(
                    color: context.pc.warning,
                  ),
                ),
              ),
            _rows(context, ref, wallet.expiringSoon.take(5).toList(), now),
          ],
          if (wallet.ready
              .where((b) => !wallet.expiringSoon.contains(b))
              .isNotEmpty) ...[
            const SectionHeader('Ready to use'),
            _rows(
              context,
              ref,
              wallet.ready
                  .where((b) => !wallet.expiringSoon.contains(b))
                  .take(5)
                  .toList(),
              now,
            ),
          ],
          if (wallet.close
              .where((b) => !wallet.expiringSoon.contains(b))
              .isNotEmpty) ...[
            const SectionHeader('Close to unlocking'),
            _rows(
              context,
              ref,
              wallet.close
                  .where((b) => !wallet.expiringSoon.contains(b))
                  .take(5)
                  .toList(),
              now,
            ),
          ],
          // Kind shelves show what the lead shelves did not — the same
          // row twice is clutter, not a wallet.
          if (!_single &&
              wallet.lounge.where((b) => !_shown(wallet, b)).isNotEmpty) ...[
            const SectionHeader('Lounge'),
            _rows(
              context,
              ref,
              wallet.lounge.where((b) => !_shown(wallet, b)).toList(),
              now,
            ),
          ],
          if (!_single &&
              wallet.vouchers.where((b) => !_shown(wallet, b)).isNotEmpty) ...[
            const SectionHeader('Vouchers'),
            _rows(
              context,
              ref,
              wallet.vouchers.where((b) => !_shown(wallet, b)).toList(),
              now,
            ),
          ],
          if (wallet.pointsAndCashback
              .where((b) => !_shown(wallet, b))
              .isNotEmpty) ...[
            const SectionHeader('Points and cashback cap'),
            _rows(
              context,
              ref,
              wallet.pointsAndCashback
                  .where((b) => !_shown(wallet, b))
                  .take(5)
                  .toList(),
              now,
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: DisclosureSection(
              title: 'All benefits by card',
              summary: [
                for (final e in wallet.byCard.entries)
                  '${e.key} ${e.value.length}',
              ].join(' · '),
              children: [
                for (final e in wallet.byCard.entries) ...[
                  SectionHeader(e.key),
                  _rows(context, ref, e.value, now),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Already rendered in a lead shelf (expiring / ready / close, as
  /// actually shown after their take(5) caps).
  bool _shown(BenefitsWallet wallet, BenefitItem b) =>
      wallet.expiringSoon.take(5).any((x) => x.id == b.id) ||
      wallet.ready
          .where((x) => !wallet.expiringSoon.contains(x))
          .take(5)
          .any((x) => x.id == b.id) ||
      wallet.close
          .where((x) => !wallet.expiringSoon.contains(x))
          .take(5)
          .any((x) => x.id == b.id);

  Widget _rows(
    BuildContext context,
    WidgetRef ref,
    List<BenefitItem> items,
    DateTime now,
  ) {
    final c = context.pc;
    return RowGroup(
      indent: ListRow.leadingInset,
      children: [
        for (final b in items)
          ListRow(
            key: Key('benefit-${b.id}'),
            leading: BankPlate(issuer: b.cardLabel, height: 26),
            title: b.title,
            subtitle: benefitStatus(b, now),
            subtitleColor:
                (b.daysLeft(now) != null && b.daysLeft(now)! <= 7) ||
                    b.state(now) == BenefitState.close ||
                    (b.isCap && (b.progress ?? 0) >= 0.85)
                ? c.warning
                : null,
            trailing: b.progress == null
                ? null
                : SizedBox(
                    width: 44,
                    child: LinearProgressIndicator(
                      value: b.progress,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
            chevron: true,
            onTap: () => showBenefitSheet(context, ref, b),
          ),
      ],
    );
  }
}

/// Detail sheet: the bank's own words, conditions, code, source and
/// check date — plus edit/hide for anything the user owns or corrects.
Future<void> showBenefitSheet(
  BuildContext context,
  WidgetRef ref,
  BenefitItem b,
) {
  final now = AppClock.now();
  return showPulseSheet<void>(
    context,
    builder: (sheetContext) {
      final c = sheetContext.pc;
      return SheetScaffold(
        title: b.title,
        subtitle: benefitStatus(b, now),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (b.detail.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: Text(b.detail, style: sheetContext.tt.bodyLarge),
              ),
            if (b.conditions != null && b.conditions!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  0,
                ),
                child: Text(
                  b.conditions!,
                  style: sheetContext.tt.bodySmall!.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ),
            if (b.code != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: SelectableText(
                  b.code!,
                  style: sheetContext.tt.headlineSmall,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.md,
                Space.gutter,
                0,
              ),
              child: Text(
                switch (b.source) {
                  BenefitSource.catalog =>
                    b.checkedOn == null
                        ? 'From the card catalog, not checked against the '
                              'bank yet. Confirm before you rely on it.'
                        : 'From the card catalog, checked '
                              '${_day.format(b.checkedOn!)}'
                              '${b.isStale(now) ? ' — worth re-checking with your bank.' : '.'}',
                  BenefitSource.user => 'Added by you.',
                  BenefitSource.derived => 'Worked out from this card.',
                },
                style: sheetContext.tt.bodySmall!.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: Space.lg),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      label: b.source == BenefitSource.user
                          ? 'Edit'
                          : 'Correct this',
                      secondary: true,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        showAddBenefitSheet(context, ref, existing: b);
                      },
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: PrimaryButton(
                      label: b.source == BenefitSource.user ? 'Delete' : 'Hide',
                      secondary: true,
                      destructive: true,
                      onPressed: () async {
                        final notifier = ref.read(
                          userBenefitsProvider.notifier,
                        );
                        if (b.source == BenefitSource.user &&
                            !b.id.contains(':')) {
                          await notifier.remove(b.id);
                        } else {
                          await notifier.save(
                            BenefitItem.fromJson({
                              ...b.toJson(),
                              'hidden': true,
                            })!,
                          );
                        }
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.lg),
          ],
        ),
      );
    },
  );
}

/// Add or edit a voucher/benefit by hand. Editing a catalog entry saves
/// a user override with the same id, so the correction wins everywhere.
Future<void> showAddBenefitSheet(
  BuildContext context,
  WidgetRef ref, {
  BenefitItem? existing,
}) {
  final cards = ref.read(myCardsProvider).value ?? const [];
  return showPulseSheet<void>(
    context,
    builder: (_) => _BenefitForm(
      existing: existing,
      cardLabels: [for (final k in cards) cardSourceName(k)],
    ),
  );
}

class _BenefitForm extends ConsumerStatefulWidget {
  const _BenefitForm({this.existing, required this.cardLabels});
  final BenefitItem? existing;
  final List<String> cardLabels;
  @override
  ConsumerState<_BenefitForm> createState() => _BenefitFormState();
}

class _BenefitFormState extends ConsumerState<_BenefitForm> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late final _detail = TextEditingController(text: widget.existing?.detail);
  late final _code = TextEditingController(text: widget.existing?.code);
  late String _cardLabel =
      widget.existing?.cardLabel ??
      (widget.cardLabels.isEmpty ? '' : widget.cardLabels.first);
  DateTime? _expires;

  @override
  void initState() {
    super.initState();
    _expires = widget.existing?.expiresOn;
  }

  @override
  void dispose() {
    _title.dispose();
    _detail.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return SheetScaffold(
      title: existing == null ? 'Add a voucher' : 'Edit benefit',
      subtitle: 'It stays on this phone, with an expiry reminder.',
      footer: PrimaryButton(
        label: 'Save',
        onPressed: _title.text.trim().isEmpty
            ? null
            : () async {
                final item = BenefitItem(
                  id:
                      existing?.id ??
                      'user-${AppClock.now().microsecondsSinceEpoch}',
                  cardKey: existing?.cardKey ?? '',
                  cardLabel: _cardLabel,
                  kind: existing?.kind ?? BenefitKind.voucher,
                  title: _title.text.trim(),
                  detail: _detail.text.trim(),
                  source: BenefitSource.user,
                  countTotal: existing?.countTotal,
                  countUsed: existing?.countUsed,
                  countPeriod: existing?.countPeriod,
                  code: _code.text.trim().isEmpty ? null : _code.text.trim(),
                  expiresOn: _expires,
                );
                await ref.read(userBenefitsProvider.notifier).save(item);
                if (context.mounted) Navigator.of(context).pop();
              },
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('benefit-title'),
              controller: _title,
              decoration: const InputDecoration(labelText: 'What is it?'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _detail,
              decoration: const InputDecoration(
                labelText: 'Details (optional)',
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _code,
              decoration: const InputDecoration(
                labelText: 'Voucher code (optional)',
              ),
            ),
            if (widget.cardLabels.length > 1) ...[
              const SizedBox(height: Space.md),
              DropdownButtonFormField<String>(
                initialValue: _cardLabel.isEmpty ? null : _cardLabel,
                decoration: const InputDecoration(labelText: 'Card'),
                items: [
                  for (final label in widget.cardLabels)
                    DropdownMenuItem(value: label, child: Text(label)),
                ],
                onChanged: (v) => setState(() => _cardLabel = v ?? ''),
              ),
            ],
            const SizedBox(height: Space.md),
            ListRow(
              title: 'Expires',
              subtitle: _expires == null
                  ? 'No expiry set'
                  : _day.format(_expires!),
              chevron: true,
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _expires ?? AppClock.now(),
                  firstDate: AppClock.now().subtract(const Duration(days: 365)),
                  lastDate: AppClock.now().add(const Duration(days: 3650)),
                );
                if (picked != null) setState(() => _expires = picked);
              },
            ),
            const SizedBox(height: Space.lg),
          ],
        ),
      ),
    );
  }
}
