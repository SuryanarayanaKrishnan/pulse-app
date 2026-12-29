/// The one confirm before a home currency switch converts the person's plans
/// (#631): every budget, goal and salary figure that changes, old and new,
/// the rate it uses and how it rounds. Convert and switch applies it all;
/// Cancel (or closing the sheet) leaves everything as it was.
library;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/plan_currency.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/plan_currency_service.dart' show PlanSwitchPreview;

/// Shows [p] and resolves to true only when the person confirms.
Future<bool> showHomeCurrencyConvertSheet(
  BuildContext context,
  PlanSwitchPreview p,
) async {
  final ok = await showPulseSheet<bool>(
    context,
    builder: (ctx) => HomeCurrencyConvertSheet(preview: p),
  );
  return ok == true;
}

/// "1 AED = ₹23.53" (or "₹100 = AED 4.25" when one unit would round away).
String rateText(String from, String to, double rate) {
  if (rate >= 1) {
    return '${Money.fmt(1, from, decimals: false)} = ${Money.fmt(rate, to)}';
  }
  return '${Money.fmt(100, from, decimals: false)} = '
      '${Money.fmt(rate * 100, to)}';
}

String _unit(String code) => switch (code) {
  'INR' => 'rupees',
  'AED' => 'dirhams',
  _ => 'units',
};

String _minorUnit(String code) => switch (code) {
  'INR' => 'paise',
  'AED' => 'fils',
  _ => 'cents',
};

String _amount(int minor, String code, {required bool exact}) =>
    Money.fmt(minor / 100, code, decimals: exact && minor % 100 != 0);

class HomeCurrencyConvertSheet extends StatelessWidget {
  const HomeCurrencyConvertSheet({super.key, required this.preview});
  final PlanSwitchPreview preview;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    final c = context.pc;
    final tt = context.tt;
    final rate = p.rate!;
    final day = p.rateAt == null
        ? null
        : DateFormat('d MMM').format(p.rateAt!.toLocal());
    final rateNote = p.rateFresh
        ? (day == null ? "Today's rate" : "Today's rate, updated $day")
        : (day == null
              ? 'Saved rate. It may be out of date.'
              : 'Rate saved $day. It may be out of date.');
    Widget section(PlanSection s, String title) {
      final rows = [
        for (final ch in p.changes)
          if (ch.section == s) ch,
      ];
      if (rows.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Space.lg, bottom: Space.xs),
            child: Semantics(
              header: true,
              child: Text(title, style: tt.labelMedium),
            ),
          ),
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              for (final ch in rows)
                _ChangeRow(change: ch, from: p.from, to: p.to),
            ],
          ),
        ],
      );
    }

    return SheetScaffold(
      key: const Key('home-currency-convert-sheet'),
      title: p.to == 'INR' ? 'Switch to rupees?' : 'Switch to dirhams?',
      subtitle:
          'Your budgets, goals and salary will be converted at the rate '
          'below. Payments keep their own currency.',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimaryButton(
            key: const Key('home-currency-confirm'),
            label: 'Convert and switch',
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: Space.sm),
          PrimaryButton(
            key: const Key('home-currency-cancel'),
            label: 'Cancel',
            secondary: true,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurfaceCard(
            key: const Key('home-currency-rate'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rateText(p.from, p.to, rate), style: tt.titleMedium),
                const SizedBox(height: Space.xs),
                Text(
                  rateNote,
                  style: tt.bodySmall!.copyWith(
                    color: p.rateFresh ? c.textSecondary : c.warning,
                  ),
                ),
              ],
            ),
          ),
          section(PlanSection.budget, 'Budget'),
          section(PlanSection.goals, 'Goals'),
          section(PlanSection.salary, 'Salary'),
          const SizedBox(height: Space.lg),
          Text(
            [
              'Budgets, goal amounts and salary are rounded to whole '
                  '${_unit(p.to)}. Money already saved keeps its '
                  '${_minorUnit(p.to)}.',
              'Earlier months of your budget change the same way.',
              if (p.restored)
                'Figures you have not changed since the last switch go back '
                    'to exactly what they were.',
            ].join(' '),
            key: const Key('home-currency-rounding'),
            style: tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({
    required this.change,
    required this.from,
    required this.to,
  });
  final PlanChange change;
  final String from, to;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final before = _amount(change.beforeMinor, from, exact: change.exact);
    final after = _amount(change.afterMinor, to, exact: change.exact);
    return Semantics(
      container: true,
      label: '${change.label}: $before becomes $after',
      excludeSemantics: true,
      child: Padding(
        key: Key('fx-change-${change.key}'),
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(change.label, style: tt.bodyLarge),
            const SizedBox(height: Space.xs),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                Text(
                  before,
                  key: Key('fx-before-${change.key}'),
                  style: tt.bodyMedium!.copyWith(color: c.textSecondary),
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 16,
                  color: c.textTertiary,
                ),
                Text(
                  after,
                  key: Key('fx-after-${change.key}'),
                  style: tt.bodyMedium!.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
