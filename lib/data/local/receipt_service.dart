import 'package:drift/drift.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/deposit_mail.dart' show detectDepositAdvice;
import '../../core/engine/insurance_mail.dart'
    show detectInsuranceMail, isInsurerRenewalNotice;
import '../../core/engine/mail_detector.dart' show MailKind;
import '../../core/engine/receipts/mail_renewals.dart';
import '../../core/engine/receipts/receipt_booking.dart';
import '../../core/engine/receipts/receipt_category.dart';
import '../../core/engine/receipts/receipt_inbox.dart';
import '../../core/engine/receipts/receipt_matcher.dart';
import '../../core/engine/receipts/receipt_models.dart';
import '../../core/engine/receipts/receipt_parsers.dart';
import '../../core/engine/receipts/receipt_source.dart';
import '../../core/engine/types.dart' show TxnSource;
import 'database.dart';
import 'gmail_lookback.dart' show mailLookbackDays;
import 'ingest_pipeline.dart';
import '../../core/utils/app_clock.dart';

class ReceiptScanResult {
  const ReceiptScanResult({
    this.matched = 0,
    this.held = 0,
    this.ignored = 0,
    this.upcoming = 0,
    this.booked = 0,
    this.skipped = false,
    this.complete = true,
    this.read = const {},
  });
  final int matched, held, ignored;

  /// Receipts booked as payments of their own: no card charge came for them.
  final int booked;

  /// Renewal reminders read this run (#511): they feed Subscriptions, never
  /// spending.
  final int upcoming;

  /// The source is not configured, so nothing was read.
  final bool skipped;

  /// Every mailbox and message this run wanted was read.
  final bool complete;

  /// Ids of the messages this run read.
  final Set<String> read;

  /// Something the person can see changed.
  bool get changed => matched + held + upcoming + booked > 0;
}

/// Links receipt emails to card charges already on this phone and enriches
/// them. A receipt from any shop whose card charge never shows up (an online
/// Apple Pay payment, a card that sends no alert) is still a payment: a sure
/// one is booked by itself after [receiptBookAfter] through the [pipeline]
/// (source `email_receipt`), and a later card text, tap, bank email or
/// statement line merges into it. One Pulse is unsure of is asked about in
/// Review ("Did you pay this?"); one with no amount waits for its charge and
/// after [holdDays] is offered for review. Email bodies are parsed and
/// dropped; only extracted fields are kept (held receipts in `app_settings`,
/// which never syncs; link and notes on the transaction row).
class ReceiptService {
  ReceiptService({
    required this.db,
    required this.source,
    required this.analytics,
    this.pipeline,
    DateTime Function()? now,
    this.lookbackBudget = defaultLookbackBudget,
  }) : _now = now ?? AppClock.now;

  final PulseDatabase db;
  final ReceiptSource source;
  final Analytics analytics;

  /// Books a receipt with no card charge as a payment. Null: nothing is
  /// booked, receipts only link or wait (as before).
  final IngestPipeline? pipeline;
  final DateTime Function() _now;

  /// Most messages the look-back reads in one scan.
  final int lookbackBudget;

  /// Reads a policy or deposit email (#554, #555) for the Wealth tab and
  /// says whether the message was one. Set by the app before a scan; when
  /// null, [isWealthMail] still keeps such mail out of spending.
  Future<bool> Function(ReceiptMessage m)? wealthMail;

  /// Insurance mail (renewals, schedules, premium receipts, claims) and
  /// fixed deposit advices are never a spend of their own: a premium is
  /// booked by the card or bank alert or the statement, and the receipt is
  /// only linked to it.
  ///
  /// An insurer's renewal or premium due notice whose details cannot be
  /// read is still wealth mail (#629): it must never show up as a
  /// subscription renewal.
  static bool isWealthMail(ReceiptMessage m) =>
      detectInsuranceMail(
            from: m.from,
            subject: m.subject,
            body: m.detectorBody,
            receivedAt: m.receivedAt,
          ) !=
          null ||
      detectDepositAdvice(
            from: m.from,
            subject: m.subject,
            body: m.detectorBody,
          ) !=
          null ||
      isInsurerRenewalNotice(
        from: m.from,
        subject: m.subject,
        body: m.detectorBody,
      );

