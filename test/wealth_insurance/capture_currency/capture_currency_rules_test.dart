import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/currency/capture_currency.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// #580: which currency a capture books in. Named wins; a known bank's own
/// currency next; the home currency only for an amount with no currency.
/// Synthetic data only.
void main() {
  group('captureCurrency', () {
    test('a named currency is kept, whatever the home currency', () {
      expect(captureCurrency(stated: 'usd', home: 'INR'), 'USD');
      expect(captureCurrency(stated: 'AED', home: 'INR'), 'AED');
      expect(
        captureCurrency(stated: 'INR', institution: 'enbd', home: 'AED'),
        'INR',
      );
    });

    test('a UAE bank books AED even with INR at home', () {
      expect(captureCurrency(institution: 'enbd', home: 'INR'), 'AED');
      expect(captureCurrency(institution: 'Emirates NBD', home: 'INR'), 'AED');
      expect(bankCurrencyFor(institution: 'adcb'), 'AED');
    });

    test('an Indian bank books INR even with AED at home', () {
      expect(captureCurrency(institution: 'HDFC Bank', home: 'AED'), 'INR');
      expect(captureCurrency(institution: 'icici', home: 'AED'), 'INR');
      expect(captureCurrency(sender: 'VM-HDFCBK', home: 'AED'), 'INR');
      expect(captureCurrency(sender: 'AD-SBIINB-S', home: 'AED'), 'INR');
      expect(bankCurrencyFor(sender: 'AXISBK'), 'INR');
    });

    test('nothing known: the home currency', () {
      expect(captureCurrency(home: 'INR'), 'INR');
      expect(captureCurrency(home: 'AED'), 'AED');
      expect(captureCurrency(institution: 'Corner Shop', home: 'inr'), 'INR');
      expect(bankCurrencyFor(), isNull);
      expect(bankCurrencyFor(sender: 'SHOPX'), isNull);
    });
  });

  group('IngestFields', () {
    test('no currency stays unnamed through the queue', () {
      final f = IngestFields.fromJson({'amount_minor': 5000});
      expect(f!.statedCurrency, isNull);
      expect(f.toJson().containsKey('currency'), isFalse);
      expect(IngestFields.fromJson(f.toJson())!.statedCurrency, isNull);
      // Older callers still read AED.
      expect(f.currency, 'AED');
    });

    test('a named currency round-trips upper-cased', () {
      final f = IngestFields.fromJson({
        'amount_minor': 5000,
        'currency': 'inr',
      });
      expect(f!.statedCurrency, 'INR');
      expect(f.toJson()['currency'], 'INR');
    });
  });

  group('Apple Pay Shortcut', () {
    final now = DateTime.utc(2026, 12, 20, 8);
    Uri link(Map<String, String> q) =>
        Uri(scheme: 'pulse', host: 'ingest', queryParameters: q);

    test('no currency: the fallback, marked unnamed, left to the pipeline', () {
      final tx = ShortcutTransaction.tryParse(
        link({'amount': '500', 'merchant': 'Chai Stall'}),
        now: now,
        fallbackCurrency: 'INR',
      )!;
      expect(tx.currency, 'INR');
      expect(tx.currencyStated, isFalse);
      final fields = (tx.toPending(now).payload['fields'] as Map)
          .cast<String, Object?>();
      expect(fields.containsKey('currency'), isFalse);
      expect(fields['amount_minor'], 50000);
    });

    test('no currency, no fallback given: AED as before', () {
      final tx = ShortcutTransaction.tryParse(
        link({'amount': '45.50', 'merchant': 'Cafe'}),
        now: now,
      )!;
      expect(tx.currency, 'AED');
      expect(tx.currencyStated, isFalse);
    });

    test('the id of a link with no currency does not depend on the home', () {
      final q = {'amount': '45', 'merchant': 'Cafe', 'ts': '1766217600'};
      final a = ShortcutTransaction.tryParse(link(q))!;
      final i = ShortcutTransaction.tryParse(link(q), fallbackCurrency: 'INR')!;
      expect(i.externalId, a.externalId);
    });

    test('a named currency is kept and sent', () {
      for (final q in [
        {'amount': '45', 'currency': 'AED'},
        {'amount': 'AED 45'},
        {'amount': '45', 'currency': 'dirhams'},
      ]) {
        final tx = ShortcutTransaction.tryParse(
          link({...q, 'merchant': 'Cafe'}),
          fallbackCurrency: 'INR',
        )!;
        expect(tx.currency, 'AED', reason: '$q');
        expect(tx.currencyStated, isTrue);
        final fields = tx.toPending(now).payload['fields'] as Map;
        expect(fields['currency'], 'AED');
      }
    });

    test('rupees, Rs and the rupee sign read as INR', () {
      for (final amount in ['₹500', 'Rs. 500', 'Rs 500', '500 rupees']) {
        final tx = ShortcutTransaction.tryParse(
          link({'amount': amount, 'merchant': 'Shop'}),
        )!;
        expect(tx.currency, 'INR', reason: amount);
        expect(tx.amountMinor, 50000, reason: amount);
      }
      expect(ShortcutTransaction.normaliseCurrency('rupees'), 'INR');
      expect(ShortcutTransaction.normaliseCurrency('Rs'), 'INR');
    });

    test('Wallet text in rupees, and labelled text with no currency', () {
      final t = ShortcutTransaction.fromWalletText(
        'Apple Pay\n₹1,250.00 at Corner Bakery',
        now: now,
        fallbackCurrency: 'AED',
      )!;
      expect(t.currency, 'INR');
      expect(t.amountMinor, 125000);
      final l = ShortcutTransaction.fromWalletText(
        'Merchant: Corner Bakery\nAmount: 80',
        now: now,
        fallbackCurrency: 'INR',
      )!;
      expect(l.currency, 'INR');
      expect(l.currencyStated, isFalse);
    });
  });

  group('voice', () {
    test(
      '"spent 500 on lunch" with INR at home is ₹500, saved straight away',
      () {
        final d = parseVoiceEntry('spent 500 on lunch', homeCurrency: 'INR');
        expect(d.amount, 500);
        expect(d.currency, 'INR');
        expect(d.ready, isTrue);
      },
    );

    test('rupees, rs, ₹ and inr are ready with INR at home', () {
      for (final s in [
        '500 rupees at chai point',
        'rs 500 at chai point',
        '₹500 at chai point',
        '500 inr at chai point',
      ]) {
        final d = parseVoiceEntry(s, homeCurrency: 'INR');
        expect(d.currency, 'INR', reason: s);
        expect(d.amount, 500, reason: s);
        expect(d.ready, isTrue, reason: s);
      }
    });

    // #633 (owner, Dec 23): AED and INR said out loud are saved as said.
    test('dirhams with INR at home: kept as AED, saved straight away', () {
      for (final s in ['50 dirhams at carrefour', '50 aed at carrefour']) {
        final d = parseVoiceEntry(s, homeCurrency: 'INR');
        expect(d.currency, 'AED', reason: s);
        expect(d.ready, isTrue, reason: s);
      }
      // A split said in another currency still gets a look first: splits
      // are kept in the home currency.
      expect(
        parseVoiceEntry(
          '100 dirhams at carrefour split with kp',
          homeCurrency: 'INR',
          knownPeople: const ['KP'],
        ).ready,
        isFalse,
      );
      // Any other currency still opens the form.
      expect(
        parseVoiceEntry('20 dollars at amazon', homeCurrency: 'INR').ready,
        isFalse,
      );
    });

    test('AED at home: as before', () {
      final plain = parseVoiceEntry('spent 50 on lunch');
      expect(plain.currency, 'AED');
      expect(plain.ready, isTrue);
      expect(parseVoiceEntry('50 dirhams at carrefour').ready, isTrue);
      expect(parseVoiceEntry('50 aed at carrefour').ready, isTrue);
      // #633: rupees said with AED at home are kept as rupees.
      final rupees = parseVoiceEntry('500 rupees at chai point');
      expect(rupees.currency, 'INR');
      expect(rupees.ready, isTrue);
    });

    test('several payments in one sentence follow the home currency', () {
      final many = parseVoiceEntries(
        '200 at chai point and 300 at book store',
        homeCurrency: 'INR',
      );
      expect(many, hasLength(2));
      expect(many.every((d) => d.currency == 'INR' && d.ready), isTrue);
    });
  });

  group('SMS read by the on-device model', () {
    ModelReading reading({String? currency}) => ModelReading(
      isTransaction: true,
      amount: '500.00',
      currency: currency,
      direction: 'debit',
      merchant: 'CHAI POINT',
      last4: '4321',
    );

    test('"Rs." in the text: the model may say Rs or INR', () {
      const text =
          'Rs. 500.00 spent on your card XX4321 at CHAI POINT on 20-12-26.';
      for (final c in ['Rs', 'RS.', 'INR', '₹']) {
        final p = validateReading(reading(currency: c), text);
        expect(p?.currency, 'INR', reason: c);
      }
    });

    test('no currency in the text: the bank\'s own currency', () {
      const text =
          'A purchase of 500.00 was made on card XX4321 at CHAI POINT.';
      expect(
        validateReading(reading(), text, sender: 'VM-HDFCBK')?.currency,
        'INR',
      );
      expect(
        validateReading(reading(), text, institution: 'enbd')?.currency,
        'AED',
      );
      expect(
        validateReading(reading(), text),
        isNull,
        reason: 'unknown bank, no currency: not trusted',
      );
      expect(
        validateReading(reading(currency: 'INR'), text, institution: 'enbd'),
        isNull,
        reason: 'a UAE bank\'s text is not in rupees',
      );
    });

    test('a text that names another currency is never the bank\'s', () {
      const text = 'USD 500.00 spent on card XX4321 at CHAI POINT.';
      expect(validateReading(reading(), text, sender: 'VM-HDFCBK'), isNull);
    });
  });
}
