import 'ai_settings.dart';

/// A downloadable model. Both are small, free, public Qwen 2.5 instruct builds
/// in MediaPipe `.task` form (CPU), which run on Android (API 24+) and iPhone
/// (iOS 16+) with the same runtime.
class AiModelOption {
  const AiModelOption({
    required this.id,
    required this.label,
    required this.url,
    required this.filename,
    required this.sizeMb,
    required this.tier,
  });

  final String id;
  final String label;
  final String url;
  final String filename;

  /// Approximate download size, shown before the person taps Download.
  final int sizeMb;

  /// The smallest phone tier this model is offered on.
  final AiTier tier;
}

const qwen05 = AiModelOption(
  id: 'qwen2.5-0.5b',
  label: 'Qwen 2.5 (0.5B), small',
  url: 'https://huggingface.co/litert-community/Qwen2.5-0.5B-Instruct/resolve/main/Qwen2.5-0.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
  filename: 'Qwen2.5-0.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
  sizeMb: 520,
  tier: AiTier.small,
);

const qwen15 = AiModelOption(
  id: 'qwen2.5-1.5b',
  label: 'Qwen 2.5 (1.5B), better answers',
  url: 'https://huggingface.co/litert-community/Qwen2.5-1.5B-Instruct/resolve/main/Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
  filename: 'Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
  sizeMb: 1600,
  tier: AiTier.standard,
);

/// Models a phone of [tier] may download, best first. Empty on [AiTier.none].
List<AiModelOption> modelsFor(AiTier tier) => switch (tier) {
  AiTier.none => const [],
  AiTier.small => const [qwen05],
  AiTier.standard => const [qwen15, qwen05],
};
