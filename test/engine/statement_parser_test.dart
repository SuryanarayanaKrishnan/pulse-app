import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/types.dart' show Direction;
import 'package:pulse/data/local/statement_service.dart' show reconcile;

/// Synthetic statements (invented merchants and amounts) with the backend
/// parser's output as ground truth: the Dart port must read them identically.
void main() {
  final gold = jsonDecode(
    File('test/fixtures/statements/golden_synthetic.json').readAsStringSync(),
  ) as List;

  for (final g in gold) {
    final inst = g['institution'] as String;
    final kind = g['kind'] as String;
    test('$inst $kind matches the backend parser', () {
      final stmt = parseStatement(g['text'] as String, institution: inst);
      final e = g['expected'] as Map<String, dynamic>;
      expect(stmt, isNotNull);
      expect(
        stmt!.kind == StatementKind.creditCard ? 'credit_card' : 'bank_account',
        e['kind'],
      );
      expect(stmt.last4, e['last4']);
      expect(stmt.currency, e['currency']);
      String d(Object? v) => v == null ? 'None' : (v as dynamic).toIso();
      expect(d(stmt.periodStart), e['period_start']);
      expect(d(stmt.periodEnd), e['period_end']);
      expect(d(stmt.statementDate), e['statement_date']);
      expect(d(stmt.dueDate), e['due_date']);
      expect(stmt.openingMinor, e['opening']);
      expect(stmt.closingMinor, e['closing']);
      expect(stmt.minDueMinor, e['min_due']);
      expect(stmt.totalPaymentsMinor, e['payments']);
      expect(stmt.totalPurchasesMinor, e['purchases']);
      expect(stmt.warnings, e['warnings']);
      final lines = e['lines'] as List;
      expect(stmt.lines.length, lines.length);
      for (var i = 0; i < lines.length; i++) {
        final l = stmt.lines[i], x = lines[i] as Map<String, dynamic>;
        expect(
          (
            l.postedOn.toIso(),
            l.description,
            l.amountMinor,
            l.direction.name,
            l.foreignAmountMinor,
            l.foreignCurrency,
            l.balanceMinor,
          ),
          (x['d'], x['desc'], x['amt'], x['dir'], x['fa'], x['fc'], x['bal']),
          reason: 'line $i',
        );
      }
    });
  }

  realLayoutTests();

  test('money tokens', () {
    expect(parseMoney('1,234.50')!.minor, 123450);
    expect(parseMoney('(12.00)')!.negative, isTrue);
    expect(parseMoney('250.00 Cr')!.marker, 'CR');
    expect(parseMoney('AED 10.00')!.minor, 1000);
    expect(parseMoney('abc'), isNull);
  });

  test('garbage gives no statement', () {
    expect(parseStatement('hello world\nnothing here'), isNull);
  });
}

