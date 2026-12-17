import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/answer_card.dart';
import '../../core/ai/ask_prompts.dart';
import '../../data/providers.dart' show myCardsProvider;
import '../../core/ai/ask_history.dart';
import '../../core/ai/assistant_providers.dart';
import '../../data/models.dart' show CreditCard, SpendCategory;
import '../../core/utils/money.dart' show Money;
import '../../core/router/router.dart';
import '../../core/router/app_shell.dart' show AppShellItems;
import '../../core/theme/tokens.dart';
import '../../core/widgets/bank_mark.dart';
import '../../core/widgets/widgets.dart';
import '../coach/coach.dart' show coachOpen;
import '../tour/tab_tip.dart' show tipControllerProvider;
import '../transactions/scan_receipt_sheet.dart' show ScanReceiptSheet;
import '../transactions/tx_detail_sheet.dart' show AddManualTxSheet;
import '../../core/ai/assistant_routes.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;
import '../voice/voice_sheet.dart' show showVoiceLog;
import 'connect_mail_card.dart';
import 'quick_button.dart';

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
  bool _showHistory = false;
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

  /// [screen] is a screen name ("budget"), as the assistant's tools use.
  /// It was handed to the router as is, which knows no "budget", so every
  /// "open X" went nowhere (simulator run, 9 Dec).
  void _open(String screen) {
    final route =
        routeForScreen(screen) ?? (screen.startsWith('/') ? screen : null);
    if (route == null) return;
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
    if (t.trim().isEmpty || ref.read(assistantChatProvider).busy) return;
    HapticFeedback.selectionClick();
    _text.clear();
    setState(() => _showHistory = false);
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
    // The sheet frame already sits this above the keyboard.
    return Padding(
      padding: EdgeInsets.zero,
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
                        'On this phone · asks before changing anything',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('assistant_history'),
                  tooltip: 'Past chats',
                  icon: const Icon(Icons.history_rounded),
                  onPressed: () => setState(() => _showHistory = !_showHistory),
                ),
                if (chat.lines.isNotEmpty)
                  IconButton(
                    key: const Key('assistant_clear'),
                    tooltip: 'New chat',
                    icon: const Icon(Icons.edit_square),
                    onPressed: () {
                      setState(() => _showHistory = false);
                      ref.read(assistantChatProvider.notifier).clear();
                    },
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
                title: 'Ask Pulse, on this phone',
                text:
                    'Ask Pulse is part of Pulse Plus. With Plus, Pulse downloads '
                    'its on-device AI once, and your questions never leave your '
                    'phone. In this beta the payment is a test and nothing is '
                    'charged.',
                label: 'See Plus',
                onTap: () => _open(Routes.plus),
              ),
              AssistantAccess.needsModel => _Gate(
                key: const Key('assistant_needs_model'),
                title: 'Turn on the on-device AI',
                text: 'The assistant needs the on-device AI. Turn it on and download the model (about a few hundred MB, once) in Settings. It never leaves your phone.',
                label: 'Set up on-device AI',
                onTap: () => _open(Routes.ai),
              ),
              AssistantAccess.ready when _showHistory => _History(
                chat: chat,
                onRestore: (r) {
                  setState(() => _showHistory = false);
                  ref.read(assistantChatProvider.notifier).restore(r);
                },
                onDelete: ref
                    .read(assistantChatProvider.notifier)
                    .deleteHistory,
                onNew: () {
                  setState(() => _showHistory = false);
                  ref.read(assistantChatProvider.notifier).clear();
                },
              ),
              AssistantAccess.ready => _Chat(
                chat: chat,
                scroll: _scroll,
                onPick: (s) {
                  _text.text = s;
                  _send();
                },
                onCancel: ref.read(assistantChatProvider.notifier).cancelAsk,
                onCorrect: () => _text.text = 'That is not right: ',
                onResume: (r) =>
                    ref.read(assistantChatProvider.notifier).restore(r),
              ),
            },
          ),
          if (access == AssistantAccess.ready && !_showHistory) ...[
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
                      // Read-only, not disabled, while it works: disabling
                      // drops the keyboard, so the next question needed an
                      // extra tap (and broke typing in the simulator run).
                      readOnly: chat.busy,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Ask or tell Pulse what to do',
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('assistant_send'),
                    tooltip: chat.busy ? 'Working' : 'Send',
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

/// Past chats: grouped, searchable, swipe or long-press to delete.
/// On this phone only, kept 30 days, never synced.
class _History extends StatefulWidget {
  const _History({
    required this.chat,
    required this.onRestore,
    required this.onDelete,
    required this.onNew,
  });
  final AssistantChat chat;
  final void Function(AskChatRecord) onRestore;
  final void Function(String) onDelete;
  final VoidCallback onNew;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final now = DateTime.now();
    final chats = [
      for (final r in widget.chat.history)
        if (r.matches(_query)) r,
    ];
    final groups = <String, List<AskChatRecord>>{};
    for (final r in chats) {
      groups.putIfAbsent(askHistoryGroup(r.at, now), () => []).add(r);
    }
    return ListView(
      padding: const EdgeInsets.all(Space.gutter),
      children: [
        Row(
          children: [
            Expanded(child: Text('Past chats', style: tt.titleMedium)),
            Pill('New chat', icon: Icons.add_rounded, onTap: widget.onNew),
          ],
        ),
        const SizedBox(height: Space.sm),
        Text(
          'Kept on this phone only for 30 days. Never synced or sent anywhere.',
          style: tt.bodySmall?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const Key('assistant_history_search'),
          onChanged: (v) => setState(() => _query = v),
          decoration: const InputDecoration(
            hintText: 'Search past chats',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        if (chats.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Space.xl),
            child: Text(
              _query.isEmpty ? 'No past chats yet.' : 'Nothing matches that.',
              style: tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ),
        for (final group in groups.entries) ...[
          const SizedBox(height: Space.lg),
          Text(
            group.key.toUpperCase(),
            style: tt.labelSmall?.copyWith(
              color: c.textSecondary,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: Space.sm),
          for (final r in group.value)
            Dismissible(
              key: Key('assistant_history_${r.id}'),
              direction: DismissDirection.endToStart,
              // A stray swipe or long-press must not silently destroy a
              // chat: deleting always asks first.
              confirmDismiss: (_) => _confirmDelete(context, r.title),
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: Space.lg),
                color: c.negative.withValues(alpha: 0.14),
                child: Icon(Icons.delete_outline_rounded, color: c.negative),
              ),
              onDismissed: (_) => widget.onDelete(r.id),
              child: InkWell(
                onTap: () => widget.onRestore(r),
                onLongPress: () async {
                  if (await _confirmDelete(context, r.title)) {
                    widget.onDelete(r.id);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              r.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.bodySmall?.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: c.textTertiary),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

Future<bool> _confirmDelete(BuildContext context, String title) async {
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

/// The Plus / model gate: the local AI is the headline, so it gets an icon,
/// a title and one clear action — not a centred wall of small text in an
/// empty sheet.
class _Gate extends StatelessWidget {
  const _Gate({
    super.key,
    required this.title,
    required this.text,
    required this.label,
    required this.onTap,
  });
  final String title, text, label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Space.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: Space.xl),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: c.seriesAt(3),
                borderRadius: BorderRadius.circular(Radii.lg),
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                size: 28,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          Semantics(
            header: true,
            child: Text(title, style: context.tt.headlineMedium),
          ),
          const SizedBox(height: Space.sm),
          Text(
            text,
            style: context.tt.bodyLarge?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              Icon(Icons.lock_outline_rounded, size: 16, color: c.positive),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Questions and chats stay on this phone.',
                  style: context.tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(label: label, onPressed: onTap),
        ],
      ),
    );
  }
}

class _Chat extends ConsumerWidget {
  const _Chat({
    required this.chat,
    required this.scroll,
    required this.onPick,
    required this.onCancel,
    required this.onCorrect,
    required this.onResume,
  });
  final AssistantChat chat;
  final ScrollController scroll;
  final void Function(String) onPick;
  final VoidCallback onCancel;
  final VoidCallback onCorrect;
  final void Function(AskChatRecord) onResume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final tt = context.tt;
    if (chat.lines.isEmpty) {
      final hour = DateTime.now().hour;
      final greeting = hour < 12
          ? 'Good morning'
          : hour < 18
          ? 'Good afternoon'
          : 'Good evening';
      // First prompt is personal when a bill is due soon or a cap is
      // nearly hit (#427); the rest stay generic. Six prompts either way.
      final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
      final contextual = contextualAskPrompt(cards, DateTime.now());
      final prompts = <(IconData, String, String?)>[
        if (contextual != null)
          (Icons.event_note_rounded, contextual.prompt, contextual.why)
        else
          (Icons.event_note_rounded, "What's due in the next 14 days?", null),
        (
          Icons.credit_card_rounded,
          switch (cards.where((c) => c.owned).length) {
            0 => 'Which card should I use for dining?',
            1 => 'Is my card best for dining, or should I use another?',
            final n => 'Which of my $n cards is best for dining?',
          },
          null,
        ),
        (
          Icons.savings_rounded,
          'How much cashback did I earn this month?',
          null,
        ),
        (
          Icons.flight_takeoff_rounded,
          'Do I have any lounge visits left?',
          null,
        ),
        (Icons.receipt_long_rounded, 'Add AED 45 at Example Cafe', null),
        (
          Icons.subscriptions_rounded,
          'Which subscriptions should I look at?',
          null,
        ),
      ];
      return ListView(
        padding: const EdgeInsets.all(Space.gutter),
        children: [
          // One heading only: the sheet title above already says Ask
          // Pulse, so the greeting is a quiet context line, not a rival
          // title (#427).
          _RiseIn(
            index: 0,
            child: Text(
              '$greeting. Ask about your money, or tell Pulse to add a spend.',
              style: tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ),
          if (cards.any((c) => c.owned)) ...[
            const SizedBox(height: Space.md),
            _RiseIn(index: 1, child: _ContextStrip(cards: cards)),
          ],
          if (chat.history.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            Text(
              'PICK UP WHERE YOU LEFT OFF',
              style: tt.labelSmall?.copyWith(
                color: c.textSecondary,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: Space.sm),
            InkWell(
              borderRadius: BorderRadius.circular(Radii.md),
              onTap: () => onResume(chat.history.first),
              child: Container(
                padding: const EdgeInsets.all(Space.md),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(Radii.md),
                ),
                child: Row(
                  children: [
                    Icon(Icons.history_rounded, color: c.accent),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Two lines, so a question like "What's due in
                          // the next 14 days?" reads in full (#509).
                          Text(
                            chat.history.first.title,
                            key: const Key('ask_resume_title'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            chat.history.first.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: c.textTertiary),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: Space.lg),
          Text(
            'TRY ASKING',
            style: tt.labelSmall?.copyWith(
              color: c.textSecondary,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: Space.sm),
          for (final (i, (icon, prompt, why)) in prompts.indexed)
            _RiseIn(
              index: i + 2,
              child: Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: InkWell(
                  key: why == null ? null : const Key('ask_contextual_prompt'),
                  borderRadius: BorderRadius.circular(Radii.md),
                  onTap: () => onPick(prompt),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.all(Space.md),
                    decoration: BoxDecoration(
                      // The personal prompt is the one hero card; the rest
                      // stay calm so hierarchy is obvious at a glance.
                      color: why == null ? c.surface : c.surfaceElevated,
                      border: Border.all(
                        color: why == null ? c.border : c.accent,
                        width: why == null ? 0.5 : 1.2,
                      ),
                      borderRadius: BorderRadius.circular(Radii.md),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 20, color: c.accent),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (why != null)
                                Text(
                                  why.toUpperCase(),
                                  style: tt.labelSmall?.copyWith(
                                    color: c.accent,
                                    letterSpacing: 1.1,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              Text(
                                prompt,
                                style: why == null
                                    ? tt.bodyMedium
                                    : tt.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                              ),
                            ],
                          ),
                        ),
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
            ),
        ],
      );
    }
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.all(Space.lg),
      children: [
        for (final l in chat.lines) ...[
          _Bubble(line: l, onPick: onPick, onCorrect: onCorrect),
          if (l.connectMail) const ConnectMailCard(),
        ],
        if (chat.busy) _Working(chat: chat, onCancel: onCancel),
      ],
    );
  }
}

/// Live, honest progress: only steps that really ran, ticked as they
/// finish, current step spinning, then a skeleton of the answer card.
/// No invented percentages, no fake steps.
class _Working extends StatelessWidget {
  const _Working({required this.chat, required this.onCancel});
  final AssistantChat chat;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final reduced = MediaQuery.disableAnimationsOf(context);
    Widget row(Widget mark, String label, {bool dim = false}) => Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Row(
        children: [
          SizedBox(width: 20, height: 20, child: Center(child: mark)),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              label,
              style: tt.bodyMedium?.copyWith(
                color: dim ? c.textSecondary : c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      liveRegion: true,
      label: chat.step ?? 'Thinking on this phone',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final done in chat.stepsDone)
            row(
              TweenAnimationBuilder<double>(
                tween: Tween(begin: reduced ? 1 : 0.4, end: 1),
                duration: reduced ? Duration.zero : Motion.base,
                curve: Curves.easeOutBack,
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: c.positive,
                ),
              ),
              done,
              dim: true,
            ),
          row(
            reduced
                ? Icon(Icons.more_horiz_rounded, size: 18, color: c.accent)
                : SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.accent,
                    ),
                  ),
            '${chat.step ?? 'Thinking on this phone'}…',
          ),
          const SizedBox(height: Space.sm),
          // Skeleton shaped like the coming answer table: headline, total,
          // then logo+name+amount rows (plain blocks if reduced motion).
          _AnswerSkeleton(reduced: reduced),
          const SizedBox(height: Space.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: Pill('Stop', icon: Icons.stop_rounded, onTap: onCancel),
          ),
        ],
      ),
    );
  }
}

/// Staggered fade/slide entrance for the Ask home. Reduced motion: no-op.
class _RiseIn extends StatelessWidget {
  const _RiseIn({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + index * 55),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) {
        // Each item starts after its stagger slot within the tween.
        final start = (index * 55) / (320 + index * 55);
        final t = ((v - start) / (1 - start)).clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Personal context at a glance: next due, nearest cap, card count.
/// Real records only; nothing is invented when data is missing.
class _ContextStrip extends StatelessWidget {
  const _ContextStrip({required this.cards});
  final List<CreditCard> cards;
  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final owned = [
      for (final x in cards)
        if (x.owned) x,
    ];
    final dues = [
      for (final x in owned)
        if (x.hasDueDate && x.totalDue > 0) x,
    ]..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    String? capLabel;
    var best = 0.5;
    for (final x in owned) {
      for (final e in x.caps.entries) {
        if (e.value.limit > 0 && !e.value.reached && e.value.progress >= best) {
          best = e.value.progress;
          capLabel = '${e.key.label} cap ${(best * 100).round()}% used';
        }
      }
    }
    final chips = <(IconData, String)>[
      if (dues.isNotEmpty)
        (
          Icons.event_note_rounded,
          '${Money.aed(dues.where((x) => x.dueDate.day == dues.first.dueDate.day && x.dueDate.month == dues.first.dueDate.month && x.dueDate.year == dues.first.dueDate.year).fold(0.0, (a, x) => a + x.totalDue), decimals: false)} due '
              '${dues.first.dueDate.day} ${_monthsShort[dues.first.dueDate.month - 1]}',
        ),
      if (capLabel != null) (Icons.savings_rounded, capLabel),
      (
        Icons.credit_card_rounded,
        '${owned.length} card${owned.length == 1 ? '' : 's'}',
      ),
    ];
    return Container(
      key: const Key('ask_context_strip'),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.sm,
      ),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Wrap(
        spacing: Space.lg,
        runSpacing: Space.xs,
        children: [
          for (final (icon, label) in chips)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: c.accent),
                const SizedBox(width: Space.xs),
                Flexible(
                  // No ellipsis: a due amount must wrap at large text,
                  // never truncate.
                  child: Text(
                    label,
                    style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Answer-table skeleton: eyebrow, total, three logo/name/amount rows.
class _AnswerSkeleton extends StatelessWidget {
  const _AnswerSkeleton({required this.reduced});
  final bool reduced;
  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    Widget block({double? width, required double height, double radius = 8}) =>
        reduced
        ? Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(radius),
            ),
          )
        : Skeleton(width: width, height: height, radius: radius);
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          block(width: 110, height: 12),
          const SizedBox(height: Space.sm),
          block(width: 170, height: 30),
          const SizedBox(height: Space.md),
          for (var i = 0; i < 3; i++) ...[
            Row(
              children: [
                block(width: 36, height: 36, radius: 10),
                const SizedBox(width: Space.md),
                Expanded(child: block(height: 14)),
                const SizedBox(width: Space.lg),
                block(width: 64, height: 14),
              ],
            ),
            if (i < 2) Divider(height: Space.lg, color: c.border),
          ],
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.line,
    required this.onPick,
    required this.onCorrect,
  });
  final ChatLine line;
  final void Function(String) onPick;
  final VoidCallback onCorrect;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    if (!line.mine && line.card != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The card carries its own headline; printing it again above
            // the card read as a stutter.
            _AnswerCardView(card: line.card!),
            _HowWorked(line: line),
            _FollowUps(card: line.card!, onPick: onPick, onCorrect: onCorrect),
          ],
        ),
      );
    }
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
            if (!line.mine) _HowWorked(line: line),
            // Plain answers get the correction chip too: "How I worked
            // this out" tells people to tap it, so it must exist here,
            // not only under structured cards.
            if (!line.mine &&
                line.proposals.isEmpty &&
                line.checks.isNotEmpty) ...[
              const SizedBox(height: Space.sm),
              Pill(
                'That’s not right',
                icon: Icons.flag_outlined,
                onTap: onCorrect,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "How I worked this out · N checks · Ts" — expandable, real steps only.
class _HowWorked extends StatelessWidget {
  const _HowWorked({required this.line});
  final ChatLine line;

  @override
  Widget build(BuildContext context) {
    if (line.checks.isEmpty) return const SizedBox.shrink();
    final secs = line.elapsed == null
        ? ''
        : ' · ${(line.elapsed!.inMilliseconds / 1000).toStringAsFixed(line.elapsed!.inMilliseconds < 10000 ? 1 : 0)}s';
    return DisclosureSection(
      title: 'How I worked this out',
      summary:
          '${line.checks.length} check${line.checks.length == 1 ? '' : 's'}$secs · on this phone',
      children: [
        for (final check in line.checks)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: context.pc.positive,
                ),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(check, style: context.tt.bodySmall)),
              ],
            ),
          ),
        Text(
          'Numbers come from your records on this phone, not the model. '
          'If a row looks wrong, tap “That’s not right”.',
          style: context.tt.bodySmall?.copyWith(
            color: context.pc.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _FollowUps extends StatelessWidget {
  const _FollowUps({
    required this.card,
    required this.onPick,
    required this.onCorrect,
  });
  final AnswerCard card;
  final void Function(String) onPick;
  final VoidCallback onCorrect;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.sm),
    child: Wrap(
      spacing: Space.sm,
      runSpacing: Space.sm,
      children: [
        for (final f in card.followUps) Pill(f, onTap: () => onPick(f)),
        Pill('That’s not right', icon: Icons.flag_outlined, onTap: onCorrect),
      ],
    ),
  );
}

const _monthsShort = [
  'JAN',
  'FEB',
  'MAR',
  'APR',
  'MAY',
  'JUN',
  'JUL',
  'AUG',
  'SEP',
  'OCT',
  'NOV',
  'DEC',
];

/// The structured answer: eyebrow, big total, filter chips, then a
/// date | logo | name | amount table with a summed total footer.
class _AnswerCardView extends StatefulWidget {
  const _AnswerCardView({required this.card});
  final AnswerCard card;
  @override
  State<_AnswerCardView> createState() => _AnswerCardViewState();
}

class _AnswerCardViewState extends State<_AnswerCardView> {
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final card = widget.card;
    final f = card.filters.isEmpty ? null : card.filters[_filter];
    final rows = card.rowsFor(f);
    return Container(
      key: const Key('assistant_answer_card'),
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            card.eyebrow,
            style: tt.labelSmall?.copyWith(
              color: c.textSecondary,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: Space.xs),
          Text(card.headline, style: tt.titleMedium),
          // Benefits have no honest money total: the headline is the hero.
          if (card.showTotal)
            AmountText(card.totalMinorFor(f) / 100, size: 34, animate: false),
          if (card.filters.length > 1) ...[
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              children: [
                for (var i = 0; i < card.filters.length; i++)
                  Pill(
                    '${card.filters[i].label} ${card.rowsFor(card.filters[i]).length}',
                    selected: i == _filter,
                    onTap: () => setState(() => _filter = i),
                  ),
              ],
            ),
          ],
          const SizedBox(height: Space.md),
          for (final r in rows) ...[
            Row(
              children: [
                SizedBox(
                  width: 40,
                  child: r.date == null
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${r.date!.day}', style: tt.titleMedium),
                            Text(
                              _monthsShort[r.date!.month - 1],
                              style: tt.labelSmall?.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                ),
                if (r.kind == AnswerRowKind.bank)
                  BankPlate(
                    issuer:
                        r.issuer ?? r.name.replaceAll(RegExp(r' ••\d+$'), ''),
                    height: 30,
                  )
                else if (r.kind == AnswerRowKind.other)
                  // A category row (spend by category) shows that
                  // category's own icon, not a merchant monogram.
                  CategoryIcon.well(
                    SpendCategory.byId(r.categoryId ?? '') ??
                        SpendCategory.other,
                    size: 36,
                  )
                else
                  MerchantMark(
                    merchant: r.name.replaceAll(RegExp(r' ••\d+$'), ''),
                    // Neutral when unknown: guessing Bills could also
                    // resolve the wrong shop-logo domain.
                    category:
                        SpendCategory.byId(r.categoryId ?? '') ??
                        SpendCategory.other,
                    size: 36,
                  ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodyMedium,
                      ),
                      if (r.detail != null)
                        Text(
                          r.detail!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                    ],
                  ),
                ),
                if (r.trailingLabel != null)
                  Flexible(
                    child: Text(
                      r.trailingLabel!,
                      textAlign: TextAlign.end,
                      style: tt.titleSmall?.copyWith(
                        color: r.trailingUrgent ? c.warning : c.accent,
                      ),
                    ),
                  )
                else
                  AmountText(r.amountMinor / 100, size: 16, animate: false),
              ],
            ),
            Divider(height: Space.lg, color: c.border),
          ],
          if (card.showTotal)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${card.totalLabel.toUpperCase()} · ${rows.length} ${card.rowNoun.toUpperCase()}${rows.length == 1 ? '' : 'S'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tt.labelSmall?.copyWith(
                      color: c.textSecondary,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                AmountText(
                  card.totalMinorFor(f) / 100,
                  size: 17,
                  animate: false,
                ),
              ],
            ),
          const SizedBox(height: Space.sm),
          Text(
            '${card.provenance} · ${card.confidence}',
            style: tt.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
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

/// How tall the floating "+" stands above the tab bar, or null while it is not
/// on screen. The tab bar's Scaffold gives its floating-button slot an
/// invisible stand-in of this height, and a floating snackbar is laid out
/// above that slot, so every Undo lands clear of the "+" instead of under it.
final assistantButtonClearance = ValueNotifier<double?>(null);

/// The split pill is 56 tall; see [QuickActionButtons].
const _addButtonHeight = QuickSplitPill.height;

void _publishClearance(double? v) {
  if (assistantButtonClearance.value == v) return;
  // Not during build: the tab bar's Scaffold listens and rebuilds.
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => assistantButtonClearance.value = v,
  );
}

/// One floating "+" at the bottom right of every tab, where a thumb rests.
/// It opens to Type it, Say it and Ask Pulse. It hides behind a sheet and
/// the keyboard, and while the page scrolls.
class AssistantButton extends ConsumerWidget {
  const AssistantButton({
    super.key,
    required this.location,
    required this.modals,
    this.hidden,
  });

  /// How many sheets or dialogs are open; the buttons hide while one is.
  final ValueListenable<int> modals;

  /// True while the page is scrolling: slide away, come back once it stops.
  final ValueListenable<bool>? hidden;

  /// The current route path, to sit above the tab bar on the five tabs.
  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only on the five tabs: on a drill-down screen the buttons would sit on
    // top of its switches and links.
    final onTab = _tabRoutes.contains(location);
    if (!onTab) {
      _publishClearance(null);
      return const SizedBox.shrink();
    }
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboard) {
      _publishClearance(null);
      return const SizedBox.shrink();
    }
    // A first-visit tip takes its own space above the tab bar and TipDock
    // reserves this pill's band under the tip card, so the pill stays in
    // its usual corner and never has to lift over the page. Unmounting
    // the pill while a tip shows (tried in #473) broke the first Home
    // after setup and any menu/Undo already in flight when the tip's
    // 900ms delay elapsed: Add/Ask/Say simply vanished mid-interaction.
    // The pill's own coach still waits its turn (suppressCoach below).
    final bottom =
        MediaQuery.viewPaddingOf(context).bottom +
        AppShellItems.barHeight(context) +
        Space.lg;
    // One teaching card at a time: while a first-visit tab tip is up, the
    // quick-button coach waits its turn instead of stacking a second
    // black card over the tip and the page. At large text the coach card
    // grows over the rows it floats above; the pill's long-press and
    // Settings still teach customising without covering the page.
    final suppressCoach =
        ref.watch(tipControllerProvider).shown != null ||
        MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final button = Positioned(
      right: Space.lg,
      bottom: bottom,
      child: ListenableBuilder(
        listenable: Listenable.merge([modals, coachOpen]),
        builder: (context, child) => modals.value > 0 || coachOpen.value > 0
            ? const SizedBox.shrink()
            : child!,
        child: ValueListenableBuilder<bool>(
          valueListenable: hidden ?? ValueNotifier<bool>(false),
          builder: (context, away, child) => IgnorePointer(
            ignoring: away,
            child: AnimatedSlide(
              duration: Motion.fast,
              curve: Curves.easeOut,
              offset: away ? const Offset(0, 1.6) : Offset.zero,
              child: AnimatedOpacity(
                duration: Motion.fast,
                opacity: away ? 0 : 1,
                child: child,
              ),
            ),
          ),
          child: QuickActionButtons(
            collapse: hidden,
            open: quickMenuOpen,
            suppressCoach: suppressCoach,
          ),
        ),
      ),
    );
    // While the three choices are open, a light veil dims the page behind
    // them so they read at any text size. A tap or a drag on it closes them
    // without also pressing whatever sits underneath.
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: Listenable.merge([quickMenuOpen, quickButtonState]),
        builder: (context, child) {
          final open = quickMenuOpen.value;
          // A little air between a snackbar and the "+" under it — and
          // above the coach/suggestion card when one floats over the
          // pill, whose dismiss X otherwise sits exactly where a
          // snackbar's Undo lands and eats its tap (the compact coach
          // in #473 moved that X onto Undo on Budget).
          final qb = quickButtonState.value;
          final cardShown =
              !open &&
              ((!suppressCoach && qb.loaded && !qb.coachSeen) ||
                  quickButtonSuggestion(qb) != null);
          _publishClearance(
            _addButtonHeight + Space.sm + (cardShown ? 156 : 0),
          );
          return Stack(
            children: [
              if (open)
                Positioned.fill(
                  child: Semantics(
                    label: 'Close the menu',
                    button: true,
                    onTap: () => quickMenuOpen.value = false,
                    child: GestureDetector(
                      key: const Key('quick_scrim'),
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (_) => quickMenuOpen.value = false,
                      onVerticalDragStart: (_) => quickMenuOpen.value = false,
                      onHorizontalDragStart: (_) => quickMenuOpen.value = false,
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: context.pc.isDark ? 0.45 : 0.28,
                        ),
                      ),
                    ),
                  ),
                ),
              // Keyed, so the veil coming and going never rebuilds the buttons.
              KeyedSubtree(key: const ValueKey('quick_buttons'), child: child!),
            ],
          );
        },
        child: button,
      ),
    );
  }
}

/// True while the "+" shows its three choices; the veil behind them follows.
final quickMenuOpen = ValueNotifier<bool>(false);

/// One split pill at the bottom right (#302). The main segment runs the
/// user's 1-tap shortcut (Say it by default); the chevron opens three
/// choices above it: scan a receipt, type a payment, say it, or Ask Pulse. A second
/// chevron tap, a choice, or any scroll closes them again, so the stack
/// never covers the page for long. Long-press either segment customises
/// the shortcut; a one-time coach and a quiet most-used suggestion sit
/// above the pill, never over a sheet, keyboard or scroll (the caller
/// hides the whole stack then).
///
/// Keys: `quick_shortcut` is the main segment, `quick_add` the chevron;
/// `quick_add_manual`, `quick_voice`, `quick_scan` and
/// `assistant_button` are the four choices.
class QuickActionButtons extends StatefulWidget {
  const QuickActionButtons({
    super.key,
    this.collapse,
    this.open,
    this.onAction,
    this.suppressCoach = false,
  });

  /// Test seam: when set, actions report here instead of opening sheets.
  final ValueChanged<QuickShortcut>? onAction;

  /// True while another teaching card (the tab tip) is showing.
  final bool suppressCoach;

  /// Fires when the page scrolls or the buttons slide away: close the choices.
  final Listenable? collapse;

  /// Shared open flag, so a veil behind the choices can show and close them.
  final ValueNotifier<bool>? open;

  @override
  State<QuickActionButtons> createState() => _QuickActionButtonsState();
}

class _QuickActionButtonsState extends State<QuickActionButtons> {
  late ValueNotifier<bool> _flag = widget.open ?? ValueNotifier<bool>(false);
  bool get _open => _flag.value;
  set _open(bool v) => _flag.value = v;

  @override
  void initState() {
    super.initState();
    loadQuickButton();
    quickButtonState.addListener(_rebuild);
    _flag.addListener(_rebuild);
    widget.collapse?.addListener(_close);
  }

  @override
  void didUpdateWidget(QuickActionButtons old) {
    super.didUpdateWidget(old);
    if (old.collapse != widget.collapse) {
      old.collapse?.removeListener(_close);
      widget.collapse?.addListener(_close);
    }
    if (old.open != widget.open) {
      _flag.removeListener(_rebuild);
      _flag = widget.open ?? ValueNotifier<bool>(false);
      _flag.addListener(_rebuild);
    }
  }

  @override
  void dispose() {
    widget.collapse?.removeListener(_close);
    quickButtonState.removeListener(_rebuild);
    _flag.removeListener(_rebuild);
    // The veil must not outlive the button (a sheet or another screen).
    if (_flag.value) {
      final flag = _flag;
      WidgetsBinding.instance.addPostFrameCallback((_) => flag.value = false);
    }
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _close() {
    if (_open && mounted) _open = false;
  }

  void _pick(VoidCallback action) {
    _open = false;
    // Count uses for the suggestion prompt, without touching the choices:
    // identity tells which action this is.
    if (action == _ask) recordQuickUse(QuickShortcut.ask);
    if (action == _addByHand) recordQuickUse(QuickShortcut.type);
    if (action == showVoiceLog) recordQuickUse(QuickShortcut.say);
    if (action == _scan) recordQuickUse(QuickShortcut.scan);
    action();
  }

  /// The main segment: 1 tap to the shortcut. "Ask each time" keeps the
  /// old behaviour — the tap opens the choices instead.
  void _runShortcut() {
    final shortcut = quickButtonState.value.shortcut;
    if (shortcut == QuickShortcut.askEachTime) {
      _toggleChoices();
      return;
    }
    recordQuickUse(shortcut);
    _open = false;
    final onAction = widget.onAction;
    if (onAction != null) {
      onAction(shortcut);
      return;
    }
    switch (shortcut) {
      case QuickShortcut.say:
        showVoiceLog();
      case QuickShortcut.type:
        _addByHand();
      case QuickShortcut.scan:
        _scan();
      case QuickShortcut.ask:
        _ask();
      case QuickShortcut.askEachTime:
        break;
    }
  }

  void _toggleChoices() {
    // Using the chevron is the coach's lesson learned: never show it again.
    dismissQuickCoach();
    _open = !_open;
  }

  void _customise() {
    dismissQuickCoach();
    _open = false;
    showQuickCustomise(context);
  }

  void _addByHand() {
    final root = rootNavigatorKey.currentContext;
    if (root != null && demoTakesOver(root, DemoAction.addPayment)) return;
    if (root != null) {
      showPulseSheet<void>(root, builder: (_) => const AddManualTxSheet());
    }
  }

  void _scan() {
    final root = rootNavigatorKey.currentContext;
    if (root != null && demoTakesOver(root, DemoAction.addPayment)) return;
    if (root != null) {
      showPulseSheet<void>(root, builder: (_) => const ScanReceiptSheet());
    }
  }

  void _ask() {
    final root = rootNavigatorKey.currentContext;
    if (root != null) showAssistant(root);
  }

  @override
  Widget build(BuildContext context) {
    final choices = <Widget>[
      // The local AI is the headline, so inside the one expandable button
      // Ask Pulse is the distinct choice: taller, indigo (series slot 3,
      // white on it 7.7:1 light / 4.9:1 dark), and named for where it runs.
      // Type it / Say it stay the calm accent. No second floating entry:
      // the user chose one button that expands.
      _Fab(
        key: const Key('assistant_button'),
        label: 'Ask Pulse, on this phone',
        caption: 'Ask Pulse',
        icon: Icons.auto_awesome_rounded,
        height: 56,
        fill: context.pc.seriesAt(3),
        ink: Colors.white,
        onTap: () => _pick(_ask),
      ),
      // Paper receipt: scan, review, save. Never auto-books (#427).
      _Fab(
        key: const Key('quick_scan'),
        label: 'Scan a receipt, read on this phone',
        caption: 'Scan',
        icon: Icons.document_scanner_rounded,
        height: 48,
        onTap: () => _pick(_scan),
      ),
      // Say it instead of typing: one tap, speak, done.
      _Fab(
        key: const Key('quick_voice'),
        label: 'Log a payment by voice',
        caption: 'Say it',
        icon: Icons.mic_rounded,
        height: 48,
        onTap: () => _pick(showVoiceLog),
      ),
      _Fab(
        key: const Key('quick_add_manual'),
        label: 'Log a payment by hand',
        caption: 'Type it',
        icon: Icons.edit_rounded,
        height: 48,
        onTap: () => _pick(_addByHand),
      ),
    ];
    final qb = quickButtonState.value;
    final suggestion = _open ? null : quickButtonSuggestion(qb);
    final showCoach =
        !_open && !widget.suppressCoach && qb.loaded && !qb.coachSeen;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (showCoach) ...[
          QuickCoachCard(shortcut: qb.shortcut, onDismiss: dismissQuickCoach),
          const SizedBox(height: Space.sm),
        ] else if (suggestion != null) ...[
          QuickSuggestionCard(
            action: suggestion,
            onAccept: () => setQuickShortcut(suggestion),
            onDismiss: () => dismissQuickSuggestion(suggestion),
          ),
          const SizedBox(height: Space.sm),
        ],
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : Motion.fast,
          curve: Curves.easeOut,
          alignment: Alignment.bottomRight,
          child: _open
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final c in choices) ...[
                      c,
                      const SizedBox(height: Space.sm),
                    ],
                  ],
                )
              : const SizedBox(width: 60),
        ),
        QuickSplitPill(
          shortcut: qb.shortcut,
          open: _open,
          onMain: _runShortcut,
          onChevron: _toggleChoices,
          onCustomise: _customise,
        ),
      ],
    );
  }
}

