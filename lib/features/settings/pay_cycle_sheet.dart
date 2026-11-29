import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/pay_cycle.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';

String ordinalDay(int d) =>
    '$d${(d % 100 >= 11 && d % 100 <= 13) ? 'th' : switch (d % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          }}';

/// One line for Settings: what the budget runs on.
String payCycleSummary(PayCycleInfo? p) {
  if (p == null || p.source == PayCycleSource.calendar) {
    return 'Calendar month. Add a salary to budget payday to payday';
  }
  if (p.isCalendar) return 'Calendar month';
  return switch (p.source) {
    PayCycleSource.chosen =>
      'Payday to payday, from the ${ordinalDay(p.payday)}',
    PayCycleSource.detected =>
      'Payday to payday, from the ${ordinalDay(p.payday)} (found from your salary)',
    _ => 'Payday to payday, from the ${ordinalDay(p.payday)} (your salary day)',
  };
}

enum _Mode { auto, calendar, day }

/// Pick how the budget counts a month: from payday (found automatically),
/// the calendar month, or a day you choose. Card cashback caps keep following
/// each card's statement date either way.
class PayCycleSheet extends ConsumerStatefulWidget {
  const PayCycleSheet({super.key, this.current});
  final PayCycleInfo? current;

  @override
  ConsumerState<PayCycleSheet> createState() => _PayCycleSheetState();
}

class _PayCycleSheetState extends ConsumerState<PayCycleSheet> {
  late _Mode _mode = switch (widget.current) {
    final p? when p.source == PayCycleSource.chosen =>
      p.isCalendar ? _Mode.calendar : _Mode.day,
    _ => _Mode.auto,
  };
  late final _day = TextEditingController(
    text: (widget.current?.isCalendar ?? true)
        ? '25'
        : widget.current!.payday.toString(),
  );
  bool _busy = false;

  @override
  void dispose() {
    _day.dispose();
    super.dispose();
  }

  int? get _dayNum {
    final d = int.tryParse(_day.text.trim());
    return (d == null || d < 1 || d > 31) ? null : d;
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await setPayCycleDay(ref, switch (_mode) {
        _Mode.auto => null,
        _Mode.calendar => 1,
        _Mode.day => _dayNum,
      });
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Could not save. Try again.')),
        );
      }
    }
  }

  Widget _option(_Mode m, String title, String subtitle) => ListRow(
    key: Key('paycycle_${m.name}'),
    title: title,
    subtitle: subtitle,
    trailing: Icon(
      _mode == m
          ? Icons.radio_button_checked_rounded
          : Icons.radio_button_unchecked_rounded,
      color: _mode == m ? context.pc.accent : context.pc.textTertiary,
    ),
    onTap: () => setState(() => _mode = m),
  );

  @override
  Widget build(BuildContext context) {
    final found = ref.watch(payCycleProvider).value;
    final autoHint = found == null || found.source == PayCycleSource.calendar
        ? 'Pulse finds it from your salary alerts. Until then, calendar months'
        : 'Now the ${ordinalDay(found.payday)}, from your salary';
    final ok = _mode != _Mode.day || _dayNum != null;
    return SheetScaffold(
      title: 'Budget month',
      subtitle: 'Pay lands before the month ends, so budgets can run from one payday to the next. Cashback caps keep following each card\'s statement date.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _option(_Mode.auto, 'Payday to payday', autoHint),
          _option(_Mode.calendar, 'Calendar month', '1st to the last day'),
          _option(
            _Mode.day,
            'Pick a payday',
            'Start each month on a day you choose',
          ),
          if (_mode == _Mode.day) ...[
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('paycycle_day'),
              controller: _day,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: 'Day of month, 1 to 31',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: Space.xl),
          PrimaryButton(
            label: 'Save',
            loading: _busy,
            onPressed: ok ? _save : null,
          ),
        ],
      ),
    );
  }
}
