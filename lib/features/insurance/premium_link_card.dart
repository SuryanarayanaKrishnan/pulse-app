import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/insurance_service.dart';
import '../../data/premium_service.dart';
import 'premium_providers.dart';

/// The premium part of a policy's details (#552): the next premium, a
/// missed premium note, "Is this your premium?" for the surest match,
/// payments linked so far, and "Save for it monthly". Shows nothing for a
/// policy with no premium to pay.
class PremiumLinkCard extends ConsumerStatefulWidget {
  const PremiumLinkCard({super.key, required this.policyId});
  final String policyId;

  @override
  ConsumerState<PremiumLinkCard> createState() => _PremiumLinkCardState();
}

class _PremiumLinkCardState extends ConsumerState<PremiumLinkCard> {
  bool _busy = false;

  Future<void> _run(
    Future<void> Function(PremiumService svc) action, {
    String? done,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await action(await ref.read(premiumServiceProvider.future));
      invalidatePremiums(ref);
      if (done != null) {
        messenger?.showSnackBar(SnackBar(content: Text(done)));
      }
    } on PremiumFundException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    } on Object {
      messenger?.showSnackBar(
        const SnackBar(content: Text('That did not save. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Takes a wrong link off. The payment stays on the ledger as it is.
  Future<void> _unlink(String txId) async {
    final ok = await confirmAction(
      context,
      title: 'Unlink this payment?',
      message: 'It stays in your payments as it is. It just stops counting as this premium.',
      confirm: 'Unlink',
      confirmKey: const Key('premium-unlink-confirm'),
    );
    if (ok != true || !mounted) return;
    await _run((svc) async {
      await svc.unlink(widget.policyId, txId);
      // Not offered or linked by itself again.
      await svc.ignore(widget.policyId, txId);
    }, done: 'Unlinked. The payment has not changed.');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(premiumStateProvider(widget.policyId)).value;
    if (s == null) return const SizedBox.shrink();
    final p = s.policy;
    if (p.employerProvided || (p.premiumMinor ?? 0) <= 0) {
      return const SizedBox.shrink();
    }
    final c = context.pc;
    final money = p.currency;
    final small = context.tt.bodySmall!.copyWith(color: c.textTertiary);
    final sug = s.suggestion;
    return Column(
      key: const Key('premium-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Premium'),
        RowGroup(
          children: [
            ListRow(
              key: const Key('premium-next'),
              dense: true,
              title: 'Next premium',
              subtitle: s.nextDue == null
                  ? 'Add the start date to see when it is due'
                  : _date(s.nextDue!),
              stackTrailingOnLargeText: true,
              trailing: Text(
                policyMoney(money, p.premiumMinor!),
                style: PulseTheme.amount(c.textPrimary, size: 15),
              ),
            ),
          ],
        ),
        if (s.note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Container(
              key: const Key('premium-note'),
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(color: c.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 20, color: c.calm),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(s.note!.text, style: context.tt.bodyMedium),
                  ),
                ],
              ),
            ),
          ),
        if (sug != null) ...[
          const SectionHeader('Is this your premium?'),
          RowGroup(
            children: [
              ListRow(
                key: const Key('premium-suggestion'),
                dense: true,
                title: sug.debit.merchant,
                subtitle: '${_date(sug.debit.date)}. ${sug.reasons.first}.',
                stackTrailingOnLargeText: true,
                trailing: Text(
                  policyMoney(sug.debit.currency, sug.debit.amountMinor),
                  style: PulseTheme.amount(c.textPrimary, size: 15),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PrimaryButton(
                  key: const Key('premium-confirm'),
                  label: 'Yes, it is',
                  icon: Icons.check_rounded,
                  loading: _busy,
                  onPressed: () => _run(
                    (svc) async =>
                        svc.confirmLink(widget.policyId, sug.debit.id),
                    done: 'Linked to this policy.',
                  ),
                ),
                const SizedBox(height: Space.sm),
                PrimaryButton(
                  key: const Key('premium-ignore'),
                  label: 'Not this one',
                  secondary: true,
                  onPressed: _busy
                      ? null
                      : () => _run(
                          (svc) => svc.ignore(widget.policyId, sug.debit.id),
                        ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Text(
              'Linking only tags the payment. It is still counted once in your budget.',
              style: small,
            ),
          ),
        ],
        if (s.linked.isNotEmpty) ...[
          const SectionHeader('Premiums paid'),
          RowGroup(
            children: [
              for (final t in s.linked)
                ListRow(
                  key: Key('premium-linked-${t.id}'),
                  dense: true,
                  title: t.merchant,
                  subtitle: _date(toDubaiDate(t.date)),
                  stackTrailingOnLargeText: true,
                  trailing: Text(
                    policyMoney(t.shownCurrency, (t.shownAmount * 100).round()),
                    style: PulseTheme.amount(c.textPrimary, size: 15),
                  ),
                  onTap: _busy ? null : () => _unlink(t.id),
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
            child: Text('Tap a payment to unlink it.', style: small),
          ),
        ],
        if (s.fundOn)
          RowGroup(
            children: [
              ListRow(
                key: const Key('premium-fund-on'),
                dense: true,
                title: 'Saving for it monthly',
                subtitle: 'In your budget under $premiumFundCategoryName',
                stackTrailingOnLargeText: true,
                trailing: Text(
                  '${policyMoney('AED', s.fundMonthlyMinor)} a month',
                  style: PulseTheme.amount(c.textPrimary, size: 15),
                ),
              ),
            ],
          )
        else if (s.canSaveMonthly) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.lg,
              Space.gutter,
              0,
            ),
            child: PrimaryButton(
              key: const Key('premium-save-monthly'),
              label: 'Save for it monthly',
              icon: Icons.savings_outlined,
              secondary: true,
              onPressed: _busy
                  ? null
                  : () => _run(
                      (svc) async => svc.saveMonthly(widget.policyId),
                      done: 'Added to your budget as a monthly saving.',
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Text(
              'Sets a little aside each month, so the premium does not land on one month.',
              style: small,
            ),
          ),
        ],
      ],
    );
  }
}

String _date(CalDate d) => formatPremiumDate(d);
