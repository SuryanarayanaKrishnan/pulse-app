import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/bugreport/redactor.dart';

final _digit = RegExp(r'\p{Nd}', unicode: true);

/// Digits that are allowed to survive: `.dart:line:col` and a leading `#n`.
String _withoutKept(String s) => s
    .replaceAll(RegExp(r'\.dart:\d+(?::\d+)?'), '.dart')
    .replaceAll(RegExp(r'^#\d+', multiLine: true), '#');

void main() {
  group('known shapes', () {
    final cases = <String, String>{
      'paid AED 1,234.50 at Spinneys': 'amount',
      'total 99.99 AED': 'amount',
      r'charged $12.40': 'amount',
      'sara.m@example.ae failed': 'email',
      'call +971 50 123 4567 now': 'phone',
      'call 0501234567 now': 'phone',
      'to AE070331234567890123456': 'iban',
      'GB29 NWBK 6016 1331 9268 19': 'iban',
      'account: 1234567890': 'redacted',
      'merchant: Carrefour City, ok': 'redacted',
      '{"merchant": "Talabat", "n": 3}': 'text',
      "FormatException: bad value 'Dad birthday gift'": 'text',
      'see https://x.test/p?token=abc': 'link',
      'amount=450 note=Rent for Sara': 'redacted',
      'balance: AED 25,000': 'redacted',
    };
    cases.forEach((input, marker) {
      test(input, () {
        final out = Redactor.redact(input);
        expect(out, contains(marker));
        expect(out, isNot(matches(_digit)), reason: out);
        for (final secret in [
          'Carrefour',
          'Talabat',
          'example.ae',
          'Rent for Sara',
          'Dad birthday',
          'abc',
        ]) {
          expect(out, isNot(contains(secret)), reason: out);
        }
      });
    });

    test('keeps stack frame positions, drops other digits', () {
      const frame = '#3      _MyState.build (package:pulse/a/b.dart:120:17)';
      final out = Redactor.redact(frame);
      expect(out, contains('b.dart:120:17'));
      expect(out, startsWith('#3 '));
    });

    test('arabic-indic digits go too', () {
      expect(Redactor.redact('رصيد ١٢٣٤٥'), isNot(matches(_digit)));
    });

    test('literal terms are removed', () {
      final out = Redactor.redactWith('opened Mashreq Neo card for Fatima', [
        'mashreq neo',
        'Fatima',
      ]);
      expect(out, isNot(contains('Fatima')));
      expect(out.toLowerCase(), isNot(contains('mashreq')));
    });

    test('plain log text passes through', () {
      expect(Redactor.redact('route /home'), 'route /home');
      expect(Redactor.redact('bug_report_opened'), 'bug_report_opened');
    });
  });

  group('fuzz', () {
    const words = [
      'Spinneys',
      'Sara',
      'Al Mansoori',
      'AED',
      'USD',
      r'$',
      'merchant',
      'note',
      'amount:',
      'iban=',
      'AE07',
      'GB82',
      'WEST',
      'x@y.ae',
      'a.b+c@mail.example.com',
      '+971',
      '050',
      '1,234.50',
      '99',
      '١٢٣',
      'Dhs',
      '12/05',
      '"quoted"',
      "'single'",
      'https://a.b/c?d=1',
      '#4',
      'file.dart:12:3',
      '\n',
      '  ',
      'Rent',
      'Netflix',
    ];

    String randomLine(Random r) {
      final b = StringBuffer();
      for (var i = 0, n = r.nextInt(12) + 1; i < n; i++) {
        switch (r.nextInt(4)) {
          case 0:
            b.write(words[r.nextInt(words.length)]);
          case 1:
            b.write(
              List.generate(r.nextInt(14) + 1, (_) => r.nextInt(10)).join(),
            );
          case 2:
            b.write(
              String.fromCharCodes(
                List.generate(r.nextInt(8) + 1, (_) => 32 + r.nextInt(95)),
              ),
            );
          default:
            b.write(' ');
        }
        if (r.nextBool()) b.write(' ');
      }
      return b.toString();
    }

    test('no digits, emails or phone-length runs survive; idempotent', () {
      final r = Random(42);
      for (var i = 0; i < 3000; i++) {
        final input = randomLine(r);
        final out = Redactor.redact(input);
        expect(
          _withoutKept(out),
          isNot(matches(_digit)),
          reason: 'in: $input\nout: $out',
        );
        expect(
          out,
          isNot(matches(RegExp(r'[\w.+\-]+@[\w\-]+\.\w+'))),
          reason: 'in: $input\nout: $out',
        );
        expect(Redactor.redact(out), out, reason: 'idempotent for: $input');
      }
    });

    test('field values and known names never survive', () {
      final r = Random(7);
      const fields = [
        'merchant',
        'name',
        'note',
        'amount',
        'iban',
        'contact',
        'balance',
      ];
      for (var i = 0; i < 500; i++) {
        final secret =
            'Zq${r.nextInt(900000)}Xy${String.fromCharCode(97 + r.nextInt(26))}';
        final f = fields[r.nextInt(fields.length)];
        final input = switch (r.nextInt(3)) {
          0 => 'evt $f: $secret, done',
          1 => 'evt $f=$secret, done',
          _ => 'evt {"$f":"$secret"} done',
        };
        final out = Redactor.redact(input);
        expect(out, isNot(contains(secret)), reason: out);
        expect(out, isNot(contains('Zq')), reason: out);
      }
    });
  });

  group('redactNote', () {
    test('the report example loses the amount, merchant and card digits', () {
      final out = Redactor.redactNote(
        'AED 123 at Carrefour card 1234',
        terms: const ['Carrefour'],
      );
      expect(out, '[amount] at [text] card #');
    });

    test('known names go as whole words only, any case', () {
      final out = Redactor.redactNote(
        'ACE hardware charge, not the place I asked about at ace',
        terms: const ['Ace', 'go'],
      );
      expect(
        out,
        '[text] hardware charge, not the place I asked about at [text]',
      );
    });

    test('apostrophes inside words survive; real quotes still go', () {
      expect(
        Redactor.redactNote(
          "It's wrong, the app said 'Sara gift' and didn't save",
        ),
        "It's wrong, the app said [text] and didn't save",
      );
    });

    test('a known name with a possessive still goes', () {
      expect(
        Redactor.redactNote(
          "Carrefour's total is off",
          terms: const ['Carrefour'],
        ),
        "[text]'s total is off",
      );
    });

    test('running it twice changes nothing', () {
      const inputs = [
        'AED 1,234.50 at Spinneys. Card 4321, call +971 50 123 4567',
        "Can't open sara@example.ae's statement",
      ];
      for (final i in inputs) {
        final once = Redactor.redactNote(i, terms: const ['Spinneys']);
        expect(Redactor.redactNote(once, terms: const ['Spinneys']), once);
        expect(once, isNot(matches(_digit)), reason: once);
      }
    });
  });

  group('wider field names and free text', () {
    test('camelCase and snake_case field names lose their values', () {
      for (final line in [
        'parsed merchantRaw: Sample Grocer Deira, ok',
        'payeeName=Sample Payee',
        'payee_name: Sample Payee',
        'senderAddress: alerts at sample bank',
        'MERCHANT_NAME=Sample Grocer',
        'merchantraw: Sample Grocer',
      ]) {
        final out = Redactor.redact(line);
        expect(out, contains('[redacted]'), reason: out);
        expect(out, isNot(contains('Sample')), reason: out);
      }
    });

    test('mail and policy fields lose their values', () {
      for (final f in [
        'sender',
        'bank',
        'subject',
        'from',
        'policy',
        'folio',
      ]) {
        final out = Redactor.redact('read $f: Sample Value Here, next');
        expect(out, 'read $f: [redacted], next');
      }
    });

    test('a harmless field before a sensitive one does not hide it', () {
      expect(
        Redactor.redact('type=sms note=Sample gift'),
        'type=sms note=[redacted]',
      );
    });

    test('shop names written in capitals go', () {
      expect(
        Redactor.redact('no rule for SAMPLE GROCER DEIRA yet'),
        'no rule for [text] yet',
      );
      expect(
        Redactor.redact("unknown AL SAMPLE & SONS L.L.C at 9"),
        'unknown [text] at #',
      );
    });

    test('references that mix letters and digits go whole', () {
      for (final r in ['X24123ABC9', 'TXN8A7B9C', 'ABCDE1234F', 'POL2024XY7']) {
        final out = Redactor.redact('ref $r failed');
        expect(out, 'ref [ref] failed', reason: r);
      }
    });

    test('error types, routes and stack frames stay readable', () {
      expect(
        Redactor.redact('FormatException: bad input'),
        'FormatException: bad input',
      );
      expect(Redactor.redact('route /settings/help'), 'route /settings/help');
      const frame =
          '#3      _State.build (package:pulse/features/notes/note_row.dart:120:17)';
      expect(Redactor.redact(frame), frame);
    });

    test('all of it is idempotent', () {
      for (final line in [
        'merchantRaw: Sample, ref FT24123ABC9 at SAMPLE GROCER',
        'payee_name=Sample from: alerts subject: Your SAMPLE BANK statement',
      ]) {
        final once = Redactor.redact(line);
        expect(Redactor.redact(once), once, reason: once);
      }
    });
  });
}
