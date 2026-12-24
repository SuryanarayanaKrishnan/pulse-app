/// The one card that introduces cars, deposits, bonds, retirement and
/// insurance on Wealth (#556).
///
/// New things hidden behind a menu go unused, and cards everywhere are
/// clutter. So this shows once, the first time Wealth opens after the
/// update, and comes back once more after 30 days only if the person still
/// has none of these, then never again. It waits for the Wealth tab tip and
/// walkthrough (one teaching card at a time), never shows on sample data,
/// and goes away for good once any of these is added.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/kv_store.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../coach/coach_progress.dart';
import '../insurance/insurance_providers.dart' show policiesProvider;
import '../wallet/add_sheets.dart' show AddAssetSheet;
import '../wealth/bond_providers.dart' show bondsProvider;
import '../wealth/deposit_providers.dart' show depositsProvider;
import '../wealth/gratuity_providers.dart' show gratuityHoldingProvider;
import '../wealth/retirement_providers.dart' show retirementHoldingsProvider;
import '../wealth/vehicle_providers.dart' show vehiclesProvider;
import '../wealth/wealth_sections.dart' show showWealthAddMenu;
import 'tour_progress.dart';

/// The card's words, in one place for the screen and its tests.
abstract final class WealthIntroCopy {
  static const title =
      'Track your car, deposits, bonds, retirement and insurance';
  static const body =
      'They count in your total worth, and Pulse reminds you before a '
      'renewal or a maturity.';
  static const add = 'Add';
  static const dismiss = 'Not now';
}

/// How long before the card may come back, once.
const wealthIntroReturnAfter = Duration(days: 30);

/// Whether the card is due now. Pure, for tests.
///
/// Never when the person already has one of the new kinds. The first time:
/// yes. The second time: only [wealthIntroReturnAfter] after the first.
/// After that: never.
bool wealthIntroDue({
  required int shows,
  required int? lastShownMs,
  required bool hasNewKinds,
  required int nowMs,
}) {
  if (hasNewKinds) return false;
  if (shows <= 0) return true;
  if (shows == 1) {
    return lastShownMs != null &&
        nowMs - lastShownMs >= wealthIntroReturnAfter.inMilliseconds;
  }
  return false;
}

/// Whether the person has any car, deposit, bond, retirement account,
/// gratuity or insurance policy. Built on the lists the screens use, so it
/// follows every add and delete. A list that cannot be read counts as
/// "has one": better no card than a card about something they have.
final hasNewWealthKindsProvider = FutureProvider<bool>((ref) async {
  Future<bool> some(Future<List<Object?>> list) =>
      list.then((l) => l.isNotEmpty, onError: (Object _) => true);
  final found = await Future.wait([
    some(ref.watch(vehiclesProvider.future)),
    some(ref.watch(depositsProvider.future)),
    some(ref.watch(bondsProvider.future)),
    some(ref.watch(retirementHoldingsProvider.future)),
    some(ref.watch(policiesProvider.future)),
    ref
        .watch(gratuityHoldingProvider.future)
        .then((g) => g != null, onError: (Object _) => true),
  ]);
  return found.any((f) => f);
});

/// Where the card's record is kept: the same local settings storage as the
/// tour and tips. Its own provider so tests can hand in their own.
final wealthIntroKvProvider = Provider<KvStore>(
  (ref) => ref.watch(tourKvProvider),
);

@immutable
class WealthIntroState {
  const WealthIntroState({
    this.loaded = false,
    this.storageFailed = false,
    this.shows = 0,
    this.lastShownMs,
    this.decided = false,
    this.visible = false,
  });

  final bool loaded;

  /// Storage could not be read: show nothing rather than nag.
  final bool storageFailed;

  /// Times the card has been shown, across app launches.
  final int shows;
  final int? lastShownMs;

  /// Whether this app session has already decided to show it or not, so
  /// it never pops in halfway through a visit.
  final bool decided;

  /// Showing now (until dismissed, Add is tapped or the app closes).
  final bool visible;

  WealthIntroState copyWith({
    int? shows,
    int? lastShownMs,
    bool? decided,
    bool? visible,
  }) => WealthIntroState(
    loaded: loaded,
    storageFailed: storageFailed,
    shows: shows ?? this.shows,
    lastShownMs: lastShownMs ?? this.lastShownMs,
    decided: decided ?? this.decided,
    visible: visible ?? this.visible,
  );
}

class WealthIntroController extends Notifier<WealthIntroState> {
  static const key = 'intro.wealth_kinds';

  @override
  WealthIntroState build() {
    _ready = _load();
    return const WealthIntroState();
  }

  late Future<void> _ready;

  /// Completes once the stored record has been read.
  Future<void> get ready => _ready;

