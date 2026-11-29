import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/kv_store.dart';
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

/// Hides a card's warning from the review inbox until [until] (the dot stays,
/// because it is still true).
Future<void> snoozeCaptureWarning(
  KvStore kv,
  String cardId,
  DateTime until,
) => kv.write(_snoozeKey(cardId), until.toIso8601String());

Future<void> clearCaptureSnooze(KvStore kv, String cardId) =>
    kv.remove(_snoozeKey(cardId));

/// True while the person has asked not to be reminded about [cardId].
Future<bool> captureWarningSnoozed(
  KvStore kv,
  String cardId,
  DateTime now,
) async {
  final raw = await kv.read(_snoozeKey(cardId));
  final until = raw == null ? null : DateTime.tryParse(raw);
  return until != null && now.isBefore(until);
}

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
