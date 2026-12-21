import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../bugreport/launcher.dart';
import '../../core/analytics/analytics.dart';
import '../../core/engine/statement_import.dart';
import '../../core/engine/statement_mask.dart';
import '../../core/network/cloud_access.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/gmail_fill_providers.dart' show gmailFillProvider;
import '../../data/local/device_gmail.dart'
    show DeviceGmail, GoogleAccessDenied;
import '../../data/providers.dart';
import '../../data/local/statement_service.dart' show StatementUpload;
import '../../data/local/statement_txns.dart' show StatementTxnResult;
import '../transactions/paid_with.dart' show paidWithLabel, pickPaidWith;
import 'statement_problem_sheet.dart';
import 'statements_screen.dart' show PasswordSheet;

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Extensions the picker offers. iOS turns each into a UTType, so these are
/// the file types Files will let the user tap.
const statementExtensions = [
  'pdf',
  'csv',
  'tsv',
  'xlsx',
  'xls',
  'txt',
  // A photo or screenshot of a statement, read on the phone.
  'jpg',
  'jpeg',
  'png',
  'heic',
  'heif',
];

/// Bytes of a picked file. iOS hands over a copy inside the app's sandbox, so
/// reading by path works too; both are tried before giving up.
Future<Uint8List> readPickedBytes(PlatformFile f) async {
  try {
    return await f.readAsBytes();
  } catch (_) {
    final path = f.path;
    if (path != null) {
      try {
        return await File(path).readAsBytes();
      } catch (_) {}
    }
    throw StatementImportException.couldNotOpen.copyWith(filename: f.name);
  }
}

/// Plain wording for a Gmail connection that could not start (never the
/// server's setup message, which names environment variables).
String gmailConnectErrorText(ApiException e) {
  if (e.code == 'gmail_not_configured' || e.statusCode == 503) {
    return 'Gmail reading is not switched on yet. '
        'You can add statements from Files in the meantime.';
  }
  if (e.isNetwork) {
    return 'Could not reach Pulse. Check your connection and try again.';
  }
  if (e.statusCode == 401 || e.statusCode == 403) {
    return 'Sign in again, then connect Gmail.';
  }
  return e.message;
}

/// Starts Gmail OAuth (`POST /v1/email-connections/gmail/start`) and opens the
/// consent page. Needs a Pulse account, so without one it shows the shared
/// "Available once you're signed in" state. Returns true when a connection
/// was started or completed.
Future<bool> connectGmail(BuildContext context, WidgetRef ref) async {
  // Gmail on the phone (#492): Google's own sign-in, no Pulse account needed.
  final device = ref.read(deviceGmailProvider);
  if (device != null) return _connectGmailOnDevice(context, ref, device);
  if (!ref.read(cloudAccessProvider).isReady) {
    await showPulseSheet<void>(
      context,
      builder: (_) => const SheetScaffold(
        title: 'Gmail',
        child: NeedsSignIn(
          feature:
              'Reads your bank emails to fill in cards and payments. '
              'Read-only.',
          detail: 'You can still add statements from Files in the meantime.',
        ),
      ),
    );
    return false;
  }
  try {
    final uri = await ref.read(repositoryProvider).startGmailConnect();
    if (uri != null) {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        if (context.mounted) {
          _toast(context, "Could not open Google's sign-in page. Try again.");
        }
        return false;
      }
    } else {
      Haptics.success();
    }
    ref.read(analyticsProvider).track(AnalyticsEvent.sourceConnected('gmail'));
    ref.invalidate(emailConnectionsProvider);
    ref.invalidate(statementsProvider);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) _toast(context, gmailConnectErrorText(e));
    return false;
  } catch (_) {
    if (context.mounted)
      _toast(
        context,
        'Could not reach Gmail right now. Try again in a moment.',
      );
    return false;
  }
}

/// Google refused the address while Pulse's Google sign-in is in testing:
/// retrying cannot help, the address has to be added as a tester (#494).
const gmailTesterOnlyText =
    'Google only lets approved testers in while Pulse is in testing. '
    'That Gmail address has to be added as a tester first.';

/// Signs in to Google on this phone and starts reading the mailbox right
/// away. False when the person closed Google's screen or it failed.
Future<bool> _connectGmailOnDevice(
  BuildContext context,
  WidgetRef ref,
  DeviceGmail device,
) async {
  try {
    final conn = await device.connect();
    if (conn == null) return false;
    Haptics.success();
    ref.read(analyticsProvider).track(AnalyticsEvent.sourceConnected('gmail'));
    ref.invalidate(emailConnectionsProvider);
    ref.invalidate(statementsProvider);
    unawaited(ref.read(gmailFillProvider.notifier).start(force: true));
    return true;
  } on GoogleAccessDenied {
    if (context.mounted) {
      _toast(context, gmailTesterOnlyText);
    }
    return false;
  } catch (_) {
    if (context.mounted) {
      _toast(
        context,
        'Could not sign in to Google. Try again in a moment. If Google said '
        'the app is only for approved testers, that Gmail address has to be '
        'added as a tester first.',
      );
    }
    return false;
  }
}

