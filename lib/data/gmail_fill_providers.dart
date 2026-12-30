import 'dart:async';
import 'dart:math' show Random;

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
import 'local/receipt_service.dart' show ReceiptScanResult, ReceiptService;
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

/// A connected mailbox gets the full read (every bank email of the last two
/// days searched and read again, and the receipt scan) at most this often.
/// In between, every open asks only for what is new (#753).
const gmailRefillEvery = Duration(hours: 3);

/// Opens closer together than this share one quick check.
const gmailQuickEvery = Duration(seconds: 20);

/// A mailbox with no usable mark is read the normal way at most this often.
const gmailFallbackEvery = Duration(minutes: 30);

/// A check started by a mail alert looks again after each of these when
/// Gmail does not show the new email yet.
const mailAlertRetries = [Duration(seconds: 4), Duration(seconds: 8)];

/// Only one program reads mail at a time: the open app or a background task.
const mailLeaseKey = 'mail.lease';
const mailLeaseFor = Duration(seconds: 60);

/// How long a check waits for the other one to finish.
const mailLeaseWait = Duration(seconds: 15);

/// '1' when a background read changed the ledger since the app last looked:
/// the next open refreshes its screens even when no newer mail came.
const mailChangedKey = 'mail.changedInBackground';

/// When a mail alert last started a check, and how many seconds after Gmail
/// got it the last new bank email was in Pulse that way. Shown in Connections
/// so the person can see it works; kept on this phone only.
const mailAlertLastKey = 'mail.alert.last';
const mailAlertDelayKey = 'mail.alert.delay';

/// Why a mailbox is looked at.
enum MailCheck {
  /// The app was opened or came back to the front.
  open,

  /// Something said an email just arrived (#754, #755).
  alert,

