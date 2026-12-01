import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/review_inbox.dart';
import '../core/theme/tokens.dart';
import 'capture_health.dart';
import 'models.dart';
import 'providers.dart';

/// Now, as a function so tests can move the clock.
final captureHealthClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

/// Capture health of every owned card, by card id. Empty while loading.
final captureHealthProvider = Provider<Map<String, CaptureHealth>>((ref) {
  final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
  final txs = ref.watch(transactionsProvider).value ?? const <Transaction>[];
  final now = ref.watch(captureHealthClockProvider)();
  final byCard = <String, List<Transaction>>{};
  for (final t in txs) {
    byCard.putIfAbsent(t.cardId, () => []).add(t);
  }
  return {
    for (final c in cards)
      c.id: evaluateCaptureHealth(
        txs: byCard[c.id] ?? const [],
        now: now,
        issuer: c.issuer,
      ),
  };
});

String _snoozeKey(String cardId) => 'capture.snooze.$cardId';

/// Hides a card's warning from the review inbox for a while. The dot stays,
/// because it is still true. Holding the state in a notifier (not in a
/// provider's `ref`) keeps the inbox buttons working after the inbox rebuilds.
class CaptureSnooze extends Notifier<int> {
  @override
  int build() => 0;

  Future<void> snooze(String cardId, int days) async {
    final now = ref.read(captureHealthClockProvider)();
    await ref
        .read(kvStoreProvider)
        .write(
          _snoozeKey(cardId),
          now.add(Duration(days: days)).toIso8601String(),
        );
    state++;
  }

  Future<void> clear(String cardId) async {
    await ref.read(kvStoreProvider).remove(_snoozeKey(cardId));
    state++;
  }

  /// True while the person has asked not to be reminded about [cardId].
  Future<bool> isSnoozed(String cardId) async {
    final raw = await ref.read(kvStoreProvider).read(_snoozeKey(cardId));
    final until = raw == null ? null : DateTime.tryParse(raw);
    return until != null &&
        ref.read(captureHealthClockProvider)().isBefore(until);
  }
}

final captureSnoozeProvider = NotifierProvider<CaptureSnooze, int>(
  CaptureSnooze.new,
);

/// One review-inbox item per card whose capture went quiet and is not
/// snoozed.
final captureReviewItemsProvider = FutureProvider<List<ReviewItem>>((
  ref,
) async {
  final cards = await ref.watch(myCardsProvider.future);
  await ref.watch(transactionsProvider.future);
  ref.watch(captureSnoozeProvider);
  final health = ref.watch(captureHealthProvider);
  final snooze = ref.read(captureSnoozeProvider.notifier);
  final now = ref.read(captureHealthClockProvider)();
  final out = <ReviewItem>[];
  for (final card in cards) {
    final h = health[card.id];
    if (h == null || !h.needsAttention) continue;
    if (await snooze.isSnoozed(card.id)) continue;
    out.add(
      ReviewItem(
        id: 'cap:${card.id}',
        kind: ReviewKind.other,
        amount: 0,
        confidence: 0.3,
        date: h.lastSeen ?? now,
        title: '${card.issuer} ${card.name} stopped capturing',
        subtitle: h.hint,
        acceptLabel: 'Fixed, check again',
        rejectLabel: 'Remind me in a week',
        onAccept: () => snooze.snooze(card.id, 2),
        onReject: () => snooze.snooze(card.id, 7),
        onUndo: () => snooze.clear(card.id),
      ),
    );
  }
  return out;
});

/// A small amber dot on the corner of [child] when [cardId] has stopped
/// capturing. Nothing extra when capture is healthy or still being learned.
class CaptureDotBadge extends ConsumerWidget {
  const CaptureDotBadge({
    super.key,
    required this.cardId,
    required this.child,
    this.size = 12,
    this.inset = 10,
  });
  final String cardId;
  final Widget child;
  final double size;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(captureHealthProvider.select((m) => m[cardId]));
    if (h == null || !h.needsAttention) return child;
    final c = context.pc;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: inset,
          right: inset,
          child: Semantics(
            label: 'Capture needs attention',
            child: Container(
              key: const Key('capture_dot_badge'),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: c.warning,
                shape: BoxShape.circle,
                border: Border.all(color: c.bg, width: 2),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
