/// Riverpod wiring for the on-device AI second reader of policy, deposit
/// and depository statement text (#762).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart' show wealthReadersOnProvider;
import 'ai_providers.dart' show aiLocalModelProvider;
import 'local_model.dart';
import 'wealth_ai.dart';

/// The model the wealth readers may ask, or null when the wealth readers
/// are off in this build (PULSE_WEALTH_READERS). The model itself reports
/// "not ready" when the AI is off, not allowed or not downloaded, so the
/// readers then run on rules alone.
final wealthAiModelProvider = Provider<LocalModel?>(
  (ref) => ref.watch(wealthReadersOnProvider)
      ? ref.watch(aiLocalModelProvider)
      : null,
);

/// The second reader the mail scan hands policy and deposit mail to.
final wealthMailAiProvider = Provider<WealthMailAi?>((ref) {
  final m = ref.watch(wealthAiModelProvider);
  return m == null ? null : WealthMailAi(m);
});
