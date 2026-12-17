import 'package:drift/drift.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/mail_detector.dart' show MailKind;
import '../../core/engine/receipts/mail_renewals.dart';
import '../../core/engine/receipts/receipt_category.dart';
import '../../core/engine/receipts/receipt_inbox.dart';
import '../../core/engine/receipts/receipt_matcher.dart';
import '../../core/engine/receipts/receipt_models.dart';
import '../../core/engine/receipts/receipt_parsers.dart';
import '../../core/engine/receipts/receipt_source.dart';
import 'database.dart';
import 'gmail_lookback.dart' show mailLookbackDays;
import '../../core/utils/app_clock.dart';

class ReceiptScanResult {
  const ReceiptScanResult({
    this.matched = 0,
    this.held = 0,
    this.ignored = 0,
    this.upcoming = 0,
    this.skipped = false,
  });
  final int matched, held, ignored;

  /// Renewal reminders read this run (#511): they feed Subscriptions, never
  /// spending.
  final int upcoming;

  /// The source is not configured, so nothing was read.
  final bool skipped;
}

/// Links receipt emails to card charges already on this phone and enriches
/// them. It never creates a transaction: a receipt with no charge waits, and
/// after [holdDays] is offered for review. Email bodies are parsed and
/// dropped; only extracted fields are kept (held receipts in `app_settings`,
/// which never syncs; link and notes on the transaction row).
class ReceiptService {
  ReceiptService({
    required this.db,
    required this.source,
    required this.analytics,
    DateTime Function()? now,
    this.lookbackBudget = defaultLookbackBudget,
  }) : _now = now ?? AppClock.now;

  final PulseDatabase db;
  final ReceiptSource source;
  final Analytics analytics;
  final DateTime Function() _now;

  /// Most messages the look-back reads in one scan.
  final int lookbackBudget;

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
        ),
    ];
  }

  /// Reads new receipts, links what matches, holds the rest.
  Future<ReceiptScanResult> scan() async {
    if (!source.isConfigured) return const ReceiptScanResult(skipped: true);
    final now = _now();
    final ranWith = int.tryParse(await db.setting(queryVersionKey) ?? '');
    final first =
        await db.setting(lastScanKey) == null ||
        (ranWith ?? 1) < receiptQueryVersion;
    final since = now.subtract(const Duration(days: lookbackDays));
    final inbox = await _load();
    final byId = <String, ReceiptMessage>{
      for (final m in await source.fetch(since: since)) m.id: m,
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
    while (complete && reachedTo.isAfter(target) && read < lookbackBudget) {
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
    for (final m in messages) {
      final r = parseReceipt(m);
      if (inbox.seen(r)) continue;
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
      final resend = incoming.any(
        (x) =>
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
                    x.when.difference(r.when).abs() <= _resendWindow(x, r))),
      );
      if (resend) {
        inbox.markDone(r);
        ignored++;
        continue;
      }
      incoming.add(r);
    }
    // Held receipts get another try: their charge may have posted since.
    final retry = [for (final h in inbox.held) h.receipt];
    var matched = 0, held = 0;
    final charges = await _charges(
      (reachedTo.isBefore(since) ? reachedTo : since).subtract(
        const Duration(days: refundMatchWindowDays),
      ),
    );
    for (final r in [...retry, ...incoming]) {
      final res = matchReceipt(r, charges);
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
          if (!inbox.held.any((h) => h.receipt.messageId == r.messageId))
            held++;
          inbox.hold(r, _heldSince(inbox, r, now));
      }
    }
    await _save(inbox);
    await db.putSetting(
      upcomingKey,
      encodeRenewals(pruneRenewals(renewals, today: now)),
    );
    await db.putSetting(lastScanKey, now.toUtc().toIso8601String());
    if (first || reachedTo != firstReached) {
      await db.putSetting(lookbackKey, reachedTo.toUtc().toIso8601String());
    }
    await db.putSetting(queryVersionKey, '$receiptQueryVersion');
    return ReceiptScanResult(
      matched: matched,
      held: held,
      ignored: ignored,
      upcoming: upcoming,
    );
  }

  bool _fetchComplete() {
    final s = source;
    return s is! PartialReceiptSource || s.lastFetchComplete;
  }

  /// How far apart two emails about the same payment may arrive. A shop's
  /// receipt and its "subscription renewed" note (or the same receipt in
  /// two mailboxes) can be a day apart; two ordinary receipts for the same
  /// amount minutes apart are a resend.
  static Duration _resendWindow(ParsedReceipt a, ParsedReceipt b) {
    const slow = {'subscription_renewal', 'invoice'};
    return slow.contains(a.mailKind) || slow.contains(b.mailKind)
        ? const Duration(hours: 36)
        : const Duration(minutes: 10);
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
