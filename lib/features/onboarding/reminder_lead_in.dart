import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/providers.dart' show kvStoreProvider;
import '../../core/demo/demo_gate.dart';
import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';

/// Set once the person has seen the bill-reminder question.
const reminderLeadInKey = 'reminders.lead_in_asked';

/// Asks once, in plain words, whether to remind before card bills are due,
/// straight after the person adds their first cards. Only "Turn on
/// reminders" shows the phone's own permission prompt. Before this, iOS
/// asked out of nowhere right after setup, with a reason about deposits and
/// documents (QA run 2, 2026-12-09).
Future<void> askForBillRemindersOnce(
  BuildContext context,
  WidgetRef ref,
) async {
  if (DemoGate.active) return;
  final kv = ref.read(kvStoreProvider);
  try {
    if (await kv.read(reminderLeadInKey) != null) return;
    await kv.write(reminderLeadInKey, '1');
  } on Object {
    return;
  }
  if (!context.mounted) return;
  final yes = await showPulseSheet<bool>(
    context,
    unprompted: true,
    builder: (_) => const _ReminderLeadIn(),
  );
  if (yes == true) {
    await ref.read(remindersProvider).requestPermission();
  }
}

class _ReminderLeadIn extends StatelessWidget {
  const _ReminderLeadIn();

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SheetScaffold(
      title: 'Remind you before card bills are due?',
      subtitle:
          '${Env.appName} reminds you 3 days and 1 day before each card '
          'is due, with the amount that avoids interest. Reminders are set '
          'on this phone.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimaryButton(
            key: const Key('reminders-yes'),
            label: 'Turn on reminders',
            icon: Icons.notifications_active_outlined,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: Space.sm),
          Center(
            child: TextAction(
              'Not now',
              key: const Key('reminders-no'),
              color: c.textSecondary,
              onTap: () => Navigator.of(context).pop(false),
            ),
          ),
        ],
      ),
    );
  }
}
