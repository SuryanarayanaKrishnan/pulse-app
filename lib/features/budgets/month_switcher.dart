import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart' show CalDate;
import '../../core/engine/pay_cycle.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// "‹ November 2026 ›": steps the month the plan and the cash flow show.
/// Never past the current month; back as far as [monthsBack].
class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({
    super.key,
    required this.month,
    required this.onChanged,
    this.now,
    this.payday = 1,
    this.monthsBack = 24,
  });
  final DateTime month;
  final ValueChanged<DateTime> onChanged;
  final DateTime? now;

  /// The day pay lands (1 to 31). Above 1 the title shows the cycle's dates
  /// ("25 Nov – 24 Dec") because the month is named by the one it starts in.
  final int payday;
  final int monthsBack;

  @override
  Widget build(BuildContext context) {
    final n = now ?? DateTime.now();
    final nowCycle = payCycleOn(CalDate(n.year, n.month, n.day), payday).start;
    final cur = nowCycle.year * 12 + nowCycle.month - 1;
    final idx = month.year * 12 + month.month - 1;
    DateTime at(int i) => DateTime(i ~/ 12, i % 12 + 1, 1);
    final canBack = idx > cur - monthsBack, canFwd = idx < cur;
    final c = context.pc;
    Widget arrow(IconData icon, String label, bool on, int to) => Semantics(
      button: true,
      enabled: on,
      label: label,
      child: Pressable(
        onTap: on ? () => onChanged(at(to)) : null,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            icon,
            size: 22,
            color: on ? c.textPrimary : c.textTertiary.withValues(alpha: 0.4),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter - 8),
      child: Row(
        key: const Key('month_switcher'),
        children: [
          arrow(Icons.chevron_left_rounded, 'Previous month', canBack, idx - 1),
          Expanded(
            child: Text(
              payday <= 1
                  ? DateFormat('MMMM y').format(month)
                  : () {
                      final c = payCycleStartingIn(
                        month.year,
                        month.month,
                        payday,
                      );
                      final f = DateFormat('d MMM');
                      return '${f.format(DateTime(c.start.year, c.start.month, c.start.day))} – ${f.format(DateTime(c.end.year, c.end.month, c.end.day))}';
                    }(),
              textAlign: TextAlign.center,
              style: context.tt.titleSmall,
            ),
          ),
          arrow(Icons.chevron_right_rounded, 'Next month', canFwd, idx + 1),
        ],
      ),
    );
  }
}