/// Layouts seen in real statement PDFs (names, numbers and amounts replaced;
/// the structure, label order and quirks are as printed by each bank).
void realLayoutTests() {
  Map<String, Object?> read(String file, {String? institution}) {
    final s = parseStatement(
      File('test/fixtures/statements/layouts/$file').readAsStringSync(),
      institution: institution,
    )!;
    final r = reconcile(s).status;
    return {
      'last4': s.last4,
      'statement': s.statementDate?.toIso(),
      'due': s.dueDate?.toIso(),
      'min': s.minDueMinor,
      'opening': s.openingMinor,
      'closing': s.closingMinor,
      'lines': s.lines.length,
      'credits': s.lines.where((l) => l.direction.name == 'credit').length,
      'recon': r,
    };
  }

  test('Emirates NBD: label row, value row below, "104.00CR"', () {
    expect(read('enbd_card.txt', institution: 'enbd'), {
      'last4': '1234',
      'statement': '2026-04-01',
      'due': '2026-04-26',
      'min': 15000,
      'opening': 20000,
      'closing': 52000,
      'lines': 4,
      'credits': 1,
      'recon': 'matched',
    });
  });

  test(
    'Sharjah Islamic: unlabelled summary rows, dd/mm rows, duplicate amounts',
    () {
      final m = read('sib_card.txt');
      expect(m, {
        'last4': '1234',
        'statement': '2026-03-14',
        'due': '2026-03-30',
        'min': 10000,
        'opening': 100000,
        'closing': 85000,
        'lines': 5,
        'credits': 2,
        'recon': 'matched',
      });
    },
  );

  test('Mashreq card: dd/mm rows with a reference and a trailing minus for credits', () {
    expect(read('mashreq_card.txt', institution: 'mashreq'), {
      'last4': '1234',
      'statement': '2026-03-12',
      'due': '2026-04-09',
      'min': 5000,
      'opening': 12000,
      'closing': 7500,
      'lines': 2,
      'credits': 1,
      'recon': 'matched',
    });
  });

  test('SIB with signed amounts: purchases negative, closing on a later line, '
      'foreign purchase over three lines', () {
    expect(read('sib_card_signed.txt'), {
      'last4': '1234',
      'statement': '2026-10-14',
      'due': '2026-10-30',
      'min': 5000,
      'opening': 0,
      'closing': 65400,
      'lines': 6,
      'credits': 2,
      'recon': 'matched',
    });
    final fx = parseStatement(
      File('test/fixtures/statements/layouts/sib_card_signed.txt')
          .readAsStringSync(),
    )!.lines.firstWhere((l) => l.foreignCurrency == 'USD');
    expect(fx.amountMinor, 73400);
    expect(fx.foreignAmountMinor, 20000);
  });

  test('Emirates NBD with the labels apart from the values', () {
    expect(read('enbd_card_detached.txt', institution: 'enbd'), {
      'last4': '1234',
      'statement': '2026-10-28',
      'due': '2026-11-22',
      'min': 15000,
      'opening': 20000,
      'closing': 62000,
      'lines': 3,
      'credits': 1,
      'recon': 'matched',
    });
  });

  test('Emirates Islamic with no purchases is still a statement', () {
    final s = parseStatement(
      File('test/fixtures/statements/layouts/ei_card_empty.txt')
          .readAsStringSync(),
      institution: 'eib',
    );
    expect(s, isNotNull);
    expect(s!.lines, isEmpty);
    expect(s.periodStart?.toIso(), '2026-10-11');
    expect(s.periodEnd?.toIso(), '2026-11-10');
    expect(s.closingMinor, -5200);
    expect(s.dueDate?.toIso(), '2026-12-05');
  });

  test(
    'Mashreq: dates on their own lines, cashback box is not the balance',
    () {
      final s = parseStatement(
        File('test/fixtures/statements/layouts/mashreq_card_detached.txt')
            .readAsStringSync(),
        institution: 'mashreq',
      )!;
      expect(s.statementDate?.toIso(), '2026-11-12');
      expect(s.dueDate?.toIso(), '2026-12-09');
      expect(s.closingMinor, isNull);
      expect(s.lines.map((l) => l.postedOn.toIso()), [
        '2026-10-29',
        '2026-11-11',
      ]);
    },
  );

  test('HSBC: amounts on a later line, "- " row prefix, "Sept" months', () {
    expect(read('hsbc_card.txt', institution: 'hsbc'), {
      'last4': '1234',
      'statement': null,
      'due': '2026-11-05',
      'min': 0,
      'opening': -10000,
      'closing': -3632,
      'lines': 6,
      'credits': 2,
      'recon': 'matched',
    });
  });

  test(
    'Dubai First: statement and due date come from the line after "CREDIT"',
    () {
      final m = read('fab_card.txt', institution: 'fab');
      expect(m['statement'], '2026-03-22');
      expect(m['due'], '2026-04-16');
      expect(m['lines'], 1);
    },
  );

  group('Mashreq NEO consolidated statement (two accounts, 3 decimals)', () {
    final text = File(
      'test/fixtures/statements/layouts/mashreq_neo_accounts.txt',
    ).readAsStringSync();

    test('reads as bank accounts, not the card in its summary', () {
      expect(detectKind(text), StatementKind.bankAccount);
    });

    test('each account is its own statement and its balances close', () {
      final all = parseStatements(text, institution: 'mashreq');
      expect(all.map((s) => s.last4), ['1111', '2222']);
      expect(all.map((s) => s.lines.length), [3, 10]);
      for (final s in all) {
        expect(s.kind, StatementKind.bankAccount);
        expect(s.periodStart?.toIso(), '2026-07-01');
        expect(s.periodEnd?.toIso(), '2026-07-31');
        expect(reconcile(s).status, 'matched', reason: s.last4);
      }
      expect(all[0].openingMinor, 2000000);
      expect(all[0].closingMinor, 700000);
      expect(all[1].openingMinor, 100000);
      expect(all[1].closingMinor, 1500000);
    });

    test('debit and credit columns set the direction', () {
      final cur = parseStatements(text, institution: 'mashreq')[1];
      final salary = cur.lines.firstWhere(
        (l) => l.description == 'Salary Received',
      );
      expect(salary.direction, Direction.credit);
      expect(salary.amountMinor, 1200000);
      final remit = cur.lines.firstWhere(
        (l) => l.description.startsWith('QuickRemit'),
      );
      expect(remit.direction, Direction.debit);
      expect(remit.amountMinor, 123450);
    });

    test('a row spread over several lines keeps its whole description', () {
      final cur = parseStatements(text, institution: 'mashreq')[1];
      final d = cur.lines.map((l) => l.description).toList();
      expect(
        d,
        contains(
          'IPP TRANSFER - EXAMPLE AUCTIONS LLC - Goods or Services Bought',
        ),
      );
      expect(
        d.where((x) => x.contains('AL HILAL BANK, CARD PAYMENT')),
        hasLength(1),
      );
      // Reference numbers are noise, not part of the name.
      expect(d.where((x) => RegExp(r'\d{10,}').hasMatch(x)), isEmpty);
    });

    test('the single-statement reader still gets the first account', () {
      final s = parseStatement(text, institution: 'mashreq');
      expect(s?.last4, '1111');
      expect(s?.lines, hasLength(3));
    });
  });

  group('SIB card transaction history', () {
    final text = File('test/fixtures/statements/layouts/sib_card_history.txt')
        .readAsStringSync();

    test('minus is a purchase, and 1-decimal amounts are read', () {
      final s = parseStatement(text, institution: 'sib')!;
      expect(s.kind, StatementKind.creditCard);
      expect(s.last4, '9876');
      expect(s.lines, hasLength(10));
      final credits = s.lines
          .where((l) => l.direction == Direction.credit)
          .map((l) => (l.description, l.amountMinor))
          .toList();
      expect(credits, [
        ('Credit Card Payment', 150000),
        ('CASHBACK CREDIT', 15000),
        ('PAYMENT-RECEIVED, THANK YOU', 80000),
      ]);
      final coffee = s.lines.firstWhere(
        (l) => l.description == 'Example Coffee',
      );
      expect(coffee.direction, Direction.debit);
      expect(coffee.amountMinor, 2500);
      final usd = s.lines.firstWhere((l) => l.foreignCurrency == 'USD');
      expect(usd.amountMinor, 36730);
      expect(usd.foreignAmountMinor, 10000);
    });

    test('a full card number on its own line gives the last 4', () {
      final s = parseStatement(
        text.replaceFirst('510299XXXXXX9876', '5102990000004321'),
        institution: 'sib',
      )!;
      expect(s.last4, '4321');
    });
  });

  test(
    'HSBC account: rows over lines and pages, direction from the balance',
    () {
      final text = File('test/fixtures/statements/layouts/hsbc_account.txt')
          .readAsStringSync();
      final all = parseStatements(text, institution: 'hsbc');
      expect(all, hasLength(1));
      final s = all.single;
      expect(s.kind, StatementKind.bankAccount);
      expect(s.last4, '7654');
      expect(s.openingMinor, 400000);
      expect(s.closingMinor, 20000);
      expect(s.statementDate?.toIso(), '2026-10-08');
      expect(reconcile(s).status, 'matched');
      expect(
        s.lines.map((l) => (l.postedOn.toIso(), l.direction, l.amountMinor)),
        [
          ('2026-09-28', Direction.debit, 250000),
          ('2026-10-02', Direction.debit, 2500),
          ('2026-10-02', Direction.debit, 125),
          ('2026-10-05', Direction.debit, 40000),
          ('2026-10-05', Direction.credit, 100000),
          ('2026-10-05', Direction.debit, 7375),
          // Ran across the page break.
          ('2026-10-07', Direction.debit, 180000),
        ],
      );
      final d = s.lines.map((l) => l.description).toList();
      expect(d[3], 'Card payment ••1234');
      expect(d.join(' '), isNot(contains('4111 1111')));
      expect(d[4], contains('Own Account Transfer'));
    },
  );
}
