import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../core/utils/money.dart';
import '../../data/home_currency_providers.dart';
import '../../data/local/splits_store.dart' show GroupAmounts;
import '../../data/repository.dart' show SplitCurrencyLedger, SplitLedger;
import '../../data/splits_util.dart';
import '../../share/split_share_providers.dart';
import 'create_group_sheet.dart' show groupEmojis;
import 'split_currency.dart';

/// What [EditGroupSheet] pops with when the group was deleted, so the group's
/// page closes too.
const groupDeleted = 'deleted';

String _message(Object e) =>
    e is ApiException ? e.message : 'That did not work. Try again.';

void _undoNote(
  ScaffoldMessengerState? messenger,
  String text,
  Future<void> Function() undo,
) {
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(text),
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
}

/// Rename a group, change its emoji, or delete it (with Undo). A group
/// shared with friends is left instead (with Undo), and only whoever made it
/// can delete it for everyone. Only on the phone's own ledger ([SplitLedger]).
class EditGroupSheet extends ConsumerStatefulWidget {
  const EditGroupSheet({super.key, required this.group});
  final SplitGroup group;
  @override
  ConsumerState<EditGroupSheet> createState() => _EditGroupSheetState();
}

class _EditGroupSheetState extends ConsumerState<EditGroupSheet> {
  late final _name = TextEditingController(text: widget.group.name);
  late String _emoji = widget.group.emoji;

  /// The currency the group is kept in (#632).
  late String _currency = widget.group.currency;
  bool _busy = false;
  String? _error;

