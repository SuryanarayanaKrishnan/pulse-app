import 'dart:convert';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// What the split pill's main segment does in one tap (#302).
enum QuickShortcut { say, type, scan, ask, askEachTime }

extension QuickShortcutCopy on QuickShortcut {
  String get caption => switch (this) {
    QuickShortcut.say => 'Say it',
    QuickShortcut.type => 'Type it',
    QuickShortcut.scan => 'Scan',
    QuickShortcut.ask => 'Ask Pulse',
    QuickShortcut.askEachTime => 'Add',
  };

  String get semanticsLabel => switch (this) {
    QuickShortcut.say => 'Say it, log a payment by voice',
    QuickShortcut.type => 'Type it, log a payment by hand',
    QuickShortcut.scan => 'Scan a receipt, read on this phone',
    QuickShortcut.ask => 'Ask Pulse, on this phone',
    QuickShortcut.askEachTime => 'Log a payment or ask Pulse',
  };

  IconData get icon => switch (this) {
    QuickShortcut.say => Icons.mic_rounded,
    QuickShortcut.type => Icons.edit_rounded,
    QuickShortcut.scan => Icons.document_scanner_rounded,
    QuickShortcut.ask => Icons.auto_awesome_rounded,
    QuickShortcut.askEachTime => Icons.add,
  };

  /// Name used in the customise sheet and the suggestion prompt.
  String get choiceName => switch (this) {
    QuickShortcut.say => 'Say it',
    QuickShortcut.type => 'Type it',
    QuickShortcut.scan => 'Scan a receipt',
    QuickShortcut.ask => 'Ask Pulse',
    QuickShortcut.askEachTime => 'Ask each time',
  };
}

/// Persisted quick-button state: the 1-tap shortcut, whether the one-time
/// coach has been seen, and how often each action was used (for the quiet
/// "make X your shortcut?" suggestion — never a silent change).
class QuickButtonState {
  const QuickButtonState({
    this.shortcut = QuickShortcut.say,
    this.explicit = false,
    this.coachSeen = false,
    this.loaded = false,
    this.counts = const {},
    this.suggestionDismissed,
  });

  /// Main-segment action. Defaults to Say it, the fastest daily capture.
  final QuickShortcut shortcut;

  /// True once the user picked a shortcut themselves (long-press or
  /// Settings). An explicit choice always wins: no suggestion after it.
  final bool explicit;

  final bool coachSeen;

  /// False until storage has been read, so the coach never flashes for
  /// someone who already dismissed it.
  final bool loaded;

  /// Uses per action (askEachTime is not an action and is never counted).
  final Map<QuickShortcut, int> counts;

  /// The action whose suggestion was dismissed; not offered again.
  final QuickShortcut? suggestionDismissed;

  QuickButtonState copyWith({
    QuickShortcut? shortcut,
    bool? explicit,
    bool? coachSeen,
    bool? loaded,
    Map<QuickShortcut, int>? counts,
    QuickShortcut? suggestionDismissed,
    bool clearSuggestionDismissed = false,
  }) => QuickButtonState(
    shortcut: shortcut ?? this.shortcut,
    explicit: explicit ?? this.explicit,
    coachSeen: coachSeen ?? this.coachSeen,
    loaded: loaded ?? this.loaded,
    counts: counts ?? this.counts,
    suggestionDismissed: clearSuggestionDismissed
        ? null
        : suggestionDismissed ?? this.suggestionDismissed,
  );
}

/// The suggestion rule (#302): after at least 5 uses with at least 70% on
/// one action, offer — once, quietly — to make it the 1-tap shortcut.
/// Returns null when there is nothing to suggest: too few uses, no clear
/// favourite, the favourite already is the shortcut, the user already
/// chose explicitly, or they dismissed this suggestion before.
QuickShortcut? quickButtonSuggestion(QuickButtonState s) {
  if (s.explicit) return null;
  final total = s.counts.values.fold(0, (a, b) => a + b);
  if (total < 5) return null;
  QuickShortcut? best;
  var bestCount = 0;
  for (final e in s.counts.entries) {
    if (e.value > bestCount) {
      best = e.key;
      bestCount = e.value;
    }
  }
  if (best == null || best == s.shortcut) return null;
  if (best == s.suggestionDismissed) return null;
  if (bestCount / total < 0.7) return null;
  return best;
}

/// Shared state, like `quickMenuOpen`: the floating button and Settings
/// both follow it, with no provider scope required.
final quickButtonState = ValueNotifier<QuickButtonState>(
  const QuickButtonState(),
);

/// Tests turn persistence off so a mocked store cannot leak between cases.
@visibleForTesting
bool quickButtonPersist = true;

