import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ask_trial.dart';
import '../../core/ai/assistant_providers.dart';
import '../../core/router/router.dart';
import '../../core/router/app_shell.dart' show AppShellItems;
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart' show sessionProvider;
import '../coach/coach.dart' show coachOpen;
import '../tour/intro/intro_marks.dart';
import '../tour/tab_tip.dart' show tipControllerProvider;
import '../transactions/scan_receipt_sheet.dart' show ScanReceiptSheet;
import '../transactions/tx_detail_sheet.dart' show AddManualTxSheet;
import '../../core/ai/assistant_routes.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;
import '../voice/voice_sheet.dart' show showVoiceLog;
import 'ai_setup_line.dart';
import 'answers/answer_view.dart';
import 'ask_chats.dart';
import 'ask_start.dart';
import 'ask_trial_bar.dart';
import 'connect_mail_card.dart';
import 'quick_button.dart';

const _tabRoutes = {
  Routes.home,
  Routes.budget,
  Routes.cards,
  Routes.splits,
  Routes.wealth,
};

/// Opens the assistant over everything, from any screen. [question] waits in
/// the box, unsent, for the person to send or change.
Future<void> showAssistant(BuildContext context, {String? question}) =>
    showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => AssistantSheet(appContext: context, question: question),
    );

/// Goes to [route] from [app], a context under the router: a tab switches,
/// anything else opens on top.
void openAppRoute(BuildContext app, String route) {
  if (_tabRoutes.contains(route)) {
    GoRouter.of(app).go(route);
  } else {
    GoRouter.of(app).push(route);
  }
}

/// Chat with the on-device assistant. It answers from your data, and every
/// change it proposes waits here for a yes.
class AssistantSheet extends ConsumerStatefulWidget {
  const AssistantSheet({super.key, required this.appContext, this.question});

  /// Put in the box when it opens (a spoken question the rules could not
  /// answer).
  final String? question;

  /// A context under the router, to open screens after the sheet closes.
  final BuildContext appContext;

  @override
  ConsumerState<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends ConsumerState<AssistantSheet> {
  bool _showHistory = false;
  late final _text = TextEditingController(text: widget.question);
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
    openAppRoute(app, route);
  }

  void _send() {
    final t = _text.text;
    if (t.trim().isEmpty || ref.read(assistantChatProvider).busy) return;
    // A follow-up tapped after the last free answer.
    if (ref.read(assistantAccessProvider) == AssistantAccess.needsPlus &&
        !ref.read(sessionProvider).demo &&
        ref.read(freeAsksLeftProvider) == 0) {
      _text.clear();
      return _open(Routes.plus);
    }
    HapticFeedback.selectionClick();
    _text.clear();
    setState(() => _showHistory = false);
    ref.read(assistantChatProvider.notifier).send(t);
    // Asked from the sheet: the Ask intro has done its job (#662).
    ref.read(introMarksProvider.notifier).mark(IntroFact.askedPulse);
  }

