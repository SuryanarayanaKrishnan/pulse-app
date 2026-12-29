import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/apple_shortcut.dart';
import '../../capture/ingest_link.dart';
import '../../capture/link_replay.dart';
import '../../capture/providers.dart';
import '../../capture/shortcut_links.dart';
import '../../core/engine/sms_parser.dart';
import '../../core/engine/types.dart' show Direction;
import '../../core/env/env.dart';
import '../../data/home_currency_providers.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';

/// Landing page of `pulse://ingest?amount=..&merchant=..&card=..` or
/// `pulse://ingest?text=..&sender=..` (a whole bank text, parsed on this
/// phone like an automation's). The router rewrites the custom-scheme link
/// to this route; the payment is queued (so it survives being offline) and
/// uploaded to `/v1/ingest/apple-shortcut`.
///
/// A link that carries this phone's link key (`&t=..`, see
/// [IngestTokenStore]) saves at once and goes back Home. Any other link
/// shows "Add this payment?" with what it would save, and saves only when
/// the person taps Add. After that tap the screen offers the key, so a
/// Shortcut made before keys existed can save without asking next time.
class AppleIngestScreen extends ConsumerStatefulWidget {
  const AppleIngestScreen({super.key, required this.params});
  final Map<String, String> params;
  @override
  ConsumerState<AppleIngestScreen> createState() => _AppleIngestScreenState();
}

enum _Stage { checking, confirm, saving, done, failed }

class _AppleIngestScreenState extends ConsumerState<AppleIngestScreen> {
  _Stage _stage = _Stage.checking;

  /// The link's fields without its key: the key is never parsed, stored or
  /// part of a payment's fingerprint.
  late final Map<String, String> _params = withoutIngestKey(widget.params);

  /// A payment link's payment, read when the link opened (so a payment
  /// confirmed a minute later keeps the time it arrived).
  ShortcutTransaction? _tx;

  /// A bank text link's text, sender and what Pulse reads from it.
  String? _text;
  String? _sender;
  ParsedTransaction? _parsedText;

  IngestLinkKey _key = IngestLinkKey.missing;
  bool _copied = false;

  bool get _isText => _text != null;

  @override
  void initState() {
    super.initState();
    final text = _params['text'];
    if (text != null && text.trim().isNotEmpty) {
      _text = text.trim();
      final sender = _params['sender']?.trim();
      _sender = (sender == null || sender.isEmpty) ? null : sender;
      // A one-time code is never stored, so there is nothing to ask about.
      if (isOtpMessage(_text!)) {
        _stage = _Stage.failed;
        return;
      }
      _parsedText = _readText(_text!, _sender);
    } else {
      _tx = ShortcutTransaction.tryParse(
        _link(),
        // No currency in the link: the home currency (#580).
        fallbackCurrency: ref.read(homeCurrencyProvider).code,
      );
      if (_tx == null) {
        _stage = _Stage.failed;
        return;
      }
    }
    _checkKey();
  }

  Uri _link() =>
      Uri(scheme: Env.urlScheme, host: 'ingest', queryParameters: _params);

  /// What the bank text says, for the question only. Saving parses it
  /// again the usual way.
  static ParsedTransaction? _readText(String text, String? sender) {
    try {
      return defaultParserRegistry.parse(text, sender: sender);
    } on Object {
      return null;
    }
  }

  Future<void> _checkKey() async {
    var key = IngestLinkKey.missing;
    try {
      key = await ref
          .read(ingestTokenStoreProvider)
          .check(widget.params[ingestKeyParam]);
    } on Object {
      // The stored key could not be read: ask, as for a link without one.
      key = IngestLinkKey.missing;
    }
    if (!mounted) return;
    _key = key;
    if (key == IngestLinkKey.matches) {
      await _save();
    } else {
      setState(() => _stage = _Stage.confirm);
    }
  }