class _Fab extends StatelessWidget {
  const _Fab({
    super.key,
    required this.label,
    this.caption,
    required this.icon,
    required this.onTap,
    required this.height,
    this.fill,
    this.ink,
  });
  final String label;

  /// Overrides for the headline choice (Ask Pulse); null = accent/onAccent.
  final Color? fill;
  final Color? ink;

  /// Null for a round, icon-only button.
  final String? caption;
  final IconData icon;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final big = height >= 56;
    final fg = ink ?? c.onAccent;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          height: height,
          width: caption == null ? height : null,
          padding: caption == null
              ? EdgeInsets.zero
              : EdgeInsets.symmetric(horizontal: big ? 22 : 16),
          decoration: BoxDecoration(
            color: fill ?? c.accent,
            borderRadius: BorderRadius.circular(height / 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: big ? 28 : 20, color: fg),
              if (caption != null) ...[
                const SizedBox(width: Space.sm),
                Text(
                  caption!,
                  // Like the tab bar and Segmented: the fixed-height pill
                  // grows its words to 1.3x at most, so it still fits a
                  // narrow screen at the largest text sizes. The
                  // semantics label above is never shortened.
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.3),
                  maxLines: 1,
                  style: (big ? context.tt.titleMedium : context.tt.labelLarge)!
                      .copyWith(color: fg, fontWeight: FontWeight.w700),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
