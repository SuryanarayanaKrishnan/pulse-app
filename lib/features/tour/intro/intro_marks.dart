/// Things the person did that leave nothing behind in their data (they
/// opened the Combos pane, saved a scanned receipt), remembered so an intro
/// to that feature stops (#662).
///
/// Each is one line where it happens:
///
/// ```dart
/// ref.read(introMarksProvider.notifier).mark(IntroFact.openedWhy);
/// // or, with only a BuildContext:
/// noteIntroFact(context, IntroFact.openedWhy);
/// ```
///
/// Kept as `intro.mark.<key>` (the time, ms) in the tour's settings store.
/// Everything else the intros need is read from data that already exists
/// (`intro_signals.dart`).
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../capture/kv_store.dart';
import '../../../capture/providers.dart' show kvStoreProvider;
import '../../../core/utils/app_clock.dart';
import '../../onboarding/setup_steps.dart' show setupVoiceKey;
import '../tour_progress.dart' show tourKvProvider;

/// What the person already uses, as one closed list. Facts marked [marked]
/// are recorded with [IntroMarksController.mark]; the rest are read from
/// the app's own data (`introFactsProvider`).
enum IntroFact {
  /// Asked Pulse something (Ask history, or a question from the sheet).
  askedPulse('asked_pulse', marked: true),

  /// Saved a payment by voice (`setup.voice_done`, or the voice sheet).
  savedByVoice('voice', marked: true),

  /// Saved a payment from a scanned receipt.
  scannedReceipt('scanned_receipt', marked: true),

  /// Switched the Cards tab to Combos.
  openedCombos('combos_pane', marked: true),

  /// Switched the Cards tab to Offers.
  openedOffers('offers_pane', marked: true),

  /// Switched the Cards tab to Credit.
  openedCredit('credit_pane', marked: true),

  /// Opened Search (every feature, one list).
  openedSearch('search', marked: true),

  /// Opened a "Why" sheet (why a number is what it is).
  openedWhy('why', marked: true),

  /// Has at least one goal.
  hasGoals('goals'),

  /// Round-ups are on.
  roundUpsOn('round_ups'),

  /// Has a salary-day plan.
  hasSalaryPlan('salary_plan'),

  /// Added a card statement.
  hasStatements('statements'),

  /// Has money sent home tagged as a remittance.
  hasRemittances('remittances'),

  /// Has an auto-sort rule (made by fixing a payment's category or name).
  hasRules('rules'),

  /// Has a split group.
  hasSplitGroups('split_groups'),

  /// Is in a household.
  inHousehold('household'),

  /// Put something in the family vault, or named someone to trust.
  vaultSetUp('vault'),

  /// A backup has finished at least once.
  backedUp('backup'),

  /// App lock is on.
  appLockOn('app_lock'),

  /// Changed Home's tiles.
  homeTilesChanged('home_tiles'),

  /// Picked the quick button's shortcut themselves.
  shortcutChosen('shortcut'),

  /// Connected an email account.
  emailConnected('email'),

  /// Has an asset in Wealth.
  hasAssets('assets'),

  /// Has Pulse Plus.
  plus('plus');

  const IntroFact(this.key, {this.marked = false});

  /// Stable storage key (`intro.mark.<key>`).
  final String key;

  /// Recorded by a one-line marker rather than read from data.
  final bool marked;
}

/// Where marks are kept: the tour's settings store.
final introMarksKvProvider = Provider<KvStore>(
  (ref) => ref.watch(tourKvProvider),
);

/// The marked facts, read once at start and added to by [mark].
class IntroMarksController extends Notifier<Set<IntroFact>> {
  static const prefix = 'intro.mark.';
  static String keyOf(IntroFact f) => '$prefix${f.key}';

  late Future<void> _ready;

  /// Completes once stored marks have been read.
  Future<void> get ready => _ready;

  @override
  Set<IntroFact> build() {
    // After build returns: a store that fails at once must not set state
    // from inside build.
    _ready = Future.microtask(_load);
    return const {};
  }

  Future<void> _load() async {
    final found = <IntroFact>{};
    try {
      final kv = ref.read(introMarksKvProvider);
      for (final f in IntroFact.values) {
        if (!f.marked) continue;
        if (await kv.read(keyOf(f)) != null) found.add(f);
      }
    } on Object {
      // Unreadable: nothing is known, which only means an intro may show.
    }
    try {
      // Builds before the marker kept only the setup flag.
      final voice = await ref.read(kvStoreProvider).read(setupVoiceKey);
      if (voice == '1') found.add(IntroFact.savedByVoice);
    } on Object {
      // As above.
    }
    if (!ref.mounted || found.isEmpty) return;
    state = {...state, ...found};
  }

  /// [fact] happened. Kept for good; marking it again changes nothing.
  Future<void> mark(IntroFact fact) async {
    assert(fact.marked, '${fact.name} is read from data, not marked');
    if (state.contains(fact)) return;
    state = {...state, fact};
    try {
      await ref
          .read(introMarksKvProvider)
          .write(keyOf(fact), '${AppClock.now().millisecondsSinceEpoch}');
    } on Object {
      // Remembered for this session; the intro is told now either way.
    }
  }
}

final introMarksProvider =
    NotifierProvider<IntroMarksController, Set<IntroFact>>(
      IntroMarksController.new,
    );

/// [IntroMarksController.mark] from a widget with only a [BuildContext].
/// Does nothing (and never throws) outside a `ProviderScope`.
void noteIntroFact(BuildContext context, IntroFact fact) {
  try {
    final c = ProviderScope.containerOf(context, listen: false);
    unawaited(c.read(introMarksProvider.notifier).mark(fact));
  } on Object {
    // No scope (a bare widget test): nothing to tell.
  }
}
