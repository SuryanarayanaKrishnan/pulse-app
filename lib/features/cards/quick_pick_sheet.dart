import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../wallet/add_sheets.dart' show AddCardSheet;
import 'card_pick_parts.dart';
import 'due_days_sheet.dart';

/// Adds each catalog card (no last four yet) and refreshes the wallet.
/// Returns the new cards' ids.
Future<Set<String>> addCatalogCards(
  WidgetRef ref,
  Iterable<String> catalogIds,
) async {
  final repo = ref.read(repositoryProvider);
  final added = <String>{};
  for (final id in catalogIds) {
    added.add((await repo.addCard(catalogId: id, last4: '')).id);
  }
  invalidateWallet(ref);
  return added;
}

/// Tick every card you hold, add them all at once. The due days are asked
/// once for all of them after; last digits and limits can be added later.
class QuickPickCardsSheet extends ConsumerStatefulWidget {
  const QuickPickCardsSheet({super.key, this.preselect = const {}});

  /// Catalog ids ticked on open.
  final Set<String> preselect;

  @override
  ConsumerState<QuickPickCardsSheet> createState() =>
      _QuickPickCardsSheetState();
}

class _QuickPickCardsSheetState extends ConsumerState<QuickPickCardsSheet> {
  late final Set<String> _picked = {...widget.preselect};
  String _query = '';
  String? _issuer;
  bool _busy = false;

  Future<void> _save(List<CreditCard> catalog) async {
    setState(() => _busy = true);
    try {
      final added = await addCatalogCards(ref, [
        for (final k in catalog)
          if (_picked.contains(k.id)) k.id,
      ]);
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        final navigator = Navigator.of(context);
        navigator.pop();
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Added. Open a card to add its last four digits so alerts match it.',
            ),
          ),
        );
        if (navigator.mounted) await showDueDays(navigator.context, added);
      }
    } on Object {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not add every card. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final catalog = ref.watch(catalogProvider).value ?? const <CreditCard>[];
    final held = {
      for (final k in ref.watch(myCardsProvider).value ?? const <CreditCard>[])
        k.catalogId,
    };
    final open = [
      for (final k in catalog)
        if (!held.contains(k.id)) k,
    ];
    final issuers = issuersByCount(open);
    final shown = filterCatalog(open, query: _query, issuer: _issuer);
    final n = _picked.length;
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              Space.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Which cards do you hold?',
                  style: context.tt.headlineSmall,
                ),
                const SizedBox(height: Space.xs),
                Text(
                  'Tick them all. Details can wait.',
                  style: context.tt.bodyMedium!.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: Space.md),
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search by bank or card',
                  ),
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
              ],
            ),
          ),
          if (issuers.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: IssuerChips(
                issuers: issuers,
                selected: _issuer,
                onSelected: (b) => setState(() => _issuer = b),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: Space.lg),
              children: [
                for (final k in shown)
                  ListRow(
                    leading: SizedBox(
                      width: 56,
                      child: CreditCardVisual(card: k, compact: true),
                    ),
                    title: '${k.issuer} ${k.name}',
                    subtitle: cardPickDetail(k),
                    trailing: Icon(
                      _picked.contains(k.id)
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      color: _picked.contains(k.id) ? c.accent : c.textTertiary,
                    ),
                    onTap: () => setState(
                      () => _picked.contains(k.id)
                          ? _picked.remove(k.id)
                          : _picked.add(k.id),
                    ),
                  ),
                ListRow(
                  key: const Key('cant_find_card'),
                  leading: IconWell(Icons.add_card_outlined, color: c.calm),
                  title: "I can't find my card",
                  subtitle: 'Add it yourself',
                  chevron: true,
                  onTap: () async {
                    await showPulseSheet<void>(
                      context,
                      full: true,
                      builder: (_) => const AddCardSheet(startCustom: true),
                    );
                    ref.invalidate(catalogProvider);
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              Space.md,
            ),
            child: PrimaryButton(
              label: n == 0
                  ? 'Pick your cards'
                  : (n == 1 ? 'Add 1 card' : 'Add $n cards'),
              loading: _busy,
              onPressed: n == 0 ? null : () => _save(catalog),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showQuickPickCards(
  BuildContext context, {
  Set<String> preselect = const {},
}) => showPulseSheet<void>(
  context,
  full: true,
  builder: (_) => QuickPickCardsSheet(preselect: preselect),
);
