import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import '../../data/statements.dart';
import '../tour/tour_progress.dart';
import '../wallet/add_sheets.dart';
import 'locked_prompt.dart'
    show canAutoAsk, ownLedger, watchIntroLock, withPromptHold;
import 'statement_actions.dart' show setStatementCard;

const _askedKey = 'statements.found_asked';

/// What the found-card sheet answered.
enum FoundCardAnswer { add, existing, later }

/// A statement for a card (or account) that is not in Pulse yet. Its payments
/// are already in, on a "Card ending 1234" placeholder. Pulse asks, once per
/// card, whether to add it; until then a row on Home offers the same. The
/// card stays optional: "Not now" keeps the payments where they are.
class FoundCardPrompt extends ConsumerStatefulWidget {
  const FoundCardPrompt({super.key});
  @override
  ConsumerState<FoundCardPrompt> createState() => _FoundCardPromptState();
}

/// One per placeholder: every statement Pulse could not place on a card.
@visibleForTesting
List<List<Statement>> foundCardGroups(List<Statement> all) {
  final groups = <String, List<Statement>>{};
  for (final s in all) {
    if (!s.cardNotSet) continue;
    groups.putIfAbsent(s.accountId ?? s.id, () => []).add(s);
  }
  return groups.values.toList();
}

String foundCardTitle(Statement s) {
  final bank = s.institution == null ? null : institutionName(s.institution);
  final what = s.isCard ? 'card' : 'account';
  final digits = s.last4 == null ? '' : ' ····${s.last4}';
  return bank == null ? 'A $what$digits' : '$bank $what$digits';
}

class _FoundCardPromptState extends ConsumerState<FoundCardPrompt> {
  bool _asking = false;

  Future<void> _ask(List<Statement> group, {bool unprompted = false}) async {
    if (_asking) return;
    _asking = true;
    try {
      final s = group.first;
      final answer = await withPromptHold(
        ref,
        'found_card',
        () => showPulseSheet<FoundCardAnswer>(
          context,
          unprompted: unprompted,
          builder: (_) => FoundCardSheet(statement: s),
        ),
      );
      if (!mounted) return;
      switch (answer) {
        case FoundCardAnswer.add:
          final bank = s.institution == null
              ? null
              : institutionName(s.institution);
          final id = await showPulseSheet<String>(
            context,
            builder: (_) => s.isCard
                ? AddCardSheet(bank: bank, last4: s.last4)
                : AddAccountSheet(bank: bank, last4: s.last4),
          );
          if (id == null || !mounted) return;
          final messenger = ScaffoldMessenger.of(context);
          final repo = ref.read(repositoryProvider);
          var n = 0;
          for (final st in group) {
            n += await repo.setStatementCard(st.id, id);
          }
          ref.invalidate(statementsProvider);
          invalidateLedger(ref);
          ref.invalidate(myCardsProvider);
          Haptics.success();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Added. ${n == 1 ? '1 payment' : '$n payments'} from the '
                'statement are on it.',
              ),
            ),
          );
        case FoundCardAnswer.existing:
          await setStatementCard(context, ref, s.id);
        case FoundCardAnswer.later || null:
          break;
      }
    } finally {
      _asking = false;
    }
  }

  Future<void> _maybeAutoAsk(List<List<Statement>> groups) async {
    if (_asking || groups.isEmpty || !canAutoAsk(context, ref)) return;
    final kv = ref.read(tourKvProvider);
    final asked = (await kv.read(_askedKey) ?? '')
        .split(',')
        .where((x) => x.isNotEmpty)
        .toSet();
    String key(List<Statement> g) => g.first.accountId ?? g.first.id;
    final fresh = groups.where((g) => !asked.contains(key(g))).firstOrNull;
    // Looked again after the wait: the person may have moved to another tab
    // meanwhile, and a sheet opening there would stop their scroll (#215).
    // Not asked yet, so it is asked next time Home is in front.
    if (fresh == null || !mounted || !canAutoAsk(context, ref)) return;
    asked.add(key(fresh));
    await kv.write(_askedKey, asked.join(','));
    if (mounted) await _ask(fresh, unprompted: true);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(statementsProvider).value ?? const <Statement>[];
    final groups = foundCardGroups(all);
    if (groups.isEmpty || !ownLedger(ref)) return const SizedBox.shrink();
    watchIntroLock(ref);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeAutoAsk(groups);
    });
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const Key('found_cards_card'),
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final g in groups)
              ListRow(
                key: Key('found_card_${g.first.id}'),
                leading: IconWell(
                  g.first.isCard
                      ? Icons.credit_card_rounded
                      : Icons.account_balance_rounded,
                  color: c.accent,
                ),
                title: '${foundCardTitle(g.first)} found',
                subtitle: 'Add it to Pulse, or say which one it is.',
                chevron: true,
                onTap: () => _ask(g),
              ),
          ],
        ),
      ),
    );
  }
}

class FoundCardSheet extends StatelessWidget {
  const FoundCardSheet({super.key, required this.statement});
  final Statement statement;

  @override
  Widget build(BuildContext context) {
    final what = statement.isCard ? 'card' : 'account';
    return SheetScaffold(
      title: 'Add this $what?',
      subtitle:
          'Pulse found a statement for ${foundCardTitle(statement)}, which '
          'is not in Pulse yet. Its payments are already in.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimaryButton(
            key: const Key('found_card_add'),
            label: 'Add this $what',
            onPressed: () => Navigator.of(context).pop(FoundCardAnswer.add),
          ),
          const SizedBox(height: Space.sm),
          PrimaryButton(
            key: const Key('found_card_existing'),
            label: 'It is one I already have',
            secondary: true,
            onPressed: () =>
                Navigator.of(context).pop(FoundCardAnswer.existing),
          ),
          const SizedBox(height: Space.sm),
          TextButton(
            key: const Key('found_card_later'),
            onPressed: () => Navigator.of(context).pop(FoundCardAnswer.later),
            child: const Text('Not now'),
          ),
        ],
      ),
    );
  }
}
