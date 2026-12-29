// FD channel re-render check (#752): every plain text FD positive of
// held-out batches 3 to 16 is re-rendered as an HTML table mail, an HTML
// definition list mail, a WhatsApp business message, a one-line SMS and a
// terse SMS in the bank's short words ("FD A/c XXXX1234 Prin Rs.50,000 ROI
// 7.25% w.e.f. 01/02/2027 Mat dt 01/02/2028 Mat amt Rs.53,625", #758; see
// fd_channel_rerender.dart), and each field the reader read right in
// the plain text must still be read right in the other channel. Fields the
// plain reading got wrong are not scored here (the batch reports score
// them).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

import 'fd_channel_rerender.dart';

String? _iso(CalDate? d) => d == null
    ? null
    : '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

bool _nameMatches(String? got, List<dynamic> aliases) {
  if (got == null || got.trim().isEmpty) return false;
  final g = got.toLowerCase();
  for (final a in aliases.cast<String>()) {
    final re = RegExp('(^|[^a-z0-9])${RegExp.escape(a)}(\$|[^a-z0-9])');
    if (re.hasMatch(g)) return true;
  }
  return false;
}

Map<String, bool> _fields(DepositAdvice? r, Map<String, dynamic> e) {
  final out = <String, bool>{
    'detect': r != null,
    'kind':
        r != null &&
        (r.kind.name == e['kind'] ||
            (e['kind_alt'] != null && r.kind.name == e['kind_alt'])),
    'bank': _nameMatches(r?.bank, e['bank_aliases'] as List),
  };
  void eq(String key, Object? got) {
    final exp = e[key];
    if (exp == null) return;
    out[key] = got == exp;
  }

  eq('country', r?.country);
  eq('currency', r?.currency);
  eq('principal_minor', r?.principalMinor);
  eq('rate_bps', r?.rateBps);
  eq('start_on', _iso(r?.startOn));
  eq('matures_on', _iso(r?.maturityDate));
  eq('maturity_amount_minor', r?.maturityAmountMinor);
  eq('last4', r?.last4);
  return out;
}

final _htmlRe = RegExp(
  r'<\s*(html|body|p|div|table|br)\b',
  caseSensitive: false,
);
const _notPlainTags = {
  'sms',
  'whatsapp',
  'app_digest',
  'app_notification',
  'digest',
  'pdf',
  'pdf_text',
};

void main() {
  test('plain text FD positives read the same in HTML, WhatsApp and SMS', () {
    final renders = <String, Rendered? Function(Map<String, dynamic>)>{
      'email_html_table': (c) => toHtmlTable(
        c['from'] as String,
        c['subject'] as String,
        c['body'] as String,
      ),
      'email_html_dl': (c) => toHtmlDl(
        c['from'] as String,
        c['subject'] as String,
        c['body'] as String,
      ),
      'whatsapp': (c) => toWhatsApp(
        c['from'] as String,
        c['subject'] as String,
        c['body'] as String,
        brand: (c['expect'] as Map)['bank'] as String?,
      ),
      'sms': (c) => toSms(
        c['from'] as String,
        c['subject'] as String,
        c['body'] as String,
        brand: (c['expect'] as Map)['bank'] as String?,
      ),
      // The same advice as a terse text message in the bank's short words
      // (#758): "A/c ... Prin ... ROI ... w.e.f. ... Mat dt ... Mat amt".
      'sms_short': (c) => toShortSms(
        c['from'] as String,
        c['subject'] as String,
        c['body'] as String,
        brand: (c['expect'] as Map)['bank'] as String?,
      ),
    };
    final kept = {for (final k in renders.keys) k: <String, int>{}};
    final items = {
      for (final k in renders.keys) k: [0, 0],
    };
    final misses = <String>[];
    var plainItems = 0;
    for (var b = 3; b <= 16; b++) {
      final f = File('test/fixtures/fresh_heldout_$b/deposit.json');
      final cases = ((jsonDecode(f.readAsStringSync()) as Map)['cases'] as List)
          .cast<Map<String, dynamic>>();
      for (final c in cases) {
        final e = c['expect'] as Map<String, dynamic>?;
        if (e == null) continue;
        final body = c['body'] as String;
        final from = c['from'] as String;
        final tags = (c['tags'] as List? ?? const []).cast<String>();
        final channel = c['channel'] as String?;
        if (_htmlRe.hasMatch(body) ||
            !from.contains('@') ||
            tags.any(_notPlainTags.contains) ||
            (channel != null && channel != 'email_plain')) {
          continue;
        }
        final plain = _fields(
          detectDepositAdvice(
            from: from,
            subject: c['subject'] as String,
            body: body,
          ),
          e,
        );
        if (!plain['detect']!) continue;
        final right = [
          for (final en in plain.entries)
            if (en.value) en.key,
        ];
        plainItems++;
        for (final ch in renders.entries) {
          if (ch.key == 'sms' && !smsShaped(body)) continue;
          final r = ch.value(c);
          if (r == null) continue;
          final got = _fields(
            detectDepositAdvice(from: r.from, subject: r.subject, body: r.body),
            e,
          );
          final lost = [
            for (final k in right)
              if (got[k] != true) k,
          ];
          final t = kept[ch.key]!;
          t['scored'] = (t['scored'] ?? 0) + right.length;
          t['kept'] = (t['kept'] ?? 0) + right.length - lost.length;
          items[ch.key]![0]++;
          if (lost.isEmpty) items[ch.key]![1]++;
          if (lost.isNotEmpty) {
            misses.add('${ch.key}\t${c['id']}\t${lost.join(',')}');
          }
        }
      }
    }
    final out = StringBuffer()
      ..writeln(
        '| Channel | Items | Fields kept % | Items with every field kept % |',
      )
      ..writeln('|---|---|---|---|');
    for (final k in renders.keys) {
      final t = kept[k]!;
      final it = items[k]!;
      out.writeln(
        '| $k | ${it[0]} | ${(100 * t['kept']! / t['scored']!).toStringAsFixed(1)} '
        '| ${(100 * it[1] / it[0]).toStringAsFixed(1)} |',
      );
    }
    // ignore: avoid_print
    print('$plainItems plain FD positives detected\n$out');
    final miss = Platform.environment['RERENDER_MISSES'];
    if (miss != null) File(miss).writeAsStringSync(misses.join('\n'));
    // Floors from the first full measurement (Dec 29 2026, #752): a channel
    // may only get better. The misses left are listed in RERENDER_MISSES.
    const floors = {
      'email_html_table': 99.0,
      'email_html_dl': 99.0,
      'whatsapp': 99.5,
      'sms': 97.5,
      // First measured Dec 29 2026 (#758) at 74.5%. The rest are mostly
      // what the terse form leaves out (a label it can't shorten, an old
      // and a new deposit number side by side).
      'sms_short': 74.0,
    };
    for (final k in renders.keys) {
      final it = items[k]!;
      expect(
        100 * it[1] / it[0],
        greaterThanOrEqualTo(floors[k]!),
        reason: '$k: items with every field kept',
      );
    }
  });
}
