import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_providers.dart';
import '../../core/ai/ai_setup.dart';
import '../../core/ai/model_catalog.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// One line on setting up the on-device AI, for people with the paid plan:
/// how far the download is, or the one thing it waits for (#730). Showing it
/// starts the setup. It never names a model.
class AiSetupLine extends ConsumerStatefulWidget {
  const AiSetupLine({super.key});

  @override
  ConsumerState<AiSetupLine> createState() => _AiSetupLineState();
}

class _AiSetupLineState extends ConsumerState<AiSetupLine> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(aiSetupProvider.notifier).start());
    });
  }

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(aiSetupProvider);
    final model = ref.watch(aiModelProvider);
    final ctl = ref.read(aiSetupProvider.notifier);
    final option = defaultModelFor(ref.watch(aiTierProvider));
    final size = option?.sizeLabel;

    final (String, (String, VoidCallback)?)? say = switch ((setup, model)) {
      (AiSetup.switchedOff, _) => (
        'The on-device AI is off. Ask Pulse answers everyday questions '
            'without it.',
        ('Turn on', () => unawaited(ctl.switchOn())),
      ),
      (_, AiDownloading(:final option, :final percent)) => (
        'Setting up Ask Pulse: $percent% of ${option.sizeLabel}. Keep Pulse '
            'open.',
        null,
      ),
      (_, AiInstalled()) => ('Ask Pulse is set up.', null),
      (AiSetup.cannotRun, _) => (
        'This phone cannot run the on-device AI, so Ask Pulse answers '
            'everyday questions only.',
        null,
      ),
      (AiSetup.askFirst, _) when size != null => (
        'Setting up Ask Pulse takes one download of $size. This phone does '
            'not seem to be on Wi-Fi.',
        (
          'Download $size now',
          () => unawaited(ctl.start(tapped: true, anyNetwork: true)),
        ),
      ),
      (_, AiFailed()) => (
        'The download did not finish. Everyday questions still work.',
        ('Try again', () => unawaited(ctl.start(tapped: true))),
      ),
      (AiSetup.removed, _) when size != null => (
        'You removed the on-device AI. Everyday questions still work.',
        ('Download $size again', () => unawaited(ctl.start(tapped: true))),
      ),
      _ => null,
    };
    if (say == null) return const SizedBox.shrink();
    final c = context.pc;
    final (text, action) = say;
    return Container(
      key: const Key('ai_setup_line'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.sm,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: context.tt.bodySmall?.copyWith(color: c.textSecondary),
          ),
          if (model case AiDownloading(:final percent)
              when setup != AiSetup.switchedOff) ...[
            const SizedBox(height: Space.sm),
            LinearProgressIndicator(
              value: percent <= 0 ? null : percent / 100,
              semanticsLabel: 'Setting up Ask Pulse',
            ),
          ],
          if (action != null) TextAction(action.$1, onTap: action.$2),
        ],
      ),
    );
  }
}