  SplitLedger get _ledger => ref.read(repositoryProvider) as SplitLedger;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final g = widget.group;
    // A new currency: an empty group just changes; one with amounts asks
    // whether to convert them or only fix the label, before anything moves.
    CurrencyChange? change;
    if (_currency != g.currency) {
      final empty = g.expenses.isEmpty && g.settlements.isEmpty;
      change = empty
          ? CurrencyChange.label
          : await showPulseSheet<CurrencyChange>(
              context,
              builder: (_) => GroupCurrencySheet(group: g, to: _currency),
            );
      if (change == null || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final container = ProviderScope.containerOf(context);
    try {
      await _ledger.updateSplitGroup(g.id, name: _name.text, emoji: _emoji);
      final repo = ref.read(repositoryProvider);
      final ledger = repo is SplitCurrencyLedger
          ? repo as SplitCurrencyLedger
          : null;
      GroupAmounts? before;
      if (change != null && ledger != null) {
        before = await ledger.setSplitGroupCurrency(
          g.id,
          _currency,
          convert: change == CurrencyChange.convert,
        );
      }
      invalidateLedger(ref);
      if (mounted) Navigator.of(context).pop();
      if (before != null &&
          (g.expenses.isNotEmpty || g.settlements.isNotEmpty)) {
        final undo = before;
        _undoNote(
          messenger,
          change == CurrencyChange.convert
              ? '${g.name} converted to ${currencyWords(_currency)}'
              : '${g.name} now reads in ${currencyWords(_currency)}',
          () async {
            await ledger!.restoreSplitGroupAmounts(undo);
            invalidateLedgerIn(container);
          },
        );
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final g = widget.group;
    final open = groupBalances(g).values.any((v) => v.abs() >= 0.005);
    final sure = await confirmAction(
      context,
      title: 'Delete ${g.name}?',
      message: open
          ? 'Not everyone is settled up yet. Deleting takes the group and '
                'what is owed in it off your list.'
          : 'It goes from your list with its expenses. Your own payments '
                'stay in Activity.',
      cancel: 'Keep',
      confirm: 'Delete',
      confirmKey: const Key('confirm_delete_group'),
    );
    if (sure != true || !mounted) return;
    final ledger = _ledger;
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await ledger.deleteSplitGroup(g.id);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _message(e);
        });
      }
      return;
    }
    invalidateLedger(ref);
    if (mounted) Navigator.of(context).pop(groupDeleted);
    _undoNote(messenger, '${g.name} deleted', () async {
      await ledger.restoreSplitGroup(g.id);
      invalidateLedgerIn(container);
    });
  }

  Future<void> _leave() async {
    final g = widget.group;
    final open = groupBalances(g)['me'];
    final owes = open != null && open.abs() >= 0.005;
    final sure = await confirmAction(
      context,
      title: 'Leave ${g.name}?',
      message: owes
          ? 'You are not settled up in it yet. It goes from your list; the '
                'others keep the group and what is owed, as it is.'
          : 'It goes from your list. The others keep the group, its '
                'expenses and who owes what, as it is.',
      cancel: 'Stay',
      confirm: 'Leave',
      confirmKey: const Key('confirm_leave_group'),
    );
    if (sure != true || !mounted) return;
    final ledger = _ledger;
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await ledger.leaveSplitGroup(g.id);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _message(e);
        });
      }
      return;
    }
    invalidateLedger(ref);
    if (mounted) Navigator.of(context).pop(groupDeleted);
    _undoNote(messenger, 'You left ${g.name}', () async {
      await ledger.restoreSplitGroup(g.id);
      invalidateLedgerIn(container);
    });
  }

  Future<void> _deleteForEveryone() async {
    final g = widget.group;
    final sure = await confirmAction(
      context,
      title: 'Delete ${g.name} for everyone?',
      message:
          'It goes from every phone in the group, with its expenses and '
          'who owes what. This cannot be undone. Your own payments stay in '
          'Activity.',
      cancel: 'Keep',
      confirm: 'Delete for everyone',
      confirmKey: const Key('confirm_delete_group_all'),
    );
    if (sure != true || !mounted) return;
    final svc = ref.read(splitShareServiceProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (svc == null || !svc.available) throw StateError('Sharing is off');
      await svc.deleteForEveryone(g.id);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              "Couldn't reach the others just now, so nothing was deleted. "
              'Check your connection and try again.';
        });
      }
      return;
    }
    invalidateLedger(ref);
    if (mounted) Navigator.of(context).pop(groupDeleted);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${g.name} deleted for everyone')));
  }

  @override
  Widget build(BuildContext context) {
    final share = ref.watch(splitShareConfigProvider(widget.group.id)).value;
    final emojis = [
      ...groupEmojis,
      if (!groupEmojis.contains(widget.group.emoji)) widget.group.emoji,
    ];
    return SheetScaffold(
      title: 'Edit ${widget.group.name}',
      subtitle: 'Its expenses and people stay as they are.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('edit-group-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Group name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final e in emojis)
                Pill(
                  e,
                  key: Key('edit-group-emoji-$e'),
                  selected: e == _emoji,
                  onTap: () => setState(() => _emoji = e),
                ),
            ],
          ),
          if (ref.read(repositoryProvider) is SplitCurrencyLedger) ...[
            const SizedBox(height: Space.lg),
            SplitCurrencyPicker(
              value: _currency,
              onChanged: (c) => setState(() => _currency = c),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: Space.md),
            Text(
              _error!,
              key: const Key('edit-group-error'),
              style: context.tt.bodyMedium?.copyWith(
                color: context.pc.negative,
              ),
            ),
          ],
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('edit-group-save'),
            label: 'Save',
            loading: _busy,
            onPressed: _name.text.trim().isEmpty ? null : _save,
          ),
          const SizedBox(height: Space.sm),
          if (share == null)
            TextButton(
              key: const Key('edit-group-delete'),
              onPressed: _busy ? null : _delete,
              child: Text(
                'Delete group',
                style: TextStyle(color: context.pc.negative),
              ),
            )
          else ...[
            TextButton(
              key: const Key('edit-group-leave'),
              onPressed: _busy ? null : _leave,
              child: Text(
                'Leave group',
                style: TextStyle(color: context.pc.negative),
              ),
            ),
            if (share.made)
              TextButton(
                key: const Key('edit-group-delete-all'),
                onPressed: _busy ? null : _deleteForEveryone,
                child: Text(
                  'Delete for everyone',
                  style: TextStyle(color: context.pc.negative),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Rename a person in a group, or take them out when nothing names them.
class EditMemberSheet extends ConsumerStatefulWidget {
  const EditMemberSheet({super.key, required this.group, required this.member});
  final SplitGroup group;
  final Member member;
  @override
  ConsumerState<EditMemberSheet> createState() => _EditMemberSheetState();
}

class _EditMemberSheetState extends ConsumerState<EditMemberSheet> {
  late final _name = TextEditingController(text: widget.member.name);
  bool _busy = false;
  String? _error;

  SplitLedger get _ledger => ref.read(repositoryProvider) as SplitLedger;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() step) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await step();
      invalidateLedger(ref);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final m = widget.member;
    final sure = await confirmAction(
      context,
      title: 'Remove ${m.name}?',
      message: 'They leave ${widget.group.name}. Nothing they were in changes.',
      cancel: 'Keep',
      confirm: 'Remove',
      confirmKey: const Key('confirm_remove_member'),
    );
    if (sure != true || !mounted) return;
    await _run(() => _ledger.removeSplitMember(widget.group.id, m.id));
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: widget.member.name,
    subtitle: 'In ${widget.group.name}.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('edit-member-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name'),
          onChanged: (_) => setState(() {}),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.md),
          Text(
            _error!,
            key: const Key('edit-member-error'),
            style: context.tt.bodyMedium?.copyWith(color: context.pc.negative),
          ),
        ],
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('edit-member-save'),
          label: 'Save',
          loading: _busy,
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => _run(
                  () => _ledger.renameSplitMember(
                    widget.group.id,
                    widget.member.id,
                    _name.text,
                  ),
                ),
        ),
        const SizedBox(height: Space.sm),
        TextButton(
          key: const Key('edit-member-remove'),
          onPressed: _busy ? null : _remove,
          child: Text(
            'Remove from group',
            style: TextStyle(color: context.pc.negative),
          ),
        ),
      ],
    ),
  );
}

