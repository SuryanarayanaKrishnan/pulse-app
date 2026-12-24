import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/habit_model.dart';
import '../../core/engine/superapps.dart';
import '../../core/learning/learning_controller.dart';
import '../../data/learning_hooks.dart';
import '../../data/providers.dart';

import '../../core/source/payment_source_provider.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import 'payment_amount.dart';

/// One transaction row: category glyph, merchant, category and source.
class TxTile extends ConsumerWidget {
  const TxTile(
    this.tx, {
    super.key,
    this.onTap,
    this.onLongPress,
    this.selected,
    this.inCurrency,
  });
  final Transaction tx;
  final VoidCallback? onTap;

  /// Shows the amount as charged when that is in this currency: an account
  /// kept in rupees lists its payments in rupees whatever the home currency
  /// (#632). Null: as every other list shows it.
  final String? inCurrency;

  /// Starts picking several payments (Activity).
  final VoidCallback? onLongPress;

  /// Null outside picking; true/false shows a tick in place of the icon.
  final bool? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final plain = _row(
      context,
      c,
      selected == null ? null : sourceOfTx(ref, tx).label,
    );
    final row = onLongPress == null
        ? plain
        : GestureDetector(onLongPress: onLongPress, child: plain);
    final sa = superAppFor(tx.merchant);
    final chips = selected == null && tx.guess && !tx.reviewed && sa != null
        ? chipsFor(
            tx.merchant,
            ranked: [
              for (final g
                  in ref
                      .read(merchantMemoryProvider)
                      .habits
                      .rank(
                        sa.key,
                        (tx.amount * 100).round(),
                        dubaiHour(tx.date),
                      ))
                g.category,
            ],
          )
        : const <String>[];
    if (chips.isEmpty) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.fromLTRB(72, 0, 16, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final slug in chips)
                ActionChip(
                  key: ValueKey('chip-$slug'),
                  label: Text(_label(slug)),
                  onPressed: () => unawaited(_pick(ref, slug, chips.first)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _label(String slug) => SpendCategory.defaults
      .firstWhere((c) => c.id == slug, orElse: () => SpendCategory.other)
      .label;

  /// One tap: set the category, learn it for this size of payment.
  Future<void> _pick(WidgetRef ref, String slug, String first) async {
    final cat = SpendCategory.defaults.firstWhere(
      (c) => c.id == slug,
      orElse: () => SpendCategory.other,
    );
    await ref.read(repositoryProvider).recategorise(tx.id, cat);
    unawaited(
      ref
          .read(merchantMemoryProvider)
          .bump(chipTaps: 1, topChipTaps: first == slug ? 1 : 0),
    );
    unawaited(
      rememberCategoryChoice(ref.read(merchantMemoryProvider), tx, cat),
    );
    unawaited(
      recordConfirmedCategory(ref.read(learningControllerProvider), tx, cat),
    );
    invalidateLedger(ref);
  }

  /// [source] is the paid-with name, by the one resolver (#512).
  Widget _row(BuildContext context, PulseColors c, String? source) {
    final amount = Text(
      // In the payment's own currency (#583); AED payments as before. In an
      // account's own currency when the list asks for it (#632).
      inCurrency != null && tx.chargedCurrency == inCurrency
          ? Money.fmt(
              tx.isIncome ? tx.chargedAmount : -tx.chargedAmount,
              inCurrency!,
              sign: true,
            )
          : paymentAmountText(tx, sign: true),
      style: PulseTheme.amount(
        tx.excluded
            ? c.textTertiary
            : (tx.isIncome ? c.positive : c.textPrimary),
      ),
    );
    return ListRow(
      leading: switch (selected) {
        null => MerchantMark.forTx(tx),
        final on => Icon(
          on ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
          key: Key('tx_select_${tx.id}'),
          size: 28,
          color: on ? c.accent : c.textTertiary,
        ),
      },
      title: tx.merchant,
      titleStyle: context.tt.bodyLarge!.copyWith(
        color: tx.excluded ? c.textTertiary : null,
      ),
      subtitle: [
        tx.category.label,
        // Split: say plainly what counts as yours; the amount on the right
        // stays what was charged.
        if (tx.othersShare > 0.005)
          // In the currency the amount is shown in (#635).
          'Your share ${paymentMoney(tx, tx.shownAmount - tx.shownOthersShare)}'
        // Provenance only when Pulse captured it automatically; repeating
        // "Manual" on every hand-entered row is noise, not information.
        else if (tx.source.automatic)
          tx.source.label,
        // Paid in another currency than the row shows (#633).
        ?paidAsText(tx),
        ?source,
        if (tx.pendingHold)
          'Hold, waiting for the final charge'
        else if (tx.excluded)
          'Excluded',
      ].join(' · '),
      // Large text: the amount goes under the category, at full size.
      stackTrailingOnLargeText: true,
      trailing: context.largeText
          ? amount
          // An enormous amount shrinks to fit instead of running off the screen.
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: amount,
              ),
            ),
      onTap: onTap,
    );
  }
}
