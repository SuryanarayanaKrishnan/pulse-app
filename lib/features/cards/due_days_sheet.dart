import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/due_reminders.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../onboarding/reminder_lead_in.dart';
import 'card_widgets.dart' show cardName;

/// "Reminders on 2 Jan, 4 Jan and 5 Jan at 9 am.": the saved reminder dates
/// in words, straight from what was scheduled. Null when nothing was. With
/// [allowed] false the phone shows none, so it says that instead.
String? dueRemindersText(
  List<DueReminder> plan,
  Set<String> cardIds, {
  bool? allowed,
}) {
  final mine = [
    for (final r in plan)
      if (cardIds.contains(r.accountId)) r,
  ]..sort((a, b) => a.at.compareTo(b.at));
  if (mine.isEmpty) return null;
  final day = DateFormat('d MMM');
  if (allowed == false) {
    return 'Notifications are off for Pulse on this phone, so no reminder '
        'will show. Turn them on in the phone\'s settings.';
  }
  final cards = {for (final r in mine) r.accountId}.length;
  if (cards > 1) {
    return 'Reminders set for $cards cards. The first is on '
        '${day.format(mine.first.at)} at 9 am.';
  }
  final days = [for (final r in mine) day.format(r.at)];
  final when = days.length == 1
      ? days.single
      : '${days.sublist(0, days.length - 1).join(', ')} and ${days.last}';
  return 'Reminders on $when at 9 am.';
}

/// After due days were saved: offers bill reminders (once ever), plans them
/// and says the dates in words. Call while [context] is still on screen.
Future<void> confirmDueDays(
  BuildContext context,
  WidgetRef ref,
  Set<String> cardIds,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final service = ref.read(cardDueRemindersProvider);
  final reminders = ref.read(remindersProvider);
  await askForBillRemindersOnce(context, ref);
  if (service == null) return;
  final plan = await service.reschedule();
  bool? allowed;
  try {
    allowed = await reminders.allowed();
  } on Object {
    allowed = null;
  }
  final text = dueRemindersText(plan, cardIds, allowed: allowed);
  if (text == null) return;
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(key: const Key('due_reminders_set'), content: Text(text)),
    );
}

/// Asked right after cards are added: the day of the month each bill falls
/// due. Every field can be left empty and the whole question skipped.
Future<void> showDueDays(BuildContext context, Set<String> cardIds) =>
    showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => DueDaysSheet(cardIds: cardIds),
    );

class DueDaysSheet extends ConsumerStatefulWidget {
  const DueDaysSheet({super.key, required this.cardIds});
  final Set<String> cardIds;

  @override
  ConsumerState<DueDaysSheet> createState() => _DueDaysSheetState();
}

class _DueDaysSheetState extends ConsumerState<DueDaysSheet> {
  final _days = <String, TextEditingController>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _days.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _of(CreditCard k) => _days.putIfAbsent(
    k.id,
    () => TextEditingController(text: k.dueDay?.toString() ?? ''),
  );

  Future<void> _skip() async {
    await askForBillRemindersOnce(context, ref);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _save(List<CreditCard> cards) async {
    final typed = <CreditCard, int>{};
    for (final k in cards) {
      final text = _of(k).text.trim();
      if (text.isEmpty) continue;
      final day = int.tryParse(text);
      if (day == null || day < 1 || day > 31) {
        setState(() => _error = 'A due day is a day of the month, 1 to 31.');
        return;
      }
      typed[k] = day;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(repositoryProvider);
      for (final MapEntry(key: k, value: day) in typed.entries) {
        await repo.updateCardDetails(
          k.id,
          last4: k.last4 == '----' ? '' : k.last4,
          limit: k.limit > 0 ? k.limit : null,
          statementDay: k.statementDay,
          dueDay: day,
        );
      }
      if (!mounted) return;
      invalidateWallet(ref);
      if (typed.isEmpty) {
        await askForBillRemindersOnce(context, ref);
      } else {
        await confirmDueDays(context, ref, {for (final k in typed.keys) k.id});
      }
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save that. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (final k in ref.watch(myCardsProvider).value ?? const <CreditCard>[])
        if (widget.cardIds.contains(k.id)) k,
    ];
    return SheetScaffold(
      key: const Key('due_days_sheet'),
      title: cards.length == 1
          ? 'When is the bill due?'
          : 'When are the bills due?',
      subtitle:
          'The day of the month, like 5. Pulse reminds you before it. Not '
          'sure? Leave it empty, and a statement can fill it later.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final k in cards) ...[
            TextField(
              key: Key('due_day_${k.id}'),
              controller: _of(k),
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              decoration: InputDecoration(
                labelText: cardName(k),
                hintText: 'Due day, 1 to 31',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: Space.md),
          ],
          if (_error != null) ...[
            Text(
              _error!,
              key: const Key('due_days_error'),
              style: context.tt.bodyMedium?.copyWith(
                color: context.pc.negative,
              ),
            ),
            const SizedBox(height: Space.md),
          ],
          PrimaryButton(
            key: const Key('due_days_save'),
            label: 'Save',
            loading: _busy,
            onPressed: () => _save(cards),
          ),
          const SizedBox(height: Space.sm),
          Center(
            child: TextAction(
              'Skip for now',
              key: const Key('due_days_skip'),
              color: context.pc.textSecondary,
              onTap: _busy ? null : _skip,
            ),
          ),
        ],
      ),
    );
  }
}
