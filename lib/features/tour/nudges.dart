import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import 'tour_progress.dart';

/// One feature worth knowing about, shown on Home as a single quiet card.
class Nudge {
  const Nudge({
    required this.id,
    required this.icon,
    required this.title,
    required this.body,
    required this.route,
    this.relevant,
  });
  final String id;
  final IconData icon;
  final String title;
  final String body;
  final String route;

  /// Null means always relevant. Receives the provider reader.
  final bool Function(Ref ref)? relevant;
}

bool _noSalary(Ref r) => r.read(manualSalaryProvider).value == null;
bool _hasCards(Ref r) => (r.read(myCardsProvider).value ?? const []).isNotEmpty;
bool _noStatements(Ref r) =>
    (r.read(statementsProvider).value ?? const []).isEmpty;
bool _noGoals(Ref r) => (r.read(goalsProvider).value ?? const []).isEmpty;

/// In the order they are offered: what makes the numbers right first, then
/// the features people tend not to find by themselves.
final nudges = <Nudge>[
  Nudge(
    id: 'salary',
    icon: Icons.payments_outlined,
    title: 'Add your salary',
    body: 'Settings, then Salary. Pulse then knows what is safe to spend.',
    route: Routes.settings,
    relevant: _noSalary,
  ),
  Nudge(
    id: 'which_card',
    icon: Icons.bolt_rounded,
    title: 'Best card, before you pay',
    body: 'Tap Which card to use on Cards and Pulse names the card to use.',
    route: Routes.whichCard,
    relevant: _hasCards,
  ),
  Nudge(
    id: 'statements',
    icon: Icons.fact_check_outlined,
    title: 'Check a statement',
    body: 'Add a card statement and Pulse flags anything missing or wrong.',
    route: Routes.statements,
    relevant: _noStatements,
  ),
  const Nudge(
    id: 'review',
    icon: Icons.inbox_outlined,
    title: 'Quick review',
    body: 'Swipe right if a transaction looks right, left to fix it.',
    route: Routes.review,
  ),
  Nudge(
    id: 'combos',
    icon: Icons.layers_outlined,
    title: 'Card combos',
    body: 'Some card pairs earn more together. See the best ones.',
    route: Routes.cardsRanked,
    relevant: _hasCards,
  ),
  const Nudge(
    id: 'recurring',
    icon: Icons.event_repeat_rounded,
    title: 'Bills and subscriptions',
    body: 'Recurring finds the repeat payments so none surprise you.',
    route: Routes.recurring,
  ),
  Nudge(
    id: 'goals',
    icon: Icons.flag_outlined,
    title: 'Save toward something',
    body: 'Set a goal and watch how close you are.',
    route: Routes.goals,
    relevant: _noGoals,
  ),
  const Nudge(
    id: 'reports',
    icon: Icons.grid_view_rounded,
    title: 'Where the month went',
    body: 'Reports shows your spending at a glance.',
    route: Routes.reports,
  ),
  const Nudge(
    id: 'household',
    icon: Icons.home_work_outlined,
    title: 'Share with a partner',
    body: 'Household shares a budget and bills with someone you trust.',
    route: Routes.household,
  ),
  const Nudge(
    id: 'ask_pulse',
    icon: Icons.auto_awesome_rounded,
    title: 'Ask Pulse',
    body: 'Tap the sparkle at the bottom, then type what you want to know.',
    route: Routes.ai,
  ),
  const Nudge(
    id: 'family',
    icon: Icons.groups_2_outlined,
    title: 'Add your family',
    body: 'See shared spending together. Each person chooses what to share.',
    route: Routes.family,
  ),
  const Nudge(
    id: 'backup',
    icon: Icons.cloud_upload_outlined,
    title: 'Back up your data',
    body: 'An encrypted copy lets you restore on a new phone.',
    route: Routes.backup,
  ),
];

/// Picks which nudge (if any) Home may show. Rules, so it never bombards:
/// one per app open, at least [gap] since the last one, only after the intro
/// tour, never while storage is unreadable.
@immutable
class NudgeStore {
  const NudgeStore({this.loaded = false, this.seen = const {}, this.lastMs});
  final bool loaded;
  final Set<String> seen;
  final int? lastMs;
}

