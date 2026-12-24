/// Facts about each intro's feature (used, relevant now, a moment firing),
/// read from the app's own data (#662).
///
/// "Used" used to mean "its screen was opened": asking Pulse from the +
/// sheet never counted, Goals counted as finding Round-ups, and the Combos
/// pane was never seen. Now it comes from what the person has:
///
/// 1. [introFactsProvider] reads the facts ([IntroFact]) from providers the
///    app already has (Ask history, goals, round-ups, statements, rules,
///    backup, app lock, Home tiles, email, assets, Plus...) plus the few
///    one-line marks in `intro_marks.dart` for things that leave no data
///    (the Combos pane, a scanned receipt, Search, a Why sheet).
/// 2. [introUsedWhen] says which facts mean an intro's feature is in use.
/// 3. [introSignalsProvider] gives the scheduler [IntroSignals.used]; it
///    marks those intros used and they stop for good.
///
/// Facts are only read from the person's own ledger: never in the demo or
/// on sample data, where a sample goal must not stop the Goals card for
/// good. A fact still loading is not known, so nothing stops on a guess.
///
/// The Home cards add their own rules (#663): which cards apply now and
/// which moments fire (a cashback cap nearly used), from
/// `nudge_catalog.dart`. "What's new" fires once per update, from
/// `discover/whats_new.dart` (#670).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../backup/backup_providers.dart' show backupStateProvider;
import '../../../core/ai/assistant_providers.dart' show assistantChatProvider;
import '../../../core/demo/demo_gate.dart';
import '../../../core/entitlement/entitlement.dart' show entitlementProvider;
import '../../../core/env/env.dart';
import '../../../core/privacy/app_lock.dart' show appLockProvider;
import '../../../data/providers.dart'
    show
        assetsProvider,
        emailConnectionsProvider,
        goalsProvider,
        localDatabaseProvider,
        rulesProvider,
        splitGroupsProvider,
        statementsProvider,
        vaultEntriesProvider,
        vaultNomineesProvider;
import '../../../data/remittance_providers.dart' show remittancesProvider;
import '../../../data/round_ups.dart' show roundUpPrefsProvider;
import '../../../data/salary_sorter.dart' show salaryPlansProvider;
import '../../../household/household_providers.dart' show jointDataProvider;
import '../../assistant/quick_button.dart' show quickButtonState;
import '../../auth/session.dart' show sessionProvider;
import '../../discover/whats_new.dart' show whatsNewIntroId, whatsNewProvider;
import '../../home/dashboard/dashboard_controller.dart' show dashboardProvider;
import '../../home/dashboard/dashboard_layout.dart' show DashboardLayout;
import '../nudge_catalog.dart' show homeCardSignals, nudgeSignalsProvider;
import 'intro.dart';
import 'intro_marks.dart';

export 'intro_marks.dart' show IntroFact, introMarksProvider, noteIntroFact;

/// Which facts mean an intro's feature is already in use (any one is
/// enough). Keyed by intro id; every key is in `AnalyticsSchema.introIds`.
///
/// An intro with no entry stops only when tapped. Intros added later add
/// their line here: voice, Search, Why, app lock, remittances, split
/// groups, email, assets, Home tiles and Plus are already read for them.
const introUsedWhen = <String, Set<IntroFact>>{
  'card_ask_pulse': {IntroFact.askedPulse},
  'card_goals': {IntroFact.hasGoals},
  'card_roundups': {IntroFact.roundUpsOn},
  'card_salary_plan': {IntroFact.hasSalaryPlan},
  'card_statements': {IntroFact.hasStatements},
  'card_automations': {IntroFact.hasRules},
  'card_backup': {IntroFact.backedUp},
  'card_household': {IntroFact.inHousehold},
  'card_vault': {IntroFact.vaultSetUp},
  'card_combos': {IntroFact.openedCombos},
  'quick_button': {IntroFact.shortcutChosen},
};

/// The intros whose feature is in use, given [facts]. Pure, for tests.
Set<String> introsUsedBy(
  Set<IntroFact> facts, [
  Map<String, Set<IntroFact>> rules = introUsedWhen,
]) => {
  for (final e in rules.entries)
    if (e.value.any(facts.contains)) e.key,
};

/// True when the app shows the person's own ledger: not a demo build, not
/// a preview without a database, and not the demo household. Facts are
/// only read then.
final introOwnLedgerProvider = Provider<bool>((ref) {
  final session = ref.watch(sessionProvider);
  // The session is a ChangeNotifier: leaving the demo changes the answer.
  void changed() => ref.invalidateSelf();
  session.addListener(changed);
  ref.onDispose(() => session.removeListener(changed));
  if (Env.demoData || session.demo || DemoGate.active) return false;
  final db = ref.watch(localDatabaseProvider);
  return db != null && !DemoGate.isDemo(db);
});