const _kShortcut = 'quick_button_shortcut';
const _kExplicit = 'quick_button_explicit';
const _kCoachSeen = 'quick_button_coach_seen';
const _kCounts = 'quick_button_counts';
const _kDismissed = 'quick_button_suggestion_dismissed';

bool _loadStarted = false;

/// Reads storage once. Safe to call on every build.
void loadQuickButton() {
  if (_loadStarted || !quickButtonPersist) return;
  _loadStarted = true;
  () async {
    try {
      final p = await SharedPreferences.getInstance();
      final counts = <QuickShortcut, int>{};
      final raw = p.getString(_kCounts);
      if (raw != null) {
        for (final e in (jsonDecode(raw) as Map).entries) {
          final action = QuickShortcut.values
              .where((v) => v.name == e.key)
              .firstOrNull;
          if (action != null && e.value is int) counts[action] = e.value;
        }
      }
      quickButtonState.value = QuickButtonState(
        shortcut:
            QuickShortcut.values
                .where((v) => v.name == p.getString(_kShortcut))
                .firstOrNull ??
            QuickShortcut.say,
        explicit: p.getBool(_kExplicit) ?? false,
        coachSeen: p.getBool(_kCoachSeen) ?? false,
        loaded: true,
        counts: counts,
        suggestionDismissed: QuickShortcut.values
            .where((v) => v.name == p.getString(_kDismissed))
            .firstOrNull,
      );
    } catch (_) {
      // No storage (tests, private mode): defaults, coach still shows once
      // per session rather than never.
      quickButtonState.value = quickButtonState.value.copyWith(loaded: true);
    }
  }();
}

Future<void> _save() async {
  if (!quickButtonPersist) return;
  final s = quickButtonState.value;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kShortcut, s.shortcut.name);
    await p.setBool(_kExplicit, s.explicit);
    await p.setBool(_kCoachSeen, s.coachSeen);
    await p.setString(
      _kCounts,
      jsonEncode({for (final e in s.counts.entries) e.key.name: e.value}),
    );
    final d = s.suggestionDismissed;
    if (d == null) {
      await p.remove(_kDismissed);
    } else {
      await p.setString(_kDismissed, d.name);
    }
  } catch (_) {}
}

/// The user picked their shortcut (long-press sheet, Settings, or accepting
/// the suggestion): it wins from now on and is never second-guessed.
void setQuickShortcut(QuickShortcut shortcut) {
  quickButtonState.value = quickButtonState.value.copyWith(
    shortcut: shortcut,
    explicit: true,
  );
  _save();
}

void dismissQuickCoach() {
  if (quickButtonState.value.coachSeen) return;
  quickButtonState.value = quickButtonState.value.copyWith(coachSeen: true);
  _save();
}

/// Settings > Quick button can replay the one-time coach.
void replayQuickCoach() {
  quickButtonState.value = quickButtonState.value.copyWith(coachSeen: false);
  _save();
}

void recordQuickUse(QuickShortcut action) {
  if (action == QuickShortcut.askEachTime) return;
  final s = quickButtonState.value;
  quickButtonState.value = s.copyWith(
    counts: {...s.counts, action: (s.counts[action] ?? 0) + 1},
  );
  _save();
}

void dismissQuickSuggestion(QuickShortcut action) {
  quickButtonState.value = quickButtonState.value.copyWith(
    suggestionDismissed: action,
  );
  _save();
}

/// The collapsed control (#302): one calm split pill, 56 tall. The main
/// segment acts in 1 tap; the chevron segment (>=48 wide, divider between)
/// opens all choices in 2. Long-press either segment to customise.
///
/// Keys: `quick_shortcut` is the main segment; `quick_add` stays on the
/// chevron so existing helpers that open the menu keep working.
class QuickSplitPill extends StatelessWidget {
  const QuickSplitPill({
    super.key,
    required this.shortcut,
    required this.open,
    required this.onMain,
    required this.onChevron,
    required this.onCustomise,
  });

  final QuickShortcut shortcut;
  final bool open;
  final VoidCallback onMain;
  final VoidCallback onChevron;
  final VoidCallback onCustomise;