  Future<bool> _wealth(ReceiptMessage m) async {
    final hook = wealthMail;
    if (hook != null) {
      try {
        if (await hook(m)) return true;
      } on Object {
        // The reader failed: still never a spend.
      }
    }
    // The reader found nothing it could use; an insurer notice it could not
    // read is still never a spend or a subscription (#629).
    return isWealthMail(m);
  }

  static const inboxKey = 'receipts.inbox';

  /// Upcoming renewals read from email (#511), see [MailRenewal].
  static const upcomingKey = 'receipts.upcoming';
  static const lastScanKey = 'receipts.lastScan';

  /// The [receiptQueryVersion] the last scan ran with. A newer search reads
  /// the full first-scan window once, so receipts the old search missed
  /// (#494: subscription receipts with a PDF attached) are found even when
  /// they are older than a fortnight.
  static const queryVersionKey = 'receipts.queryVersion';

  /// First scan reads the same six months as the bank-email fill, so a
  /// second inbox's subscriptions surface in Everything found; later scans
  /// overlap a fortnight (seen ids make re-reads free of double-counts).
  static const firstLookbackDays = 183;
  static const lookbackDays = 14;

  /// The 12-month look-back (#428): the oldest moment every mailbox is read
  /// back to. Older months are read a slice at a time, newest first, at
  /// most [defaultLookbackBudget] messages a scan, until a year is covered. A new
  /// search ([receiptQueryVersion]) starts it again from today.
  static const lookbackKey = 'receipts.lookbackTo';
  static const lookbackSliceDays = 31;
  static const defaultLookbackBudget = 1500;

  Future<ReceiptInbox> _load() async =>
      ReceiptInbox.decode(await db.setting(inboxKey));
  Future<void> _save(ReceiptInbox i) => db.putSetting(inboxKey, i.encode());

  /// Receipts that waited long enough for a charge and still have none.
  Future<List<HeldReceipt>> dueForReview() async =>
      (await _load()).dueForReview(_now());

  /// Renewals the emails say are coming, soonest first.
  Future<List<MailRenewal>> upcomingRenewals() async => pruneRenewals(
    decodeRenewals(await db.setting(upcomingKey)),
    today: _now(),
  );

  Future<int> waitingCount() async => (await _load()).waiting(_now()).length;

  Future<void> dismiss(String messageId) async {
    final i = await _load();
    i.dismiss(messageId);
    await _save(i);
  }

