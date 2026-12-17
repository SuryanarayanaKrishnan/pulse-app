import 'package:material_ui/material_ui.dart';

import '../../core/ai/ask_history.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import 'ask_start.dart' show AskChatTile;

/// Every saved Ask Pulse chat, on this phone only: search, grouped by day,
/// swipe left or press and hold to delete (always asks first). Each chat is
/// kept 12 months after it was last used, never synced (#500).
class AskChatsView extends StatefulWidget {
  const AskChatsView({
    super.key,
    required this.chats,
    required this.onBack,
    required this.onOpen,
    required this.onDelete,
    required this.onNew,
  });

  final List<AskChatRecord> chats;
  final VoidCallback onBack;
  final void Function(AskChatRecord) onOpen;
  final void Function(String id) onDelete;
  final VoidCallback onNew;

  @override
  State<AskChatsView> createState() => _AskChatsViewState();
}

class _AskChatsViewState extends State<AskChatsView> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final now = AppClock.now();
    final shown = [
      for (final r in widget.chats)
        if (r.matches(_query)) r,
    ];
    final groups = <String, List<AskChatRecord>>{};
    for (final r in shown) {
      groups.putIfAbsent(askHistoryGroup(r.at, now), () => []).add(r);
    }
    final n = widget.chats.length;
    return ListView(
      key: const Key('ask_chats'),
      padding: EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        MediaQuery.viewPaddingOf(context).bottom + Space.xl,
      ),
      children: [
        Row(
          children: [
            _RoundButton(
              key: const Key('ask_chats_back'),
              tooltip: 'Back',
              icon: Icons.arrow_back_ios_new_rounded,
              onTap: widget.onBack,
            ),
            const Spacer(),
            _RoundButton(
              key: const Key('ask_chats_new'),
              tooltip: 'New chat',
              icon: Icons.edit_square,
              filled: true,
              onTap: widget.onNew,
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        Semantics(
          header: true,
          child: Text(
            'Chats',
            style: PulseTheme.display(c.ink, size: 34, height: 1.1),
          ),
        ),
        const SizedBox(height: Space.lg),
        TextField(
          key: const Key('assistant_history_search'),
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search your chats',
            prefixIcon: const Icon(Icons.search_rounded),
            filled: true,
            fillColor: c.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.pill),
              borderSide: BorderSide(color: c.border, width: 0.5),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.pill),
              borderSide: BorderSide(color: c.border, width: 0.5),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.pill),
              borderSide: BorderSide(color: c.accent, width: 1.2),
            ),
          ),
        ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Space.xl),
            child: Text(
              _query.isEmpty
                  ? 'No chats yet. Ask something and it is kept here.'
                  : 'Nothing matches that.',
              style: tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ),
        for (final group in groups.entries) ...[
          const SizedBox(height: Space.xl),
          Semantics(
            header: true,
            child: Text(
              group.key.toUpperCase(),
              style: tt.labelSmall?.copyWith(
                color: c.textSecondary,
                letterSpacing: 1.6,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: Space.xs),
          for (final r in group.value)
            Dismissible(
              key: Key('assistant_history_${r.id}'),
              direction: DismissDirection.endToStart,
              // A stray swipe or long-press must not silently destroy a
              // chat: deleting always asks first.
              confirmDismiss: (_) => confirmDeleteChat(context, r.title),
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: Space.lg),
                decoration: BoxDecoration(
                  color: c.negative.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(Radii.md),
                ),
                child: Icon(Icons.delete_outline_rounded, color: c.negative),
              ),
              onDismissed: (_) => widget.onDelete(r.id),
              child: AskChatTile(
                record: r,
                now: now,
                onTap: () => widget.onOpen(r),
                onLongPress: () async {
                  if (await confirmDeleteChat(context, r.title)) {
                    widget.onDelete(r.id);
                  }
                },
              ),
            ),
        ],
        const SizedBox(height: Space.xl),
        Text(
          '${n == 1 ? '1 chat' : '$n chats'}, kept only on this phone and '
          'never synced. Each one stays for 12 months after you last use '
          'it. To delete one, swipe it left or press and hold it.',
          key: const Key('ask_chats_retention'),
          style: tt.bodySmall?.copyWith(color: c.textSecondary, height: 1.45),
        ),
      ],
    );
  }
}

/// Asks before a chat is deleted; true only on "Delete".
Future<bool> confirmDeleteChat(BuildContext context, String title) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete this chat?'),
      content: Text('“$title” will be removed from this phone.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Keep it'),
        ),
        TextButton(
          key: const Key('assistant_history_delete_confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// A 48pt round button: outlined, or filled in the accent.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.filled = false,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: 20,
      style: IconButton.styleFrom(
        fixedSize: const Size(48, 48),
        backgroundColor: filled ? c.accent : c.surface,
        foregroundColor: filled ? c.onAccent : c.textPrimary,
        side: filled ? null : BorderSide(color: c.border, width: 0.5),
      ),
      icon: Icon(icon),
    );
  }
}
