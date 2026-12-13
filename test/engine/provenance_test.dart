import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/everything_found.dart';
import 'package:pulse/core/engine/provenance.dart';
import 'package:pulse/core/engine/user_edits.dart';

/// Where a detail came from and how sure Pulse is, in plain words (#340).
void main() {
  test('confidence reads in three plain steps', () {
    expect(surenessOf(1), Sureness.sure);
    expect(surenessOf(0.85), Sureness.sure);
    expect(surenessOf(0.7), Sureness.fairlySure);
    expect(surenessOf(0.5), Sureness.fairlySure);
    expect(surenessOf(0.25), Sureness.check);
    expect(Sureness.check.words, 'check this');
  });

  test('sources read in plain words, most trusted first, each once', () {
    expect(
      sourcesFromWires(['email', 'sms', 'notification', 'statement', 'x']),
      [FoundSource.statement, FoundSource.sms, FoundSource.email],
    );
    expect(sourcesPhrase([FoundSource.sms]), 'From a bank text');
    expect(
      sourcesPhrase([FoundSource.sms, FoundSource.email]),
      'From a bank text and an email',
    );
    expect(
      sourcesPhrase([
        FoundSource.statement,
        FoundSource.sms,
        FoundSource.email,
      ]),
      'From your statement, a bank text and an email',
    );
    expect(sourcesPhrase([FoundSource.wallet]), 'From a wallet tap');
    expect(sourcesPhrase([FoundSource.voice]), 'From what you said');
    expect(sourcesPhrase([FoundSource.imported]), 'From your import');
    expect(sourcesPhrase([FoundSource.manual]), 'Added by you');
    expect(sourcesPhrase(const []), isNull);
  });

  test('a detail line: source and sureness, or yours', () {
    expect(
      fieldOrigin(wires: ['sms'], confidence: 0.95).words,
      'From a bank text · sure',
    );
    expect(
      fieldOrigin(wires: ['email'], confidence: 0.25).words,
      'From an email · check this',
    );
    expect(
      fieldOrigin(wires: ['statement'], confidence: 0.7).words,
      'From your statement · fairly sure',
    );
    // No measure: the source alone.
    expect(fieldOrigin(wires: ['google_wallet']).words, 'From a wallet tap');
    // Typed by the person: never a guess.
    expect(
      fieldOrigin(wires: ['manual'], confidence: 0.25).words,
      'Added by you',
    );
    // Changed by the person: theirs, whatever detection thought.
    expect(
      fieldOrigin(wires: ['sms'], confidence: 0.25, byYou: true).words,
      'You set this',
    );
    // Nothing known and not theirs: say nothing rather than guess.
    expect(fieldOrigin(wires: ['salary_plan'], confidence: 1).words, isNull);
  });

  test('a series: more steady charges, surer', () {
    expect(
      surenessOf(seriesConfidence(occurrences: 4, fixed: true)),
      Sureness.sure,
    );
    expect(
      surenessOf(seriesConfidence(occurrences: 4, fixed: false)),
      Sureness.fairlySure,
    );
    expect(
      surenessOf(seriesConfidence(occurrences: 2, fixed: true)),
      Sureness.fairlySure,
    );
    expect(
      surenessOf(seriesConfidence(occurrences: 1, fixed: true)),
      Sureness.check,
    );
  });

  test(
    'a category the person picked is tagged as theirs, and can be untagged',
    () {
      final on = tagsWithCategoryByYou(['user_edited'], byYou: true);
      expect(on, ['user_edited', editedCategoryTag]);
      // Once only.
      expect(tagsWithCategoryByYou(on, byYou: true), on);
      expect(tagsWithCategoryByYou(on, byYou: false), ['user_edited']);
    },
  );
}
