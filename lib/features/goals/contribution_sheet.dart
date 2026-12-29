import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/goal_models.dart';
import '../../data/goal_path.dart';
import '../../data/providers.dart';
import '../wealth/wealth_widgets.dart';
import 'goal_widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../core/utils/money.dart';

/// Put money into a goal, take some back, or log a payment on a pay down goal.
class ContributionSheet extends ConsumerStatefulWidget {
  const ContributionSheet({
    super.key,
    required this.goal,
    this.withdraw = false,
    this.initialMinor,
  });
  final GoalView goal;
  final bool withdraw;

  /// Prefills the amount (the catch-up figure, for one).
  final int? initialMinor;

  @override
  ConsumerState<ContributionSheet> createState() => _ContributionSheetState();
}

class _ContributionSheetState extends ConsumerState<ContributionSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final m = widget.initialMinor;
    if (m != null && m > 0) _amount.text = _plain(m);
  }

  static String _plain(int minor) =>
      minor % 100 == 0 ? '${minor ~/ 100}' : (minor / 100).toStringAsFixed(2);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _v => parseMinor(_amount.text);

  /// You cannot take back more than the goal holds.
  bool get _valid {
    final v = _v;
    if (v == null || v <= 0) return false;
    return !widget.withdraw || v <= widget.goal.state.currentMinor;
  }

  Future<void> _go() async {
    if (!_valid || _busy) return;
    setState(() => _busy = true);
    await ref
        .read(goalServiceProvider)
        .contribute(
          widget.goal.id,
          widget.withdraw ? -_v! : _v!,
          note: _note.text,
        );
    invalidateGoals(ref);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final g = widget.goal;
    final title = widget.withdraw
        ? 'Withdraw'
        : (g.isPaydown ? 'Log a payment' : 'Add money');
    final tooMuch = widget.withdraw && (_v ?? 0) > g.state.currentMinor;
    return SheetScaffold(
      title: title,
      subtitle: g.record.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('contribution_amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Amount',
              prefixIcon: CurrencyPrefix(Money.symbolFor(ccy)),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (!widget.withdraw) ...[
            const SizedBox(height: Space.sm),
            Wrap(
              key: const Key('contribution_quick'),
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final (label, minor) in quickAmounts(g))
                  Pill(
                    '$label · ${homeMinor(minor, ccy)}',
                    key: Key('quick_$label'),
                    selected: _v == minor,
                    onTap: () => setState(() {
                      _amount.text = _plain(minor);
                      _amount.selection = TextSelection.collapsed(
                        offset: _amount.text.length,
                      );
                    }),
                  ),
              ],
            ),
          ],
          if (tooMuch)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Text(
                'This goal holds ${homeMinor(g.state.currentMinor, ccy)}, so that is the most you can take back.',
                style: context.tt.bodySmall!.copyWith(
                  color: context.pc.warning,
                ),
              ),
            ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('contribution_note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Note (optional)'),
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('contribution_save'),
            label: title,
            loading: _busy,
            onPressed: _valid ? _go : null,
          ),
        ],
      ),
    );
  }
}
