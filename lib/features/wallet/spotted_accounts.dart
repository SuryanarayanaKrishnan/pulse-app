import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart' show SpottedAccount;
import 'add_sheets.dart';

/// Cards and accounts Pulse made up from alerts or statements ("Card ending
/// 1234"), under your own on the Cards tab. Detection is a draft: you add the
/// real card (its payments move onto it) or remove the guess. Nothing shows
/// when there are none.
class SpottedAccountsSection extends ConsumerWidget {
  const SpottedAccountsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(spottedAccountsProvider).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    final c = context.pc;
    return Column(
      key: const Key('spotted_accounts'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Spotted in your alerts'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final s in list)
              ListRow(
                key: Key('spotted_${s.id}'),
                leading: IconWell(Icons.help_outline_rounded, color: c.calm),
                title: s.name,
                subtitle: spottedSubtitle(s),
                chevron: true,
                onTap: () => showPulseSheet<void>(
                  context,
                  builder: (_) => SpottedAccountSheet(spotted: s),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// "Emirates NBD · 3 payments".
String spottedSubtitle(SpottedAccount s) => [
  if ((s.bank ?? '').isNotEmpty) s.bank!,
  s.payments == 1 ? '1 payment' : '${s.payments} payments',
].join(' · ');

/// One spotted card or account: add the real one, or remove the guess.
class SpottedAccountSheet extends ConsumerStatefulWidget {
  const SpottedAccountSheet({super.key, required this.spotted});
  final SpottedAccount spotted;
  @override
  ConsumerState<SpottedAccountSheet> createState() =>
      _SpottedAccountSheetState();
}

class _SpottedAccountSheetState extends ConsumerState<SpottedAccountSheet> {
  bool get _isAccount => widget.spotted.name.startsWith('Account');

  Future<void> _add() async {
    final s = widget.spotted;
    final navigator = Navigator.of(context);
    final id = await showPulseSheet<String>(
      context,
      full: !_isAccount,
      builder: (_) => _isAccount
          ? AddAccountSheet(bank: s.bank, last4: s.last4)
          : AddCardSheet(bank: s.bank, last4: s.last4),
    );
    if (id == null || !mounted) return;
    invalidateWallet(ref);
    navigator.pop();
  }

  Future<void> _remove() async {
    final s = widget.spotted;
    final navigator = Navigator.of(context);
    final removed = await confirmDeleteAsset(
      context,
      ref,
      Asset(
        id: 'account:${s.id}',
        name: s.name,
        kind: AssetKind.cash,
        value: 0,
        editable: true,
      ),
      title: 'Remove ${s.name}?',
      message: 'Its payments stay in Activity and in your totals.',
      confirm: 'Remove',
      done: '${s.name} removed',
    );
    if (removed) {
      invalidateWallet(ref);
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.spotted;
    return SheetScaffold(
      title: s.name,
      subtitle:
          'Pulse made this from your alerts '
          '(${s.payments == 1 ? '1 payment' : '${s.payments} payments'}). '
          'Add the real ${_isAccount ? 'account' : 'card'} and they move onto '
          'it, or remove it if it is not yours to track.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimaryButton(
            key: const Key('spotted_add'),
            label: _isAccount ? 'Add this account' : 'Add this card',
            onPressed: _add,
          ),
          const SizedBox(height: Space.sm),
          TextButton(
            key: const Key('spotted_remove'),
            onPressed: _remove,
            child: Text('Remove', style: TextStyle(color: context.pc.negative)),
          ),
        ],
      ),
    );
  }
}