  Future<void> _save() async {
    if (_stage == _Stage.saving || _stage == _Stage.done) return;
    setState(() => _stage = _Stage.saving);
    final bool stored;
    if (_isText) {
      stored = await ref
          .read(captureServiceProvider)
          .ingestText(_text!, sender: _sender);
    } else {
      await _submitLink(_tx!);
      stored = true;
    }
    if (!mounted) return;
    setState(() => _stage = stored ? _Stage.done : _Stage.failed);
    // A link made for this phone (the person's own Shortcut) opens the app
    // just to hand over data: go back to where they were after a moment.
    // After "Add" the screen stays, to offer the key.
    if (stored && _key == IngestLinkKey.matches) {
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (mounted) context.go(Routes.home);
    }
  }

  /// A link with no `ts` opened again soon after keeps its first time, so a
  /// re-run of the same Shortcut does not add the payment twice.
  Future<void> _submitLink(ShortcutTransaction tx) async {
    var toSave = tx;
    final ts = _params['ts'];
    if (ts == null || ts.trim().isEmpty) {
      final at = await LinkReplayGuard(ref.read(kvStoreProvider))
          .timeFor(_params, tx.timestamp);
      toSave =
          ShortcutTransaction.tryParse(
            _link(),
            now: at,
            fallbackCurrency: tx.currency,
          ) ??
          tx;
    }
    final queue = ref.read(ingestQueueProvider);
    await queue.enqueue(toSave.toPending(DateTime.now()));
    await queue.flush();
  }