  /// The OS's periodic background run.
  background,
}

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

  /// An alert came while a read was running: look once more after it.
  bool _again = false;
  DateTime? _lastQuick;
  final _holder = '${identityHashCode(Object())}.${Random().nextInt(1 << 32)}';

  /// Payments the last [start] added or confirmed.
  int lastChanged = 0;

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
  ///
  /// A mailbox read less than [gmailRefillEvery] ago gets a quick check
  /// instead: only what arrived since (#753).
  Future<void> start({bool force = false}) => _start(force: force);

  /// [start] for something other than an open: a mail alert, or the
  /// OS's own run. [headless] is a run with no screens, in the background.
  Future<void> check(MailCheck why, {bool headless = false}) =>
      _start(check: why, headless: headless);

  /// [start], with [everyMailbox] reading every mailbox now, as after an
  /// upgrade to Plus.
  Future<void> _start({
    bool force = false,
    bool everyMailbox = false,
    MailCheck check = MailCheck.open,
    bool headless = false,
  }) async {
    if (_busy) {
      // Never dropped: the read under way may already be past this email.
      if (check == MailCheck.alert) _again = true;
      return;
    }
    lastChanged = 0;
    await _run(force, everyMailbox, check, headless);
    while (_again) {
      _again = false;
      await _run(false, false, MailCheck.alert, headless);
    }
  }

  Future<void> _run(
    bool force,
    bool everyMailbox,
    MailCheck check,
    bool headless,
  ) async {
    final svc = ref.read(gmailFillServiceProvider);
    if (svc == null) return;
    _busy = true;
    var leased = false;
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
      leased = await _lease(svc.db);
      if (!leased) return;
      // What the other one read while this one waited.
      if (!headless) await _showBackgroundReads(svc.db);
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
      if (due.isEmpty) {
        await _quick(svc, conns, plan, check);
        return;
      }
      var totalAdded = 0;
      for (final conn in due) {
        await _read(svc, conn, plan);
        lastChanged += (state?.added ?? 0) + (state?.matched ?? 0);
        // Each mailbox replaces the progress state; the offer below is for
        // history from any of them, not just the last one read.
        totalAdded += state?.added ?? 0;
      }
      await _receipts(plan);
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
      // Offline or no account: the next app open tries again. What a
      // background read already brought in still shows.
      if (!headless) await _showBackgroundReads(svc.db);
    } finally {
      if (leased) {
        try {
          if (headless && lastChanged > 0) {
            await svc.db.putMark(mailChangedKey, '1');
          }
          await svc.db.dropLease(mailLeaseKey, _holder);
        } on Object {
          // It runs out by itself.
        }
      }
      _busy = false;
    }
  }

  /// Waits a little for a background read (or the app) to finish.
  Future<bool> _lease(PulseDatabase db) async {
    final clock = Stopwatch()..start();
    while (true) {
      if (await _holdLease(db)) return true;
      if (clock.elapsed >= mailLeaseWait) return false;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  Future<bool> _holdLease(PulseDatabase db) => db.takeLease(
    mailLeaseKey,
    _holder,
    hold: mailLeaseFor,
    now: AppClock.now(),
  );

  /// Payments a background read added while the app's screens were built.
  Future<void> _showBackgroundReads(PulseDatabase db) async {
    try {
      if (await db.setting(mailChangedKey) != '1') return;
      await db.putMark(mailChangedKey, '0');
      invalidateWalletFrom(ref);
      ref.invalidate(receiptsWaitingProvider);
      ref.invalidate(heldReceiptsDueProvider);
    } on Object {
      // The next open looks again.
    }
  }

  /// Only what arrived since the last read (#753): the bank emails among it,
  /// then its receipts on Plus. Screens refresh only when something changed.
  Future<void> _quick(
    GmailFillService svc,
    List<EmailConnection> conns,
    MailAccess plan,
    MailCheck check,
  ) async {
    final now = AppClock.now();
    final last = _lastQuick;
    if (check == MailCheck.open &&
        last != null &&
        !now.isBefore(last) &&
        now.difference(last) < gmailQuickEvery) {
      return;
    }
    _lastQuick = now;
    if (check == MailCheck.alert) {
      await svc.db.putMark(mailAlertLastKey, now.toUtc().toIso8601String());
    }
    final found = <EmailConnection, QuickMailCheck>{};
    for (final c in conns) {
      final q = await svc.quickCheck(
        c,
        retries: check == MailCheck.alert ? mailAlertRetries : const [],
      );
      await _holdLease(svc.db);
      if (!q.usable) {
        // No mark yet (the first open after an update), or Gmail no longer
        // keeps it: read the normal way, which leaves a new one. Not on
        // every open, in case that read cannot finish either.
        if (await _fallbackDue(svc.db, c, now)) {
          await _read(svc, c, plan);
          lastChanged += (state?.added ?? 0) + (state?.matched ?? 0);
        }
        continue;
      }
      if (q.needsSignIn) {
        state = GmailFillProgress(
          phase: GmailFillPhase.needsSignIn,
          fullHistory: plan.fullHistory,
        );
      }
      lastChanged += q.changed;
      found[c] = q;
      final got = q.newest;
      if (check == MailCheck.alert && got != null) {
        final late = AppClock.now().difference(got).inSeconds;
        // The phone's clock can run a little behind Google's.
        await svc.db.putMark(mailAlertDelayKey, '${late < 0 ? 0 : late}');
      }
    }
    final receipts = await _receipts(
      plan,
      newIds: {for (final e in found.entries) e.key.id: e.value.newIds},
    );
    for (final e in found.entries) {
      final mark = e.value.mark;
      // A message that could not be read keeps the old mark: the next check
      // sees it again, and what was read already is known by its id.
      if (mark == null || !e.value.complete || !receipts.complete) continue;
      await svc.saveMark(e.key.email, mark, {
        for (final id in e.value.unread)
          if (!receipts.read.contains('gmail:${e.key.id}:$id')) id,
      });
    }
    if (receipts.changed) lastChanged++;
    if (lastChanged > 0) invalidateWalletFrom(ref);
  }

  Future<bool> _fallbackDue(
    PulseDatabase db,
    EmailConnection c,
    DateTime now,
  ) async {
    final key = 'gmail.fallback.${c.email.toLowerCase()}';
    final at = DateTime.tryParse(await db.setting(key) ?? '');
    if (at != null &&
        !now.isBefore(at) &&
        now.difference(at) < gmailFallbackEvery) {
      return false;
    }
    await db.putMark(key, now.toUtc().toIso8601String());
    return true;
  }

  /// App receipts from the same mailboxes (#404): match/hold against the
  /// charges the bank read just brought in, never double-counted.
  /// Receipts from any sender (and the renewal reminders read with
  /// them) are Plus (#576): a free scan leaves the receipt state alone,
  /// so an upgrade reads them from the start.
  ///
  /// With [newIds], only those messages, unless a full scan is still owed.
  Future<ReceiptScanResult> _receipts(
    MailAccess plan, {
    Map<String, Set<String>>? newIds,
  }) async {
    var result = const ReceiptScanResult(skipped: true);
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
        if (receipts != null) {
          final full = newIds == null || await receipts.needsFullScan();
          result = await receipts.scan(newIds: full ? null : newIds);
        }
        if (wealth.changed) refreshAfterMailScan(ref.invalidate);
      }
      // Always: a receipt can also become due just by waiting.
      ref.invalidate(receiptsWaitingProvider);
      ref.invalidate(heldReceiptsDueProvider);
    } on Object {
      // Receipts retry on the next fill; bank mail already landed.
      return const ReceiptScanResult(complete: false);
    }
    return result;
  }

  Future<void> _read(
    GmailFillService svc,
    EmailConnection conn,
    MailAccess plan,
  ) async {
    mailbox = conn.email;
    var shownRead = -1;
    await for (final p in svc.run(conn, access: plan)) {
      await _holdLease(svc.db);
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

/// What the last mail alerts did (see [mailAlertLastKey]).
typedef MailAlertStatus = ({DateTime? last, int? delaySeconds});

final mailAlertStatusProvider = FutureProvider.autoDispose<MailAlertStatus>((
  ref,
) async {
  final db = ref.watch(localDatabaseProvider);
  if (db == null) return (last: null, delaySeconds: null);
  return (
    last: DateTime.tryParse(await db.setting(mailAlertLastKey) ?? ''),
    delaySeconds: int.tryParse(await db.setting(mailAlertDelayKey) ?? ''),
  );
});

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