  Future<List<Charge>> _charges(DateTime from) async {
    final accounts = {
      for (final a in await db.select(db.accounts).get()) a.id: a.last4,
    };
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.deletedAt.isNull() & t.postedAt.isBiggerOrEqualValue(from),
            ))
            .get();
    return [
      for (final t in rows)
        Charge(
          id: t.id,
          amountMinor: t.amountMinor,
          postedAt: t.postedAt.toLocal(),
          merchant: t.merchantNormalized ?? t.merchantRaw ?? '',
          cardLast4: accounts[t.accountId],
          currency: t.currency,
          linked: t.receiptRef != null,
          isDebit: t.direction == 'debit',
          fromReceipt: t.sources == receiptOnlySourcesJson,
        ),
    ];
  }

  /// True until the first scan and the year's look-back are through (or the
  /// search changed): only a full [scan] moves those on.
  Future<bool> needsFullScan() async {
    if (!source.isConfigured) return false;
    if (await db.setting(lastScanKey) == null) return true;
    final ranWith = int.tryParse(await db.setting(queryVersionKey) ?? '') ?? 1;
    if (ranWith < receiptQueryVersion) return true;
    final reached = DateTime.tryParse(await db.setting(lookbackKey) ?? '');
    // Reached once is reached: the year's start moves on every day.
    return reached == null ||
        reached.isAfter(
          _now().subtract(
            const Duration(days: mailLookbackDays - lookbackSliceDays),
          ),
        );
  }

  /// Reads new receipts, links what matches, holds the rest.
  ///
  /// With [newIds] (mail ids by mailbox) only those messages are read, for a
  /// check between two full scans (#753): receipts already waiting get their
  /// usual retry, and the scan's own marks stay where they are.
  Future<ReceiptScanResult> scan({Map<String, Set<String>>? newIds}) async {
    if (!source.isConfigured) return const ReceiptScanResult(skipped: true);
    final src = source;
    if (newIds != null && src is! TargetedReceiptSource) {
      return const ReceiptScanResult(skipped: true);
    }
    final quick = newIds != null;
    final now = _now();
    final ranWith = int.tryParse(await db.setting(queryVersionKey) ?? '');
    final first =
        await db.setting(lastScanKey) == null ||
        (ranWith ?? 1) < receiptQueryVersion;
    final since = now.subtract(const Duration(days: lookbackDays));
    final inbox = await _load();
    final byId = <String, ReceiptMessage>{
      for (final m
          in quick
              ? await (src as TargetedReceiptSource).fetchNew(
                  newIds,
                  since: now.subtract(const Duration(days: 2)),
                )
              : await source.fetch(since: since))
        m.id: m,
    };
    var complete = _fetchComplete();
    // Then older months, up to a year back (#428). A phone that scanned
    // before the look-back existed has read [firstLookbackDays] already.
    final target = now.subtract(const Duration(days: mailLookbackDays));
    var reachedTo = first
        ? since
        : DateTime.tryParse(await db.setting(lookbackKey) ?? '') ??
              now.subtract(const Duration(days: firstLookbackDays));
    final firstReached = reachedTo;
    final stale = <String>{};
    final staleBefore = now.subtract(const Duration(days: firstLookbackDays));
    var read = 0;
    while (!quick &&
        complete &&
        reachedTo.isAfter(target) &&
        read < lookbackBudget) {
      final from =
          reachedTo
              .subtract(const Duration(days: lookbackSliceDays))
              .isBefore(target)
          ? target
          : reachedTo.subtract(const Duration(days: lookbackSliceDays));
      // A day of overlap: Gmail's dates are whole days.
      final got = await source.fetch(
        since: from,
        until: reachedTo.add(const Duration(days: 1)),
      );
      if (!_fetchComplete()) {
        complete = false;
        break;
      }
      for (final m in got) {
        if (byId.containsKey(m.id)) continue;
        byId[m.id] = m;
        if (m.receivedAt.isBefore(staleBefore)) stale.add(m.id);
      }
      read += got.length;
      reachedTo = from;
    }
    final messages = byId.values.toList()
      ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    final incoming = <ParsedReceipt>[];
    var ignored = 0, upcoming = 0;
    var renewals = decodeRenewals(await db.setting(upcomingKey));
    // A resend can come after its first copy was already read and is waiting
    // for its charge: that copy counts too, not only the ones in this run.
    final waiting = [for (final h in inbox.held) h.receipt];
    for (final m in messages) {
      final r = parseReceipt(m);
      // A receipt held before Pulse recorded how sure it is is read again.
      if (inbox.seen(r) && !inbox.heldFromBefore(r.messageId)) continue;
      // A policy or deposit email goes to Wealth, never to spending.
      if (await _wealth(m)) {
        inbox.markDone(r);
        ignored++;
        continue;
      }
      // "Will renew on 15 Jan" is a charge that has not happened: it goes
      // to Subscriptions as upcoming, never to spending or Review (#511).
      if (r.mailKind == MailKind.renewalReminder.wire) {
        final due = r.dueDate;
        if (due != null) {
          renewals = upsertRenewal(
            renewals,
            MailRenewal(
              merchant: r.merchantName,
              dueOn: due,
              messageId: r.messageId,
              seenOn: m.receivedAt,
              amountMinor: r.totalMinor,
              currency: r.totalMinor == null ? null : r.currency,
            ),
            today: now,
          );
          upcoming++;
        }
        inbox.markDone(r);
        continue;
      }
      if (r.stage != ReceiptStage.confirmed &&
          r.stage != ReceiptStage.accepted) {
        inbox.markDone(r);
        ignored++;
        continue;
      }
      // The same order can arrive twice (resend, or the same receipt in
      // two connected inboxes): the first one wins, never double-counted.
      final resend = [...incoming, ...waiting].any(
        (x) =>
            x.messageId != r.messageId &&
            x.stage == r.stage &&
            x.isRefund == r.isRefund &&
            ((r.orderId != null && x.orderId == r.orderId) ||
                (x.merchantName.toLowerCase() == r.merchantName.toLowerCase() &&
                    x.totalMinor != null &&
                    x.totalMinor == r.totalMinor &&
                    x.currency == r.currency &&
                    (r.orderId == null ||
                        x.orderId == null ||
                        r.orderId == x.orderId) &&
                    x.when.difference(r.when).abs() <=
                        resendWindow(x.mailKind, r.mailKind))),
      );
      if (resend) {
        inbox.markDone(r);
        ignored++;
        continue;
      }
      incoming.add(r);
    }
    // Held receipts get another try: their charge may have posted since.
    final reread = {for (final r in incoming) r.messageId};
    final retry = [
      for (final h in inbox.held)
        if (!reread.contains(h.receipt.messageId)) h.receipt,
    ];
    var matched = 0, held = 0, booked = 0;
    final charges = await _charges(
      (reachedTo.isBefore(since) ? reachedTo : since).subtract(
        const Duration(days: refundMatchWindowDays),
      ),
    );
    for (final r in [...retry, ...incoming]) {
      final pool = chargesForReceipt(r, charges);
      final res = matchReceipt(r, pool);
      if (stale.contains(r.messageId) &&
          (res.kind == MatchKind.none || res.kind == MatchKind.ambiguous)) {
        // A receipt from more than six months ago with no charge to link:
        // nothing to act on so long after, so it never waits in Review.
        inbox.markDone(r);
        ignored++;
        continue;
      }
      switch (res.kind) {
        case MatchKind.matched:
          if (await _apply(res.charge!.id, r)) {
            matched++;
            inbox.markDone(r);
            final i = charges.indexWhere((c) => c.id == res.charge!.id);
            final c = charges[i];
            charges[i] = Charge(
              id: c.id,
              amountMinor: c.amountMinor,
              postedAt: c.postedAt,
              merchant: c.merchant,
              cardLast4: c.cardLast4,
              currency: c.currency,
              linked: true,
              isDebit: c.isDebit,
              fromReceipt: c.fromReceipt,
            );
            analytics.track(AnalyticsEvent.receiptMatched(r.kind.name));
          }
        case MatchKind.alreadyLinked:
          // Its charge already has a receipt: nothing to add, never twice.
          inbox.markDone(r);
        case MatchKind.ambiguous:
          if (!inbox.held.any((h) => h.receipt.messageId == r.messageId))
            held++;
          inbox.hold(
            r,
            _heldSince(inbox, r, now),
            ambiguousWith: [for (final c in res.candidates) c.id],
          );
        case MatchKind.none:
          final isNew = !inbox.held.any(
            (h) => h.receipt.messageId == r.messageId,
          );
          // A purchase with a total that waited long enough for its card
          // charge: book it, or ask when Pulse is unsure.
          // Without a pipeline nothing can be booked or added: wait as before.
          if (pipeline != null &&
              receiptWorthAsking(r) &&
              receiptWaitedEnough(r, now)) {
            final lookalikes = lookalikeCharges(r, pool);
            if (receiptBookable(r) && lookalikes.isEmpty) {
              final (txId, covered) = await _book(r, now);
              if (txId != null) {
                booked++;
                inbox.markDone(r);
                charges.add(
                  Charge(
                    id: txId,
                    amountMinor: r.totalMinor!,
                    postedAt: r.when,
                    merchant: r.merchantName,
                    cardLast4: r.cardLast4,
                    currency: r.currency,
                    linked: true,
                    fromReceipt: true,
                  ),
                );
                continue;
              }
              if (covered) {
                // The person's own sheet already records those days.
                inbox.markDone(r);
                ignored++;
                continue;
              }
            }
            if (isNew) held++;
            inbox.hold(
              r,
              _heldSince(inbox, r, now),
              ambiguousWith: [for (final c in lookalikes) c.id],
              ask: true,
            );
            continue;
          }
          if (isNew) held++;
          inbox.hold(r, _heldSince(inbox, r, now));
      }
    }
    await _save(inbox);
    await db.putSetting(
      upcomingKey,
      encodeRenewals(pruneRenewals(renewals, today: now)),
    );
    if (!quick) {
      await db.putSetting(lastScanKey, now.toUtc().toIso8601String());
      if (first || reachedTo != firstReached) {
        await db.putSetting(lookbackKey, reachedTo.toUtc().toIso8601String());
      }
      await db.putSetting(queryVersionKey, '$receiptQueryVersion');
    }
    return ReceiptScanResult(
      matched: matched,
      held: held,
      ignored: ignored,
      upcoming: upcoming,
      booked: booked,
      complete: complete,
      read: byId.keys.toSet(),
    );
  }

  /// Books [r] as a payment of its own through the ingest pipeline, which
  /// files it on the card the receipt names (or "Card not known"),
  /// categorises it like any payment and still folds it into a payment the
  /// ledger already has. Returns the payment's id, or whether the days are
  /// already covered by the person's own import (then nothing is added).
  Future<(String?, bool)> _book(ParsedReceipt r, DateTime now) async {
    final p = pipeline;
    final total = r.totalMinor;
    if (p == null || total == null || total <= 0) return (null, false);
    final out = await p.ingest(
      IngestInput(
        channel: TxnSource.emailReceipt,
        externalId: 'receipt:${r.messageId}',
        receivedAt: r.when,
        // Older than a day: no "Logged" banner, and a stretch the person
        // brought in from a sheet keeps its own record.
        historic: now.difference(r.when) > const Duration(days: 1),
        fields: IngestFields(
          amountMinor: total,
          currency: r.currency.toUpperCase(),
          merchant: r.merchantName,
          last4: r.cardLast4,
          postedAt: r.when,
        ),
      ),
    );
    final id = out.transactionId;
    if (id == null) return (null, out.reason == 'covered_by_import');
    await _apply(id, r);
    return (id, false);
  }

  /// The person said they paid a receipt Pulse asked about: book it now.
  /// False when it is gone or has no amount.
  Future<bool> addHeld(String messageId) async {
    final inbox = await _load();
    final h = inbox.held
        .where((h) => h.receipt.messageId == messageId)
        .firstOrNull;
    if (h == null || !h.receipt.hasAmount || h.receipt.isRefund) return false;
    final (id, _) = await _book(h.receipt, _now());
    if (id == null) return false;
    inbox.markDone(h.receipt);
    await _save(inbox);
    return true;
  }

  bool _fetchComplete() {
    final s = source;
    return s is! PartialReceiptSource || s.lastFetchComplete;
  }

  DateTime _heldSince(ReceiptInbox i, ParsedReceipt r, DateTime now) =>
      i.held
          .where((h) => h.receipt.messageId == r.messageId)
          .firstOrNull
          ?.firstSeen ??
      now;

  /// The user picked the charge for a held receipt.
  Future<bool> linkManually(String messageId, String txId) async {
    final inbox = await _load();
    final h = inbox.held
        .where((h) => h.receipt.messageId == messageId)
        .firstOrNull;
    if (h == null) return false;
    final ok = await _apply(txId, h.receipt);
    if (ok) {
      inbox.markDone(h.receipt);
      await _save(inbox);
      analytics.track(AnalyticsEvent.receiptMatched(h.receipt.kind.name));
    }
    return ok;
  }

  /// Adds the receipt's link, notes and (for unreviewed rows) a better
  /// category. Amount, date, merchant and direction are never touched.
  Future<bool> _apply(String txId, ParsedReceipt r) async {
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(txId))).getSingleOrNull();
    if (row == null || row.receiptRef != null) return false;
    final notes = receiptNotes(r);
    String? catId;
    final slug = categoryFromReceipt(r);
    if (slug != null && !row.reviewed && row.categoryId != slug) {
      final c = await (db.select(
        db.categories,
      )..where((t) => t.id.equals(slug))).getSingleOrNull();
      catId = c?.id;
    }
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        receiptRef: Value(r.messageId),
        receiptNotes: Value(notes.isEmpty ? null : notes),
        categoryId: catId == null ? const Value.absent() : Value(catId),
      ),
    );
    return true;
  }
}
