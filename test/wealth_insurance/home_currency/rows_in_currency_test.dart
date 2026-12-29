import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/fx_rows.dart';

final _at = DateTime.utc(2026, 12, 1, 8);

TxRow _row(String id, int minor, String ccy, {List<String> tags = const []}) =>
    TxRow(
      id: id,
      accountId: 'acc',
      amountMinor: minor,
      currency: ccy,
      direction: 'debit',
      postedAt: _at,
      source: 'manual',
      excludeFromBudget: false,
      tags: jsonEncode(tags),
      sources: '[]',
      statementLocked: false,
      reviewed: true,
      createdAt: _at,
      owner: 'me',
      isPrivate: false,
    );

PriceQuote _fx(String ccy, double aedPerUnit) =>
    PriceQuote(symbol: 'FX_${ccy}_AED', price: aedPerUnit, fetchedAt: _at);

/// Synthetic rows across currencies, with and without a billed-AED tag.
List<TxRow> _fixtures() {
  const ccys = ['AED', 'USD', 'INR', 'EUR', 'GBP', 'JPY', 'aed'];
  final out = <TxRow>[];
  var i = 0;
  for (final c in ccys) {
    for (final minor in [0, 1, 99, 1050, 123456, 987654321]) {
      out.add(_row('r${i++}', minor, c, tags: const ['groceries']));
      out.add(
        _row(
          'r${i++}',
          minor,
          c,
          tags: ['aed_billed:${minor * 3 + 7}', 'travel'],
        ),
      );
    }
  }
  return out;
}

/// The pre-#577 rowInAed, copied verbatim, to prove the wrapper is unchanged.
TxRow _legacyRowInAed(TxRow t, PriceBook book) {
  if (t.currency == 'AED') return t;
  final billed = RegExp(r'"aed_billed:(\d+)"').firstMatch(t.tags);
  final int? aed;
  final bool exact;
  if (billed != null) {
    aed = int.parse(billed.group(1)!);
    exact = true;
  } else {
    final rate = book.fx(t.currency);
    aed = rate == null ? null : (t.amountMinor * rate).round();
    exact = false;
  }
  if (aed == null) return t;
  final tags = (jsonDecode(t.tags) as List).cast<Object?>();
  return t.copyWith(
    amountMinor: aed,
    currency: 'AED',
    tags: jsonEncode([
      ...tags,
      'fx:${t.currency}:${t.amountMinor}:${exact ? 'exact' : 'approx'}',
    ]),
  );
}

void main() {
  final books = {
    'bundled': bundledPriceBook(),
    'live': PriceBook([_fx('INR', 0.0441), _fx('EUR', 4.01)]),
    'empty': PriceBook([]),
  };

  for (final MapEntry(key: name, value: book) in books.entries) {
    test('to AED matches rowInAed and the old code for every fixture '
        '($name book)', () {
      for (final t in _fixtures()) {
        final viaNew = rowInCurrency(t, 'AED', book);
        expect(viaNew, rowInAed(t, book), reason: t.id);
        expect(viaNew, _legacyRowInAed(t, book), reason: t.id);
      }
    });

    test('rowsInCurrency to AED matches rowsInAed ($name book)', () {
      final rows = _fixtures();
      for (final only in [false, true]) {
        expect(
          rowsInCurrency(rows, 'AED', book, onlyTarget: only),
          rowsInAed(rows, book, onlyAed: only),
        );
      }
    });
  }

  test('all rows already in the target come back as the same list', () {
    final rows = [_row('a', 100, 'INR'), _row('b', 200, 'INR')];
    expect(identical(rowsInCurrency(rows, 'INR', null), rows), isTrue);
    final aed = [_row('c', 100, 'AED')];
    expect(identical(rowsInAed(aed, null), aed), isTrue);
  });

  group('INR target', () {
    final book = PriceBook([_fx('INR', 0.04), _fx('EUR', 4.0)]);

    test('an AED row converts with the cross rate, marked approximate', () {
      final r = rowInCurrency(_row('a', 10000, 'AED'), 'INR', book);
      expect(r.currency, 'INR');
      expect(r.amountMinor, 250000); // AED 100 = ₹2,500
      expect(jsonDecode(r.tags), contains('fx:AED:10000:approx'));
    });

    test('a billed AED tag is crossed to INR and marked approximate', () {
      // USD 10 billed as AED 37.00: the billed AED is the base, not USD.
      final t = _row('b', 1000, 'USD', tags: const ['aed_billed:3700']);
      final r = rowInCurrency(t, 'INR', book);
      expect(r.currency, 'INR');
      expect(r.amountMinor, 92500); // 3700 fils / 0.04
      final tags = (jsonDecode(r.tags) as List).cast<String>();
      expect(tags, contains('fx:USD:1000:approx'));
      expect(tags, contains('aed_billed:3700'), reason: 'kept');
      expect(tags.where((x) => x.endsWith(':exact')), isEmpty);
    });

    test('the same billed row to AED is exact', () {
      final t = _row('b', 1000, 'USD', tags: const ['aed_billed:3700']);
      final r = rowInCurrency(t, 'AED', book);
      expect(r.amountMinor, 3700);
      expect(jsonDecode(r.tags), contains('fx:USD:1000:exact'));
    });

    test('a foreign row without a billed tag crosses through AED', () {
      final r = rowInCurrency(_row('c', 1000, 'EUR'), 'INR', book);
      expect(r.amountMinor, 100000); // EUR 10 = AED 40 = ₹1,000
      expect(jsonDecode(r.tags), contains('fx:EUR:1000:approx'));
    });

    test('an INR row is untouched', () {
      final t = _row('d', 5000, 'INR');
      expect(identical(rowInCurrency(t, 'INR', book), t), isTrue);
    });

    test('no rate keeps the row as it was; onlyTarget drops it', () {
      final jpy = _row('e', 500, 'JPY');
      expect(rowInCurrency(jpy, 'INR', book), jpy);
      final rows = [jpy, _row('f', 100, 'AED')];
      final kept = rowsInCurrency(rows, 'INR', book, onlyTarget: true);
      expect(kept.map((r) => r.id), ['f']);
      expect(rowsInCurrency(rows, 'INR', book).map((r) => r.id), ['e', 'f']);
    });

    test('an INR book with no INR rate leaves AED rows in AED', () {
      final noInr = PriceBook([_fx('EUR', 4.0)]);
      final t = _row('g', 100, 'AED');
      expect(rowInCurrency(t, 'INR', noInr), t);
    });

    test('totals in INR equal the sum of the converted parts', () {
      final rows = [
        _row('a', 10000, 'AED'),
        _row('b', 1000, 'USD', tags: const ['aed_billed:3700']),
        _row('c', 50000, 'INR'),
        _row('d', 1000, 'EUR'),
      ];
      final inr = rowsInCurrency(rows, 'INR', book, onlyTarget: true);
      final total = inr.fold<int>(0, (s, r) => s + r.amountMinor);
      expect(total, 250000 + 92500 + 50000 + 100000);
    });
  });
}
