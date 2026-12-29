import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/dates.dart';
import '../core/engine/round_ups.dart';
import 'goal_models.dart';
import 'models.dart';
import 'providers.dart';

/// Where the round-up choices live on the phone (mirrored into backups).
const roundUpPrefsKey = 'roundups.prefs';

/// The round-up choices. Off until the person turns it on.
class RoundUpPrefsController extends AsyncNotifier<RoundUpPrefs> {
  @override
  Future<RoundUpPrefs> build() async {
    try {
      final raw = await ref.read(kvStoreProvider).read(roundUpPrefsKey);
      if (raw == null || raw.isEmpty) return const RoundUpPrefs();
      return RoundUpPrefs.fromJson(jsonDecode(raw));
    } on Object {
      return const RoundUpPrefs();
    }
  }

  RoundUpPrefs get _cur => state.value ?? const RoundUpPrefs();

  Future<void> save(RoundUpPrefs p) async {
    state = AsyncData(p);
    try {
      await ref
          .read(kvStoreProvider)
          .write(roundUpPrefsKey, jsonEncode(p.toJson()));
    } on Object {
      // A convenience: the in-memory choice still applies this session.
    }
  }

  Future<void> setEnabled(bool on) => save(_cur.copyWith(enabled: on));
  Future<void> setGoal(String goalId) => save(_cur.copyWith(goalId: goalId));
  Future<void> setStep(int stepMinor) =>
      save(_cur.copyWith(stepMinor: stepMinor));
  Future<void> setCap(int? capMinor) => save(
    capMinor == null
        ? _cur.copyWith(clearCap: true)
        : _cur.copyWith(capMinor: capMinor),
  );

  /// Records that the person moved [minor] themselves for [monthKey]. Only
  /// the last 12 months are kept.
  Future<void> addMoved(String monthKey, int minor) async {
    final moved = {..._cur.moved};
    moved[monthKey] = (moved[monthKey] ?? 0) + minor;
    final keys = moved.keys.toList()..sort();
    for (final k in keys.take(keys.length > 12 ? keys.length - 12 : 0)) {
      moved.remove(k);
    }
    await save(_cur.copyWith(moved: moved));
  }
}

final roundUpPrefsProvider =
    AsyncNotifierProvider<RoundUpPrefsController, RoundUpPrefs>(
      RoundUpPrefsController.new,
    );

/// The card payments and refunds round-ups read: card payments that count as
/// spending (not holds, own transfers or excluded lines), and card refunds,
/// in the home currency (#579); a payment with no rate to it stays out.
List<RoundUpLine> roundUpLines(
  Iterable<Transaction> txs,
  Set<String> cardIds,
) => [
  for (final t in txs)
    if (cardIds.contains(t.cardId) &&
        t.inHome &&
        !t.excluded &&
        !t.pendingHold &&
        !t.isOwnTransfer &&
        (!t.isIncome || t.refund))
      RoundUpLine(
        id: t.id,
        amountMinor: (t.homeAmount! * 100).round(),
        on: toDubaiDate(t.date),
        refund: t.isIncome,
      ),
];

/// This budget month's round-ups and the goal they go to.
class RoundUpView {
  const RoundUpView({
    required this.prefs,
    required this.tally,
    required this.goal,
    required this.monthKey,
    required this.since,
  });
  final RoundUpPrefs prefs;
  final RoundUpTally tally;

  /// Null when no goal is picked, or the picked one is gone or reached.
  final GoalView? goal;
  final String monthKey;

  /// The day this budget month began.
  final CalDate since;

  bool get ready => prefs.enabled && goal != null;
}

/// Null while round-ups are off.
final roundUpViewProvider = FutureProvider<RoundUpView?>((ref) async {
  final prefs = await ref.watch(roundUpPrefsProvider.future);
  if (!prefs.enabled) return null;
  final today = ref.watch(todayProvider);
  final (txs, cards, cycle, goals) = await (
    ref.watch(transactionsProvider.future),
    ref.watch(myCardsProvider.future),
    ref.watch(payCycleProvider.future),
    ref.watch(goalsProvider.future),
  ).wait;
  final period = cycle.on(today);
  final key = period.key;
  final lines = roundUpLines(txs, {for (final c in cards) c.id});
  return RoundUpView(
    prefs: prefs,
    tally: tallyRoundUps(
      lines,
      start: period.start,
      end: period.nextStart,
      stepMinor: prefs.stepMinor,
      capMinor: prefs.capMinor,
      movedMinor: prefs.moved[key] ?? 0,
    ),
    goal: goals.where((g) => g.id == prefs.goalId && !g.state.done).firstOrNull,
    monthKey: key,
    since: period.start,
  );
});
