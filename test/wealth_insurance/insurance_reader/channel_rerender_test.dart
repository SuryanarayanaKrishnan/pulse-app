// Channel re-render check (#749): every plain text positive of held-out
// batches 3 to 15 is re-rendered as an HTML mail, a WhatsApp business
// message and an SMS (see channel_rerender.dart), and each field the
// reader read right in the plain text must still be read right in the
// other channel. Fields the plain reading got wrong are not scored here
// (the batch reports score them).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/insurance_mail.dart';

import 'channel_rerender.dart';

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

/// Field name to "right?" for one reading against its labels.
Map<String, bool> _fields(InsuranceMailResult? r, Map<String, dynamic> e) {
  final out = <String, bool>{
    'detect': r != null,
    'kind':
        r != null &&
        (r.kind.wire == e['kind'] ||
            (e['kind_alt'] != null && r.kind.wire == e['kind_alt'])),
    'insurer': _nameMatches(r?.insurer, e['insurer_aliases'] as List),
  };
  if (e['policy_kind'] != null) {
    final got = r?.policyKind.wire;
    out['policy_kind'] =
        got == e['policy_kind'] ||
        (e['policy_kind_alt'] != null && got == e['policy_kind_alt']);
  }
  void eq(String key, Object? got) {
    final exp = e[key];
    if (exp == null) return;
    out[key] = got is String && exp is String
        ? got.toUpperCase() == exp.toUpperCase()
        : got == exp;
  }

  eq('renews_on', _iso(r?.renewsOn));
  eq('start_on', _iso(r?.startOn));
  eq('paid_on', _iso(r?.paidOn));
  eq('premium_minor', r?.premiumMinor);
  eq('currency', r?.currency);
  eq('sum_insured_minor', r?.sumInsuredMinor);
  eq('policy_last4', r?.policyRefLast4);
  eq('claim_status', r?.claimStatus?.wire);
  eq('claim_amount_minor', r?.claimAmountMinor);
  eq('end_reason', r?.endReason?.name);
  return out;
}

final _htmlRe = RegExp(
  r'<\s*(html|body|p|div|table|br)\b',
  caseSensitive: false,
);
const _notPlainTags = {'sms', 'whatsapp', 'app_digest', 'app_notification'};

void main() {
  test('plain text positives read the same as HTML, WhatsApp and SMS', () {
    final renders =
        <String, Rendered? Function(String, String, String, {String? brand})>{
          'email_html': toHtml,
          'email_html_stacked': toHtmlStacked,
          'whatsapp': toWhatsApp,
          'sms': toSms,
          // A terse text message in the insurer's short words (#761).
          'sms_short': toShortSms,
        };
    final kept = {for (final k in renders.keys) k: <String, int>{}};
    final items = {
      for (final k in renders.keys) k: [0, 0],
    };
    final misses = <String>[];
    var plainItems = 0;
    for (var b = 3; b <= 15; b++) {
      final f = File('test/fixtures/fresh_heldout_$b/insurance.json');
      final cases = ((jsonDecode(f.readAsStringSync()) as Map)['cases'] as List)
          .cast<Map<String, dynamic>>();
      for (final c in cases) {
        final e = c['expect'] as Map<String, dynamic>?;
        if (e == null) continue;
        final body = c['body'] as String;
        final tags = (c['tags'] as List? ?? const []).cast<String>();
        final channel = c['channel'] as String?;
        if (_htmlRe.hasMatch(body) ||
            tags.any(_notPlainTags.contains) ||
            (channel != null && channel != 'email_plain')) {
          continue;
        }
        final at = DateTime.parse(c['received_at'] as String);
        final from = c['from'] as String;
        final subject = c['subject'] as String;
        final plain = _fields(
          detectInsuranceMail(
            from: from,
            subject: subject,
            body: body,
            receivedAt: at,
          ),
          e,
        );
        final right = [
          for (final en in plain.entries)
            if (en.value) en.key,
        ];
        if (!plain['detect']!) continue;
        plainItems++;
        for (final ch in renders.entries) {
          // A long mail with tables never comes as one text message.
          if (ch.key.startsWith('sms') && !smsShaped(body)) continue;
          final r = ch.value(
            from,
            subject,
            body,
            brand: e['insurer'] as String?,
          );
          if (r == null) continue;
          final got = _fields(
            detectInsuranceMail(
              from: r.from,
              subject: r.subject,
              body: r.body,
              receivedAt: at,
            ),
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
    print('$plainItems plain positives detected\n$out');
    final miss = Platform.environment['RERENDER_MISSES'];
    if (miss != null) File(miss).writeAsStringSync(misses.join('\n'));
    // Floors from the first full measurement (Dec 29 2026, #749): a channel
    // may only get better. The misses left are listed in RERENDER_MISSES.
    const floors = {
      'email_html': 98.0,
      'email_html_stacked': 97.5,
      'whatsapp': 98.5,
      'sms': 98.5,
      'sms_short': 0.0,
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
