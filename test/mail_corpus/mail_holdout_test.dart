// Scores today's transaction-mail code path against the HELD-OUT set in
// test/fixtures/mail_holdout/ (#511). That set was written without looking
// at the detector or at the tuning corpus, so it shows how the detector does
// on mail it was not tuned on. The floors in
// test/fixtures/mail_holdout/thresholds.json are what it scored when the set
// was added; raise them as the detector improves, never lower them.
//
// Do not tune the detector on these emails: fix what the misses point at,
// then add new examples to the tuning corpus (test/fixtures/mail_corpus/).
//
//   flutter test test/mail_corpus/mail_holdout_test.dart
//   MAIL_CORPUS_MISSES=1 flutter test test/mail_corpus/mail_holdout_test.dart
//   MAIL_CORPUS_FLOORS=1 flutter test test/mail_corpus/mail_holdout_test.dart
@Tags(['mail_corpus'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'mail_corpus.dart';

const holdoutDir = 'test/fixtures/mail_holdout';

void main() {
  final corpus = loadMailCorpus(dir: holdoutDir);

  test('held-out set is well formed and apart from the tuning corpus', () {
    expect(corpus.length, greaterThanOrEqualTo(150));
    final ids = corpus.map((m) => m.id).toSet();
    expect(ids.length, corpus.length, reason: 'ids are unique');
    expect(
      ids.intersection(loadMailCorpus().map((m) => m.id).toSet()),
      isEmpty,
      reason: 'no email is shared with the tuning corpus',
    );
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

  test('today\'s code path stays at or above its held-out floors', () {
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
    expect(belowThresholds(score, loadThresholds(dir: holdoutDir)), isEmpty);
  });
}