  void _ask(String question) {
    _text.text = question;
    _send();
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

  void _newChat() {
    setState(() => _showHistory = false);
    ref.read(assistantChatProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final access = ref.watch(assistantAccessProvider);
    final chat = ref.watch(assistantChatProvider);
    ref.listen(assistantChatProvider, (_, _) => _toEnd());
    // Without the paid plan a few questions are free (#730). Not counted in
    // the demo: that money is not the person's own.
    final counted =
        access == AssistantAccess.needsPlus && !ref.watch(sessionProvider).demo;
    final left = counted ? ref.watch(freeAsksLeftProvider) : null;
    final usedUp = left == 0;
    final ready = access == AssistantAccess.needsPlus
        ? !counted || (left ?? 0) > 0
        : true;
    // Answers already given stay readable after the last free one.
    final chats = ready || (usedUp && chat.history.isNotEmpty);
    if (chats && _showHistory) {
      // The chats list is its own page inside the sheet, with its own back
      // and new-chat buttons (#500).
      return AskChatsView(
        chats: chat.history,
        onBack: () => setState(() => _showHistory = false),
        onOpen: (r) {
          setState(() => _showHistory = false);
          ref.read(assistantChatProvider.notifier).restore(r);
        },
        onDelete: ref.read(assistantChatProvider.notifier).deleteHistory,
        onNew: _newChat,
      );
    }
    final start = ready && chat.lines.isEmpty;
    // The sheet frame already sits this above the keyboard.
    return DecoratedBox(
      // The start screen sits in a soft wash of Pulse's own accent (#500).
      decoration: start ? askWash(c) : const BoxDecoration(),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.md,
              Space.md,
              Space.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    // Scales down rather than overflow at large text.
                    child: chats
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: _ChatsPill(
                              count: chat.history.length,
                              onTap: () => setState(() => _showHistory = true),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                Flexible(
                  flex: 0,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      children: [
                        Text(
                          'Ask Pulse',
                          style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'ON THIS PHONE',
                          style: tt.labelSmall?.copyWith(
                            color: c.textSecondary,
                            letterSpacing: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Shrinks rather than overflows at large text sizes (2x text
                // with a chat open ran 12 px past the edge, #584).
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (chat.lines.isNotEmpty)
                          IconButton(
                            key: const Key('assistant_clear'),
                            tooltip: 'New chat',
                            icon: const Icon(Icons.edit_square),
                            onPressed: _newChat,
                          ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded),
                          style: IconButton.styleFrom(
                            backgroundColor: c.surface,
                            side: BorderSide(color: c.border, width: 0.5),
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!start) Divider(height: 1, color: c.border),
          Expanded(
            child: _WithSetupLine(
              show: access == AssistantAccess.needsModel,
              child: switch (access) {
                // The count is still being read.
                AssistantAccess.needsPlus when counted && left == null =>
                  const SizedBox.shrink(),
                AssistantAccess.needsPlus when usedUp && chat.lines.isEmpty =>
                  _Gate(
                    key: const Key('assistant_needs_plus'),
                    title: 'Ask Pulse, on this phone',
                    lead: freeAsksUsedText,
                    text:
                        'Ask Pulse is part of Pulse Pro. With Pro, Pulse downloads '
                        'its on-device AI once, and your questions never leave your '
                        'phone. In this beta the payment is a test and nothing is '
                        'charged.',
                    label: 'See Pro',
                    onTap: () => _open(Routes.plus),
                  ),
                _ when start => AskStartView(
                  chat: chat,
                  onPick: _ask,
                  onResume: (r) =>
                      ref.read(assistantChatProvider.notifier).restore(r),
                  onAllChats: () => setState(() => _showHistory = true),
                ),
                _ => _Chat(
                  chat: chat,
                  scroll: _scroll,
                  onPick: _ask,
                  onCancel: ref.read(assistantChatProvider.notifier).cancelAsk,
                  // Only the model can take a correction, so without it there
                  // is no button that leads nowhere.
                  onCorrect: access == AssistantAccess.ready
                      ? () => _text.text = 'That is not right: '
                      : null,
                ),
              },
            ),
          ),
          // Also after the last free question: it may have been "add 50 at
          // Carrefour", which still waits for its yes.
          if (chat.pending.isNotEmpty && !chat.busy) const _ConfirmBar(),
          if (usedUp && chat.lines.isNotEmpty)
            FreeAsksUsedBar(onSeePlan: () => _open(Routes.plus)),
          if (ready) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.sm,
                Space.lg,
                0,
              ),
              child: Container(
                padding: const EdgeInsets.only(left: Space.lg, right: 6),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(Radii.pill),
                  border: Border.all(color: c.border),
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
                        style: tt.bodyLarge,
                        decoration: InputDecoration(
                          hintText: 'Ask, or add a spend',
                          hintStyle: tt.bodyLarge?.copyWith(
                            color: c.textTertiary,
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: Space.lg,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('assistant_send'),
                      tooltip: chat.busy ? 'Working' : 'Send',
                      style: IconButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: c.onAccent,
                        disabledBackgroundColor: c.surfaceElevated,
                        fixedSize: const Size(44, 44),
                      ),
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
            ),
            if (left != null) FreeAsksLine(left),
            SizedBox(
              height: MediaQuery.viewPaddingOf(context).bottom + Space.sm,
            ),
          ],
        ],
      ),
    );
  }
}

/// "Chats 3": the way into saved chats, labelled so people know they are
/// kept (#499), not a bare history icon.
class _ChatsPill extends StatelessWidget {
  const _ChatsPill({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    return Semantics(
      button: true,
      label: count == 0
          ? 'Chats, none saved yet'
          : 'Chats, $count saved on this phone',
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: StadiumBorder(side: BorderSide(color: c.border, width: 0.5)),
        child: InkWell(
          key: const Key('assistant_history'),
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.md),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.format_list_bulleted_rounded,
                    size: 20,
                    color: c.textPrimary,
                  ),
                  const SizedBox(width: Space.sm),
                  Text('Chats', style: tt.bodyLarge),
                  if (count > 0) ...[
                    const SizedBox(width: Space.sm),
                    Text(
                      '$count',
                      style: tt.bodyMedium?.copyWith(color: c.textTertiary),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The setup line over the chat, for the paid plan without its model yet:
/// the rules answer meanwhile, so nobody waits for the download (#730). It
/// steps aside when the keyboard leaves little room.
class _WithSetupLine extends StatelessWidget {
  const _WithSetupLine({required this.show, required this.child});
  final bool show;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Column(
      children: [
        if (show && box.maxHeight >= 300)
          const Padding(
            key: Key('assistant_needs_model'),
            padding: EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
            child: AiSetupLine(),
          ),
        Expanded(child: child),
      ],
    ),
  );
}

/// The Plus gate: the local AI is the headline, so it gets an icon,
/// a title and one clear action — not a centred wall of small text in an
/// empty sheet.
class _Gate extends StatelessWidget {
  const _Gate({
    super.key,
    required this.title,
    required this.text,
    required this.label,
    required this.onTap,
    this.lead,
  });
  final String title, text, label;

  /// Why the gate is here now, above the rest.
  final String? lead;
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
          if (lead != null) ...[
            Text(lead!, style: context.tt.bodyLarge),
            const SizedBox(height: Space.sm),
          ],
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
  });
  final AssistantChat chat;
  final ScrollController scroll;
  final void Function(String) onPick;
  final VoidCallback onCancel;
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    if (!line.mine && line.card != null) {
      // Structured answer (#501, #503): lead, hero, list/verdict, where it
      // came from, how it was worked out, follow-ups.
      return Padding(
        padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xl),
        child: AnswerView(
          card: line.card!,
          checks: line.checks,
          elapsed: line.elapsed,
          onPick: onPick,
          onCorrect: onCorrect,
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
            if (!line.mine)
              _HowWorked(line: line, canCorrect: onCorrect != null),
            // Plain answers get the correction chip too: "How I worked
            // this out" tells people to tap it, so it must exist here,
            // not only under structured cards.
            if (!line.mine &&
                onCorrect != null &&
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
  const _HowWorked({required this.line, required this.canCorrect});
  final ChatLine line;
  final bool canCorrect;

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
          'Numbers come from your records on this phone, not the model.'
          '${canCorrect ? ' If a row looks wrong, tap “That’s not right”.' : ''}',
          style: context.tt.bodySmall?.copyWith(
            color: context.pc.textSecondary,
          ),
        ),
      ],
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
              onPressed: () {
                // Sample money is not changed; the person's own can be.
                if (ref.read(sessionProvider).demo) {
                  final root = rootNavigatorKey.currentContext ?? context;
                  Navigator.of(context).pop();
                  demoTakesOver(root, DemoAction.start);
                  return;
                }
                ctl.confirm();
              },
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
    // black card over the tip and the page. At large text the coach docks
    // to one slim line instead of hiding (#666), so Settings' replay works
    // there too.
    final suppressCoach = ref.watch(tipControllerProvider).shown != null;
    // The demo shows sample money: the tip waits for the person's own, so
    // it is neither shown nor used up there (#666), like the tab tips.
    final session = ref.watch(sessionProvider);
    final docked =
        MediaQuery.textScalerOf(context).scale(1) > QuickCoachCard.dockFrom;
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
          child: ListenableBuilder(
            listenable: session,
            builder: (context, _) => QuickActionButtons(
              collapse: hidden,
              open: quickMenuOpen,
              suppressCoach: suppressCoach,
              demo: session.demo,
            ),
          ),
        ),
      ),
    );
    // While the three choices are open, a light veil dims the page behind
    // them so they read at any text size. A tap or a drag on it closes them
    // without also pressing whatever sits underneath.
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          quickMenuOpen,
          quickButtonState,
          session,
        ]),
        builder: (context, child) {
          final open = quickMenuOpen.value;
          // A little air between a snackbar and the "+" under it — and
          // above the coach/suggestion card when one floats over the
          // pill, whose dismiss X otherwise sits exactly where a
          // snackbar's Undo lands and eats its tap (the compact coach
          // in #473 moved that X onto Undo on Budget).
          final qb = quickButtonState.value;
          final coachShown =
              !open &&
              !suppressCoach &&
              !session.demo &&
              qb.loaded &&
              !qb.coachSeen;
          final suggestionShown = !open && quickButtonSuggestion(qb) != null;
          final card = coachShown
              ? (docked ? QuickCoachCard.dockedHeight + Space.sm : 156)
              : suggestionShown
              ? 156
              : 0;
          _publishClearance(_addButtonHeight + Space.sm + card);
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
    this.demo = false,
  });

  /// Test seam: when set, actions report here instead of opening sheets.
  final ValueChanged<QuickShortcut>? onAction;

  /// True while another teaching card (the tab tip) is showing.
  final bool suppressCoach;

  /// In the demo the coach is neither shown nor used up: it waits for the
  /// person's own money (#666).
  final bool demo;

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
    // Not in the demo, where the coach was never shown.
    if (!widget.demo) dismissQuickCoach();
    _open = !_open;
  }

  void _customise() {
    if (!widget.demo) dismissQuickCoach();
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
        !_open &&
        !widget.suppressCoach &&
        !widget.demo &&
        qb.loaded &&
        !qb.coachSeen;
    final docked =
        MediaQuery.textScalerOf(context).scale(1) > QuickCoachCard.dockFrom;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (showCoach) ...[
          QuickCoachCard(
            shortcut: qb.shortcut,
            onDismiss: dismissQuickCoach,
            docked: docked,
          ),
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
