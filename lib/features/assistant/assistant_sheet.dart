import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/assistant_providers.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../transactions/tx_detail_sheet.dart' show AddManualTxSheet;

const _tabRoutes = {
  Routes.home,
  Routes.budget,
  Routes.cards,
  Routes.splits,
  Routes.wealth,
};

/// Opens the assistant over everything, from any screen.
Future<void> showAssistant(BuildContext context) => showPulseSheet<void>(
  context,
  full: true,
  builder: (_) => AssistantSheet(appContext: context),
);

/// Chat with the on-device assistant. It answers from your data, and every
/// change it proposes waits here for a yes.
class AssistantSheet extends ConsumerStatefulWidget {
  const AssistantSheet({super.key, required this.appContext});

  /// A context under the router, to open screens after the sheet closes.
  final BuildContext appContext;

  @override
  ConsumerState<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends ConsumerState<AssistantSheet> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  late final AssistantChatController _chat;

  @override
  void initState() {
    super.initState();
    _chat = ref.read(assistantChatProvider.notifier)..navigator = _open;
  }

  @override
  void dispose() {
    _chat.navigator = null;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _open(String route) {
    final app = widget.appContext;
    if (mounted) Navigator.of(context).pop();
    if (!app.mounted) return;
    if (_tabRoutes.contains(route)) {
      GoRouter.of(app).go(route);
    } else {
      GoRouter.of(app).push(route);
    }
  }

  void _send() {
    final t = _text.text;
    if (t.trim().isEmpty) return;
    HapticFeedback.selectionClick();
    _text.clear();
    ref.read(assistantChatProvider.notifier).send(t);
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final access = ref.watch(assistantAccessProvider);
    final chat = ref.watch(assistantChatProvider);
    ref.listen(assistantChatProvider, (_, _) => _toEnd());
    final pad = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: pad),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.lg,
              Space.sm,
              Space.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ask Pulse', style: tt.titleLarge),
                      const SizedBox(height: 2),
                      Text(
                        'Runs on this phone. Asks before it changes anything.',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                if (chat.lines.isNotEmpty)
                  IconButton(
                    key: const Key('assistant_clear'),
                    tooltip: 'Start over',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: ref.read(assistantChatProvider.notifier).clear,
                  ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.border),
          Expanded(
            child: switch (access) {
              AssistantAccess.needsPlus => _Gate(
                key: const Key('assistant_needs_plus'),
                text: 'The assistant is part of Pulse Plus. In this beta the payment is a test and nothing is charged.',
                label: 'See Plus',
                onTap: () => _open(Routes.plus),
              ),
              AssistantAccess.needsModel => _Gate(
                key: const Key('assistant_needs_model'),
                text: 'The assistant needs the on-device AI. Turn it on and download the model (about a few hundred MB, once) in Settings. It never leaves your phone.',
                label: 'Set up on-device AI',
                onTap: () => _open(Routes.ai),
              ),
              AssistantAccess.ready => _Chat(
                chat: chat,
                scroll: _scroll,
                onPick: (s) {
                  _text.text = s;
                  _send();
                },
              ),
            },
          ),
          if (access == AssistantAccess.ready) ...[
            if (chat.pending.isNotEmpty && !chat.busy) const _ConfirmBar(),
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.lg,
                Space.sm,
                Space.sm,
                MediaQuery.viewPaddingOf(context).bottom + Space.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('assistant_input'),
                      controller: _text,
                      enabled: !chat.busy,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Ask or tell Pulse what to do',
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('assistant_send'),
                    icon: chat.busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_upward_rounded),
                    onPressed: chat.busy ? null : _send,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Gate extends StatelessWidget {
  const _Gate({
    super.key,
    required this.text,
    required this.label,
    required this.onTap,
  });
  final String text, label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Space.gutter),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: context.tt.bodyMedium?.copyWith(
            color: context.pc.textSecondary,
          ),
        ),
        const SizedBox(height: Space.lg),
        PrimaryButton(label: label, onPressed: onTap),
      ],
    ),
  );
}

const _suggestions = [
  'Move my last Starbucks payment to Eating out',
  'Which subscriptions should I look at?',
  'Add a Pets category and set its budget to 300',
  'Show me the Budget screen',
];

