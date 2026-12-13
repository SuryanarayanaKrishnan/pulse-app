import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/card_scan.dart';
import 'package:pulse/core/engine/catalog.dart';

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
final _now = DateTime(2026, 12, 13);

void main() {
  test('known card: issuer+product+network+last4+expiry identified', () {
    final r = parseCardScan(
      'Emirates NBD Skywards Infinite VISA 4111 1111 1111 1111 '
      'VALID THRU 08/29 SYNTHETIC HOLDER',
      _catalog,
      now: _now,
    );
    expect(r.catalogCard?.id, 'enbd-skywards-infinite');
    expect(r.network, 'visa');
    expect(r.last4, '1111');
    expect(r.expiryMonth, 8);
    expect(r.expiryYear, 2029);
    expect(r.confidence, greaterThan(0.8));
  });

  test('never returns PAN, CVV or cardholder name', () {
    final r = parseCardScan(
      'Mashreq Cashback Mastercard 5500 0055 5555 5559 CVV 123 '
      'SYNTHETIC HOLDER 01/28',
      _catalog,
      now: _now,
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
      now: _now,
    );
    expect(r.catalogCard?.id, 'ei-cashback-plus');
    expect(r.last4, '4411');
  });

  test('unknown product: issuer guess only, no name leakage', () {
    final r = parseCardScan(
      'Mashreq Zebra Rewards SYNTHETIC HOLDER **** 9021 03/30',
      _catalog,
      now: _now,
    );
    expect(r.known, isFalse);
    expect(r.issuerGuess, 'Mashreq');
    expect(r.productGuess, isNull);
    expect(r.confidence, lessThan(0.8));
  });

  test('unreadable scan: empty result, manual fallback', () {
    final r = parseCardScan('blurry photo', _catalog, now: _now);
    expect(r.known, isFalse);
    expect(r.last4, isNull);
    expect(r.confidence, 0);
  });

  test('past expiry is not accepted', () {
    final r = parseCardScan(
      'Mashreq Cashback **** 4411 01/20',
      _catalog,
      now: _now,
    );
    expect(r.expiryYear, isNull);
  });

  test('bank logo domain: correct per issuer, null fallback', () {
    expect(issuerLogoDomain('Emirates NBD'), 'emiratesnbd.com');
    expect(issuerLogoDomain('Mashreq'), 'mashreqbank.com');
    expect(issuerLogoDomain('Unknown Bank'), isNull);
    expect(issuerLogoDomain(null), isNull);
    final r = parseCardScan('Mashreq Cashback **** 4411', _catalog, now: _now);
    expect(r.logoDomain, 'mashreqbank.com');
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
}