/// Asset ids Pulse makes from accounts, cards and pay-later plans. Anything
/// else in Wealth was added by the person.
const _derivedAssetPrefixes = ['account:', 'card:', 'bnpl:'];

/// True when Home's tiles are the person's own: more than one dashboard,
/// or Everyday is neither today's default nor the earlier calm one.
@visibleForTesting
bool homeTilesAreOwn(DashboardLayout layout) {
  if (layout.dashboards.length > 1) return true;
  if (layout.everydayIsCalmDefault) return false;
  String tiles(DashboardLayout l) =>
      jsonEncode([for (final d in l.dashboards) d.toJson()]);
  return tiles(layout) != tiles(DashboardLayout.defaults());
}

/// What the person already uses, from their own data and the marks. Empty
/// in the demo and on sample data.
final introFactsProvider = Provider<Set<IntroFact>>((ref) {
  if (!ref.watch(introOwnLedgerProvider)) return const {};
  final facts = <IntroFact>{...ref.watch(introMarksProvider)};

  // One fact at a time: a provider that fails (no plugin, no server) only
  // leaves its own fact unknown.
  void read(IntroFact f, bool Function() has) {
    try {
      if (has()) facts.add(f);
    } on Object catch (e) {
      debugPrint('Intro fact ${f.key} unknown: $e');
    }
  }

  bool any<T>(AsyncValue<List<T>> v) => (v.value ?? const []).isNotEmpty;

  // A ChangeNotifier the app keeps outside Riverpod: follow it.
  void follow(Listenable l) {
    void changed() => ref.invalidateSelf();
    l.addListener(changed);
    ref.onDispose(() => l.removeListener(changed));
  }

  read(IntroFact.askedPulse, () {
    final chat = ref.watch(assistantChatProvider);
    return chat.history.isNotEmpty || chat.lines.any((l) => l.mine);
  });
  read(IntroFact.hasGoals, () => any(ref.watch(goalsProvider)));
  read(
    IntroFact.roundUpsOn,
    () => ref.watch(roundUpPrefsProvider).value?.enabled ?? false,
  );
  read(
    IntroFact.hasSalaryPlan,
    () => ref.watch(salaryPlansProvider).value?.plans.isNotEmpty ?? false,
  );
  read(IntroFact.hasStatements, () => any(ref.watch(statementsProvider)));
  read(IntroFact.hasRemittances, () => any(ref.watch(remittancesProvider)));
  read(IntroFact.hasRules, () => any(ref.watch(rulesProvider)));
  read(IntroFact.hasSplitGroups, () => any(ref.watch(splitGroupsProvider)));
  read(IntroFact.inHousehold, () => ref.watch(jointDataProvider).value != null);
  read(
    IntroFact.vaultSetUp,
    () =>
        any(ref.watch(vaultEntriesProvider)) ||
        any(ref.watch(vaultNomineesProvider)),
  );
  read(
    IntroFact.backedUp,
    () => ref.watch(backupStateProvider).lastSuccess != null,
  );
  read(IntroFact.appLockOn, () {
    final lock = ref.watch(appLockProvider);
    follow(lock);
    return lock.enabled;
  });
  read(
    IntroFact.homeTilesChanged,
    () => homeTilesAreOwn(ref.watch(dashboardProvider).layout),
  );
  read(IntroFact.shortcutChosen, () {
    follow(quickButtonState);
    return quickButtonState.value.explicit;
  });
  read(
    IntroFact.emailConnected,
    () => any(ref.watch(emailConnectionsProvider)),
  );
  read(
    IntroFact.hasAssets,
    () => (ref.watch(assetsProvider).value ?? const []).any(
      (a) => !_derivedAssetPrefixes.any(a.id.startsWith),
    ),
  );
  read(IntroFact.plus, () => ref.watch(entitlementProvider).isPlus);
  return Set.unmodifiable(facts);
});

/// What the scheduler reads: the intros whose feature is in use, and the
/// Home cards' relevance and moments. Nothing in the demo or on sample
/// data, where no intro shows anyway.
final introSignalsProvider = Provider<IntroSignals>((ref) {
  if (!ref.watch(introOwnLedgerProvider)) return IntroSignals.none;
  final used = introsUsedBy(ref.watch(introFactsProvider));
  final home = homeCardSignals(ref.watch(nudgeSignalsProvider));
  final news = ref.watch(whatsNewProvider);
  return IntroSignals(
    used: used,
    relevant: home.relevant,
    moments: {...home.moments, whatsNewIntroId: ?news?.moment},
  );
});
