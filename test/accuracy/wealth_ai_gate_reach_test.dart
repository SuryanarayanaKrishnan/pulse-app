// REPORT ONLY (#762): how much of each held-out batch the on-device AI
// second reader could even see. The AI sees only mail the rules flag as a
// policy or deposit but cannot read in full; this counts, per batch, the
// positives the rules read in full, those that would reach the AI (fields
// missing, or unread but flagged), those out of its reach (the rules see
// nothing wealth-like), and the negatives that would reach it (a false
// positive risk the grounding and kind checks must stop). No model runs
// here: this measures the gate, not the AI's accuracy.
//
// Rule misses: a labelled positive whose rule reading is missing or gets a
// labelled kind, date, amount or reference wrong. The AI can only help on a
// miss that reaches it AND is a missing field: a wrong value the rules
// read stays (the rules' values always win).
//
// Prints a table; always passes. WEALTH_AI_BATCHES picks the batches
// (comma separated numbers), default 3 to 18.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/depository_ai.dart' show depositoryAiAsks;
import 'package:pulse/core/ai/wealth_ai.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/depository_cas.dart';
import 'package:pulse/core/engine/insurance_mail.dart';

String? _iso(CalDate? d) => d?.toIso();

class _Row {
  int pos = 0, complete = 0, aiFields = 0, aiUnread = 0, out = 0;
  int neg = 0, negReach = 0;
  int miss = 0, missReach = 0, missUnreached = 0, missWrongValue = 0;

  String line(String name) =>
      '| $name | $pos | $complete | $aiFields | $aiUnread | $out | $miss | '
      '$missReach | $missWrongValue | $missUnreached | $negReach of $neg |';
}

