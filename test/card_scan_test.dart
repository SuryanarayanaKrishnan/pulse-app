import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/card_scan.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/logos/bank_domains.dart';

// Synthetic card fronts only. PANs below are well-known test numbers.
CatalogCard _c(String id, String issuer, String name, String net) =>
    CatalogCard(
      id: id,
      issuer: issuer,
      name: name,
      network: net,
      annualFeeMinor: 0,
      minSalaryMinor: null,
      rewardStructure: const {},
      perks: const {},
    );

final _catalog = CardCatalog(
  version: 1,
  updatedOn: '2026-12-13',
  cards: [
    _c('enbd-skywards-infinite', 'Emirates NBD', 'Skywards Infinite', 'visa'),
    _c('enbd-skywards', 'Emirates NBD', 'Skywards', 'visa'),
    _c('mashreq-cashback', 'Mashreq', 'Cashback', 'mastercard'),
    _c('ei-cashback-plus', 'Emirates Islamic', 'Cashback Plus', 'visa'),
  ],
);

void main() {
  test('known card: issuer+product+network+last4 identified', () {
    final r = parseCardScan(
      'Emirates NBD Skywards Infinite VISA 4111 1111 1111 1111 '
      'VALID THRU 08/29 SYNTHETIC HOLDER',
      _catalog,
    );
    expect(r.catalogCard?.id, 'enbd-skywards-infinite');
    expect(r.network, 'visa');
    expect(r.last4, '1111');
    expect(r.confidence, greaterThan(0.8));
  });

  test('never returns PAN, CVV or cardholder name', () {
    final r = parseCardScan(
      'Mashreq Cashback Mastercard 5500 0055 5555 5559 CVV 123 '
      'SYNTHETIC HOLDER 01/28',
      _catalog,
    );
    final fields = [
      r.issuerGuess,
      r.productGuess,
      r.network,
      r.last4,
      r.catalogCard?.name,
    ].join(' ');
    expect(fields.contains('5500'), isFalse);
    expect(fields.contains('123'), isFalse);
    expect(fields.toLowerCase().contains('synthetic'), isFalse);
    expect(r.last4, '5559');
  });

  test('masked number gives last4 without a PAN', () {
    final r = parseCardScan(
      'Emirates Islamic Cashback Plus **** 4411 12/27',
      _catalog,
    );
    expect(r.catalogCard?.id, 'ei-cashback-plus');
    expect(r.last4, '4411');
  });

  test('unknown product: issuer guess only, no name leakage', () {
    final r = parseCardScan(
      'Mashreq Zebra Rewards SYNTHETIC HOLDER **** 9021 03/30',
      _catalog,
    );
    expect(r.known, isFalse);
    expect(r.issuerGuess, 'Mashreq');
    expect(r.productGuess, isNull);
    expect(r.confidence, lessThan(0.8));
  });

  test('unreadable scan: empty result, manual fallback', () {
    final r = parseCardScan('blurry photo', _catalog);
    expect(r.known, isFalse);
    expect(r.last4, isNull);
    expect(r.confidence, 0);
  });

  test('bank logo domain: correct per issuer, null fallback', () {
    expect(issuerLogoDomain('Emirates NBD'), 'emiratesnbd.com');
    // Same confirmed map as the bank logos on card and account rows.
    expect(issuerLogoDomain('Mashreq'), bankLogoDomain('Mashreq'));
    expect(issuerLogoDomain('Mashreq'), 'mashreq.com');
    expect(issuerLogoDomain('Unknown Bank'), isNull);
    expect(issuerLogoDomain(null), isNull);
    final r = parseCardScan('Mashreq Cashback **** 4411', _catalog);
    expect(r.logoDomain, 'mashreq.com');
  });

  test('duplicate needs issuer/catalogue + last4, not last4 alone', () {
    const existing = [
      (issuer: 'Mashreq', catalogId: 'mashreq-cashback', last4: '4411'),
    ];
    expect(
      isDuplicateCard(
        issuer: 'Mashreq',
        catalogId: null,
        last4: '4411',
        existing: existing,
      ),
      isTrue,
    );
    expect(
      isDuplicateCard(
        issuer: 'ADCB',
        catalogId: null,
        last4: '4411',
        existing: existing,
      ),
      isFalse,
    );
    expect(
      isDuplicateCard(
        issuer: 'Mashreq',
        catalogId: null,
        last4: null,
        existing: existing,
      ),
      isFalse,
    );
  });

  test('expiry and CVV are never read or returned', () {
    final r = parseCardScan(
      'Mashreq Cashback VALID THRU 08/29 CVV 321 4111 1111 1111 1111',
      _catalog,
    );
    final all = _everyString(r);
    expect(all, isNot(contains('08/29')));
    expect(all, isNot(contains('2029')));
    expect(all, isNot(contains('321')));
    expect(all, isNot(contains('4111 1111')));
    expect(all, isNot(contains('411111')));
  });

  test('a misread number (fails the checksum) gives no last 4', () {
    final r = parseCardScan('Mashreq Cashback 4111 1111 1111 1112', _catalog);
    expect(r.catalogCard?.id, 'mashreq-cashback');
    expect(r.last4, isNull, reason: 'wrong digits are worse than none');
  });

  test('whole words only: a name is never read as a bank or product', () {
    // "Olivia" contains "liv", "Fabian" contains "fab": neither is a bank.
    final r = parseCardScan('OLIVIA FABIAN SYNTHETIC **** 4411', _full);
    expect(r.issuerGuess, isNull);
    expect(r.known, isFalse);
  });

  test('two cards fit equally: no exact match, both offered', () {
    // Bank + tier printed, no network read: Visa Platinum and Mastercard
    // Platinum fit the same, so the user picks.
    final r = parseCardScan('Emirates NBD PLATINUM **** 1234', _full);
    expect(r.known, isFalse);
    expect(r.issuerGuess, 'Emirates NBD');
    final ids = r.alternatives.map((c) => c.id);
    expect(
      ids,
      containsAll(
        _ids(_full, 'Emirates NBD', const [
          'Visa Platinum',
          'Mastercard Platinum',
        ]),
      ),
    );
    expect(r.last4, '1234');
  });

  test('printed network settles the tie', () {
    final r = parseCardScan('Emirates NBD PLATINUM VISA **** 1234', _full);
    expect(r.catalogCard?.name, 'Visa Platinum');
    expect(r.network, 'visa');
    expect(
      r.alternatives.map((c) => c.name),
      isNot(contains('Mastercard Platinum')),
      reason: 'contradicts the printed network',
    );
  });

  test('real catalogue: exact matches from synthetic card fronts', () {
    const fronts = {
      'Emirates NBD\nSkywards\nInfinite\nVISA\n4111 1111 1111 1111\n'
          'SYNTHETIC HOLDER': (
        'Emirates NBD',
        'Skywards Infinite',
      ),
      'Emirates Islamic\nSkywards Infinite\nVISA': (
        'Emirates Islamic',
        'Skywards Infinite',
      ),
      'mashreq\naura world elite\nmastercard': ('Mashreq', 'Aura World Elite'),
      'mashreq\naura world\nmastercard': ('Mashreq', 'Aura World'),
      'FAB\nEtihad Guest\nSignature\nVISA': (
        'First Abu Dhabi Bank',
        'Etihad Guest Signature',
      ),
      'ADIB\nEtihad Guest\nPlatinum\nVISA': (
        'ADIB',
        'Etihad Guest Visa Platinum Card',
      ),
      'Dubai Islamic Bank SHAMS Infinite VISA': (
        'Dubai Islamic Bank',
        'SHAMS Infinite',
      ),
      'Standard Chartered\nX Card\nVISA': ('Standard Chartered', 'X Card'),
      'HSBC Live+ ': ('HSBC', 'Live+'),
      'Emirates Islamic Barca Cashback VISA': (
        'Emirates Islamic',
        'Barca Cashback (FC Barcelona)',
      ),
      'AMERICAN EXPRESS PLATINUM CREDIT CARD': (
        'American Express',
        'Platinum Credit Card',
      ),
    };
    for (final e in fronts.entries) {
      final r = parseCardScan(e.key, _full);
      expect(
        (r.catalogCard?.issuer, r.catalogCard?.name),
        e.value,
        reason: e.key,
      );
      expect(r.alternatives, isNot(contains(r.catalogCard)));
    }
  });

  test('bank name beats a network that is also an issuer', () {
    final r = parseCardScan('Emirates NBD Diners Club American Express', _full);
    expect(r.issuerGuess, 'Emirates NBD');
  });

  test('no bank read: closest product names offered, not exact', () {
    final r = parseCardScan('SKYWARDS INFINITE VISA', _full);
    expect(r.known, isFalse);
    expect(r.issuerGuess, isNull);
    expect(
      r.alternatives.map((c) => c.name),
      everyElement(contains('Skywards')),
    );
    expect(r.alternatives, isNotEmpty);
  });

  test('result type holds nothing but safe fields', () {
    // Synthetic front with everything a card front can carry.
    final r = parseCardScan(
      'Emirates NBD Skywards Infinite VISA 4111 1111 1111 1111 '
      'VALID THRU 08/29 SYNTHETIC HOLDER',
      _full,
    );
    final all = _everyString(r);
    expect(all, isNot(contains('411111')));
    expect(all.toLowerCase(), isNot(contains('synthetic')));
    expect(all.toLowerCase(), isNot(contains('holder')));
    expect(all, isNot(contains('08')));
  });
}

final CardCatalog _full = CardCatalog.fromJson(
  Map<String, Object?>.from(
    jsonDecode(File('assets/catalog/cards.json').readAsStringSync()) as Map,
  ),
);

List<String> _ids(CardCatalog c, String issuer, List<String> names) => [
  for (final k in c.cards)
    if (k.issuer == issuer && names.contains(k.name)) k.id,
];

/// Every string the result exposes, for leak checks.
String _everyString(CardScanResult r) => [
  r.issuerGuess,
  r.productGuess,
  r.network,
  r.last4,
  r.logoDomain,
  r.catalogCard?.id,
  r.catalogCard?.name,
  for (final a in r.alternatives) ...[a.id, a.name],
].whereType<String>().join(' ');
