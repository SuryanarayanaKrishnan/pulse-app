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
