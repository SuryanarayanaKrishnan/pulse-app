import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/bank_sample.dart';
import '../../capture/capture_platform.dart';
import '../../capture/providers.dart';
import '../../capture/user_senders.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// Opens "Add a bank we missed". Returns the sender that was added, if any.
Future<String?> showAddBankSheet(BuildContext context) =>
    showPulseSheet<String>(context, builder: (_) => const AddBankSheet());

enum _Step { pick, paste, confirm, done }

/// Teach Pulse a bank with one text. Pick it from recent messages (or paste
/// it), see how Pulse reads it, and tap once to add the bank.
class AddBankSheet extends ConsumerStatefulWidget {
  const AddBankSheet({super.key});
  @override
  ConsumerState<AddBankSheet> createState() => _AddBankSheetState();
}

class _AddBankSheetState extends ConsumerState<AddBankSheet> {
  _Step _step = _Step.pick;
  List<InboxMessage>? _inbox;
  final _sender = TextEditingController();
  final _body = TextEditingController();
  String? _pickedSender;
  SampleReading? _reading;
  bool _busy = false;
  int _found = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sender.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await ref.read(captureServiceProvider).recentPaymentTexts();
    if (!mounted) return;
    setState(() {
      _inbox = list;
      // No readable inbox: go straight to paste.
      if (list.isEmpty) _step = _Step.paste;
    });
  }

  void _read(String sender, String body) {
    final id = UserSenders.clean(sender);
    final r = id == null ? null : readBankSample(id, body);
    setState(() {
      _pickedSender = id;
      _reading = r;
      _step = _Step.confirm;
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = data?.text;
    if (t != null && t.trim().isNotEmpty && mounted) {
      setState(() => _body.text = t.trim());
    }
  }

  Future<void> _add() async {
    final sender = _pickedSender;
    if (sender == null) return;
    setState(() => _busy = true);
    try {
      final n = await ref.read(captureServiceProvider).addBank(sender);
      if (!mounted) return;
      setState(() {
        _found = n ?? 0;
        _step = _Step.done;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => switch (_step) {
    _Step.pick => _pick(context),
    _Step.paste => _pasteStep(context),
    _Step.confirm => _confirm(context),
    _Step.done => _doneStep(context),
  };

  Widget _pick(BuildContext context) {
    final inbox = _inbox;
    return SheetScaffold(
      title: 'Add a bank we missed',
      subtitle:
          'Pick a payment text from your bank. Pulse reads it on this phone '
          'and learns the sender.',
      child: inbox == null
          ? const Padding(
              padding: EdgeInsets.all(Space.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RowGroup(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final m in inbox.take(8))
                      ListRow(
                        key: ValueKey(
                          'bank-text-${m.sender}-${m.at.millisecondsSinceEpoch}',
                        ),
                        title: m.sender,
                        subtitle: m.body.replaceAll(RegExp(r'\s+'), ' '),
                        trailing: Text(
                          DateFormat('d MMM').format(m.at),
                          style: context.tt.bodySmall,
                        ),
                        onTap: () => _read(m.sender, m.body),
                      ),
                  ],
                ),
                const SizedBox(height: Space.lg),
                Center(
                  child: TextAction(
                    'Paste a text instead',
                    key: const Key('bank-paste-instead'),
                    onTap: () => setState(() => _step = _Step.paste),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _pasteStep(BuildContext context) {
    final ready =
        UserSenders.clean(_sender.text) != null && _body.text.trim().isNotEmpty;
    return SheetScaffold(
      title: 'Add a bank we missed',
      subtitle:
          'Open the text from your bank in your messages, copy it, and paste '
          'it here with the name it shows as the sender.',
      footer: PrimaryButton(
        key: const Key('bank-read'),
        label: 'Read this text',
        onPressed: ready ? () => _read(_sender.text, _body.text) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('bank-sender'),
            controller: _sender,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              hintText: 'Sender name, as shown in Messages (WIO, NBF...)',
            ),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('bank-body'),
            controller: _body,
            onChanged: (_) => setState(() {}),
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(
              hintText: 'Paste the payment text here',
            ),
          ),
          const SizedBox(height: Space.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: TextAction('Paste from clipboard', onTap: _paste),
          ),
          if ((_inbox ?? const []).isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: TextAction(
                'Pick from my messages',
                onTap: () => setState(() => _step = _Step.pick),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _confirm(BuildContext context) {
    final c = context.pc;
    final r = _reading;
    final sender = _pickedSender;
    if (r == null || sender == null) {
      return SheetScaffold(
        title: sender == null
            ? 'That sender name will not work'
            : 'Cannot read this one yet',
        subtitle: sender == null
            ? 'Banks text from a name such as WIO or NBF, not a phone number.'
            : 'Pulse could not find a payment in this text. Try another text '
                  'from the same bank, ideally a card purchase.',
        footer: PrimaryButton(
          label: 'Try another',
          onPressed: () => setState(
            () =>
                _step = (_inbox ?? const []).isEmpty ? _Step.paste : _Step.pick,
          ),
        ),
        child: const SizedBox.shrink(),
      );
    }
    return SheetScaffold(
      title: 'Is this right?',
      subtitle: 'This is what Pulse reads from the text.',
      footer: PrimaryButton(
        key: const Key('bank-add'),
        label: 'Yes, add $sender',
        loading: _busy,
        onPressed: _add,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.isIncome ? '+' : ''}${r.amount}',
                  key: const Key('bank-reading-amount'),
                  style: context.tt.headlineSmall,
                ),
                const SizedBox(height: Space.xs),
                Text(
                  [
                    r.isIncome ? 'Money in' : 'Payment',
                    if (r.merchant != null) r.merchant!,
                    if (r.last4 != null) 'card ${r.last4}',
                  ].join(' · '),
                  style: context.tt.bodyMedium,
                ),
                const SizedBox(height: Space.sm),
                Text(
                  'From $sender',
                  style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
          Text(
            'From now on, texts from $sender are logged automatically, and the '
            'last 90 days are imported once if Pulse may read your messages.',
            style: context.tt.bodySmall,
          ),
          const SizedBox(height: Space.md),
          Align(
            alignment: Alignment.centerLeft,
            child: TextAction(
              'Not right, try another',
              onTap: () => setState(
                () => _step = (_inbox ?? const []).isEmpty
                    ? _Step.paste
                    : _Step.pick,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _doneStep(BuildContext context) => SheetScaffold(
    title: '${_pickedSender ?? 'Bank'} added',
    subtitle: _found > 0
        ? 'Found $_found ${_found == 1 ? 'payment' : 'payments'} in your last 90 days. '
              'New ones are logged the moment they arrive.'
        : 'New payments from this bank are logged the moment they arrive.',
    footer: PrimaryButton(
      key: const Key('bank-done'),
      label: 'Done',
      onPressed: () => Navigator.of(context).pop(_pickedSender),
    ),
    child: const SizedBox.shrink(),
  );
}