class NudgeController extends Notifier<NudgeStore> {
  static const gap = Duration(hours: 6);
  static const seenPrefix = 'nudge.seen.';
  static const lastKey = 'nudge.last';

  @override
  NudgeStore build() {
    _load();
    return const NudgeStore();
  }

  /// The nudge chosen for this app open. Stays put until the app restarts.
  String? _chosen;

  Future<void> _load() async {
    try {
      final kv = ref.read(tourKvProvider);
      final seen = <String>{};
      for (final n in nudges) {
        if (await kv.read('$seenPrefix${n.id}') == '1') seen.add(n.id);
      }
      final last = int.tryParse(await kv.read(lastKey) ?? '');
      if (!ref.mounted) return;
      state = NudgeStore(loaded: true, seen: seen, lastMs: last);
    } catch (_) {
      // No storage: stay quiet.
    }
  }

  /// The nudge to show now, or null.
  Nudge? current() {
    if (!state.loaded) return null;
    if (!ref.read(tourProgressProvider).tourSeen) return null;
    if (_chosen != null) {
      return nudges.where((n) => n.id == _chosen).firstOrNull;
    }
    final last = state.lastMs;
    final now = AppClock.now().millisecondsSinceEpoch;
    if (last != null && now - last < gap.inMilliseconds) return null;
    for (final n in nudges) {
      if (state.seen.contains(n.id)) continue;
      if (n.relevant != null && !n.relevant!(ref)) continue;
      _chosen = n.id;
      // Recorded after this frame: state must not change while building.
      Future.microtask(() {
        if (ref.mounted) _stamp(now);
      });
      return n;
    }
    return null;
  }

  Future<void> _stamp(int now) async {
    state = NudgeStore(loaded: true, seen: state.seen, lastMs: now);
    try {
      await ref.read(tourKvProvider).write(lastKey, '$now');
    } catch (_) {}
  }

  Future<void> markSeen(String id) async {
    state = NudgeStore(
      loaded: true,
      seen: {...state.seen, id},
      lastMs: state.lastMs,
    );
    _chosen = null;
    try {
      await ref.read(tourKvProvider).write('$seenPrefix$id', '1');
    } catch (_) {}
  }

  Future<void> resetAll() async {
    state = NudgeStore(loaded: true, lastMs: null);
    _chosen = null;
    try {
      final kv = ref.read(tourKvProvider);
      for (final n in nudges) {
        await kv.remove('$seenPrefix${n.id}');
      }
      await kv.remove(lastKey);
    } catch (_) {}
  }
}

final nudgeProvider = NotifierProvider<NudgeController, NudgeStore>(
  NudgeController.new,
);

/// The slim "Did you know" card on Home. Nothing when no nudge is due.
class NudgeCard extends ConsumerStatefulWidget {
  const NudgeCard({super.key});
  @override
  ConsumerState<NudgeCard> createState() => _NudgeCardState();
}

class _NudgeCardState extends ConsumerState<NudgeCard> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    ref.watch(nudgeProvider);
    ref.watch(tourProgressProvider);
    ref.watch(manualSalaryProvider);
    ref.watch(myCardsProvider);
    ref.watch(statementsProvider);
    ref.watch(goalsProvider);
    if (_hidden) return const SizedBox.shrink();
    final n = ref.read(nudgeProvider.notifier).current();
    if (n == null) return const SizedBox.shrink();
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        Space.sm,
      ),
      child: Container(
        key: const Key('nudge_card'),
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(color: c.border, width: 0.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(n.icon, color: c.accent, size: 22),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.title, style: context.tt.titleSmall),
                  const SizedBox(height: Space.xs),
                  Text(
                    n.body,
                    style: context.tt.bodyMedium!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.xl,
                    runSpacing: Space.xs,
                    children: [
                      TextAction(
                        'Show me',
                        key: const Key('nudge_open'),
                        onTap: () {
                          ref.read(nudgeProvider.notifier).markSeen(n.id);
                          setState(() => _hidden = true);
                          context.push(n.route);
                        },
                      ),
                      TextAction(
                        'Got it',
                        key: const Key('nudge_dismiss'),
                        color: c.textSecondary,
                        onTap: () {
                          ref.read(nudgeProvider.notifier).markSeen(n.id);
                          setState(() => _hidden = true);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
