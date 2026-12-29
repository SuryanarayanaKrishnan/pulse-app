// Re-renders a plain text FD advice into the other channels its bank may
// use (#752): an HTML mail whose "Label: value" lines are side by side
// table cells with no colon, inside an Outlook shell (comments, styles, an
// insurance-worded hidden preheader, a header bar); an HTML mail whose
// fields are a definition list (<dt> over <dd>, one tag per source line);
// a WhatsApp business message (no subject, *bold* labels and figures,
// emoji, a phone number sender); and one SMS line with its fields joined
// by " | ". The reader must read each the way it reads the plain text.

/// One rendering of a mail.
class Rendered {
  const Rendered(this.from, this.subject, this.body);
  final String from;
  final String subject;
  final String body;
}

final _kvRe = RegExp(r'^([A-Za-z][A-Za-z0-9 ./()&%\-]{1,40}?)\s*:\s+(\S.*)$');
final _moneyRe = RegExp(
  r'(?:₹|Rs\.?|INR|AED|Dhs\.?|USD|US\$)\s?\d[\d,]*(?:\.\d{1,2})?',
);
final _ruleRe = RegExp(r'^[\-=_+|:\s]{8,}$');

String _esc(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/// The sender's display name, else its domain's first word.
String displayName(String from) {
  final m = RegExp(r'^\s*"?([^"<]+?)"?\s*<').firstMatch(from);
  if (m != null && m.group(1)!.trim().isNotEmpty) return m.group(1)!.trim();
  final d = RegExp(r'@([a-z0-9\-]+)', caseSensitive: false).firstMatch(from);
  return d?.group(1) ?? from.trim();
}

List<String> _lines(String body) => [
  for (final l in body.split(RegExp(r'\r?\n')))
    if (l.trim().isNotEmpty) l.trim(),
];

List<String> _cols(String l) => l.split(RegExp(r'\s{2,}|\t+'));

const _shellHead =
    '<!DOCTYPE html><html><head><meta charset="utf-8"><title>Advice</title>'
    '<style>td{padding:4px 8px}.k{color:#666}</style></head><body>\n'
    '<div style="display:none;max-height:0;overflow:hidden">'
    'Your policy update inside</div>\n'
    '<!--[if mso]><table width="600"><tr><td><![endif]-->\n';
const _shellFoot =
    '<!--[if mso]></td></tr></table><![endif]-->\n'
    '<p style="font-size:11px">You are receiving this e-mail because you '
    'are a registered customer. <a href="https://example.invalid/u">'
    'Unsubscribe</a></p></body></html>';

Rendered toHtmlTable(String from, String subject, String body) {
  final out = StringBuffer(_shellHead)
    ..write(
      '<table width="100%"><tr><td style="font-size:18px">'
      '${_esc(displayName(from))}</td></tr></table>\n',
    );
  var inTable = false;
  for (final l in _lines(body)) {
    if (_ruleRe.hasMatch(l)) continue;
    final cols = _cols(l);
    final kv = _kvRe.firstMatch(l);
    if (cols.length >= 3 || kv != null) {
      if (!inTable) out.write('<table>\n');
      inTable = true;
      final cells = cols.length >= 3
          ? [for (final c in cols) c.trim()]
          : [kv!.group(1)!, kv.group(2)!];
      out.write(
        '<tr>${[for (final c in cells) '<td>${_esc(c)}</td>'].join()}</tr>\n',
      );
      continue;
    }
    if (inTable) out.write('</table>\n');
    inTable = false;
    out.write('<p style="margin:0 0 8px">${_esc(l)}</p>\n');
  }
  if (inTable) out.write('</table>\n');
  out.write(_shellFoot);
  return Rendered(from, subject, out.toString());
}

Rendered toHtmlDl(String from, String subject, String body) {
  final out = StringBuffer('<html><body>\n');
  var inDl = false;
  for (final l in _lines(body)) {
    if (_ruleRe.hasMatch(l)) continue;
    final kv = _kvRe.firstMatch(l);
    if (kv != null) {
      if (!inDl) out.write('<dl>\n');
      inDl = true;
      out
        ..write('  <dt>${_esc(kv.group(1)!)}</dt>\n')
        ..write('  <dd>${_esc(kv.group(2)!)}</dd>\n');
      continue;
    }
    if (inDl) out.write('</dl>\n');
    inDl = false;
    final cols = _cols(l);
    if (cols.length >= 3) {
      out.write('<p>${_esc(cols.join('   '))}</p>\n');
      continue;
    }
    out.write('<p>${_esc(l)}</p>\n');
  }
  if (inDl) out.write('</dl>\n');
  out.write('</body></html>');
  return Rendered(from, subject, out.toString());
}

/// A business number by the sender domain's country: a UAE domain writes
/// from "+971 ...", an Indian one from "+91 ...", any other from its name
/// alone.
String _chatSender(String from, String? brand) {
  final d = RegExp(r'@([a-z0-9.\-]+)', caseSensitive: false).firstMatch(from);
  final dom = (d?.group(1) ?? '').toLowerCase();
  final name = brand ?? displayName(from);
  if (dom.endsWith('.ae')) return '$name <whatsapp:+97143000000>';
  if (dom.endsWith('.in')) return '$name <whatsapp:+912240000000>';
  return '$name ✓ <WhatsApp Business>';
}

/// [brand] is the verified business name WhatsApp shows as the sender (the
/// bank's brand); the mail's display name otherwise.
Rendered toWhatsApp(String from, String subject, String body, {String? brand}) {
  final out = <String>[if (subject.trim().isNotEmpty) '🔔 *${subject.trim()}*'];
  for (final raw in body.split(RegExp(r'\r?\n'))) {
    final l = raw.trim();
    final kv = _kvRe.firstMatch(l);
    if (l.isEmpty) {
      out.add('');
    } else if (kv != null) {
      out.add(
        out.length.isEven
            ? '📌 *${kv.group(1)}:* ${kv.group(2)}'
            : '${kv.group(1)}: *${kv.group(2)}*',
      );
    } else {
      out.add(raw.replaceAllMapped(_moneyRe, (m) => '*${m[0]}*'));
    }
  }
  out
    ..add('')
    ..add('_Reply STOP to opt out_');
  return Rendered(_chatSender(from, brand), '', out.join('\n'));
}

/// A text message sender ID from the mail's domain ("alerts@hdfcbank.com"
/// gives "VM-HDFCBA").
String smsSender(String from) {
  final d = RegExp(r'@([a-z0-9.\-]+)', caseSensitive: false).firstMatch(from);
  const generic = {
    'mail',
    'email',
    'alerts',
    'alert',
    'info',
    'noreply',
    'co',
    'com',
    'in',
    'ae',
    'net',
    'org',
    'notify',
    'notifications',
    'mailer',
    'customer',
    'care',
    'service',
    'services',
    'news',
    'www',
    'bank',
  };
  final parts = [
    for (final p in (d?.group(1) ?? '').toLowerCase().split('.'))
      if (!generic.contains(p) && p.length >= 3) p,
  ]..sort((a, b) => b.length.compareTo(a.length));
  final base = (parts.isNotEmpty ? parts.first : displayName(from))
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z]'), '');
  return 'VM-${base.length > 6 ? base.substring(0, 6) : base}';
}

