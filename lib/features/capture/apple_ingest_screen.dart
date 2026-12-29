import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/apple_shortcut.dart';
import '../../capture/link_replay.dart';
import '../../capture/providers.dart';
import '../../core/env/env.dart';
import '../../data/home_currency_providers.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';

/// Landing page of `pulse://ingest?amount=..&merchant=..&card=..` or
/// `pulse://ingest?text=..&sender=..` (a whole bank text, parsed on this
/// phone like an automation's). The router rewrites the custom-scheme link to this route; the payment is queued (so it
/// survives being offline) and uploaded to `/v1/ingest/apple-shortcut`.
class AppleIngestScreen extends ConsumerStatefulWidget {
  const AppleIngestScreen({super.key, required this.params});
  final Map<String, String> params;
  @override
  ConsumerState<AppleIngestScreen> createState() => _AppleIngestScreenState();
}

class _AppleIngestScreenState extends ConsumerState<AppleIngestScreen> {
  ShortcutTransaction? _tx;
  bool _done = false;
  bool _failed = false;

  /// True for `pulse://ingest?text=..&sender=..`: a whole bank text rather
  /// than an amount, merchant and card.
  bool _isText = false;

  @override
  void initState() {
    super.initState();
    final text = widget.params['text'];
    if (text != null && text.trim().isNotEmpty) {
      _isText = true;
      _submitText(text, widget.params['sender']);
      return;
    }
    _tx = ShortcutTransaction.tryParse(
      Uri(
        scheme: Env.urlScheme,
        host: 'ingest',
        queryParameters: widget.params,
      ),
      // No currency in the link: the home currency (#580).
      fallbackCurrency: ref.read(homeCurrencyProvider).code,
    );
    if (_tx == null) {
      _failed = true;
    } else {
      _submitLink(_tx!);
    }
  }

  /// A link with no `ts` opened again soon after keeps its first time, so a
  /// re-run of the same Shortcut does not add the payment twice.
  Future<void> _submitLink(ShortcutTransaction tx) async {
    final ts = widget.params['ts'];
    if (ts != null && ts.trim().isNotEmpty) return _submit(tx);
    final at = await LinkReplayGuard(ref.read(kvStoreProvider))
        .timeFor(widget.params, tx.timestamp);
    final again = ShortcutTransaction.tryParse(
      Uri(
        scheme: Env.urlScheme,
        host: 'ingest',
        queryParameters: widget.params,
      ),
      now: at,
      fallbackCurrency: tx.currency,
    );
    return _submit(again ?? tx);
  }

  Future<void> _submitText(String text, String? sender) async {
    final stored = await ref
        .read(captureServiceProvider)
        .ingestText(text, sender: sender);
    if (!mounted) return;
    setState(() {
      _failed = !stored;
      _done = stored;
    });
    if (stored) {
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (mounted) context.go(Routes.home);
    }
  }

  Future<void> _submit(ShortcutTransaction tx) async {
    final queue = ref.read(ingestQueueProvider);
    await queue.enqueue(tx.toPending(DateTime.now()));
    await queue.flush();
    if (!mounted) return;
    setState(() => _done = true);
    // Shortcuts opens the app just to hand over data; go back to where the
    // user was after a moment.
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted) context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tx = _tx;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Space.gutter),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _failed
                      ? Icons.error_outline_rounded
                      : (_done
                            ? Icons.check_circle_rounded
                            : Icons.sync_rounded),
                  size: 56,
                  color: _failed ? c.negative : (_done ? c.positive : c.accent),
                ),
                const SizedBox(height: Space.lg),
                Text(
                  _failed
                      ? (_isText
                            ? 'Could not use that text'
                            : 'Could not read that payment')
                      : (_done
                            ? (_isText ? 'Bank text added' : 'Payment captured')
                            : 'Saving payment...'),
                  style: context.tt.headlineMedium,
                ),
                if (tx != null) ...[
                  const SizedBox(height: Space.sm),
                  Text(
                    '${tx.merchant} · ${tx.currency == 'AED' ? Money.aed(tx.amountMinor / 100) : '${tx.currency} ${(tx.amountMinor / 100).toStringAsFixed(2)}'}',
                    style: context.tt.bodyLarge,
                  ),
                ],
                if (_failed) ...[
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
                    onPressed: () => context.go(Routes.home),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
