import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/providers.dart' show kvStoreProvider;

/// How many questions Ask Pulse answers before it needs the paid plan
/// (#730). The only place this number lives.
const freeAskQuestions = 3;

/// How many free questions have been answered, kept on this phone. Null
/// until it has been read. Only a question that got a useful answer is
/// counted (`AssistantTurn.useful`).
class AskTrialController extends Notifier<int?> {
  static const storageKey = 'ask.free.used';

  late Future<void> _loaded;

  @override
  int? build() {
    _loaded = _load();
    return null;
  }

  Future<void> _load() async {
    var used = 0;
    try {
      final kv = ref.read(kvStoreProvider);
      used = int.tryParse(await kv.read(storageKey) ?? '') ?? 0;
    } on Object catch (e) {
      debugPrint('Free questions not read: $e');
    }
    if (ref.mounted) state = used < 0 ? 0 : used;
  }

  /// One free question got its answer.
  Future<void> count() async {
    await _loaded;
    if (!ref.mounted) return;
    final used = (state ?? 0) + 1;
    state = used;
    try {
      await ref.read(kvStoreProvider).write(storageKey, '$used');
    } on Object catch (e) {
      debugPrint('Free questions not saved: $e');
    }
  }
}

final askTrialProvider = NotifierProvider<AskTrialController, int?>(
  AskTrialController.new,
);

/// Free questions left, or null while the count is being read.
final freeAsksLeftProvider = Provider<int?>((ref) {
  final used = ref.watch(askTrialProvider);
  if (used == null) return null;
  return used >= freeAskQuestions ? 0 : freeAskQuestions - used;
});
