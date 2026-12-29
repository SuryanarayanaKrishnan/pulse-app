import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/dates.dart' show toDubaiDate;
import '../core/entitlement/entitlement.dart';
import '../core/entitlement/mail_access.dart';
import '../core/utils/app_clock.dart';
import 'everything_found_providers.dart'
    show foundOfferOpenProvider, markHistoryFound;
import 'local/database.dart' show PulseDatabase;
import 'local/gmail_fill.dart';
import 'local/receipt_service.dart' show ReceiptService;
import 'mail_background.dart' show mailBackgroundFollows;
import 'statements.dart' show EmailConnection;
import 'providers.dart';
import '../core/demo/demo_gate.dart';
import '../features/wealth/mail_wealth.dart'
    show mailWealthReaderProvider, refreshAfterMailScan;

/// Null with sample data or without the on-device ledger.
final gmailFillServiceProvider = Provider<GmailFillService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  final pipeline = ref.watch(ingestPipelineProvider);
  if (db == null || pipeline == null || DemoGate.isDemo(db)) return null;
  final repo = ref.watch(repositoryProvider);
  return GmailFillService(db: db, pipeline: pipeline, access: repo.gmailAccess);
});

/// A connected mailbox is read again at most this often on app open.
const gmailRefillEvery = Duration(hours: 3);

/// The Gmail fill as the app runs it: started when Gmail is connected (the
/// browser hands back to the app) and on later app opens. Its state is what
/// the fill screen and the Home banner show; null when nothing ran yet.
class GmailFillController extends Notifier<GmailFillProgress?> {
  @override
  GmailFillProgress? build() {
    // Upgrading to Plus (#576) reads what the free plan left out at once:
    // the older months of every mailbox (once), a second mailbox, receipts.
    ref.listen<Entitlement>(entitlementProvider, (prev, next) {
      // The saved plan loading at app start is not an upgrade.
      final bought = ref.read(entitlementProvider.notifier).hasLoaded;
      if (bought && prev != null && !prev.isPlus && next.isPlus) {
        upgradeFill = _start(everyMailbox: true);
      }
    });
    return null;
  }

  bool _busy = false;

  /// The read an upgrade started, while it runs (tests await it).
  Future<void>? upgradeFill;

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
  Future<void> start({bool force = false}) => _start(force: force);

  /// [start], with [everyMailbox] reading every mailbox now, as after an
  /// upgrade to Plus.
  Future<void> _start({bool force = false, bool everyMailbox = false}) async {
    final svc = ref.read(gmailFillServiceProvider);
    if (svc == null || _busy) return;
    _busy = true;
    try {
      // The saved plan, not the free stand-in shown while it loads: a
      // background read starts in a fresh container (#576).
      final plan = MailAccess.of(
        await ref.read(entitlementProvider.notifier).loaded(),
      );
      final connected = [
        // Fresh: a mailbox may have been connected a moment ago.
        for (final c in await ref.refresh(emailConnectionsProvider.future))
          if (c.active) c,
      ];
      await mailBackgroundFollows(ref, connected);
      // Free reads one mailbox, the first; a second one is Plus. One kept
      // after Plus ended stays connected and keeps what it brought in.
      final conns = mailboxesToRead(connected, plan);
      if (conns.isEmpty) return;
      final last = {for (final c in conns) c.id: await svc.lastFilled(c.email)};
      final fresh = conns.where((c) => last[c.id] == null).toList();
      final now = AppClock.now();
      final due = everyMailbox
          ? conns
          : force && fresh.isNotEmpty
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
        await _read(svc, conn, plan);
        // Each mailbox replaces the progress state; the offer below is for
        // history from any of them, not just the last one read.
        totalAdded += state?.added ?? 0;
      }
      // App receipts from the same mailboxes (#404): match/hold against the
      // charges the bank fill just brought in, never double-counted.
      // Receipts from any sender (and the renewal reminders read with
      // them) are Plus (#576): a free scan leaves the receipt state alone,
      // so an upgrade reads them from the start.
      try {
        final db = ref.read(localDatabaseProvider);
        if (db != null && await receiptsMayScan(db, plan)) {
          final receipts = ref.read(receiptServiceProvider);
          // Policy and deposit mail read in the same pass goes to Wealth
          // as suggestions (#554, #555), never to spending.
          final wealth = ref.read(mailWealthReaderProvider)
            ..changed = false
            ..scanPlan = plan;
          // Off in a release built without the wealth readers: such mail
          // still stays out of spending, but nothing is suggested.
          receipts?.wealthMail = ref.read(wealthReadersOnProvider)
              ? wealth.read
              : null;
          await receipts?.scan();
          if (wealth.changed) refreshAfterMailScan(ref.invalidate);
        }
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

  Future<void> _read(
    GmailFillService svc,
    EmailConnection conn,
    MailAccess plan,
  ) async {
    mailbox = conn.email;
    var shownRead = -1;
    await for (final p in svc.run(conn, access: plan)) {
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

/// The connected mailboxes [plan] reads: every one on Plus, the first on
/// free (#576). A mailbox kept after Plus ended is not read again until the
/// person is back on Plus; nothing it brought in is removed.
List<EmailConnection> mailboxesToRead(
  List<EmailConnection> active,
  MailAccess plan,
) => plan.secondMailbox ? active : active.take(1).toList();

/// Set while receipt reading is paused on the free plan after it ran on
/// Plus (#576).
const receiptsPausedKey = 'mail.receipts.paused';

/// Whether the receipt scan runs on [plan]. Free: no; if receipts were read
/// before (Plus that ended), that is noted. Plus after such a pause: the
/// receipt scan's marks are cleared so it reads the year again once, the
/// stretch skipped while free included; receipts already handled are seen
/// by their id and never counted twice.
Future<bool> receiptsMayScan(PulseDatabase db, MailAccess plan) async {
  if (!plan.anySender) {
    if (await db.setting(ReceiptService.lastScanKey) != null &&
        await db.setting(receiptsPausedKey) != '1') {
      await db.putSetting(receiptsPausedKey, '1');
    }
    return false;
  }
  if (await db.setting(receiptsPausedKey) == '1') {
    await _clearSettings(db, [
      ReceiptService.lastScanKey,
      ReceiptService.lookbackKey,
      receiptsPausedKey,
    ]);
  }
  return true;
}

Future<void> _clearSettings(PulseDatabase db, List<String> keys) =>
    (db.delete(db.appSettings)..where((t) => t.key.isIn(keys))).go();