  static const height = 56.0;
  static const chevronWidth = 48.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final fg = c.onAccent;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // Caption clamp 1.3x, like the tab bar: the fixed-height pill must fit
    // a narrow screen at the largest text sizes; semantics never shorten.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: c.accent,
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
        children: [
          Semantics(
            button: true,
            label: shortcut.semanticsLabel,
            excludeSemantics: true,
            customSemanticsActions: {
              const CustomSemanticsAction(
                label: 'Change quick-button shortcut',
              ): onCustomise,
            },
            child: GestureDetector(
              key: const Key('quick_shortcut'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                onMain();
              },
              onLongPress: () {
                HapticFeedback.mediumImpact();
                onCustomise();
              },
              child: Container(
                height: height,
                constraints: const BoxConstraints(minWidth: 48),
                padding: const EdgeInsets.only(left: 20, right: 14),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(shortcut.icon, size: 24, color: fg),
                    const SizedBox(width: Space.sm),
                    Text(
                      shortcut.caption,
                      textScaler: scaler,
                      maxLines: 1,
                      style: context.tt.titleMedium!.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(width: 1, height: 32, color: fg.withValues(alpha: 0.35)),
          Semantics(
            button: true,
            label: open
                ? 'Close quick actions'
                : 'More quick actions: Scan, Type it, Say it and Ask Pulse',
            excludeSemantics: true,
            child: GestureDetector(
              key: const Key('quick_add'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                onChevron();
              },
              onLongPress: () {
                HapticFeedback.mediumImpact();
                onCustomise();
              },
              child: SizedBox(
                width: chevronWidth,
                height: height,
                child: AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: reduceMotion ? Duration.zero : Motion.fast,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 26,
                    color: fg,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// First-run anchored coach: shown once, dismissible, and only while the
/// pill itself is on screen (the caller hides both together on scroll,
/// sheet and keyboard).
class QuickCoachCard extends StatelessWidget {
  const QuickCoachCard({
    super.key,
    required this.shortcut,
    required this.onDismiss,
  });

  final QuickShortcut shortcut;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    // Only the X takes taps: the card floats over content (and snackbars)
    // and must never block what is behind it.
    return ConstrainedBox(
      key: const Key('quick_coach'),
      constraints: const BoxConstraints(maxWidth: 288),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.textPrimary,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.sm + 2,
              Space.sm,
              Space.sm + 2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: IgnorePointer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Tap ${shortcut.caption} to log.',
                          style: tt.titleSmall?.copyWith(
                            color: c.bg,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          // Short on purpose: this card floats, so every
                          // line is a line of page it covers. Long-press
                          // customising is taught in Settings and by the
                          // pill's own semantics action.
                          'Chevron: Scan, Type it, Ask Pulse.',
                          style: tt.bodySmall?.copyWith(
                            color: c.bg.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Dismiss quick-button tip',
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: const Key('quick_coach_dismiss'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onDismiss,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(Icons.close_rounded, size: 20, color: c.bg),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The quiet suggestion prompt. Accepting makes it explicit; dismissing
/// never offers the same action again. Muscle memory never moves silently.
class QuickSuggestionCard extends StatelessWidget {
  const QuickSuggestionCard({
    super.key,
    required this.action,
    required this.onAccept,
    required this.onDismiss,
  });

  final QuickShortcut action;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    // Only the two actions take taps; the card never blocks content or a
    // snackbar behind it.
    return ConstrainedBox(
      key: const Key('quick_suggestion'),
      constraints: const BoxConstraints(maxWidth: 300),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  border: Border.all(color: c.border, width: 0.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.md,
              Space.md,
              Space.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Make ${action.choiceName} your 1-tap shortcut?',
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                // Wrap, not Row: at large text sizes the two actions stack
                // instead of overflowing the card.
                Wrap(
                  children: [
                    TextButton(
                      key: const Key('quick_suggestion_accept'),
                      onPressed: onAccept,
                      child: const Text('Make it so'),
                    ),
                    TextButton(
                      key: const Key('quick_suggestion_dismiss'),
                      onPressed: onDismiss,
                      child: const Text('Not now'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Long-press sheet: pick the 1-tap shortcut. Also in Settings.
Future<void> showQuickCustomise(BuildContext context) => showPulseSheet<void>(
  context,
  builder: (sheetContext) => ValueListenableBuilder<QuickButtonState>(
    valueListenable: quickButtonState,
    builder: (context, s, _) => Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        Space.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quick button shortcut', style: context.tt.titleLarge),
          const SizedBox(height: 2),
          Text(
            'One tap on the pill does this. The chevron always shows '
            'Scan, Type it, Say it and Ask Pulse.',
            style: context.tt.bodySmall?.copyWith(
              color: context.pc.textSecondary,
            ),
          ),
          const SizedBox(height: Space.md),
          for (final option in QuickShortcut.values)
            Semantics(
              button: true,
              selected: s.shortcut == option,
              label: option.choiceName,
              excludeSemantics: true,
              child: GestureDetector(
                key: Key('quick_shortcut_option_${option.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setQuickShortcut(option);
                  Navigator.of(sheetContext).pop();
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                  child: Row(
                    children: [
                      Icon(option.icon, size: 22, color: context.pc.accent),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Text(
                          option.choiceName,
                          style: context.tt.bodyLarge,
                        ),
                      ),
                      if (s.shortcut == option)
                        Icon(
                          Icons.check_rounded,
                          size: 22,
                          color: context.pc.accent,
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  ),
);
