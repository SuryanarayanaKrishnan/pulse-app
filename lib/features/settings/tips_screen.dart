import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../assistant/quick_button.dart' show replayQuickCoach;
import '../tour/intro/intro_replay.dart';
import '../tour/intro/intro_scheduler.dart';
import '../tour/intro/intro_signals.dart';
import '../tour/nudges.dart';
import '../tour/tour_progress.dart' show TipTab;

/// Where an intro stands for the person, as Settings shows it.
enum IntroStatus {
  /// Not shown yet.
  fresh('New'),

  /// Shown (or covered by another intro that said the same).
  seen('Seen'),

  /// The person uses the feature: it stays quiet for good.
  using('Using');

  const IntroStatus(this.label);
  final String label;
}

/// [id]'s status from its record and the app's signals.
IntroStatus introStatus(String id, IntroRecord rec, IntroSignals signals) {
  if (rec.used || signals.used.contains(id)) return IntroStatus.using;
  if (rec.seen) return IntroStatus.seen;
  return IntroStatus.fresh;
}

/// Where "Show me" takes the person for [intro], or null when it has no
/// screen to open. A Home card opens its feature; anything else opens the
/// screen it lives on, where its surface replays it.
String? introShowMeRoute(Intro intro) {
  final id = intro.id;
  if (id.startsWith('card_')) {
    final nudge = id.substring('card_'.length);
    for (final n in nudges) {
      if (n.id == nudge) return n.route;
    }
  }
  return intro.screen;
}

/// The tab an intro belongs to: its screen when that is a tab's root.
TipTab? _tabOf(Intro intro) {
  for (final t in TipTab.values) {
    if (t.path == intro.screen) return t;
  }
  return null;
}

const _tabNames = {
  TipTab.home: 'Home',
  TipTab.budget: 'Budget',
  TipTab.cards: 'Cards',
  TipTab.splits: 'Splits',
  TipTab.wealth: 'Wealth',
};

/// Within a tab: the walkthrough first, then its tip, then cards.
int _surfaceOrder(IntroSurface s) => switch (s) {
  IntroSurface.walkthrough => 0,
  IntroSurface.tip => 1,
  IntroSurface.screenCard => 2,
  IntroSurface.homeCard => 3,
  IntroSurface.quickTip => 4,
};

String _kindOf(IntroSurface s) => switch (s) {
  IntroSurface.walkthrough => 'Walkthrough',
  IntroSurface.tip => 'Tab tip',
  IntroSurface.homeCard => 'Card on Home',
  IntroSurface.screenCard => 'Card on its screen',
  IntroSurface.quickTip => 'Quick button tip',
};

IconData _iconOf(IntroSurface s) => switch (s) {
  IntroSurface.walkthrough => Icons.tour_outlined,
  IntroSurface.tip => Icons.lightbulb_outline_rounded,
  IntroSurface.homeCard => Icons.auto_awesome_outlined,
  IntroSurface.screenCard => Icons.auto_awesome_outlined,
  IntroSurface.quickTip => Icons.touch_app_outlined,
};

/// A readable name for an intro without a label (every registered one
/// should have one; a test keeps it so).
String _nameOf(Intro intro) =>
    intro.label ??
    intro.id
        .replaceAll('_', ' ')
        .replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase());

/// Every intro the app has, by tab, with whether it is new, seen or in use,
/// and "Show me" to see one again (#667). "Show tips again" makes what was
/// seen new again; what was tapped or is in use stays quiet.
class TipsScreen extends ConsumerWidget {
  const TipsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(introProvider);
    final signals = ref.watch(introSignalsProvider);
    final intros = ref.watch(introRegistryProvider);

    // Tabs in tab-bar order, then other screens, then the rest.
    final byTab = {for (final t in TipTab.values) t: <Intro>[]};
    final otherScreens = <Intro>[];
    final everywhere = <Intro>[];
    for (final i in intros) {
      final tab = _tabOf(i);
      if (tab != null) {
        byTab[tab]!.add(i);
      } else if (i.screen != null) {
        otherScreens.add(i);
      } else {
        everywhere.add(i);
      }
    }
    List<Intro> ordered(List<Intro> l) {
      final indexed = [for (var n = 0; n < l.length; n++) (n, l[n])];
      indexed.sort((a, b) {
        final s = _surfaceOrder(a.$2.surface) - _surfaceOrder(b.$2.surface);
        return s != 0 ? s : a.$1 - b.$1;
      });
      return [for (final e in indexed) e.$2];
    }

