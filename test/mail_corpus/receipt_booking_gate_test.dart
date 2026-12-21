// Gate for booking a shop's receipt as a payment of its own (#511
// follow-up): when no card charge shows up, a SURE receipt from any sender
// is booked (receipt_booking.dart). A wrong booking is spending that never
// happened, so false positives matter more than misses.
//
// Scored on the HELD-OUT set (test/fixtures/mail_holdout/), written without
// looking at the detector:
//  * booking precision: of the emails Pulse would book, how many are a
//    purchase (receipt, order, renewal, or a paid invoice) with the right
//    amount and currency;
//  * no promotion, newsletter, shipping update, failed payment, reminder,
//    refund, statement or bank alert is ever booked;
//  * receipts (receipt, order, subscription renewal): how many are read as
//    a purchase with the right amount (kind + amount), and how many as the
//    exact kind with the right amount.
//
// The judge set (test/fixtures/mail_judge/) is scored on demand only:
//   MAIL_JUDGE=1 flutter test test/mail_corpus/receipt_booking_gate_test.dart
@Tags(['mail_corpus'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/receipts/receipt_booking.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_parsers.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';

import 'mail_corpus.dart';

const _purchase = {'receipt', 'order', 'subscription_renewal'};

class BookingScore {
  int booked = 0, bookedRight = 0, bookedNegative = 0, bookedWrongAmount = 0;
  int receipts = 0, readAsPurchase = 0, exactKind = 0, bookedReceipts = 0;
  final wrong = <String>[];

  double get precision => booked == 0 ? 1 : bookedRight / booked;
  double get purchaseRate => receipts == 0 ? 1 : readAsPurchase / receipts;
  double get exactRate => receipts == 0 ? 1 : exactKind / receipts;
  double get bookedRate => receipts == 0 ? 1 : bookedReceipts / receipts;

  String report(String name) =>
      '$name: booked $booked, right $bookedRight '
      '(precision ${(precision * 100).toStringAsFixed(1)}%), '
      'non-purchases booked $bookedNegative, wrong amount $bookedWrongAmount\n'
      '  receipts $receipts: purchase+amount '
      '${(purchaseRate * 100).toStringAsFixed(1)}%, exact kind+amount '
      '${(exactRate * 100).toStringAsFixed(1)}%, booked when alone '
      '${(bookedRate * 100).toStringAsFixed(1)}%'
      '${wrong.isEmpty ? '' : '\n  ${wrong.join('\n  ')}'}';
}

BookingScore scoreBooking(List<CorpusMail> mails) {
  final s = BookingScore();
  for (final m in mails) {
    final e = m.expect;
    final u = m.receivedAt.toUtc().add(dubaiOffset);
    final local = DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);
    final found = receiptQueryFinds(
      from: m.from,
      subject: m.subject,
      text: m.bodyText,
    );
    ParsedReceipt? r;
    if (found) {
      r = parseReceipt(
        ReceiptMessage(
          id: m.id,
          from: m.from,
          subject: m.subject,
          body: m.text ?? m.html ?? '',
          receivedAt: local,
          isHtml: m.text == null,
        ),
      );
    }
    final amountRight =
        r != null &&
        r.totalMinor == e.amountMinor &&
        r.currency == (e.currency ?? r.currency);
    if (_purchase.contains(e.kind)) {
      s.receipts++;
      if (r != null &&
          r.stage == ReceiptStage.confirmed &&
          {..._purchase, 'invoice'}.contains(r.mailKind) &&
          amountRight) {
        s.readAsPurchase++;
        if (r.mailKind == e.kind) s.exactKind++;
      }
    }
    if (r == null || !receiptBookable(r)) continue;
    s.booked++;
    final purchase = _purchase.contains(e.kind) || e.kind == 'invoice';
    if (!purchase) {
      s.bookedNegative++;
      s.wrong.add('${m.id}: ${e.kind} booked as ${r.mailKind}');
    } else if (!amountRight) {
      s.bookedWrongAmount++;
      s.wrong.add(
        '${m.id}: ${r.currency} ${r.totalMinor} for '
        '${e.currency} ${e.amountMinor}',
      );
    } else {
      s.bookedRight++;
      if (_purchase.contains(e.kind)) s.bookedReceipts++;
    }
  }
  return s;
}

void main() {
  test('held-out set: bookings are right, nothing else is ever booked', () {
    final s = scoreBooking(loadMailCorpus(dir: 'test/fixtures/mail_holdout'));
    // ignore: avoid_print
    print(s.report('held-out'));
    expect(s.bookedNegative, 0, reason: s.wrong.join('\n'));
    expect(s.precision, greaterThanOrEqualTo(0.95), reason: s.wrong.join('\n'));
    expect(s.purchaseRate, greaterThanOrEqualTo(0.95));
  });

  test('tuning corpus: bookings are right, nothing else is ever booked', () {
    final s = scoreBooking(loadMailCorpus());
    // ignore: avoid_print
    print(s.report('corpus'));
    expect(s.bookedNegative, 0, reason: s.wrong.join('\n'));
    expect(s.precision, greaterThanOrEqualTo(0.95), reason: s.wrong.join('\n'));
  });

  test(
    'judge set (on demand)',
    () {
      final s = scoreBooking(loadMailCorpus(dir: 'test/fixtures/mail_judge'));
      // ignore: avoid_print
      print(s.report('judge'));
    },
    skip: Platform.environment['MAIL_JUDGE'] == '1'
        ? false
        : 'judge set: run on demand',
  );
}
