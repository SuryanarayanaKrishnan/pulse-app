import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/assistant_providers.dart';
import '../../core/router/router.dart';
import '../../core/router/app_shell.dart' show AppShellItems;
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../coach/coach.dart' show coachOpen;
import '../tour/tab_tip.dart' show tipControllerProvider;
import '../transactions/tx_detail_sheet.dart' show AddManualTxSheet;
import '../../core/ai/assistant_routes.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;
import '../voice/voice_sheet.dart' show showVoiceLog;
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
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    '${chat.step ?? 'Thinking on this phone'}…',
                    key: const Key('assistant_step'),
                    style: tt.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ),
              ],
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

/// How tall the floating "+" stands above the tab bar (its own height, plus
/// the lift when a first-visit tip sits under it), or null while it is not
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
/// It opens to Type it, Say it and Ask Pulse. It hides behind a sheet, the
/// keyboard and the first-visit tip, and while the page scrolls.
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
    // A first-visit tip sits just above the tab bar: stay clear of it.
    final tip = onTab && ref.watch(tipControllerProvider).shown != null;
    // The tip's words grow with large text, and so does its card.
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 3.0);
    final bottom =
        MediaQuery.viewPaddingOf(context).bottom +
        (onTab ? AppShellItems.barHeight(context) + Space.lg : Space.lg) +
        (tip ? 84 * textScale : 0);
    // A little air between a snackbar and the "+" under it.
    _publishClearance(_addButtonHeight + Space.sm + (tip ? 84 * textScale : 0));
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
          child: QuickActionButtons(collapse: hidden, open: quickMenuOpen),
        ),
      ),
    );
    // While the three choices are open, a light veil dims the page behind
    // them so they read at any text size. A tap or a drag on it closes them
    // without also pressing whatever sits underneath.
    return Positioned.fill(
      child: ValueListenableBuilder<bool>(
        valueListenable: quickMenuOpen,
        builder: (context, open, child) => Stack(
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
        ),
        child: button,
      ),
    );
  }
}

/// True while the "+" shows its three choices; the veil behind them follows.
final quickMenuOpen = ValueNotifier<bool>(false);

/// One split pill at the bottom right (#302). The main segment runs the
/// user's 1-tap shortcut (Say it by default); the chevron opens three
/// choices above it: type a payment, say it, or Ask Pulse. A second
/// chevron tap, a choice, or any scroll closes them again, so the stack
/// never covers the page for long. Long-press either segment customises
/// the shortcut; a one-time coach and a quiet most-used suggestion sit
/// above the pill, never over a sheet, keyboard or scroll (the caller
/// hides the whole stack then).
///
/// Keys: `quick_shortcut` is the main segment, `quick_add` the chevron;
/// `quick_add_manual`, `quick_voice` and `assistant_button` are the
/// three choices.
class QuickActionButtons extends StatefulWidget {
  const QuickActionButtons({
    super.key,
    this.collapse,
    this.open,
    this.onAction,
  });

  /// Test seam: when set, actions report here instead of opening sheets.
  final ValueChanged<QuickShortcut>? onAction;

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
    final showCoach = !_open && qb.loaded && !qb.coachSeen;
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
    this.turned = false,
    this.fill,
    this.ink,
  });
  final String label;

  /// The "+" turns into an "x" while the choices are open.
  final bool turned;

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
              AnimatedRotation(
                turns: turned ? 0.125 : 0,
                duration: Motion.fast,
                child: Icon(icon, size: big ? 28 : 20, color: fg),
              ),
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
