// The JUDGE set in test/fixtures/mail_judge/ (#511): a third synthetic mail
// set, written without looking at the detector, the tuning corpus
// (test/fixtures/mail_corpus/) or the held-out set
// (test/fixtures/mail_holdout/). It exists to judge a detector change
// honestly, so it has no floors file and its scoring test does not run with
// the normal `flutter test`:
//
//   MAIL_JUDGE=1 flutter test test/mail_corpus/mail_judge_test.dart
//   MAIL_JUDGE=1 MAIL_CORPUS_MISSES=1 flutter test test/mail_corpus/mail_judge_test.dart
//
// Never tune the detector on these emails, and never copy them into the
// tuning corpus: once a fix is shaped by this set it can no longer judge it.
//
// Labels follow the corpus format. `date` is the day the money moved as the
// mail states it (the charge, order, refund or alert day; the invoice or
// statement date; for a renewal reminder, the day the reminder was sent).
// `due_date` is the payment due date of a bill or statement and the
// renewal day of a reminder. A bank alert's merchant is the shop on the
// card line; a statement's is the bank. Every name, amount and id is
// invented.
@Tags(['mail_corpus'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'mail_corpus.dart';

const judgeDir = 'test/fixtures/mail_judge';

void main() {
  final corpus = loadMailCorpus(dir: judgeDir);

  test('judge set is well formed and apart from the other sets', () {
    expect(corpus.length, greaterThanOrEqualTo(150));
    final ids = corpus.map((m) => m.id).toSet();
    expect(ids.length, corpus.length, reason: 'ids are unique');
    final others = {
      ...loadMailCorpus().map((m) => m.id),
      ...loadMailCorpus(dir: 'test/fixtures/mail_holdout').map((m) => m.id),
    };
    expect(
      ids.intersection(others),
      isEmpty,
      reason: 'no email is shared with the tuning or held-out sets',
    );
    expect(
      File('$judgeDir/thresholds.json').existsSync(),
      isFalse,
      reason: 'the judge set has no floors',
    );
    final negatives = corpus.where((m) => !m.expect.isTransaction).length;
    expect(negatives / corpus.length, inInclusiveRange(0.35, 0.40));
    for (final k in mailKinds) {
      expect(
        corpus.where((m) => m.expect.kind == k),
        isNotEmpty,
        reason: 'every kind has examples: $k',
      );
    }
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
      } else {
        expect(e.amountMinor, isNull, reason: '${m.id}: negative, no amount');
      }
      if (e.kind == 'renewal_reminder' || e.kind == 'statement') {
        expect(e.dueDate, isNotNull, reason: '${m.id}: due date');
      }
    }
  });

  test(
    'judge set: precision and recall per kind, extraction accuracy',
    () {
      final score = scoreCorpus(corpus, currentPipelineClassifier);
      // ignore: avoid_print
      print(score.report());
      if (Platform.environment['MAIL_CORPUS_MISSES'] == '1') {
        // ignore: avoid_print
        print(score.missReport());
      }
      expect(score.total, corpus.length);
    },
    skip: Platform.environment['MAIL_JUDGE'] == '1'
        ? false
        : 'judge set: run on demand',
  );
}
