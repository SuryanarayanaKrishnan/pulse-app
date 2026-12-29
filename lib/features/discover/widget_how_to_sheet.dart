import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// How to put Pulse's widget on the Home Screen (and, on iPhone, the Lock
/// Screen). The widget is added from the phone's own Home Screen, so the
/// app can only say how: Search's "Home Screen widget" opens this (#669).
Future<void> showWidgetHowTo(BuildContext context) =>
    showPulseSheet<void>(context, builder: (_) => const WidgetHowToSheet());

class WidgetHowToSheet extends StatelessWidget {
  const WidgetHowToSheet({super.key});

  static const _iphone = [
    'Touch and hold an empty spot on your Home Screen until the apps jiggle.',
    'Tap Edit, then Add Widget. On older iPhones, tap + in the corner.',
    'Search for Pulse, pick a size and tap Add Widget.',
  ];

  static const _android = [
    'Touch and hold an empty spot on your Home Screen.',
    'Tap Widgets.',
    'Find "Pulse: safe to spend", then touch and hold it and drag it into place.',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final ios = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    final steps = ios ? _iphone : _android;
    return SheetScaffold(
      key: const Key('widget_how_to'),
      title: 'Add the Pulse widget',
      subtitle:
          'Safe to spend today, your next card bill and the best card to '
          'use, without opening the app.',
      footer: PrimaryButton(
        key: const Key('widget_how_to_done'),
        label: 'Done',
        onPressed: () => Navigator.of(context).pop(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < steps.length; i++)
            _Step(number: i + 1, text: steps[i]),
          if (ios)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Text(
                'For the Lock Screen: touch and hold it, tap Customise, '
                'then Lock Screen, and add Pulse under the clock.',
                style: context.tt.bodyMedium,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: Space.lg),
            child: Text(
              'With App lock on, the widget shows no amounts: it sits '
              'outside the lock.',
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      label: 'Step $number. $text',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Text(
                '$number',
                textScaler: TextScaler.noScaling,
                style: context.tt.labelLarge!.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(child: Text(text, style: context.tt.bodyLarge)),
          ],
        ),
      ),
    );
  }
}