    Widget group(String title, String key, List<Intro> list) => Column(
      key: Key('tips_group_$key'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final i in ordered(list))
              _IntroRow(
                intro: i,
                status: introStatus(i.id, state.record(i.id), signals),
                onShowMe: introShowMeRoute(i) == null
                    ? null
                    : () => _showMe(context, ref, i),
              ),
          ],
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tips and walkthroughs'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.settingsSection('help')),
        ),
      ),
      body: ListView(
        key: const Key('tips_list'),
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Text(
              'What each screen can show you. Pulse shows one at a time, '
              'and stops for good once you use the feature.',
              style: context.tt.bodyMedium!.copyWith(
                color: context.pc.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: Space.md),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                key: const Key('tips_reset'),
                leading: const IconWell(Icons.replay_rounded),
                title: 'Show tips again',
                subtitle:
                    'What you have seen shows again, one at a time. '
                    'Features you use stay quiet.',
                subtitleMaxLines: null,
                onTap: () => _reset(context, ref),
              ),
            ],
          ),
          if (!state.loaded)
            const Padding(
              padding: EdgeInsets.all(Space.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            for (final t in TipTab.values)
              if (byTab[t]!.isNotEmpty) group(_tabNames[t]!, t.key, byTab[t]!),
            if (otherScreens.isNotEmpty)
              group('Other screens', 'other', otherScreens),
            if (everywhere.isNotEmpty)
              group('Around the app', 'everywhere', everywhere),
          ],
        ],
      ),
    );
  }

  /// Opens [intro]'s screen and asks its surface to show it again
  /// (`IntroRequest.replay` there). A tab is switched to; any other screen
  /// opens over this page, so Back comes here.
  void _showMe(BuildContext context, WidgetRef ref, Intro intro) {
    final route = introShowMeRoute(intro);
    if (route == null) return;
    ref.read(introReplayProvider.notifier).request(intro.id);
    final path = Uri.parse(route).path;
    if (TipTab.values.any((t) => t.path == path)) {
      context.go(route);
    } else {
      context.push(route);
    }
  }

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final intros = ref.read(introProvider.notifier);
    // Every intro, Home cards and the quick-button tip included (as "Reset
    // tips" did), except the first-run tour, which has its own row.
    await intros.resetSeen();
    // Surfaces not yet on the scheduler keep their own copy: bring them in
    // step with what was just written.
    ref.invalidate(nudgeProvider);
    if (!intros.record('quick_button').seen) replayQuickCoach();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tips will show again, one at a time')),
    );
  }
}

class _IntroRow extends StatelessWidget {
  const _IntroRow({
    required this.intro,
    required this.status,
    required this.onShowMe,
  });
  final Intro intro;
  final IntroStatus status;
  final VoidCallback? onShowMe;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final name = _nameOf(intro);
    final kind = _kindOf(intro.surface);
    final stacked = context.largeText;
    final showMe = onShowMe == null
        ? null
        : _ShowMeButton(
            key: Key('tips_show_${intro.id}'),
            name: name,
            onTap: onShowMe!,
          );
    return ConstrainedBox(
      key: Key('tips_row_${intro.id}'),
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            IconWell(_iconOf(intro.surface)),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Read as one: "Budget walkthrough, Seen, Walkthrough".
                  MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(name, style: context.tt.bodyLarge),
                        const SizedBox(height: Space.xs),
                        Wrap(
                          spacing: Space.sm,
                          runSpacing: Space.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _StatusTag(status),
                            Text(
                              kind,
                              style: context.tt.bodySmall!.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (stacked && showMe != null)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: showMe,
                    ),
                ],
              ),
            ),
            if (!stacked && showMe != null) ...[
              const SizedBox(width: Space.sm),
              showMe,
            ],
          ],
        ),
      ),
    );
  }
}

/// New, Seen or Using, as a small tag. Read out as part of its row.
class _StatusTag extends StatelessWidget {
  const _StatusTag(this.status);
  final IntroStatus status;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final (bg, fg, border) = switch (status) {
      IntroStatus.fresh => (c.accent, c.onAccent, null),
      IntroStatus.seen => (c.surfaceElevated, c.textSecondary, null),
      IntroStatus.using => (null, c.textPrimary, c.border),
    };
    return Container(
      key: Key('tips_status_${status.name}'),
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        border: border == null ? null : Border.all(color: border),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status == IntroStatus.using) ...[
            Icon(Icons.check_rounded, size: 14, color: fg),
            const SizedBox(width: 2),
          ],
          Text(
            status.label,
            // Grows with the system text, up to 2x, like the app's chips.
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 2),
            style: context.tt.labelMedium!.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShowMeButton extends StatelessWidget {
  const _ShowMeButton({super.key, required this.name, required this.onTap});
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Show me: $name',
    excludeSemantics: true,
    onTap: onTap,
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
      ),
      child: const Text('Show me'),
    ),
  );
}