/// How a group with amounts moves to another currency (#632).
enum CurrencyChange {
  /// Every amount converted at today's rate; each expense keeps what it was
  /// paid in, shown beside it.
  convert,

  /// The amounts were typed in the new currency all along: only the label
  /// changes, the numbers stay.
  label,
}

/// Asks how to move a group that already has amounts to [to]: convert at
/// today's rate, or fix the label only. Shows what each does to the total
/// before anything is changed; pops with the choice (null: keep as it is).
class GroupCurrencySheet extends ConsumerWidget {
  const GroupCurrencySheet({super.key, required this.group, required this.to});
  final SplitGroup group;
  final String to;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final from = group.currency;
    final rate = ref.watch(homeMoneyProvider).book.fxTo(from, to);
    final total = group.total;
    final was = Money.fmt(total, from);
    return SheetScaffold(
      title: 'Change to ${currencyWords(to)}?',
      subtitle: '${group.name} has amounts in ${currencyWords(from)}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            padding: EdgeInsets.zero,
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                key: const Key('group-currency-convert'),
                leading: IconWell(
                  Icons.currency_exchange_rounded,
                  color: c.accent,
                ),
                title: 'Convert at today\'s rate',
                subtitle: rate == null
                    ? 'No rate yet. Try again once prices have loaded.'
                    : '$was becomes ${Money.fmt(total * rate, to)} at '
                          '${rateText(rate, from, to)}. Each expense keeps what '
                          'it was paid in.',
                subtitleMaxLines: 4,
                chevron: rate != null,
                onTap: rate == null
                    ? null
                    : () => Navigator.of(context).pop(CurrencyChange.convert),
              ),
              ListRow(
                key: const Key('group-currency-label'),
                leading: IconWell(Icons.edit_outlined, color: c.calm),
                title: 'They were in ${currencyWords(to)} already',
                subtitle:
                    'Only the label changes: $was reads '
                    '${Money.fmt(total, to)}. No amount moves.',
                subtitleMaxLines: 4,
                chevron: true,
                onTap: () => Navigator.of(context).pop(CurrencyChange.label),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextButton(
            key: const Key('group-currency-keep'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Keep ${currencyWords(from)}'),
          ),
        ],
      ),
    );
  }
}
