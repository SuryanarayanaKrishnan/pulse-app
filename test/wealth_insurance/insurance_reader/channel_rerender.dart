// Re-renders a plain text insurance mail into the other channels its
// sender may use (#749): an HTML mail whose "Label: value" lines are side
// by side table cells with no colon, inside an Outlook shell (comments,
// styles, a hidden preheader, a header bar); a WhatsApp business message
// (no subject, *bold* labels and figures, emoji); and one SMS line with
// its fields joined by " | ". The reader must read each the way it reads
// the plain text.

/// One rendering of a mail.
class Rendered {
  const Rendered(this.from, this.subject, this.body);
  final String from;
  final String subject;
  final String body;
}

final _kvRe = RegExp(r'^([A-Za-z][A-Za-z0-9 ./()&\-]{1,40}?)\s*:\s+(\S.*)$');
final _moneyRe = RegExp(
  r'(?:₹|Rs\.?|INR|AED|Dhs\.?|USD|US\$)\s?\d[\d,]*(?:\.\d{1,2})?',
);

String _esc(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/// The sender's display name (`SBI Life <renewals@sbilife.co.in>` gives
/// "SBI Life"), else its domain's first word.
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

Rendered toHtml(String from, String subject, String body, {String? brand}) {
  final out = StringBuffer()
    ..write(
      '<!DOCTYPE html><html><head><meta charset="utf-8"><title>x</title>'
      '<style>td{padding:4px 8px}.k{color:#666}</style></head><body>\n',
    )
    ..write(
      '<div style="display:none;max-height:0;overflow:hidden">'
      'Important update about your account</div>\n',
    )
    ..write('<!--[if mso]><table width="600"><tr><td><![endif]-->\n')
    ..write(
      '<table width="100%"><tr><td style="font-size:18px">'
      '${_esc(displayName(from))}</td></tr></table>\n',
    );
  var inTable = false;
  for (final l in _lines(body)) {
    // A plain text column table ("Policy No   Plan   Premium" over its
    // row) is an HTML table: one cell per column, side by side.
    if (RegExp(r'^[\-=_+|:\s]{8,}$').hasMatch(l)) continue;
    final cols = l.split(RegExp(r'\s{2,}|\t+'));
    if (cols.length >= 3) {
      if (!inTable) out.write('<table>');
      inTable = true;
      out.write(
        '<tr>${[for (final c in cols) '<td>${_esc(c.trim())}</td>'].join()}</tr>\n',
      );
      continue;
    }
    final kv = _kvRe.firstMatch(l);
    if (kv != null) {
      if (!inTable) out.write('<table>');
      inTable = true;
      out.write(
        '<tr><td class="k">${_esc(kv.group(1)!)}</td>'
        '<td class="v"><b>${_esc(kv.group(2)!)}</b></td></tr>\n',
      );
      continue;
    }
    if (inTable) out.write('</table>\n');
    inTable = false;
    out.write('<p style="margin:0 0 8px">${_esc(l)}</p>\n');
  }
  if (inTable) out.write('</table>\n');
  out
    ..write('<!--[if mso]></td></tr></table><![endif]-->\n')
    ..write(
      '<p style="font-size:11px">You are receiving this e-mail because you '
      'are a registered customer. <a href="https://example.invalid/u">'
      'Unsubscribe</a></p></body></html>',
    );
  return Rendered(from, subject, out.toString());
}

/// [brand] is the verified business name WhatsApp shows as the sender
/// (the insurer's or broker's brand); the mail's display name otherwise.
/// An HTML mail laid out as stacked cards (#749): each "Label: value"
/// line is a label block over a value block, no colon, the way payment
/// gateways and app mails print fields; other lines are paragraphs.
Rendered toHtmlStacked(
  String from,
  String subject,
  String body, {
  String? brand,
}) {
  final out = StringBuffer('<html><body>\n');
  var inTable = false;
  for (final l in _lines(body)) {
    if (RegExp(r'^[\-=_+|:\s]{8,}$').hasMatch(l)) continue;
    final cols = l.split(RegExp(r'\s{2,}|\t+'));
    if (cols.length >= 3) {
      if (!inTable) out.write('<table>');
      inTable = true;
      out.write(
        '<tr>${[for (final c in cols) '<td>${_esc(c.trim())}</td>'].join()}</tr>\n',
      );
      continue;
    }
    if (inTable) out.write('</table>\n');
    inTable = false;
    final kv = _kvRe.firstMatch(l);
    if (kv != null) {
      out.write(
        '<div><div><span>${_esc(kv.group(1)!)}</span></div>'
        '<div><span>${_esc(kv.group(2)!)}</span></div></div>\n',
      );
      continue;
    }
    out.write('<div><span>${_esc(l)}</span></div>\n');
  }
  if (inTable) out.write('</table>\n');
  out.write('</body></html>');
  return Rendered(from, subject, out.toString());
}

Rendered toWhatsApp(String from, String subject, String body, {String? brand}) {
  final name = brand ?? displayName(from);
  final out = <String>[if (subject.trim().isNotEmpty) '🔔 *${subject.trim()}*'];
  for (final raw in body.split(RegExp(r'\r?\n'))) {
    final l = raw.trim();
    final kv = _kvRe.firstMatch(l);
    if (l.isEmpty) {
      out.add('');
    } else if (kv != null) {
      // Half the fields bold their label, half their value.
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
  return Rendered('$name ✓ <WhatsApp Business>', '', out.join('\n'));
}

/// A text message sender ID from the mail's domain ("alerts@sbilife.co.in"
/// gives "VM-SBILIF"): the domain's longest part that is no mail word.
String smsSender(String from) {
  final d = RegExp(r'@([a-z0-9.\-]+)', caseSensitive: false).firstMatch(from);
  const generic = {
    'mail',
    'email',
    'emails',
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
    'comms',
    'www',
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

/// True when a plain text mail could have come as a text message: a few
/// short lines, no column table, no box or bar table, no long footer.
bool smsShaped(String body) {
  final lines = _lines(body);
  return lines.length <= 12 &&
      body.length <= 900 &&
      !lines.any((l) => RegExp(r'\S {3,}\S|\t|\|').hasMatch(l));
}

/// A text message signs off with its sender's [brand] ("-SBI Life") when
/// its text does not name it already.
Rendered toSms(String from, String subject, String body, {String? brand}) {
  final parts = <String>[if (subject.trim().isNotEmpty) subject.trim()];
  for (final l in _lines(body)) {
    parts.add(l);
  }
  var text = parts.join(' | ');
  if (brand != null && !text.toLowerCase().contains(brand.toLowerCase())) {
    text = '$text -$brand';
  }
  return Rendered(smsSender(from), '', text);
}

final _ruleRe = RegExp(r'^[\-=_*~.]{5,}$');
final _numberRe = RegExp(
  r'[Xx*•]{2,}\s?-?\d{3,}|\d{5,}|[A-Z]{1,6}[/\-]\S*\d{3,}',
);
final _dateValueRe = RegExp(
  r'\d{1,4}[\-/.]\d{1,2}[\-/.]\d{2,4}|'
  r'\b\d{1,2}(st|nd|rd|th)?[ \-]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]{0,6}\.?[ \-,]*\d{2,4}\b|'
  r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]{0,6}\.? \d{1,2}(st|nd|rd|th)?,? \d{4}\b',
  caseSensitive: false,
);

/// An insurer's short word for a field label, as a terse text message
/// prints it (#761): "Pol", "Prem", "SI", "Due", "exp", "Start", "Paid
/// on", "Clm", "Clm amt", "Appr amt", "Status". The value decides between
/// labels that share words. Null for a label such a message leaves out.
String? _insShortLabel(String label, String value, {bool claimMail = false}) {
  final l = label.toLowerCase().trim();
  bool has(String re) => RegExp(re).hasMatch(l);
  final isMoney = _moneyRe.hasMatch(value);
  final isDate = _dateValueRe.hasMatch(value);
  if (has(r'^(from|to|cc|sent|subject|date)$') &&
      RegExp(r'\d{1,2}:\d{2}|@').hasMatch(value)) {
    return null;
  }
  if (has(r'\b(tax|gst|vat)\b') &&
      !has(r'premium|total|incl|payable|paid|amount due')) {
    return null;
  }
  if (has(
    r'previous|old|earlier|last year|nominee|branch|agent|'
    r'advisor|hospital|address|holder|insured name|^name|vehicle|registration|reg\b|member|'
    r'card|account|a/c|mobile|email|deductible|excess|co-?pay|idv',
  )) {
    return null;
  }
  if (isMoney) {
    if (has(r'claim(ed)?|bill|estimat|request')) {
      if (has(r'approv|sanction|authori')) return 'Appr amt';
      if (has(r'settl|paid|credit|transfer|reimburs')) return 'Paid amt';
      return 'Clm amt';
    }
    if (has(r'approv|sanction|authori')) return 'Appr amt';
    if (has(r'sum (insured|assured)|cover(age)?\b|limit')) return 'SI';
    if (claimMail &&
        has(r'settl|paid|credit|transfer|reimburs|payable|amount|net')) {
      return 'Paid amt';
    }
    if (has(r'premium|contribution|amount|total|payable|paid|due|price')) {
      return 'Prem';
    }
    return null;
  }
  if (isDate) {
    if (has(r'period|validity|term\b|duration') ||
        _dateValueRe.allMatches(value).length >= 2) {
      return 'Period';
    }
    if (has(r'paid|payment|receipt|received|transaction')) return 'Paid on';
    if (has(r'start|commenc|from|incept|effective|issue|risk')) return 'Start';
    if (has(r'expir|valid|end|\bto\b|till|until|maturity')) return 'exp';
    if (has(r'due|renew|next')) return 'Due';
    return null;
  }
  if (has(r'status')) return 'Status';
  if (has(
    r'^(plan|product|cover type|policy type|plan name|product name|type of (cover|policy)|scheme)$',
  )) {
    return 'Plan';
  }
  if (_numberRe.hasMatch(value)) {
    if (has(r'claim|intimation|pre-?auth')) return 'Clm';
    if (has(r'policy|certificate|contract|pol\b')) return 'Pol';
  }
  return null;
}

/// The insurer's short words in a text message's sentences (#761).
String _shortProse(String s) => s
    .replaceAll(
      RegExp(r'\bsum (insured|assured)\b', caseSensitive: false),
      'SI',
    )
    .replaceAll(RegExp(r'\bpremium\b', caseSensitive: false), 'Prem')
    .replaceAll(RegExp(r'\bpolicy\b', caseSensitive: false), 'Pol')
    .replaceAll(RegExp(r'\bclaim\b', caseSensitive: false), 'Clm')
    .replaceAll(RegExp(r'\bapproved\b', caseSensitive: false), 'Appr')
    .replaceAll(RegExp(r'\bamount\b', caseSensitive: false), 'Amt')
    .replaceAll(
      RegExp(
        r'\b(will expire|expires|is expiring|expiring) on\b',
        caseSensitive: false,
      ),
      'ends',
    )
    .replaceAll(RegExp(r'\binsurance\b', caseSensitive: false), 'Ins');

/// One terse text message in the insurer's short words (#761): the mail's
/// own sentence of what happened (greetings, footers and selling lines
/// dropped), then its known fields as "Pol XXXX1234 Prem Rs.5,000 Due
/// 12-Jan-2027 SI Rs.5,00,000", then the insurer's name. Only for a mail
/// with at least three such fields; null otherwise.
Rendered? toShortSms(
  String from,
  String subject,
  String body, {
  String? brand,
}) {
  final claimMail = RegExp(
    r'\bclaim',
    caseSensitive: false,
  ).hasMatch('$subject $body');
  final fields = <String, String>{};
  final prose = <String>[];
  for (final l in _lines(body)) {
    final kv = _kvRe.firstMatch(l);
    if (kv == null) {
      if (prose.length >= 2 ||
          _ruleRe.hasMatch(l) ||
          RegExp(
            r'^(dear|hi|hello|regards|warm regards|yours|thank|team|sincerely|'
            r'please|kindly|note|for any|in case)\b|disclaimer|do not reply|'
            r'unsubscribe|confidential|this (is an? )?(auto|system)|cin:|©|'
            r'irdai|uin|regulated|never share|otp|forwarded|'
            r'^(from|to|date|sent|subject):|call\b|visit|www\.|https?:|'
            r'buy|offer|discount|explore|tips|\bt&c',
            caseSensitive: false,
          ).hasMatch(l) ||
          !RegExp(
            r'issued|renew|due|expir|lapse|paid|received|credited|debited|'
            r'claim|approv|settl|reject|regist|cancel|surrender|matur|'
            r'terminat|active|enrol|confirm|pending|document|live\b|ready|'
            r'attached',
            caseSensitive: false,
          ).hasMatch(l)) {
        continue;
      }
      // Each sentence ends with its stop, as a text message writes it.
      prose.add(RegExp(r'[.!?:]$').hasMatch(l) ? l : '$l.');
      continue;
    }
    final v = kv.group(2)!.trim();
    final short = _insShortLabel(kv.group(1)!, v, claimMail: claimMail);
    if (short == null) continue;
    // The first of a kind, unless a later one is the total to pay.
    if (fields.containsKey(short) &&
        !(short == 'Prem' &&
            RegExp(
              r'total|payable|gross|incl',
              caseSensitive: false,
            ).hasMatch(kv.group(1)!))) {
      continue;
    }
    fields[short] = '$short $v';
  }
  if (fields.length < 3) return null;
  var h = [
    if (subject.trim().isNotEmpty &&
        !prose.any((p) => p.contains(subject.trim())))
      subject.trim().endsWith('.') ? subject.trim() : '${subject.trim()}.',
    ...prose,
  ].join(' ').trim();
  h = _shortProse(h);
  if (h.isNotEmpty && !RegExp(r'[.!:]$').hasMatch(h)) h = '$h.';
  var text = [if (h.isNotEmpty) h, fields.values.join(' ')].join(' ');
  if (brand != null && !text.toLowerCase().contains(brand.toLowerCase())) {
    text = '$text -$brand';
  }
  return Rendered(smsSender(from), '', text);
}