  KvStore get _kv => ref.read(wealthIntroKvProvider);

  Future<void> _load() async {
    try {
      final raw = await _kv.read(key);
      var shows = 0;
      int? last;
      if (raw != null && raw.isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          shows = m['n'] is num ? (m['n'] as num).toInt() : 0;
          last = m['a'] is num ? (m['a'] as num).toInt() : null;
        }
      }
      if (!ref.mounted) return;
      state = WealthIntroState(loaded: true, shows: shows, lastShownMs: last);
    } catch (_) {
      if (ref.mounted) {
        state = const WealthIntroState(loaded: true, storageFailed: true);
      }
    }
  }

  /// Shows the card for this session and counts it.
  Future<void> show(int nowMs) async {
    if (state.decided) return;
    final shows = state.shows + 1;
    state = state.copyWith(
      shows: shows,
      lastShownMs: nowMs,
      decided: true,
      visible: true,
    );
    try {
      await _kv.write(key, jsonEncode({'n': shows, 'a': nowMs}));
    } catch (_) {}
  }

  /// Not this session.
  void skip() {
    if (!state.decided) state = state.copyWith(decided: true);
  }

  /// Waved away, or Add was tapped. It does not come back this session.
  void dismiss() => state = state.copyWith(decided: true, visible: false);
}

final wealthIntroProvider =
    NotifierProvider<WealthIntroController, WealthIntroState>(
      WealthIntroController.new,
    );

/// The card itself, ready to sit near the top of Wealth. It takes no space
/// when it is not due.
class WealthIntroMoment extends ConsumerWidget {
  const WealthIntroMoment({super.key});

  void _decide(WidgetRef ref) {
    final st = ref.read(wealthIntroProvider);
    if (st.decided || !st.loaded) return;
    // Sample data: the demo bar does the explaining, and the card is kept
    // for the person's own money.
    if (ref.read(sessionProvider).demo) return;
    final tour = ref.read(tourProgressProvider);
    final coach = ref.read(coachProgressProvider);
    final hasNew = ref.read(hasNewWealthKindsProvider);
    if (!tour.loaded || !coach.loaded || !hasNew.hasValue) return;
    final ctl = ref.read(wealthIntroProvider.notifier);
    final now = AppClock.now().millisecondsSinceEpoch;
    final ok =
        !st.storageFailed &&
        !tour.storageFailed &&
        // One teaching card at a time: the Wealth tip and walkthrough go
        // first. A visit that still owes either shows no card at all.
        tour.tipSeen(TipTab.wealth) &&
        coach.isSeen(CoachScreen.wealth) &&
        wealthIntroDue(
          shows: st.shows,
          lastShownMs: st.lastShownMs,
          hasNewKinds: hasNew.requireValue,
          nowMs: now,
        );
    if (ok) {
      ctl.show(now);
    } else {
      ctl.skip();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(wealthIntroProvider);
    final hasNew = ref.watch(hasNewWealthKindsProvider);
    if (st.visible) {
      // Added one (from the card or anywhere else): the card has done its job.
      if (hasNew.value ?? false) return const SizedBox.shrink();
      return _IntroCard(
        onAdd: () {
          ref.read(wealthIntroProvider.notifier).dismiss();
          showWealthAddMenu(context, assetSheet: (_) => const AddAssetSheet());
        },
        onDismiss: () => ref.read(wealthIntroProvider.notifier).dismiss(),
      );
    }
    if (!st.decided) {
      ref.watch(tourProgressProvider);
      ref.watch(coachProgressProvider);
      // Providers must not change while the tree is building.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) _decide(ref);
      });
    }
    return const SizedBox.shrink();
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.onAdd, required this.onDismiss});
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    // Lined up with the Total worth card below it (same side margin) and
    // kept off it by the same gap as above it (#695).
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ForestCard.sideMargin,
        Space.md,
        ForestCard.sideMargin,
        Space.md,
      ),
      child: Semantics(
        container: true,
        child: SurfaceCard(
          key: const Key('wealth_intro'),
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.lg,
            Space.sm,
            Space.lg,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconWell(Icons.directions_car_outlined, color: c.accent),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      WealthIntroCopy.title,
                      key: const Key('wealth_intro_title'),
                      style: context.tt.titleSmall,
                    ),
                    const SizedBox(height: Space.xs),
                    Text(WealthIntroCopy.body, style: context.tt.bodySmall),
                    const SizedBox(height: Space.md),
                    PrimaryButton(
                      key: const Key('wealth_intro_add'),
                      label: WealthIntroCopy.add,
                      icon: Icons.add_rounded,
                      expand: false,
                      onPressed: onAdd,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('wealth_intro_dismiss'),
                tooltip: WealthIntroCopy.dismiss,
                onPressed: onDismiss,
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
