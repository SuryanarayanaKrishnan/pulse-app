import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// Renewal reminders: renewal and policy emails become reminders that come
/// up before the date.
class PlusRemindersScene extends StatelessWidget {
  const PlusRemindersScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  static const description =
      'A renewal email from an example insurer turns into a reminder card '
      'that says the car insurance renews in 14 days, and a second reminder '
      'for an example streaming plan follows.';

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final turn = seg(t, .22, .38);
    // The email and the reminder it becomes share one place: the email
    // fades as the reminder rises into it.
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              FilmAppear(
                seg(t, 0, .16) * (1 - turn),
                child: Container(
                  width: 260,
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.lg,
                    vertical: Space.sm,
                  ),
                  decoration: filmPanel(c),
                  child: PlusSceneRow(
                    p: 1,
                    icon: Icons.mail_outline_rounded,
                    color: c.textSecondary,
                    title: 'Example Insurance',
                    subtitle: 'Your policy is due for renewal',
                  ),
                ),
              ),
              FilmAppear(
                turn,
                dy: 16,
                child: const _Reminder(
                  icon: Icons.directions_car_outlined,
                  title: 'Car insurance renews',
                  when: 'In 14 days',
                  strong: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          FilmAppear(
            seg(t, .5, .66),
            dy: 16,
            child: const _Reminder(
              icon: Icons.live_tv_outlined,
              title: 'Streaming renews',
              when: 'On 3 January',
            ),
          ),
        ],
      ),
    );
  }
}

class _Reminder extends StatelessWidget {
  const _Reminder({
    required this.icon,
    required this.title,
    required this.when,
    this.strong = false,
  });
  final IconData icon;
  final String title;
  final String when;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      width: 260,
      padding: const EdgeInsets.all(Space.lg),
      decoration: filmPanel(c).copyWith(
        border: Border.all(
          color: strong ? c.accent : c.border,
          width: strong ? 1.5 : .5,
        ),
      ),
      child: Row(
        children: [
          PlusSceneWell(
            Icons.notifications_active_outlined,
            color: strong ? c.accent : c.textSecondary,
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.titleSmall,
                ),
                Text(
                  when,
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
          Icon(icon, size: 20, color: c.textSecondary),
        ],
      ),
    );
  }
}