/// Stops reading a Gmail account. Statements already saved stay.
Future<bool> disconnectGmail(
  BuildContext context,
  WidgetRef ref,
  String connectionId,
) async {
  try {
    final device = ref.read(deviceGmailProvider);
    var revoked = true;
    if (device != null) {
      revoked = await device.disconnect(connectionId);
    } else {
      await ref.read(repositoryProvider).disconnectEmail(connectionId);
    }
    ref.invalidate(emailConnectionsProvider);
    if (context.mounted) {
      _toast(
        context,
        revoked
            ? 'Gmail is off. Statements already saved stay.'
            : 'Gmail is off. Pulse could not reach Google, so also remove '
                  "Pulse from your Google account's third-party connections.",
      );
    }
    return true;
  } on ApiException catch (e) {
    if (context.mounted) _toast(context, e.message);
    return false;
  } catch (_) {
    if (context.mounted) {
      _toast(context, 'Could not turn Gmail off right now. Try again.');
    }
    return false;
  }
}

/// Picks a statement file (PDF, CSV, Excel, text, or a photo of the page)
/// and reads it on this phone.
/// Nothing is uploaded. Every failure ends in a sheet that says what is wrong
/// and what to do next.
Future<bool> uploadStatement(BuildContext context, WidgetRef ref) async {
  final List<PlatformFile> files;
  try {
    files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: statementExtensions,
    );
  } catch (_) {
    if (context.mounted) {
      await showStatementProblem(
        context,
        ref,
        StatementImportException.couldNotOpen,
      );
    }
    return false;
  }
  if (files.isEmpty) return false;
  final f = files.first;
  Uint8List bytes;
  try {
    bytes = await readPickedBytes(f);
  } on StatementImportException catch (e) {
    if (context.mounted) await showStatementProblem(context, ref, e);
    return false;
  }
  if (!context.mounted) return false;
  return importStatementBytes(context, ref, bytes: bytes, filename: f.name);
}

/// Reads [bytes] and reports the result. [columns] and [rows] come from the
/// column-mapping sheet.
Future<bool> importStatementBytes(
  BuildContext context,
  WidgetRef ref, {
  required Uint8List bytes,
  required String filename,
  StatementColumns? columns,
  List<List<String>>? rows,
}) async {
  try {
    final svc = ref.read(localStatementServiceProvider);
    final bool duplicate;
    StatementUpload? up;
    if (svc != null) {
      up = await svc.upload(
        bytes: bytes,
        filename: filename,
        columns: columns,
        rows: rows,
      );
      duplicate = up.duplicate;
    } else {
      duplicate =
          (await ref
                  .read(repositoryProvider)
                  .uploadStatement(bytes: bytes, filename: filename))
              .duplicate;
    }
    ref.read(analyticsProvider).track(AnalyticsEvent.statementUploaded);
    ref.invalidate(statementsProvider);
    invalidateLedger(ref);
    Haptics.success();
    if (context.mounted) {
      final lines = up?.lines;
      final messenger = ScaffoldMessenger.of(context);
      final statementId = up?.id;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            key: const Key('statement_result'),
            duration: const Duration(seconds: 8),
            // An action would keep it up for good: let it go after 8 s.
            persist: false,
            content: Text(
              duplicate
                  ? 'That statement is already in Pulse.'
                  : statementResultText(lines),
            ),
            // Optional, never in the way: the payments are already in.
            // A first statement matches nothing, so it fills the past; one
            // tap keeps only the statement for anyone starting fresh. The
            // card can be set on the statement's row any time.
            action: duplicate || lines == null || statementId == null
                ? null
                : lines.created > 0 && lines.merged == 0
                ? SnackBarAction(
                    key: const Key('statement_start_fresh'),
                    label: 'Start fresh',
                    onPressed: () => startFresh(context, ref, statementId),
                  )
                : lines.onPlaceholder
                ? SnackBarAction(
                    label: 'Set card',
                    onPressed: () =>
                        setStatementCard(context, ref, statementId),
                  )
                : null,
          ),
        );
    }
    return true;
  } on StatementImportException catch (e) {
    ref.invalidate(statementsProvider);
    if (context.mounted) {
      await showStatementProblem(context, ref, e, bytes: bytes);
    }
    return false;
  } on NeedsSignInException {
    if (context.mounted) {
      await showPulseSheet<void>(
        context,
        builder: (_) => const SheetScaffold(
          title: 'Statements',
          child: NeedsSignIn(feature: 'Reading statements on this build.'),
        ),
      );
    }
    return false;
  } on ApiException catch (e) {
    if (context.mounted) _toast(context, e.message);
    return false;
  } catch (_) {
    if (context.mounted) {
      await showStatementProblem(
        context,
        ref,
        StatementImportException.damaged.copyWith(filename: filename),
      );
    }
    return false;
  }
}

