import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart' show SplitLedger;
import '../../data/splits_util.dart';
import '../../share/split_share_providers.dart';
import 'create_group_sheet.dart' show groupEmojis;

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
  bool _busy = false;
  String? _error;

  SplitLedger get _ledger => ref.read(repositoryProvider) as SplitLedger;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _ledger.updateSplitGroup(
        widget.group.id,
        name: _name.text,
        emoji: _emoji,
      );
      invalidateLedger(ref);
      if (mounted) Navigator.of(context).pop();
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
