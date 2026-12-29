import 'package:material_ui/material_ui.dart';

import '../../core/ai/ask_trial.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// "2 free questions left", in small type under the input (#730).
class FreeAsksLine extends StatelessWidget {
  const FreeAsksLine(this.left, {super.key});
  final int left;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.xs),
    child: Text(
      left == 1 ? '1 free question left' : '$left free questions left',
      key: const Key('ask_free_left'),
      textAlign: TextAlign.center,
      style: context.tt.bodySmall?.copyWith(color: context.pc.textSecondary),
    ),
  );
}

/// What was used, said the same way on the gate and under the last answer.
const freeAsksUsedText = 'You have used your $freeAskQuestions free questions.';

/// Takes the input's place after the last free answer, so the answer stays
/// on screen with the way on under it.
class FreeAsksUsedBar extends StatelessWidget {
  const FreeAsksUsedBar({super.key, required this.onSeePlan});
  final VoidCallback onSeePlan;

  @override
  Widget build(BuildContext context) => Padding(
    key: const Key('ask_free_used'),
    padding: EdgeInsets.fromLTRB(
      Space.lg,
      Space.sm,
      Space.lg,
      MediaQuery.viewPaddingOf(context).bottom + Space.sm,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$freeAsksUsedText Ask Pulse is part of Pulse Plus.',
          style: context.tt.bodyMedium?.copyWith(
            color: context.pc.textSecondary,
          ),
        ),
        const SizedBox(height: Space.sm),
        PrimaryButton(label: 'See Plus', onPressed: onSeePlan),
      ],
    ),
  );
}
