// Shared by the Home card tests (#663): the scheduler on a memory store, a
// set-up person on their own ledger, and an empty ledger the cards read.
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/widgets.dart' show AppLifecycleState, VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/round_ups.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/household_service.dart' show JointData;
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/round_ups.dart';
import 'package:pulse/features/tour/intro/intro_legacy.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';
import 'package:pulse/features/tour/nudges.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/household/household_providers.dart';

/// A set-up person on their own money, with no sheet or walkthrough up.
class CardEnv implements IntroEnvironment {
  @override
  bool demo = false;
  @override
  bool sampleData = false;
  @override
  bool setUp = true;
  @override
  bool introsOff = false;
  @override
  bool walkthroughOpen = false;
  @override
  bool sheetOpen = false;
  @override
  bool keyboardOpen = false;

  @override
  DateTime now() => AppClock.now();

  @override
  VoidCallback listenLifecycle(void Function(AppLifecycleState) onChange) =>
      () {};
}

class EventSink implements Analytics {
  final events = <AnalyticsEvent>[];
  @override
  Future<void> init() async {}
  @override
  void track(AnalyticsEvent e) => events.add(e);
  @override
  void screen(String name) {}
  @override
  void identify(String userId) {}
  @override
  void reset() {}

  List<String> get names => [for (final e in events) e.name];
}

class _Round extends RoundUpPrefsController {
  @override
  Future<RoundUpPrefs> build() async => const RoundUpPrefs();
}

/// A card nearly at its cashback cap this cycle.
CardCapStatus nearCap({String cycle = '2027-01-01'}) {
  final start = CalDate.parse(cycle);
  return CardCapStatus(
    cardId: 'sib',
    title: 'SIB Cashback',
    cycleStart: start,
    cycleEnd: CalDate(start.year, start.month, 28),
    basis: CycleBasis.calendar,
    spendAed: 2700,
    earnedAed: 270,
    meters: const [
      CapMeter(
        id: 'online',
        label: 'Online',
        isTotal: false,
        capAed: 300,
        earnedAed: 270,
        rate: 0.1,
        spentAed: 2700,
        categories: {'shopping'},
        approxSpend: false,
        isCashback: true,
      ),
    ],
  );
}

/// What the person already uses; change [value] to tell the cards.
typedef LiveFacts = ValueNotifier<Set<IntroFact>>;

/// The overrides a Home card needs: [kv] for every intro record, [env] for
/// the never-rules, [facts] for what the person already uses.
List<Override> homeCardOverrides(
  MemoryKvStore kv, {
  CardEnv? env,
  LiveFacts? facts,
  List<CardCapStatus> caps = const [],
  Analytics? analytics,
  MemoryLegacyPrefs? prefs,
}) => [
  tourKvProvider.overrideWithValue(kv),
  introEnvironmentProvider.overrideWithValue(env ?? CardEnv()),
  introLegacyPrefsProvider.overrideWithValue(prefs ?? MemoryLegacyPrefs()),
  introOwnLedgerProvider.overrideWithValue(true),
  introFactsProvider.overrideWith((ref) {
    final f = facts;
    if (f == null) return const {};
    void changed() => ref.invalidateSelf();
    f.addListener(changed);
    ref.onDispose(() => f.removeListener(changed));
    return f.value;
  }),
  analyticsProvider.overrideWithValue(analytics ?? EventSink()),
  manualSalaryProvider.overrideWith((ref) async => null),
  myCardsProvider.overrideWith((ref) async => []),
  statementsProvider.overrideWith((ref) async => []),
  goalsProvider.overrideWith((ref) async => []),
  transactionsProvider.overrideWith((ref) async => []),
  jointDataProvider.overrideWith((ref) async => null as JointData?),
  roundUpPrefsProvider.overrideWith(_Round.new),
  capWatchProvider.overrideWith((ref) async => caps),
  capSnapshotProvider.overrideWith(
    (ref) async => CapSnapshot(today: const CalDate(2027, 1, 10), cards: caps),
  ),
];

/// A cold start on [kv]: the scheduler has read its records and the cards'
/// facts have loaded.
Future<ProviderContainer> openApp(
  MemoryKvStore kv, {
  CardEnv? env,
  LiveFacts? facts,
  List<CardCapStatus> caps = const [],
  Analytics? analytics,
}) async {
  final c = ProviderContainer(
    overrides: homeCardOverrides(
      kv,
      env: env,
      facts: facts,
      caps: caps,
      analytics: analytics,
    ),
  );
  addTearDown(c.dispose);
  c.read(nudgeProvider);
  c.read(tourProgressProvider);
  // Keep the inputs alive and loaded, as Home does by watching them.
  c.listen(introSignalsProvider, (_, _) {});
  await c.read(introProvider.notifier).ready;
  await c.read(tourProgressProvider.notifier).ready;
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return c;
}

/// Lets queued writes and the state publish land.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));