/// Takes out the payments a statement added; the statement stays.
Future<void> startFresh(
  BuildContext context,
  WidgetRef ref,
  String statementId,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final n = await ref
      .read(repositoryProvider)
      .removeStatementPayments(statementId);
  ref.invalidate(statementsProvider);
  invalidateLedger(ref);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const Key('statement_fresh_done'),
        content: Text(
          n == 0
              ? 'Nothing to take out.'
              : 'Took out ${n == 1 ? '1 past payment' : '$n past payments'}. '
                    'The statement stays for its balances.',
        ),
      ),
    );
}

/// "Added 23 payments" (and what was already there) after a statement read.
String statementResultText(StatementTxnResult? r) {
  if (r == null) return 'Statement read.';
  if (r.total == 0) {
    return 'Statement read. It had no payments in it.';
  }
  String n(int k) => k == 1 ? '1 payment' : '$k payments';
  final parts = [
    if (r.created > 0)
      r.merged == 0
          ? 'Added ${n(r.created)} from the statement'
          : 'Added ${n(r.created)}',
    if (r.merged > 0)
      '${n(r.merged)} already in Pulse, now checked against the bank',
    if (r.created == 0 && r.merged == 0) '${n(r.skipped)} already in Pulse',
  ];
  final text = parts.join('. ');
  return r.onPlaceholder
      ? '$text. Set the card any time to count its cashback.'
      : '$text.';
}

/// Optional: which card a statement is for. Its payments that Pulse could
/// not place move onto the card chosen.
Future<void> setStatementCard(
  BuildContext context,
  WidgetRef ref,
  String statementId,
) async {
  if (!context.mounted) return;
  final id = await pickPaidWith(context);
  if (id == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final n = await ref
        .read(repositoryProvider)
        .setStatementCard(statementId, id);
    ref.invalidate(statementsProvider);
    invalidateLedger(ref);
    ref.invalidate(myCardsProvider);
    Haptics.success();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '${n == 1 ? '1 payment' : '$n payments'} now on '
          '${paidWithLabel(ref, id)}.',
        ),
      ),
    );
  } on Object {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not set the card. Try again.')),
    );
  }
}

/// Shows [e] with its next steps: the password prompt for a locked PDF, the
/// column picker for an unknown table, "send us a sample" for an unknown bank.
Future<void> showStatementProblem(
  BuildContext context,
  WidgetRef ref,
  StatementImportException e, {
  Uint8List? bytes,
}) async {
  if (e.problem == StatementProblem.passwordNeeded ||
      e.problem == StatementProblem.wrongPassword) {
    await showPulseSheet<void>(
      context,
      builder: (_) => PasswordSheet(
        institution: e.institution,
        statementId: e.statementId,
        notice: e.problem == StatementProblem.wrongPassword ? e.message : null,
      ),
    );
    return;
  }
  final action = await showPulseSheet<StatementProblemAction>(
    context,
    full: e.canMapColumns,
    builder: (_) => StatementProblemSheet(problem: e),
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case StatementProblemAction.chooseAnother:
      await uploadStatement(context, ref);
    case StatementProblemAction.sendSample:
      // The layout, not the statement: names, numbers and amounts are
      // replaced on this phone before anything is sent.
      final text = e.layoutText;
      await ref
          .read(bugReportLauncherProvider)
          .launch(
            'statement',
            note:
                'Statement not read${e.institution == null ? '' : ' (${e.institution})'}: '
                '${e.message}',
            attach: text == null || text.trim().isEmpty
                ? const []
                : [
                    '--- statement layout (masked on the phone) ---',
                    ...maskStatementText(text, maxLines: 120).split('\n'),
                  ],
          );
    case StatementProblemAction.mapColumns:
      final rows = e.rows;
      if (rows == null || bytes == null) return;
      final cols = await showPulseSheet<StatementColumns>(
        context,
        full: true,
        builder: (_) => ColumnMappingSheet(rows: rows),
      );
      if (cols != null && context.mounted) {
        await importStatementBytes(
          context,
          ref,
          bytes: bytes,
          filename: e.filename ?? 'statement',
          columns: cols,
          rows: rows,
        );
      }
  }
}
