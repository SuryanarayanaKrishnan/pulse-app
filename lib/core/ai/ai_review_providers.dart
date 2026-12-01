import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/kv_store.dart';
import '../../capture/providers.dart';
import '../../data/providers.dart';
import 'ai_memory.dart';
import 'ai_providers.dart';
import 'ai_review.dart';

// ---- memory and the twice-a-day review --------------------------------------

final aiMemoryProvider = Provider<AiMemory>(
  (ref) => AiMemory(ref.watch(kvStoreProvider)),
);

final aiChangeLogProvider = Provider<AiChangeLog>(
  (ref) => AiChangeLog(ref.watch(kvStoreProvider)),
);

/// Moves the AI made that are waiting for a tap in the review inbox.
final aiOpenChangesProvider = FutureProvider<List<AiChange>>(
  (ref) => ref.watch(aiChangeLogProvider).open(),
);

const _lastReviewKey = 'ai.review.last';

/// Runs the review when a slot (07:00 or 19:00 Dubai) has passed since the
/// last one. Called when the app opens and when it comes back to the front:
/// nothing runs while the app is closed (phones do not let apps load a model
/// in the background reliably), so a missed slot is caught up on next open.
class AiReviewRunner {
  AiReviewRunner(this.ref, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final Ref ref;
  final DateTime Function() _clock;
  var _running = false;

  Future<AiReviewResult?> runIfDue() async {
    if (_running || !ref.read(aiAllowedProvider)) return null;
    final kv = ref.read(kvStoreProvider);
    final last = DateTime.tryParse(await kv.read(_lastReviewKey) ?? '');
    final slot = aiReviewDueSlot(
      dubaiWall(_clock()),
      last == null ? null : dubaiWall(last),
    );
    if (slot == null) return null;
    return _run(kv);
  }

  /// "Check now" in the AI screen: ignores the schedule.
  Future<AiReviewResult?> runNow() async {
    if (_running || !ref.read(aiAllowedProvider)) return null;
    return _run(ref.read(kvStoreProvider));
  }

  Future<AiReviewResult?> _run(KvStore kv) async {
    _running = true;
    try {
      final r = await AiReviewer(
        model: ref.read(aiLocalModelProvider),
        repo: ref.read(repositoryProvider),
        log: ref.read(aiChangeLogProvider),
        memory: ref.read(aiMemoryProvider),
        clock: _clock,
      ).run();
      // A run that could not start (model not ready) does not use up the slot.
      if (r.ran) await kv.write(_lastReviewKey, _clock().toIso8601String());
      ref.invalidate(aiOpenChangesProvider);
      if (r.changed > 0) invalidateLedgerIn(ref.container);
      return r;
    } on Object catch (e) {
      debugPrint('AI review failed: $e');
      return null;
    } finally {
      _running = false;
    }
  }
}

final aiReviewRunnerProvider = Provider<AiReviewRunner>(AiReviewRunner.new);
