import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/engine/benefits_wallet.dart';
import '../core/engine/valuation.dart' show notificationIdFor;
import '../core/source/payment_source.dart' show cardSourceName;
import '../core/utils/app_clock.dart';
import 'cap_providers.dart' show capSnapshotProvider;
import 'cap_snapshot.dart' show CapSource;
import 'providers.dart';
import 'welcome_offers_providers.dart';

const _userKey = 'benefits.user';

/// The user's own benefits and vouchers, plus edits/hides of catalog
/// entries, stored on this phone as JSON. Expiry reminders (a week and a
/// day before) are re-registered on every change.
class UserBenefits extends AsyncNotifier<List<BenefitItem>> {
  @override
  Future<List<BenefitItem>> build() async {
    final db = ref.watch(localDatabaseProvider);
    final raw = db == null ? null : await db.setting(_userKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final e in list) ?BenefitItem.fromJson(e)];
    } on Object {
      return const [];
    }
  }

  Future<void> save(BenefitItem item) async {
    final next = [
      for (final b in state.value ?? const <BenefitItem>[])
        if (b.id != item.id) b,
      item,
    ];
    await _store(next);
  }

  Future<void> remove(String id) async {
    final next = [
      for (final b in state.value ?? const <BenefitItem>[])
        if (b.id != id) b,
    ];
    await _store(next);
  }

  Future<void> _store(List<BenefitItem> next) async {
    state = AsyncData(next);
    await ref
        .read(localDatabaseProvider)
        ?.putSetting(_userKey, jsonEncode([for (final b in next) b.toJson()]));
    await _reschedule(next);
  }

  Future<void> _reschedule(List<BenefitItem> items) async {
    final reminders = ref.read(remindersProvider);
    final now = AppClock.now();
    for (final b in items) {
      final ids = [
        for (var i = 0; i < 2; i++) notificationIdFor('benefit:${b.id}:$i'),
      ];
      for (final id in ids) {
        await reminders.cancel(id);
      }
      if (b.hidden) continue;
      final times = benefitReminderTimes(b, now);
      for (var i = 0; i < times.length; i++) {
        final lastDay = b.daysLeft(times[i]) == 1;
        await reminders.schedule(
          id: ids[lastDay ? 1 : 0],
          title: lastDay
              ? 'Expires tomorrow: ${b.title}'
              : 'A week left: ${b.title}',
          body:
              '${b.cardLabel} benefit expires soon. Open Pulse to use it '
              'before it goes.',
          at: times[i],
        );
      }
    }
  }
}

final userBenefitsProvider =
    AsyncNotifierProvider<UserBenefits, List<BenefitItem>>(UserBenefits.new);

/// Every benefit of the cards the user holds: catalog perks (backend
/// catalog, so they update without a build), points/cap state derived
/// from the held card, and the user's own vouchers/edits merged over.
final benefitsItemsProvider = FutureProvider<List<BenefitItem>>((ref) async {
  final catalog = await ref.watch(factsCatalogProvider.future);
  final mine = ref.watch(myCardsProvider).value ?? const [];
  final user = ref.watch(userBenefitsProvider).value ?? const [];
  final byCatalogId = {for (final c in catalog) c.id: c};
  // This cycle's spend per held card, from the on-device ledger only: the
  // demo repository has no real cycle spend, and a zero there would read
  // as "nothing spent yet" on every spend-to-unlock perk.
  final cycles = ref.watch(repositoryProvider) is CapSource
      ? {
          for (final s
              in ref.watch(capSnapshotProvider).value?.cards ?? const [])
            s.cardId: s,
        }
      : const {};
  final items = <BenefitItem>[];
  for (final card in mine) {
    final label = cardSourceName(card);
    final cat = card.catalogId == null ? null : byCatalogId[card.catalogId];
    final cycle = cycles[card.id];
    if (cat != null) {
      items.addAll(
        catalogBenefits(
          cat,
          cycleSpendMinor: cycle == null
              ? null
              : (cycle.spendAed * 100).round(),
          cycleEnd: cycle == null
              ? null
              : DateTime(
                  cycle.cycleEnd.year,
                  cycle.cycleEnd.month,
                  cycle.cycleEnd.day,
                ),
        ),
      );
    }
    if (card.rewardPoints > 0 || card.rewardValueAed > 0) {
      items.add(
        BenefitItem(
          id: '${card.id}:points',
          cardKey: card.id,
          cardLabel: label,
          kind: BenefitKind.points,
          title: card.rewardsLabel.isEmpty ? 'Points' : card.rewardsLabel,
          detail: card.rewardPoints > 0
              ? '${card.rewardPoints} points'
              : 'Reward balance on this card',
          source: BenefitSource.derived,
          valueMinor: (card.rewardValueAed * 100).round(),
        ),
      );
    }
    for (final e in card.caps.entries) {
      items.add(
        BenefitItem(
          id: '${card.id}:cap-${e.key.name}',
          cardKey: card.id,
          cardLabel: label,
          kind: BenefitKind.cashback,
          title: '${e.key.label} cap',
          detail:
              'AED ${e.value.remaining.toStringAsFixed(0)} of '
              'AED ${e.value.limit.toStringAsFixed(0)} cap left this month',
          source: BenefitSource.derived,
          // A cap is a ceiling, not an unlock target (#393).
          capLimitMinor: (e.value.limit * 100).round(),
          capUsedMinor: (e.value.used * 100).round(),
        ),
      );
    }
  }
  return mergeBenefits(items, user);
});

final benefitsWalletProvider = FutureProvider<BenefitsWallet>((ref) async {
  final items = await ref.watch(benefitsItemsProvider.future);
  return benefitsWallet(items, now: AppClock.now());
});
