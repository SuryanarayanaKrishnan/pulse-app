import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/institutions.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/packs/parser_rules.dart';

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

Map<String, Object?> _msg(List<Map<String, Object?>> parts, {String subject = 'Alert'}) => {
  'id': 'x1',
  'internalDate': '1764662400000',
  'payload': {
    'mimeType': 'multipart/mixed',
    'headers': [
      {'name': 'From', 'value': 'ENBD <alerts@info.emiratesnbd.com>'},
      {'name': 'Subject', 'value': subject},
    ],
    'parts': parts,
  },
};

void main() {
  tearDown(() => institutions.setRemoteEmailDomains(const {}));

  test('plain text wins; attachments are ignored', () {
    final e = bankEmailFromGmail(_msg([
      {'mimeType': 'text/plain', 'filename': '', 'body': {'data': _b64('Purchase of AED 45.00 at CARREFOUR with card ending 1234.')}},
      {'mimeType': 'text/html', 'filename': '', 'body': {'data': _b64('<p>other</p>')}},
      {'mimeType': 'application/pdf', 'filename': 'statement.pdf', 'body': {'attachmentId': 'a'}},
    ]))!;
    expect(e.body, contains('AED 45.00'));
    expect(e.from, contains('emiratesnbd.com'));
    expect(e.receivedAt.isUtc, isTrue);
    expect(e.alertText, startsWith('Alert. Purchase'));
  });

  test('HTML-only emails (and a "view in browser" plain part) are read from the HTML', () {
    final e = bankEmailFromGmail(_msg([
      {'mimeType': 'text/plain', 'filename': '', 'body': {'data': _b64('View online')}},
      {
        'mimeType': 'text/html',
        'filename': '',
        'body': {
          'data': _b64('<html><style>p{}</style><table><tr><td>Amount</td><td>AED&nbsp;120.00</td></tr>'
              '<tr><td>Merchant</td><td>NOON.COM &amp; co</td></tr></table></html>'),
        },
      },
    ]))!;
    expect(e.body, contains('AED 120.00'));
    expect(e.body, contains('NOON.COM & co'));
    expect(e.body, isNot(contains('p{}')));
  });

  test('footers, offers and legal text are cut off before the parser sees them', () {
    final t = trimAlertBody(
      'Dear Customer, your card ending 1234 was used for AED 45.00 at CARREFOUR. '
      'If you did not make this transaction call us. Get AED 500 cashback on travel! '
      'Terms and conditions apply.',
    );
    expect(t, contains('AED 45.00'));
    expect(t, isNot(contains('500')));
    expect(trimAlertBody('x' * 2000).length, maxAlertChars);
  });

  test('the search asks only for bank domains, skips promotions and PDFs', () {
    final q = bankAlertQuery(DateTime.utc(2026, 6, 2));
    expect(q, contains('from:emiratesnbd.com'));
    expect(q, contains('from:tabby.ai'));
    expect(q, contains('after:2026/06/02'));
    expect(q, contains('-category:promotions'));
    expect(q, contains('-filename:pdf'));
  });

  test('bank email addresses, subdomains included; a look-alike domain is not a bank', () {
    expect(institutions.fromEmailAddress('alerts@info.emiratesnbd.com'), 'enbd');
    expect(institutions.fromEmailAddress('Mashreq <noreply@mashreqbank.com>'), 'mashreq');
    expect(institutions.fromEmailAddress('x@emiratesnbd.com.evil.io'), isNull);
    expect(bankFromEmailSender('alerts@info.emiratesnbd.com'), 'enbd');
  });

  test('a new bank domain from the signed rule pack is searched and trusted', () {
    applyParserRules(ParserRegistry(), {
      'email_domains': [
        {'institution': 'enbd', 'domain': 'enbd-alerts.ae'},
        {'institution': 'nobank', 'domain': 'x.ae'},
        {'institution': 'enbd', 'domain': 'not a domain'},
      ],
    });
    expect(institutions.fromEmailAddress('a@enbd-alerts.ae'), 'enbd');
    expect(bankEmailDomains(), contains('enbd-alerts.ae'));
    expect(bankEmailDomains(), isNot(contains('x.ae')));
  });
}
