import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/plural.dart';
import '../../core/engine/dates.dart' show CalDate;
import '../../core/entitlement/entitlement.dart';
import '../../core/entitlement/mail_access.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/gmail_fill_providers.dart';
import '../../data/local/gmail_fill.dart';
import '../plus/plus_line.dart';
import 'statement_actions.dart';

/// Where the browser hands back after Gmail is connected (`pulse://gmail`).
/// Starts reading bank emails at once and shows them landing: payments, the
/// ones Pulse already had, and the cards it found. The person can leave at
/// any time; the reading carries on.
class GmailFillScreen extends ConsumerStatefulWidget {
  const GmailFillScreen({super.key, this.status, this.error});

  /// `connected` or `failed`, from the link.
  final String? status;

  /// Google's reason, when the link passes one on (`access_denied`).
  final String? error;

  /// The link says Gmail was not connected: `failed`, an error, or any
  /// status other than `connected`. Reading must not start then: it would
  /// read the mailboxes already connected and look as if the new address
  /// worked (#494). No status at all (opened from Home) is not a failure.
  bool get linkFailed =>
      (error ?? '').isNotEmpty || (status != null && status != 'connected');

  @override
  ConsumerState<GmailFillScreen> createState() => _GmailFillScreenState();
}

class _GmailFillScreenState extends ConsumerState<GmailFillScreen> {
  @override
  void initState() {
    super.initState();
    if (!widget.linkFailed) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref.read(gmailFillProvider.notifier).start(force: true),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(gmailFillProvider);
    final c = context.pc;
    final failedLink = widget.linkFailed;
    // Which Gmail is being read: it can differ from the sign-in email.
    final mailbox = p == null
        ? null
        : ref.read(gmailFillProvider.notifier).mailbox;
    final phase = failedLink ? GmailFillPhase.failed : p?.phase;
    final title = switch (phase) {
      GmailFillPhase.done => 'Pulse is filled in',
      GmailFillPhase.needsSignIn => 'Sign in to Gmail again',
      GmailFillPhase.failed => 'Gmail is not connected',
      _ => 'Filling Pulse from Gmail',
    };
    final line = switch (phase) {
      null || GmailFillPhase.connecting => 'Connecting to Gmail...',
      GmailFillPhase.searching => 'Finding bank emails...',
      GmailFillPhase.reading =>
        'Read ${p!.read} of ${counted(p.found, 'bank email')}. Newest first, so this '
            'month is ready before the older ones.',
      // Free (#576): the last 30 days, then new mail as it comes.
      GmailFillPhase.done when !p!.fullHistory =>
        p.found == 0
            ? 'No bank emails in the last $freeMailFirstScanDays days. New '
                  'ones will be read each time you open Pulse.'
            : 'Read ${p.found} bank emails from the last '
                  '$freeMailFirstScanDays days. New ones are read each time '
                  'you open Pulse.',
      GmailFillPhase.done => switch ((p!.found, p.lookbackDone)) {
        (0, true) =>
          'No bank emails in the last 12 months. New ones will be read '
              'each time you open Pulse.',
        (_, true) =>
          '${p.found == 1 ? 'The 1 bank email' : 'All ${p.found} bank emails'} read, back 12 months. New ones are '
              'read each time you open Pulse.',
        _ =>
          'Read ${counted(p.found, 'bank email')}, back to '
              '${_month(p.lookbackDay)}. Older ones, up to a year back, '
              'are read next time.',
      },
      GmailFillPhase.needsSignIn =>
        'Google ended the link (it does this every 7 days while Pulse is in '
            'testing). One tap to sign in again; nothing is lost.',
      GmailFillPhase.failed =>
        failedLink
            ? 'Nothing was changed. Try again, and tap Allow on the Google '
                  'page. If Google said the app is only for approved testers, '
                  'that Gmail address has to be added as a tester first.'
            : 'Could not reach Gmail. Pulse tries again next time you open it.',
    };
    final hasSome = p != null && (p.added + p.matched) > 0;
    // How far back the look-back has reached (#428), while it runs.
    final back =
        p != null && p.running && p.fullHistory && p.lookbackDay != null
        ? (p.lookbackDone
              ? 'Back 12 months'
              : 'Back to ${_month(p.lookbackDay)} so far, up to 12 months')
        : null;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Space.gutter),
          children: [
            const SizedBox(height: Space.xl),
            Icon(
              phase == GmailFillPhase.done
                  ? Icons.check_circle_rounded
                  : (phase == GmailFillPhase.failed ||
                            phase == GmailFillPhase.needsSignIn
                        ? Icons.mail_lock_rounded
                        : Icons.mark_email_read_rounded),
              size: 52,
              color: phase == GmailFillPhase.done ? c.positive : c.accent,
            ),
            const SizedBox(height: Space.lg),
            Text(title, style: context.tt.headlineMedium),
            const SizedBox(height: Space.sm),
            Text(line, key: const Key('gmail_fill_line')),
            if (mailbox != null && !failedLink) ...[
              const SizedBox(height: Space.xs),
              Text(
                'From $mailbox',
                key: const Key('gmail_fill_mailbox'),
                style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
              ),
            ],
            if (p != null && p.running) ...[
              const SizedBox(height: Space.lg),
              LinearProgressIndicator(
                value: p.phase == GmailFillPhase.reading ? p.fraction : null,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
              if (back != null) ...[
                const SizedBox(height: Space.xs),
                Text(
                  back,
                  key: const Key('gmail_fill_lookback'),
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ],
            ],
            if (phase == GmailFillPhase.done && !p!.fullHistory) ...[
              const SizedBox(height: Space.sm),
              const PlusLine(
                'Older emails, receipts from any shop and statements come '
                'with Pro.',
                key: Key('gmail_fill_plus'),
                feature: PlusFeature.mailFullHistory,
              ),
            ],
            if (p != null && (p.read > 0 || p.newCards.isNotEmpty)) ...[
              const SizedBox(height: Space.xl),
              Row(
                children: [
                  Expanded(
                    child: SummaryTile(
                      key: const Key('gmail_fill_added'),
                      icon: Icons.receipt_long_rounded,
                      label: 'New payments',
                      value: '${p.added}',
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: SummaryTile(
                      key: const Key('gmail_fill_matched'),
                      icon: Icons.done_all_rounded,
                      label: 'Already in Pulse',
                      value: '${p.matched}',
                      caption: 'Matched, not added twice',
                    ),
                  ),
                ],
              ),
              if (p.newCards.isNotEmpty) ...[
                const SizedBox(height: Space.md),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.newCards.length == 1
                            ? 'Found 1 card'
                            : 'Found ${p.newCards.length} cards and accounts',
                        style: context.tt.titleMedium,
                      ),
                      const SizedBox(height: Space.xs),
                      for (final n in p.newCards)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.xs),
                          child: Text(n),
                        ),
                      const SizedBox(height: Space.sm),
                      Text(
                        'Open Cards to say which card each one is, so its '
                        'rewards and due dates count.',
                        style: context.tt.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
              if (p.alreadyImported > 0) ...[
                const SizedBox(height: Space.md),
                Text(
                  '${p.alreadyImported} left out: your sheet or a statement '
                  'already has those days.',
                  key: const Key('gmail_fill_covered'),
                  style: context.tt.bodySmall,
                ),
              ],
            ],
            const SizedBox(height: Space.xl),
            if (phase == GmailFillPhase.needsSignIn ||
                phase == GmailFillPhase.failed)
              PrimaryButton(
                label: phase == GmailFillPhase.needsSignIn
                    ? 'Sign in again'
                    : 'Try again',
                onPressed: () => connectGmail(context, ref),
              )
            else
              PrimaryButton(
                key: const Key('gmail_fill_see'),
                // Value first: what was found, grouped by week, with what
                // needs a look (#337). The full list stays one tap away.
                label: hasSome ? 'See what Pulse found' : 'Continue',
                onPressed: () =>
                    context.go(hasSome ? Routes.everythingFound : Routes.home),
              ),
            if (hasSome &&
                phase != GmailFillPhase.needsSignIn &&
                phase != GmailFillPhase.failed) ...[
              const SizedBox(height: Space.sm),
              Center(
                child: TextAction(
                  'See all payments',
                  key: const Key('gmail_fill_all'),
                  onTap: () => context.go(Routes.activity),
                ),
              ),
            ],
            if (p != null && p.running) ...[
              const SizedBox(height: Space.sm),
              Text(
                'You can leave this screen. Reading carries on.',
                textAlign: TextAlign.center,
                style: context.tt.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "March 2026" for the look-back line.
String _month(CalDate? d) =>
    d == null ? 'a year ago' : '${_monthNames[d.month - 1]} ${d.year}';
