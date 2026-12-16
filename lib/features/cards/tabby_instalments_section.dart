import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/money.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/dues.dart' show aed;
import '../../core/engine/tabby_instalments.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/local/tabby_instalments_store.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

final instalmentPlansProvider = FutureProvider<List<InstalmentPlan>>((
  ref,
) async {
  final db = ref.watch(localDatabaseProvider);
  return db == null ? const [] : loadInstalmentPlans(db);
});

CalDate _today() {
  final n = DateTime.now();
  return toDubaiDate(n);
}

DateTime _dt(CalDate d) => DateTime(d.year, d.month, d.day);

/// Tabby pay-in-4 purchases: the next instalments, one tap to mark paid.
/// Payments to Tabby that Pulse captures settle them by themselves.
class TabbyInstalmentsSection extends ConsumerWidget {
  const TabbyInstalmentsSection({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    await ref.read(cardDueRemindersProvider)?.reschedule();
    ref.invalidate(instalmentPlansProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(localDatabaseProvider);
    if (db == null) return const SizedBox.shrink();
    final plans = ref.watch(instalmentPlansProvider).value ?? const [];
    // The debt is Tabby's; the card that pays it is named, not owed twice.
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    String? payer(InstalmentPlan p) =>
        cards.where((k) => k.id == p.paidWithCardId).firstOrNull?.issuer;
    final rows =
        <({InstalmentPlan plan, int index})>[
          for (final p in plans)
            for (var i = 0; i < p.items.length; i++)
              if (!p.items[i].paid) (plan: p, index: i),
        ]..sort(
          (a, b) => a.plan.items[a.index].dueOn.compareTo(
            b.plan.items[b.index].dueOn,
          ),
        );
    final c = context.pc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Tabby instalments',
          action: 'Add',
          onAction: () async {
            await showPulseSheet<void>(
              context,
              builder: (_) => const AddInstalmentsSheet(),
              full: true,
            );
            await _refresh(ref);
          },
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Split a Tabby purchase in four and Pulse reminds you before '
              'each payment.',
              style: context.tt.bodySmall,
            ),
          )
        else
          RowGroup(
            children: [
              for (final r in rows.take(6))
                Builder(
                  builder: (context) {
                    final it = r.plan.items[r.index];
                    final days = it.dueOn.daysSince(_today());
                    final late = days < 0;
                    return ListRow(
                      key: Key('instalment-${r.plan.id}-${r.index}'),
                      leading: IconWell(
                        Icons.payments_outlined,
                        color: late ? c.negative : c.calm,
                      ),
                      title: r.plan.merchant,
                      subtitle:
                          'Payment ${r.index + 1} of ${r.plan.items.length} · '
                          '${late ? 'was due ' : 'due '}'
                          '${DateFormat('d MMM').format(_dt(it.dueOn))}'
                          '${payer(r.plan) == null ? '' : ' · Paid with ${payer(r.plan)}'}',
                      subtitleColor: late ? c.negative : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            aed(it.amountMinor),
                            style: context.tt.titleSmall,
                          ),
                          PopupMenuButton<String>(
                            key: Key('instalment-menu-${r.plan.id}-${r.index}'),
                            onSelected: (v) async {
                              if (v == 'paid') {
                                await setInstalmentPaid(
                                  db,
                                  r.plan.id,
                                  r.index,
                                  paid: true,
                                  today: _today(),
                                );
                              } else {
                                await ref
                                    .read(cardDueRemindersProvider)
                                    ?.deletePlan(r.plan);
                              }
                              await _refresh(ref);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'paid',
                                child: Text('Mark paid'),
                              ),
                              PopupMenuItem(
                                value: 'remove',
                                child: Text('Remove this purchase'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      onTap: () async {
                        await setInstalmentPaid(
                          db,
                          r.plan.id,
                          r.index,
                          paid: true,
                          today: _today(),
                        );
                        await _refresh(ref);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            // An action would keep it up for good (and queue every later
                            // note behind it): let it go like any other.
                            persist: false,
                            content: Text(
                              'Marked paid: ${aed(it.amountMinor)}',
                            ),
                            action: SnackBarAction(
                              label: 'Undo',
                              onPressed: () async {
                                await setInstalmentPaid(
                                  db,
                                  r.plan.id,
                                  r.index,
                                  paid: false,
                                  today: _today(),
                                );
                                await _refresh(ref);
                              },
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}

class AddInstalmentsSheet extends ConsumerStatefulWidget {
  const AddInstalmentsSheet({super.key});
  @override
  ConsumerState<AddInstalmentsSheet> createState() =>
      _AddInstalmentsSheetState();
}

class _AddInstalmentsSheetState extends ConsumerState<AddInstalmentsSheet> {
  final _merchant = TextEditingController();
  final _total = TextEditingController();
  DateTime _first = DateTime.now();
  bool _monthly = true;
  String? _paidWith;
  bool _busy = false;

  @override
  void dispose() {
    _merchant.dispose();
    _total.dispose();
    super.dispose();
  }

  int? get _minor {
    final v = Money.parseTyped(_total.text);
    return v == null ? null : (v * 100).round();
  }

  Future<void> _save() async {
    final db = ref.read(localDatabaseProvider);
    final minor = _minor;
    if (db == null || minor == null) return;
    setState(() => _busy = true);
    await addInstalmentPlan(
      db,
      merchant: _merchant.text,
      totalMinor: minor,
      first: toDubaiDate(_first),
      everyDays: _monthly ? null : 14,
      paidWithCardId: _paidWith,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final minor = _minor;
    final per = minor == null ? null : aed((minor / 4).floor());
    // Cards that can pay Tabby: any but a Tabby card itself.
    final payers = [
      for (final k in ref.watch(myCardsProvider).value ?? const <CreditCard>[])
        if (!k.issuer.toLowerCase().contains('tabby')) k,
    ];
    return SheetScaffold(
      title: 'Split a Tabby purchase',
      subtitle: 'Four payments. Check the dates in the Tabby app.',
      footer: PrimaryButton(
        label: 'Save',
        onPressed: _busy || minor == null ? null : _save,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('instalment_merchant'),
            controller: _merchant,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Shop, like Noon'),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('instalment_total'),
            controller: _total,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            decoration: InputDecoration(
              labelText: 'Total (AED)',
              helperText: per == null ? null : 'About $per each',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          ListRow(
            key: const Key('instalment_first_date'),
            title: 'First payment',
            subtitle: DateFormat('d MMM yyyy').format(_first),
            chevron: true,
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _first,
                firstDate: DateTime.now().subtract(const Duration(days: 60)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (d != null) setState(() => _first = d);
            },
          ),
          const SizedBox(height: Space.md),
          Segmented<bool>(
            segments: const {true: 'Monthly', false: 'Every 2 weeks'},
            value: _monthly,
            onChanged: (v) => setState(() => _monthly = v),
          ),
          if (payers.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            Text('Paid with', style: context.tt.labelMedium),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final k in payers)
                  Pill(
                    k.nickname?.trim().isNotEmpty ?? false
                        ? k.nickname!.trim()
                        : '${k.issuer} ••${k.last4}',
                    key: Key('instalment_paid_with_${k.id}'),
                    selected: _paidWith == k.id,
                    onTap: () => setState(
                      () => _paidWith = _paidWith == k.id ? null : k.id,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