  Future<void> _copyKey() async {
    final key = await ref.read(ingestTokenStoreProvider).token();
    await Clipboard.setData(ClipboardData(text: ingestKeySuffix(key)));
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _openShortcuts() async {
    try {
      await ref.read(urlOpenerProvider)(ShortcutDeepLinks.open);
    } on Object {
      // Shortcuts is not on this phone: nothing to open.
    }
  }

  void _close() => context.go(Routes.home);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.gutter),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _stage == _Stage.confirm
                  ? _confirm(context)
                  : _status(context),
            ),
          ),
        ),
      ),
    );
  }

  static String _money(int minor, String currency) => currency == 'AED'
      ? Money.aed(minor / 100)
      : '$currency ${(minor / 100).toStringAsFixed(2)}';

  /// What the link would save: amount, shop and card.
  Widget _details(BuildContext context) {
    final c = context.pc;
    final tx = _tx;
    final p = _parsedText;
    final amount = tx != null
        ? _money(tx.amountMinor, tx.currency)
        : (p == null ? null : _money(p.amountMinor, p.currency));
    final refund = tx != null
        ? tx.direction == 'credit'
        : p?.direction == Direction.credit;
    final merchant = tx?.merchant ?? p?.merchantRaw?.trim();
    final last4 = tx?.last4 ?? p?.last4;
    final card = tx?.card ?? (last4 == null ? null : '•••• $last4');
    return SurfaceCard(
      key: const Key('apple_ingest_details'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (amount != null)
            Text(
              refund ? '$amount back' : amount,
              key: const Key('apple_ingest_amount'),
              style: context.tt.headlineMedium,
            ),
          if (merchant != null && merchant.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(merchant, style: context.tt.titleMedium),
          ],
          if (card != null && card.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(
              card,
              style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
          if (_isText) ...[
            if (amount != null) const SizedBox(height: Space.md),
            if (_sender != null)
              Text(
                'Text from $_sender',
                style: context.tt.bodySmall?.copyWith(color: c.textTertiary),
              ),
            const SizedBox(height: Space.xs),
            Text(
              _text!,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _confirm(BuildContext context) {
    final c = context.pc;
    return Column(
      key: const Key('apple_ingest_confirm'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            _isText ? 'Add this bank text?' : 'Add this payment?',
            style: context.tt.headlineMedium,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: Space.sm),
        Text(
          'A link opened ${Env.appName} with this. Nothing is saved unless '
          'you tap Add.',
          style: context.tt.bodyLarge?.copyWith(color: c.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.xl),
        _details(context),
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('apple_ingest_add'),
          label: _isText ? 'Add bank text' : 'Add payment',
          onPressed: _save,
        ),
        const SizedBox(height: Space.md),
        PrimaryButton(
          key: const Key('apple_ingest_skip'),
          label: "Don't add",
          secondary: true,
          onPressed: _close,
        ),
      ],
    );
  }

  Widget _status(BuildContext context) {
    final c = context.pc;
    final failed = _stage == _Stage.failed;
    final done = _stage == _Stage.done;
    final tx = _tx;
    final offerKey = done && _key != IngestLinkKey.matches;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          failed
              ? Icons.error_outline_rounded
              : (done ? Icons.check_circle_rounded : Icons.sync_rounded),
          size: 56,
          color: failed ? c.negative : (done ? c.positive : c.accent),
        ),
        const SizedBox(height: Space.lg),
        Semantics(
          liveRegion: true,
          child: Text(
            failed
                ? (_isText
                      ? 'Could not use that text'
                      : 'Could not read that payment')
                : (done
                      ? (_isText ? 'Bank text added' : 'Payment captured')
                      : (_stage == _Stage.checking
                            ? 'Opening payment...'
                            : 'Saving payment...')),
            style: context.tt.headlineMedium,
            textAlign: TextAlign.center,
          ),
        ),
        if (tx != null && !failed) ...[
          const SizedBox(height: Space.sm),
          Text(
            '${tx.merchant} · ${_money(tx.amountMinor, tx.currency)}',
            style: context.tt.bodyLarge,
            textAlign: TextAlign.center,
          ),
        ],
        if (failed) ...[
          const SizedBox(height: Space.sm),
          Text(
            _isText
                ? 'The text was empty or a one-time code, so nothing was stored.'
                : 'The link had no valid amount. Check the Shortcut passes the Amount.',
            style: context.tt.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            label: 'Back to ${Env.appName}',
            expand: false,
            onPressed: _close,
          ),
          const SizedBox(height: Space.md),
          PrimaryButton(
            key: const Key('apple_ingest_setup_guide'),
            label: 'Check the setup guide',
            expand: false,
            secondary: true,
            onPressed: () => context.go(Routes.applePaySetup),
          ),
        ],
        if (offerKey) ...[
          const SizedBox(height: Space.xl),
          _KeyOffer(
            copied: _copied,
            onCopy: _copyKey,
            onOpenShortcuts: _openShortcuts,
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('apple_ingest_done'),
            label: 'Done',
            onPressed: _close,
          ),
        ],
      ],
    );
  }
}

/// After a confirmed link: how to make the Shortcut save without asking.
class _KeyOffer extends StatelessWidget {
  const _KeyOffer({
    required this.copied,
    required this.onCopy,
    required this.onOpenShortcuts,
  });
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback onOpenShortcuts;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SurfaceCard(
      key: const Key('apple_ingest_key_offer'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Save without asking next time', style: context.tt.titleMedium),
          const SizedBox(height: Space.sm),
          Text(
            'Only if this came from a Shortcut you made yourself: copy its '
            'key. In Shortcuts, open that Shortcut, find the Open URL action '
            'and paste the key at the very end of its link. Keep the key to '
            'your own Shortcuts.',
            style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.lg),
          Semantics(
            liveRegion: copied,
            child: PrimaryButton(
              key: const Key('apple_ingest_copy_key'),
              label: copied ? 'Key copied' : 'Copy key',
              icon: copied ? Icons.check_rounded : Icons.copy_rounded,
              secondary: true,
              onPressed: onCopy,
            ),
          ),
          if (copied) ...[
            const SizedBox(height: Space.md),
            PrimaryButton(
              key: const Key('apple_ingest_open_shortcuts'),
              label: 'Open Shortcuts',
              icon: Icons.open_in_new_rounded,
              secondary: true,
              onPressed: onOpenShortcuts,
            ),
          ],
        ],
      ),
    );
  }
}