/// True when a plain text mail could have come as a text message.
bool smsShaped(String body) {
  final lines = _lines(body);
  return lines.length <= 12 &&
      body.length <= 900 &&
      !lines.any((l) => RegExp(r'\S {3,}\S|\t|\|').hasMatch(l));
}

/// A text message signs off with its bank's [brand] when its text does not
/// name it already.
Rendered toSms(String from, String subject, String body, {String? brand}) {
  final parts = <String>[if (subject.trim().isNotEmpty) subject.trim()];
  parts.addAll(_lines(body));
  var text = parts.join(' | ');
  if (brand != null && !text.toLowerCase().contains(brand.toLowerCase())) {
    text = '$text -$brand';
  }
  return Rendered(smsSender(from), '', text);
}

/// The bank's short words for a field label, as a terse text message
/// prints them (#758): "FD A/c", "Prin", "ROI", "w.e.f.", "Mat dt", "Mat
/// amt", "Int". The value decides between labels that share words (a
/// penalty rate is never a maturity date). Null for a label such a message
/// leaves out.
String? _shortLabel(String label, String value, String depWord) {
  final l = label.toLowerCase().trim();
  bool has(String re) => RegExp(re).hasMatch(l);
  const month =
      r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]{0,6}\.?';
  final isRate =
      RegExp(r'\d\s*%').hasMatch(value) ||
      (has(r'rate|roi') && RegExp(r'^\d{1,2}(\.\d{1,3})?$').hasMatch(value));
  final isMoney = _moneyRe.hasMatch(value);
  final isDate = RegExp(
    '\\d{1,4}[\\-/.]\\d{1,2}[\\-/.]\\d{2,4}|'
    '\\b\\d{1,2}(st|nd|rd|th)?[ \\-]?$month[ \\-,]*\\d{2,4}\\b|'
    '\\b$month \\d{1,2}(st|nd|rd|th)?,? \\d{4}\\b',
    caseSensitive: false,
  ).hasMatch(value);
  // A forwarded mail's own headers and a time of day are no deposit date.
  if (has(r'^(from|to|cc|sent|subject|date)$') &&
      RegExp(r'\d{1,2}:\d{2}|@').hasMatch(value)) {
    return null;
  }
  if (has(
    r'penal|previous|old|original|earlier|tds|tax|nominee|branch|'
    r'credit(ed)? to|debit|linked|payout account|savings|instruction|'
    r'scheme|type|name',
  )) {
    return null;
  }
  if (isRate) return has(r'rate|roi|\bp\.?a\b') ? 'ROI' : null;
  if (isMoney) {
    if (has(r'interest|profit')) return 'Int';
    if (has(
      r'matur|amount (due|payable)|proceeds|payout amount|redemption|'
      r'credited|paid|total',
    )) {
      return 'Mat amt';
    }
    if (has(r'principal|amount|deposit|invest')) return 'Prin';
    return null;
  }
  if (isDate) {
    if (has(r'matur|due date|^due on$|^till$')) return 'Mat dt';
    if (has(
      r'start|deposit|value|open|book|renew|roll|effective|invest|'
      r'placement|issue|^date$',
    )) {
      return 'w.e.f.';
    }
    return null;
  }
  if (has(r'tenure|tenor|period|term')) return 'Tenure';
  final isNumber = RegExp(r'[Xx*•]{2,}\s?-?\d{3,}|\d{6,}').hasMatch(value);
  if (isNumber &&
      has(
        r'no\b|number|#|ref|account|a/c|deposit|receipt|contract|deal|'
        r'certificate|fdr|tdr',
      )) {
    return '$depWord A/c';
  }
  return null;
}