class _Chat extends StatelessWidget {
  const _Chat({required this.chat, required this.scroll, required this.onPick});
  final AssistantChat chat;
  final ScrollController scroll;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    if (chat.lines.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(Space.gutter),
        children: [
          Text(
            'Try one of these',
            style: tt.labelLarge?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.sm),
          for (final s in _suggestions)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.md),
                onTap: () => onPick(s),
                child: Container(
                  padding: const EdgeInsets.all(Space.md),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(Radii.md),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(s, style: tt.bodyMedium)),
                      Icon(
                        Icons.north_east_rounded,
                        size: 16,
                        color: c.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.all(Space.lg),
      children: [
        for (final l in chat.lines) _Bubble(line: l),
        if (chat.busy)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            child: Text(
              'Thinking on this phone…',
              style: tt.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.line});
  final ChatLine line;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    return Align(
      alignment: line.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.sm),
        padding: const EdgeInsets.all(Space.md),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        decoration: BoxDecoration(
          color: line.mine ? c.accent.withValues(alpha: 0.16) : c.surface,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: c.border, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(line.text, style: tt.bodyMedium),
            for (final p in line.proposals) ...[
              const SizedBox(height: Space.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3, right: 6),
                    child: Icon(
                      Icons.edit_note_rounded,
                      size: 16,
                      color: c.accent,
                    ),
                  ),
                  Expanded(child: Text(p.summary, style: tt.bodyMedium)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Nothing is changed until this is pressed.
class _ConfirmBar extends ConsumerWidget {
  const _ConfirmBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(assistantChatProvider).pending.length;
    final ctl = ref.read(assistantChatProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
      child: Row(
        children: [
          Expanded(
            child: PrimaryButton(
              key: const Key('assistant_cancel'),
              label: 'Not now',
              secondary: true,
              onPressed: ctl.cancel,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: PrimaryButton(
              key: const Key('assistant_confirm'),
              label: n == 1 ? 'Do it' : 'Do all $n',
              onPressed: ctl.confirm,
            ),
          ),
        ],
      ),
    );
  }
}

/// Two round buttons at the bottom of every screen: "+" logs a payment by
/// hand, the sparkle opens Ask Pulse. They match, so both read as ways to add
/// something.
class AssistantButton extends ConsumerWidget {
  const AssistantButton({
    super.key,
    required this.location,
    required this.modals,
  });

  /// How many sheets or dialogs are open; the buttons hide while one is.
  final ValueListenable<int> modals;

  /// The current route path, to sit above the tab bar on the five tabs.
  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onTab = _tabRoutes.contains(location);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboard) return const SizedBox.shrink();
    // On the five tabs the buttons live in the tab bar itself.
    if (onTab) return const SizedBox.shrink();
    return Positioned(
      right: Space.lg,
      bottom: MediaQuery.viewPaddingOf(context).bottom + 16,
      child: ValueListenableBuilder<int>(
        valueListenable: modals,
        builder: (context, open, child) =>
            open > 0 ? const SizedBox.shrink() : child!,
        child: const QuickActionButtons(),
      ),
    );
  }
}

/// "+" logs a payment by hand, the sparkle opens Ask Pulse. They match.
class QuickActionButtons extends StatelessWidget {
  const QuickActionButtons({super.key, this.size = 48, this.labelled = false});
  final double size;

  /// Words under the buttons ("Add", "Ask"), so nobody has to guess what a
  /// bare plus or sparkle does.
  final bool labelled;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _RoundButton(
        key: const Key('quick_add'),
        label: 'Log a payment',
        caption: labelled ? 'Add' : null,
        // Icons.add (not add_rounded) so it is never mistaken for a screen's own "+".
        icon: Icons.add,
        size: size,
        onTap: () {
          final root = rootNavigatorKey.currentContext;
          if (root != null) {
            showPulseSheet<void>(
              root,
              builder: (_) => const AddManualTxSheet(),
            );
          }
        },
      ),
      SizedBox(width: size <= 40 ? Space.sm : Space.md),
      _RoundButton(
        key: const Key('assistant_button'),
        label: 'Ask Pulse',
        caption: labelled ? 'Ask' : null,
        icon: Icons.auto_awesome_rounded,
        size: size,
        onTap: () {
          final root = rootNavigatorKey.currentContext;
          if (root != null) showAssistant(root);
        },
      ),
    ],
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.size = 48,
    this.caption,
  });
  final double size;
  final String? caption;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: caption == null ? 0 : 44),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: c.accent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(
                  icon,
                  size: size * 0.5,
                  color: c.isDark ? c.bg : Colors.white,
                ),
              ),
              if (caption != null) ...[
                const SizedBox(height: 2),
                Text(
                  caption!,
                  style: context.tt.labelSmall!.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
