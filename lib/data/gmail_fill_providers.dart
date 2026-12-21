import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/dates.dart' show toDubaiDate;
import '../core/utils/app_clock.dart';
import 'everything_found_providers.dart'
    show foundOfferOpenProvider, markHistoryFound;
import 'local/gmail_fill.dart';
import 'local/gmail_statements.dart';
import 'mail_background.dart' show mailBackgroundFollows;
import 'statements.dart' show EmailConnection;
import 'providers.dart';
import '../core/demo/demo_gate.dart';

/// Null with sample data or without the on-device ledger.
final gmailFillServiceProvider = Provider<GmailFillService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  final pipeline = ref.watch(ingestPipelineProvider);
  if (db == null || pipeline == null || DemoGate.isDemo(db)) return null;
  return GmailFillService(
    db: db,
    pipeline: pipeline,
    access: ref.watch(gmailAccessProvider),
  );
});

/// Statement PDFs from Gmail, read on this phone (#492). Only when Gmail is
/// connected on the phone: otherwise the server fetches them as before.
final gmailStatementPullProvider = Provider<GmailStatementPull?>((ref) {
  if (ref.watch(deviceGmailProvider) == null) return null;
  final db = ref.watch(localDatabaseProvider);
  final svc = ref.watch(localStatementServiceProvider);
  if (db == null || svc == null || DemoGate.isDemo(db)) return null;
  return GmailStatementPull(
    db: db,
    upload: (bytes, filename, institution) async {
      final r = await svc.upload(
        bytes: bytes,
        filename: filename,
        institution: institution,
        source: 'gmail',
      );
      return !r.duplicate;
    },
  );
});

/// A connected mailbox is read again at most this often on app open.
const gmailRefillEvery = Duration(hours: 3);

/// The Gmail fill as the app runs it: started when Gmail is connected (the
/// browser hands back to the app) and on later app opens. Its state is what
/// the fill screen and the Home banner show; null when nothing ran yet.
class GmailFillController extends Notifier<GmailFillProgress?> {
  @override
  GmailFillProgress? build() => null;

  bool _busy = false;

  /// The mailbox being read now (or read last), for the fill screen.
  String? mailbox;

  /// Reads every connected mailbox, one after the other: statements can come
  /// to a different Gmail than the one first connected, and a person may
  /// have both (#216). Each mailbox keeps its own "read up to" mark, and a
  /// payment found in two of them is still counted once.
  ///
  /// [force] is for a mailbox just connected: one never read before is read
  /// now (and the others only when they are due). With none new, every
  /// mailbox is read now, as after signing in to Gmail again.
  Future<void> start({bool force = false}) async {
    final svc = ref.read(gmailFillServiceProvider);
    if (svc == null || _busy) return;
    _busy = true;
    try {
      final conns = [
        // Fresh: a mailbox may have been connected a moment ago.
        for (final c in await ref.refresh(emailConnectionsProvider.future))
          if (c.active) c,
      ];
      await mailBackgroundFollows(ref, conns);
      if (conns.isEmpty) return;
      final last = {for (final c in conns) c.id: await svc.lastFilled(c.email)};
      final fresh = conns.where((c) => last[c.id] == null).toList();
      final now = AppClock.now();
      final due = force && fresh.isNotEmpty
          ? fresh
          : [
              for (final c in conns)
                if (force ||
                    last[c.id] == null ||
                    now.difference(last[c.id]!) >= gmailRefillEvery)
                  c,
            ];
      var totalAdded = 0;
      for (final conn in due) {
        await _read(svc, conn);
        // Each mailbox replaces the progress state; the offer below is for
        // history from any of them, not just the last one read.
        totalAdded += state?.added ?? 0;
      }
      // Gmail on the phone: statement PDFs come from the same mailboxes,
      // read here (the server never sees them, #492).
      final statements = ref.read(gmailStatementPullProvider);
      if (statements != null) {
        var brought = 0;
        for (final conn in due) {
          brought += await statements.pull(conn, ref.read(gmailAccessProvider));
        }
        if (brought > 0) {
          totalAdded += brought;
          ref.invalidate(statementsProvider);
        }
      }
      // App receipts from the same mailboxes (#404): match/hold against the
      // charges the bank fill just brought in, never double-counted.
      try {
        await ref.read(receiptServiceProvider)?.scan();
        ref.invalidate(receiptsWaitingProvider);
        ref.invalidate(heldReceiptsDueProvider);
      } on Object {
        // Receipts retry on the next fill; bank mail already landed.
      }
      // History came in: "Everything found" is offered for 30 days.
      if (totalAdded > 0) {
        await markHistoryFound(
          ref.read(kvStoreProvider),
          toDubaiDate(AppClock.now()),
        );
        ref.invalidate(foundOfferOpenProvider);
      }
      invalidateWalletFrom(ref);
      ref.invalidate(emailConnectionsProvider);
    } on Object {
      // Offline or no account: the next app open tries again.
    } finally {
      _busy = false;
    }
  }

  Future<void> _read(GmailFillService svc, EmailConnection conn) async {
    mailbox = conn.email;
    var shownRead = -1;
    await for (final p in svc.run(conn)) {
      state = p;
      // Screens follow the ledger as it fills, one batch at a time.
      if (p.read != shownRead && p.read > 0) {
        shownRead = p.read;
        invalidateWalletFrom(ref);
      }
    }
  }
}

final gmailFillProvider =
    NotifierProvider<GmailFillController, GmailFillProgress?>(
      GmailFillController.new,
    );
