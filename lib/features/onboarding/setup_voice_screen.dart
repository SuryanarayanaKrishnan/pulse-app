import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../voice/voice_sheet.dart';
import 'setup_steps.dart';

/// Setup's voice step: try it once for real, then learn the quickest ways to
/// open it (the mic button, the app icon, Siri and the Action button). The
/// step is done the first time a payment is saved by voice.
class SetupVoiceScreen extends ConsumerWidget {
  const SetupVoiceScreen({super.key});

  static const examples = [
    '50 at Carrefour',
    '120 ENOC yesterday',
    '300 at Vox split with Sara',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final tried =
        ref.watch(setupProgressProvider).value?.stateOf(SetupStep.voice) ==
        SetupState.done;
    final iphone = defaultTargetPlatform == TargetPlatform.iOS;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('setup-voice-back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.pop(tried),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.lg,
                ),
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tried ? c.positive : c.accent,
                    ),
                    child: Icon(
                      tried ? Icons.check_rounded : Icons.mic_rounded,
                      size: 36,
                      color: c.onAccent,
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  Text(
                    tried ? 'Voice logging works' : 'Log a payment by voice',
                    key: const Key('setup-voice-title'),
                    style: context.tt.displayMedium,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    tried
                        ? 'That payment is saved. Any time you pay cash or '
                              'something did not log itself, just say it.'
                        : 'The fastest way to log anything. Tap Try it now '
                              'and say a payment you made today, like:',
                    style: context.tt.bodyLarge!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  if (!tried) ...[
                    const SizedBox(height: Space.md),
                    Wrap(
                      spacing: Space.sm,
                      runSpacing: Space.sm,
                      children: [
                        for (final e in examples)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.md,
                              vertical: Space.sm,
                            ),
                            decoration: BoxDecoration(
                              color: c.surface,
                              borderRadius: BorderRadius.circular(Radii.lg),
                            ),
                            child: Text('"$e"', style: context.tt.bodyMedium),
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      'It saves straight away and picks the category. If it '
                      'heard you wrong, tap Undo.',
                      style: context.tt.bodyMedium!.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.xl),
                  Text(
                    'OPEN IT IN ONE MOVE',
                    style: context.tt.labelMedium!.copyWith(
                      color: c.textTertiary,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  RowGroup(
                    padding: EdgeInsets.zero,
                    indent: ListRow.leadingInset,
                    children: [
                      ListRow(
                        key: const Key('setup-voice-mic'),
                        leading: IconWell(Icons.mic_rounded, color: c.accent),
                        title: 'The mic button',
                        subtitle:
                            'Bottom right of Home and every main tab, next '
                            'to Ask.',
                      ),
                      ListRow(
                        leading: IconWell(Icons.apps_rounded, color: c.accent),
                        title: 'The app icon',
                        subtitle:
                            'Press and hold the ${Env.appName} icon, then tap '
                            'Log by voice.',
                      ),
                      if (iphone) ...[
                        ListRow(
                          leading: IconWell(
                            Icons.record_voice_over_rounded,
                            color: c.accent,
                          ),
                          title: 'Siri',
                          subtitle: 'Say "Log a payment in ${Env.appName}".',
                        ),
                        ListRow(
                          key: const Key('setup-voice-action-button'),
                          leading: IconWell(
                            Icons.smart_button_rounded,
                            color: c.accent,
                          ),
                          title: 'Action button (iPhone 15 Pro and newer)',
                          subtitle:
                              'Settings, Action Button, swipe to Shortcut, '
                              'Choose a Shortcut, ${Env.appName}, Log by voice.',
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                Space.md,
              ),
              child: tried
                  ? PrimaryButton(
                      key: const Key('setup-voice-done'),
                      label: 'Next step',
                      onPressed: () => context.pop(true),
                    )
                  : PrimaryButton(
                      key: const Key('setup-voice-try'),
                      label: 'Try it now',
                      icon: Icons.mic_rounded,
                      onPressed: () async {
                        await showVoiceLog(context);
                        ref.invalidate(setupProgressProvider);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
