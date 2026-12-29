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
