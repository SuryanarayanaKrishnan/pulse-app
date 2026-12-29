import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/providers.dart';
import '../../core/entitlement/entitlement.dart';
import '../../core/entitlement/mail_access.dart';
import '../../core/entitlement/plus_gate.dart';
import '../../core/network/cloud_access.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/gmail_fill_providers.dart' show mailAlertStatusProvider;
import '../../data/providers.dart';
import '../../data/statements.dart' show EmailConnection;
import '../auth/session.dart' show signedInEmailProvider;
import '../capture/capture_paths.dart';
import '../capture/capture_setup_sheet.dart';
import '../capture/live_mail_sheet.dart';
import '../statements/statement_actions.dart';

bool get _android => !kIsWeb && Platform.isAndroid;

/// One place for everything Pulse reads. Each connection is a switch in plain
/// words with a status line underneath.
class ConnectionsScreen extends ConsumerWidget {
  const ConnectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final ready = ref.watch(cloudAccessProvider).isReady;
    final gmail = ref.watch(emailConnectionsProvider).value ?? const [];
    final signIn = ref.watch(signedInEmailProvider);
    // What the plan reads from Gmail (#576). Free: bank and card alerts
    // from the first mailbox; each Plus part shows one quiet row here.
    final plan = MailAccess.of(ref.watch(entitlementProvider));
    final working = gmail.any((g) => g.active);
    final firstWorking = gmail.where((g) => g.active).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connections'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.settings),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: _Intro(),
          ),
          const SectionHeader('Reading your money'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              if (!ready || gmail.isEmpty)
                ListRow(
                  key: const Key('connection_gmail'),
                  leading: const IconWell(Icons.mail_outline_rounded),
                  title: 'Read statement emails',
                  subtitle: !ready
                      ? needsSignInTitle
                      : 'Off. You pick the Gmail, and it can be a different '
                            'one from the email you sign in with.',
                  trailing: Switch(
                    key: const Key('connection_gmail_switch'),
                    value: false,
                    onChanged: (v) {
                      if (v) connectGmail(context, ref);
                    },
                  ),
                )
              else ...[
                for (var i = 0; i < gmail.length; i++)
                  _MailboxRow(
                    gmail[i],
                    first: i == 0,
                    plan: plan,
                    // Free reads one mailbox: the first that works.
                    paused:
                        !plan.secondMailbox &&
                        gmail[i].active &&
                        gmail[i] != firstWorking,
                  ),
                if (!plan.fullHistory && working)
                  ListRow(
                    key: const Key('connection_gmail_plus_history'),
                    leading: const IconWell(Icons.history_rounded),
                    title: 'Full history and statements',
                    subtitle:
                        'Emails older than 30 days, and statement PDFs '
                        'opened with your saved passwords.',
                    subtitleMaxLines: null,
                    stackTrailingOnLargeText: true,
                    trailing: const PlusBadge(),
                    onTap: () =>
                        showPaywall(context, PlusFeature.mailFullHistory),
                  ),
                if (!plan.secondMailbox && working)
                  ListRow(
                    key: const Key('connection_gmail_other'),
                    leading: const IconWell(Icons.alternate_email_rounded),
                    title: 'Add a second Gmail',
                    subtitle: 'Read the other Gmail your bank emails too.',
                    stackTrailingOnLargeText: true,
                    trailing: const PlusBadge(),
                    onTap: () =>
                        showPaywall(context, PlusFeature.secondMailbox),
                  )
                else
                  ListRow(
                    key: const Key('connection_gmail_other'),
                    leading: const IconWell(Icons.alternate_email_rounded),
                    title: 'Use a different email',
                    subtitle:
                        'Pick another Gmail, the one your bank emails. '
                        'Your sign-in stays the same.',
                    chevron: true,
                    onTap: () => connectGmail(context, ref),
                  ),
                if (working)
                  ListRow(
                    key: const Key('connection_live_mail'),
                    leading: const IconWell(Icons.bolt_rounded),
                    title: 'New emails, sooner',
                    subtitle: ref
                        .watch(mailAlertStatusProvider)
                        .maybeWhen(
                          data: liveMailStatus,
                          orElse: () => 'With Pulse closed too',
                        ),
                    subtitleMaxLines: null,
                    chevron: true,
                    onTap: () => showLiveMailSheet(context),
                  ),
              ],
              if (_android)
                ListRow(
                  key: const Key('connection_sms'),
                  leading: const IconWell(Icons.sms_outlined),
                  title: 'Read bank texts and wallet alerts',
                  subtitle: 'Permissions, status and what is read',
                  chevron: true,
                  onTap: () => showCaptureSetupSheet(context),
                )
              else
                ListRow(
                  key: const Key('connection_iphone'),
                  leading: const IconWell(Icons.apple),
                  title: 'Automatic payments',
                  subtitle: ref
                      .watch(captureProgressProvider)
                      .maybeWhen(
                        data: (d) {
                          final n = d.where(CapturePath.guided.contains).length;
                          final all = CapturePath.guided.length;
                          return n >= all
                              ? 'All $all working'
                              : n == 0
                              ? 'Optional. Payments log themselves, no typing.'
                              : '$n of $all working. Add more any time.';
                        },
                        orElse: () => 'Shortcuts that send alerts to Pulse',
                      ),
                  chevron: true,
                  onTap: () => context.push(Routes.applePaySetup),
                ),
              if (!plan.anySender && working)
                ListRow(
                  key: const Key('settings_email_receipts'),
                  leading: const IconWell(Icons.receipt_long_outlined),
                  title: 'Email receipts',
                  subtitle:
                      'Receipts from any shop, renewals and policies. '
                      'Bank and card alerts are read now.',
                  subtitleMaxLines: null,
                  stackTrailingOnLargeText: true,
                  trailing: const PlusBadge(),
                  onTap: () => showPaywall(context, PlusFeature.mailAnySender),
                )
              else
                ListRow(
                  key: const Key('settings_email_receipts'),
                  leading: const IconWell(Icons.receipt_long_outlined),
                  title: 'Email receipts',
                  subtitle: working
                      ? 'On with Gmail. Receipts matched to charges, '
                            'never counted twice.'
                      : 'Off until Gmail is connected above. Then receipts '
                            'are matched to charges, never counted twice.',
                  // The subtitle is the explanation: show it whole.
                  subtitleMaxLines: null,
                  trailing: Switch(
                    key: const Key('settings_email_receipts_switch'),
                    value: working,
                    // Follows the Gmail connection above; disconnect Gmail to stop.
                    onChanged: null,
                  ),
                ),
            ],
          ),
          if (ready && gmail.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                0,
              ),
              child: Text(
                [
                  if (signIn != null) 'You sign in to Pulse as $signIn.',
                  if (plan.secondMailbox)
                    'Pulse reads statements and alerts from every Gmail above. '
                        'Switch one off and nothing it already brought in is '
                        'deleted; a payment emailed to two of them counts once.'
                  else
                    'Pulse reads bank and card alerts from your first Gmail, '
                        'from the last 30 days on. Switch it off and nothing '
                        'it already brought in is deleted.',
                ].join(' '),
                key: const Key('connection_gmail_note'),
                style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// One connected Gmail: the address itself, big enough to check at a glance,
/// and a switch that stops reading it.
/// A mailbox address as a row title. A long address may only wrap after its
/// "@", so "bank.statements@example.com" never ends on a lone "m" (#216).
@visibleForTesting
String mailboxTitle(String email) => email.replaceFirst('@', '@\u200B');

class _MailboxRow extends ConsumerWidget {
  const _MailboxRow(
    this.conn, {
    required this.first,
    required this.plan,
    this.paused = false,
  });
  final EmailConnection conn;
  final bool first;
  final MailAccess plan;

  /// Connected, but not read on the free plan: a second Gmail kept after
  /// Plus ended. What it brought in stays.
  final bool paused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final needsAgain = !conn.active;
    return ListRow(
      key: first
          ? const Key('connection_gmail')
          : Key('connection_gmail_${conn.id}'),
      leading: const IconWell(Icons.mail_outline_rounded),
      title: conn.email.isEmpty ? 'Gmail' : mailboxTitle(conn.email),
      subtitle: needsAgain
          ? 'Gmail. Sign in again to keep reading.'
          : paused
          ? 'Gmail. Paused, a second Gmail is read with Pro.'
          : plan.statements
          ? 'Gmail. Reading statement and alert emails.'
          : 'Gmail. Reading bank and card alerts.',
      subtitleColor: needsAgain ? c.warning : null,
      trailing: Switch(
        key: first
            ? const Key('connection_gmail_switch')
            : Key('connection_gmail_switch_${conn.id}'),
        value: !needsAgain,
        onChanged: (v) {
          if (v) {
            connectGmail(context, ref);
          } else {
            disconnectGmail(context, ref, conn.id);
          }
        },
      ),
      onTap: needsAgain
          ? () => connectGmail(context, ref)
          : paused
          ? () => showPaywall(context, PlusFeature.secondMailbox)
          : null,
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();
  @override
  Widget build(BuildContext context) => Text(
    'Turn a connection off and Pulse stops reading it. '
    'Nothing already saved is deleted.',
    style: context.tt.bodySmall,
  );
}