/// One terse text message in the bank's short words (#758): the advice's
/// own sentences (greetings and footers dropped), "Fixed Deposit" as "FD",
/// then its known fields as "FD A/c XXXX1234 Prin Rs.50,000 ROI 7.25%
/// w.e.f. 01/02/2027 Mat dt 01/02/2028 Mat amt Rs.53,625", then the bank's
/// name. Only for an advice with at least three such fields; null
/// otherwise.
Rendered? toShortSms(
  String from,
  String subject,
  String body, {
  String? brand,
}) {
  final depWord =
      RegExp(
        r'term|time|\bTD\b',
        caseSensitive: false,
      ).hasMatch('$subject $body')
      ? 'TD'
      : 'FD';
  final fields = <String>[];
  final prose = <String>[];
  final seen = <String>{};
  for (final l in _lines(body)) {
    final kv = _kvRe.firstMatch(l);
    if (kv == null) {
      // A text message keeps the advice's own sentence of what happened,
      // never its greeting, footer, promotion or fine print.
      if (prose.length >= 2 ||
          _ruleRe.hasMatch(l) ||
          RegExp(
            r'^(dear|hi|hello|regards|warm regards|yours|thank|team|sincerely|'
            r'please|kindly|note)\b|insured|dicgc|disclaimer|do not reply|'
            r'unsubscribe|confidential|this (is an? )?(auto|system)|cin:|©|'
            r'never share|otp|\btds\b|15g|regulated|charges|book now|'
            r'rates? (up ?to|of)|earn|offer|senior citizen|not guaranteed|'
            r'attached|forwarded|^(from|to|date|sent|subject):|platform|'
            r'call\b|visit|www\.|https?:',
            caseSensitive: false,
          ).hasMatch(l) ||
          !RegExp(
            r'book|open|plac|renew|roll|matur|clos|credit|confirm|generat|'
            r'acknowledg|receipt|accept|creat|withdr|paid|issued',
            caseSensitive: false,
          ).hasMatch(l)) {
        continue;
      }
      prose.add(l);
      continue;
    }
    final v = kv.group(2)!.trim();
    final short = _shortLabel(kv.group(1)!, v, depWord);
    if (short == null || !seen.add(short)) continue;
    fields.add('$short $v');
  }
  if (fields.length < 3) return null;
  // The subject leads, as a text message opens with what happened.
  var h = [
    if (subject.trim().isNotEmpty &&
        !prose.any((p) => p.contains(subject.trim())))
      subject.trim().endsWith('.') ? subject.trim() : '${subject.trim()}.',
    ...prose,
  ].join(' ').trim();
  h = h
      .replaceAll(RegExp(r'fixed deposit', caseSensitive: false), 'FD')
      .replaceAll(RegExp(r'term deposit', caseSensitive: false), 'TD');
  if (h.isNotEmpty && !RegExp(r'[.!:]$').hasMatch(h)) h = '$h.';
  var text = [if (h.isNotEmpty) h, fields.join(' ')].join(' ');
  if (brand != null && !text.toLowerCase().contains(brand.toLowerCase())) {
    text = '$text -$brand';
  }
  return Rendered(smsSender(from), '', text);
}
