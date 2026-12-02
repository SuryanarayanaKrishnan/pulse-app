import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/freshness.dart';

void main() {
  final now = DateTime(2026, 12, 1);
  const bank = 'https://www.mashreq.com/en/uae/neo/cards';

  FactFreshness f({String? url = bank, DateTime? on, SourceStatus? status}) =>
      factFreshness(
        issuer: 'Mashreq',
        sourceUrl: url,
        checkedOn: on,
        now: now,
        status: status,
      );

  test('bank source read recently says where and how long ago', () {
    final r = f(on: DateTime(2026, 11, 28));
    expect(r.label, 'Verified from Mashreq site, 3 days ago');
    expect(r.level, FreshnessLevel.fresh);
    expect(r.detail, isNull);
  });

  test('today and yesterday read naturally', () {
    expect(f(on: now).label, 'Verified from Mashreq site, today');
    expect(
      f(on: DateTime(2026, 11, 30)).label,
      'Verified from Mashreq site, yesterday',
    );
  });

  test('an old check is flagged, never hidden', () {
    final r = f(on: DateTime(2026, 9, 1));
    expect(r.level, FreshnessLevel.aging);
    expect(r.label, 'Verified from Mashreq site, 3 months ago');
    expect(r.detail, isNotNull);
  });

  test('a changed bank page needs a re-check even when the date is recent', () {
    final r = f(
      on: DateTime(2026, 11, 28),
      status: const SourceStatus(status: 'changed'),
    );
    expect(r.level, FreshnessLevel.needsCheck);
    expect(r.detail, contains('updated its page'));
  });

  test('an unreadable bank page is mentioned', () {
    final r = f(
      on: DateTime(2026, 11, 28),
      status: const SourceStatus(status: 'unreadable'),
    );
    expect(r.level, FreshnessLevel.aging);
    expect(r.detail, contains('could not re-read'));
  });

  test('a bank that blocks our checks asks for a manual check', () {
    final r = f(
      on: DateTime(2026, 11, 28),
      status: const SourceStatus(status: 'blocked'),
    );
    expect(r.level, FreshnessLevel.needsCheck);
    expect(r.detail, contains('blocks our automatic checks'));
  });

  test('no source or no date is unverified', () {
    expect(
      f(url: null, on: DateTime(2026, 11, 28)).level,
      FreshnessLevel.unverified,
    );
    expect(f(on: null).label, 'Not verified yet');
  });

  test('a comparison site is never labelled as the bank', () {
    final r = f(
      url: 'https://kredit.ae/credit-cards/x',
      on: DateTime(2026, 11, 28),
    );
    expect(r.level, FreshnessLevel.unverified);
    expect(r.label, isNot(contains('Verified from')));
  });

  test('pack parsing skips malformed entries', () {
    final m = sourceStatusFromPack({
      'version': 1,
      'cards': {
        'a': {
          'status': 'changed',
          'read_on': '2026-11-29',
          'changed_on': '2026-11-29',
        },
        'b': 'junk',
        'c': {'status': 'ok'},
      },
    });
    expect(m.keys, containsAll(['a', 'c']));
    expect(m.containsKey('b'), isFalse);
    expect(m['a']!.readOn, DateTime(2026, 11, 29));
    expect(sourceStatusFromPack(null), isEmpty);
  });

  group('combos', () {
    const src = ['https://www.mastercard.com/news/x'];
    test('says when it was confirmed and from where', () {
      final r = comboFreshness(
        lastConfirmed: DateTime(2026, 11, 28),
        sourceUrls: src,
        now: now,
      );
      expect(r.label, 'Confirmed 3 days ago from mastercard.com');
      expect(r.level, FreshnessLevel.fresh);
    });

    test('a changed bank page on one of its cards flags it', () {
      final r = comboFreshness(
        lastConfirmed: DateTime(2026, 11, 28),
        sourceUrls: src,
        now: now,
        cardStatuses: const [
          null,
          SourceStatus(status: 'changed'),
        ],
      );
      expect(r.level, FreshnessLevel.needsCheck);
    });

    test('old or unsourced combos are never shown as fresh', () {
      expect(
        comboFreshness(
          lastConfirmed: DateTime(2026, 8, 1),
          sourceUrls: src,
          now: now,
        ).level,
        FreshnessLevel.aging,
      );
      expect(
        comboFreshness(
          lastConfirmed: null,
          sourceUrls: const [],
          now: now,
        ).level,
        FreshnessLevel.unverified,
      );
    });
  });
}
