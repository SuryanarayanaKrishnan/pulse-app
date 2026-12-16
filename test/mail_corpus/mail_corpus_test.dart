// Scores today's transaction-mail code path against the synthetic corpus
// (#511) and fails when any metric drops below its floor in
// test/fixtures/mail_corpus/thresholds.json.
//
//   flutter test test/mail_corpus                       # report + guard
//   MAIL_CORPUS_MISSES=1 flutter test test/mail_corpus  # also every miss
//   MAIL_CORPUS_FLOORS=1 flutter test test/mail_corpus  # print floors JSON
//                                   (today's values, to paste when raising)
//
// To score another detector, pass its function to scoreCorpus().
@Tags(['mail_corpus'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'mail_corpus.dart';

void main() {
  final corpus = loadMailCorpus();

  test('corpus is well formed and big enough', () {
    expect(corpus.length, greaterThanOrEqualTo(200));
    final ids = corpus.map((m) => m.id).toSet();
    expect(ids.length, corpus.length, reason: 'ids are unique');
    final negatives = corpus.where((m) => !m.expect.isTransaction).length;
    expect(negatives / corpus.length, inInclusiveRange(0.3, 0.45));
    final html = corpus.where((m) => m.html != null).length;
    expect(html / corpus.length, greaterThanOrEqualTo(0.25));
    for (final m in corpus) {
      final e = m.expect;
      expect(
        e.kind == notTransaction || mailKinds.contains(e.kind),
        isTrue,
        reason: '${m.id}: kind ${e.kind}',
      );
      expect(m.fromAddress, contains('@'), reason: m.id);
      expect(m.bodyText.trim(), isNotEmpty, reason: m.id);
      if (e.isTransaction) {
        expect(e.amountMinor, isNotNull, reason: '${m.id}: amount');
        expect(e.currency, matches(RegExp(r'^[A-Z]{3}$')), reason: m.id);
        expect(e.merchant, isNotNull, reason: '${m.id}: merchant');
        expect(e.date, isNotNull, reason: '${m.id}: date');
      }
      if (e.kind == 'renewal_reminder') {
        expect(e.dueDate, isNotNull, reason: '${m.id}: due date');
      }
    }
  });

  test('today\'s code path stays at or above its floors', () {
    final score = scoreCorpus(corpus, currentPipelineClassifier);
    // ignore: avoid_print
    print(score.report());
    if (Platform.environment['MAIL_CORPUS_MISSES'] != null) {
      // ignore: avoid_print
      print(score.missReport());
    }
    if (Platform.environment['MAIL_CORPUS_FLOORS'] != null) {
      // ignore: avoid_print
      print(floorsJson(score));
    }
    expect(belowThresholds(score, loadThresholds()), isEmpty);
  });

  test('merchant names match loosely', () {
    expect(merchantMatches('Careem', 'Careem Food'), isTrue);
    expect(merchantMatches('noon', 'NOON'), isTrue);
    expect(merchantMatches('Apple', 'Spotify'), isFalse);
    expect(merchantMatches('du', 'Dubai Duty Free'), isFalse);
  });
}
