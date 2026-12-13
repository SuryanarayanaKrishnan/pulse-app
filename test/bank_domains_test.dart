import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/logos/bank_domains.dart';

void main() {
  test('known UAE issuers resolve to their official domains', () {
    expect(bankLogoDomain('Emirates NBD'), 'emiratesnbd.com');
    expect(bankLogoDomain('Emirates Islamic'), 'emiratesislamic.ae');
    expect(bankLogoDomain('Mashreq'), 'mashreq.com');
    expect(bankLogoDomain('ADCB'), 'adcb.com');
    expect(bankLogoDomain('First Abu Dhabi Bank'), 'bankfab.com');
    expect(bankLogoDomain('Sharjah Islamic Bank'), 'sib.ae');
    expect(bankLogoDomain('Al Hilal Bank'), 'alhilalbank.ae');
    expect(bankLogoDomain('Wio'), 'wio.io');
    expect(bankLogoDomain('Tabby'), 'tabby.ai');
    expect(bankLogoDomain('Dubai First'), 'dubaifirst.com');
    expect(bankLogoDomain('Al Masraf'), 'almasraf.ae');
    expect(bankLogoDomain('Mawarid'), 'mawarid.ae');
    expect(bankLogoDomain('NBF'), 'nbf.ae');
    expect(bankLogoDomain('National Bank of Umm Al Quwain'), 'nbq.ae');
    expect(bankLogoDomain('Invest Bank'), 'investbank.ae');
    expect(bankLogoDomain('Ruya Bank'), 'ruya.ae');
    // No verified domain: monogram, never a wrong logo.
    expect(bankLogoDomain('Deem Finance'), isNull);
  });

  test('card labels resolve by longest issuer prefix, unknown falls back', () {
    expect(bankLogoDomain('Emirates NBD Skywards Infinite'), 'emiratesnbd.com');
    expect(bankLogoDomain('Mashreq Neo Cashback'), 'mashreq.com');
    expect(bankLogoDomain('Some Unknown Bank'), isNull);
    expect(bankLogoDomain(''), isNull);
  });

  test('most catalog cards belong to an issuer with a confirmed domain', () {
    final catalog = CardCatalog.fromJson(
      jsonDecode(File('assets/catalog/cards.json').readAsStringSync())
          as Map<String, Object?>,
    );
    final covered = catalog.cards
        .where((c) => bankLogoDomain(c.issuer) != null)
        .length;
    // Unconfirmed issuers keep the monogram rather than risk a wrong logo.
    expect(covered, greaterThan(catalog.cards.length * 0.95));
  });
}