void main() {
  test('wealth AI gate reach (report only, always passes)', () {
    final pick = Platform.environment['WEALTH_AI_BATCHES'];
    final batches = pick == null
        ? [for (var i = 3; i <= 18; i++) i]
        : [for (final s in pick.split(',')) int.parse(s.trim())];
    final out = StringBuffer()
      ..writeln(
        '| Batch / reader | Positives | Rules complete | AI: fields | '
        'AI: unread | Out of reach | Rule misses | Misses reaching AI | '
        'of which wrong value (AI cannot fix) | Misses out of reach | '
        'Negatives reaching AI |',
      )
      ..writeln('|---|---|---|---|---|---|---|---|---|---|---|');
    for (final n in batches) {
      final dir = n == 1
          ? 'test/fixtures/fresh_heldout'
          : 'test/fixtures/fresh_heldout_$n';
      final insF = File('$dir/insurance.json');
      final depF = File('$dir/deposit.json');
      if (!insF.existsSync() || !depF.existsSync()) continue;
      final ins =
          ((jsonDecode(insF.readAsStringSync()) as Map)['cases'] as List)
              .cast<Map<String, dynamic>>();
      final dep =
          ((jsonDecode(depF.readAsStringSync()) as Map)['cases'] as List)
              .cast<Map<String, dynamic>>();

      final ri = _Row();
      for (final c in ins) {
        final from = c['from'] as String, subject = c['subject'] as String;
        final body = c['body'] as String;
        final r = detectInsuranceMail(
          from: from,
          subject: subject,
          body: body,
          receivedAt: DateTime.parse(c['received_at'] as String),
        );
        final unread =
            r == null &&
            insuranceUnread(from: from, subject: subject, body: body);
        final missing = r == null ? const <String>[] : insuranceMissing(r);
        final reach =
            unread ||
            (r != null &&
                missing.isNotEmpty &&
                r.kind != InsuranceMailKind.claimUpdate);
        final e = c['expect'] as Map<String, dynamic>?;
        if (e == null) {
          ri.neg++;
          if (reach) ri.negReach++;
          continue;
        }
        ri.pos++;
        if (r == null) {
          unread ? ri.aiUnread++ : ri.out++;
        } else if (reach) {
          ri.aiFields++;
        } else {
          ri.complete++;
        }
        bool wrong(String key, Object? got) =>
            e[key] != null && got != null && '${e[key]}' != '$got';
        bool absent(String key, Object? got) => e[key] != null && got == null;
        final kindWrong =
            r != null &&
            r.kind.wire != e['kind'] &&
            r.kind.wire != e['kind_alt'];
        final wrongValue =
            kindWrong ||
            wrong('renews_on', _iso(r?.renewsOn)) ||
            wrong('start_on', _iso(r?.startOn)) ||
            wrong('paid_on', _iso(r?.paidOn)) ||
            wrong('premium_minor', r?.premiumMinor) ||
            wrong('sum_insured_minor', r?.sumInsuredMinor) ||
            wrong('policy_last4', r?.policyRefLast4);
        final missingValue =
            r == null ||
            absent('renews_on', r.renewsOn) ||
            absent('premium_minor', r.premiumMinor) ||
            absent('policy_last4', r.policyRefLast4) ||
            absent('paid_on', r.paidOn);
        if (wrongValue || missingValue) {
          ri.miss++;
          if (reach) {
            ri.missReach++;
            if (wrongValue) ri.missWrongValue++;
          } else {
            ri.missUnreached++;
          }
        }
      }

      final rd = _Row();
      for (final c in dep) {
        final from = c['from'] as String, subject = c['subject'] as String;
        final body = c['body'] as String;
        final r = detectDepositAdvice(from: from, subject: subject, body: body);
        final unread =
            r == null &&
            depositUnreadKind(subject: subject, body: body) != null;
        final missing = r == null ? const <String>[] : depositMissing(r);
        final reach = unread || (r != null && missing.isNotEmpty);
        final e = c['expect'] as Map<String, dynamic>?;
        if (e == null) {
          rd.neg++;
          if (reach) rd.negReach++;
          continue;
        }
        rd.pos++;
        if (r == null) {
          unread ? rd.aiUnread++ : rd.out++;
        } else if (reach) {
          rd.aiFields++;
        } else {
          rd.complete++;
        }
        bool wrong(String key, Object? got) =>
            e[key] != null && got != null && '${e[key]}' != '$got';
        bool absent(String key, Object? got) => e[key] != null && got == null;
        final wrongValue =
            (r != null &&
                r.kind.name != e['kind'] &&
                r.kind.name != e['kind_alt']) ||
            wrong('principal_minor', r?.principal) ||
            wrong('rate_bps', r?.rateBps) ||
            wrong('matures_on', _iso(r?.maturityDate)) ||
            wrong('maturity_amount_minor', r?.maturityAmountMinor) ||
            wrong('last4', r?.last4);
        final missingValue =
            r == null ||
            absent('principal_minor', r.principal) ||
            absent('rate_bps', r.rateBps) ||
            absent('matures_on', r.maturityDate) ||
            absent('last4', r.last4);
        if (wrongValue || missingValue) {
          rd.miss++;
          if (reach) {
            rd.missReach++;
            if (wrongValue) rd.missWrongValue++;
          } else {
            rd.missUnreached++;
          }
        }
      }
      out
        ..writeln(ri.line('$n insurance'))
        ..writeln(rd.line('$n deposit'));

      // CAS: labelled debt holdings the parser missed or read without a
      // maturity, and how many of them the AI's row gate would ask about;
      // plus ISINs it would ask about that are no labelled debt holding.
      final labF = File('$dir/cas_labels.json');
      if (!labF.existsSync()) continue;
      final samples =
          ((jsonDecode(labF.readAsStringSync()) as Map)['samples'] as List)
              .cast<Map<String, dynamic>>();
      var want = 0, missed = 0, missedReach = 0, noMat = 0, extraAsk = 0;
      for (final smp in samples) {
        final f = File('$dir/${smp['file']}');
        if (!f.existsSync()) continue;
        final text = f.readAsStringSync();
        final r = parseDepositoryCas(text);
        final got = {for (final h in r.holdings) h.isin.toUpperCase(): h};
        final labelled = {
          for (final h in (smp['holdings'] as List).cast<Map>())
            '${h['isin']}'.toUpperCase(),
        };
        final asked = depositoryAiAsks(r);
        for (final isin in labelled) {
          want++;
          final h = got[isin];
          if (h == null) {
            missed++;
            if (asked.contains(isin)) missedReach++;
          } else if (h.maturesOn == null &&
              h.maturityYear == null &&
              !h.perpetual) {
            noMat++;
          }
        }
        extraAsk += asked.where((i) => !labelled.contains(i)).length;
      }
      out.writeln(
        '| $n CAS | $want holdings | ${want - missed} read | '
        '$noMat read without maturity | missed $missed | of which the AI '
        'gate asks $missedReach | | | | | non-debt ISINs asked: $extraAsk |',
      );
    }
    // ignore: avoid_print
    print(out);
  });
}
