// Report-only regression for miss classes found when the insurance and fixed
// deposit readers were run over a real mailbox (read only, never stored).
// Every case here is synthetic and brand neutral; one case per miss class.
// This test never fails on a miss: it prints which classes the readers still
// miss so each can be tracked as its own issue. It fails only if the fixture
// file itself is broken.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/insurance_mail.dart';

List<String> _insuranceProblems(
  Map<String, Object?> e,
  InsuranceMailResult? r,
) {
  final out = <String>[];
  if (e.containsKey('kind')) {
    final want = e['kind'];
    if (want == null && r != null) out.add('expected none, got ${r.kind.wire}');
    if (want != null && r?.kind.wire != want) {
      out.add('kind: expected $want, got ${r?.kind.wire}');
    }
  }
  if (e['kindNot'] != null && r?.kind.wire == e['kindNot']) {
    out.add('kind must not be ${e['kindNot']}');
  }
  if (r == null) return out;
  void eq(String key, Object? got) {
    if (e.containsKey(key) && '${e[key]}' != '$got') {
      out.add('$key: expected ${e[key]}, got $got');
    }
  }

  eq('renewsOn', r.renewsOn);
  eq('startOn', r.startOn);
  eq('premiumMinor', r.premiumMinor);
  eq('currency', r.currency);
  eq('policyKind', r.policyKind.wire);
  eq('claimStatus', r.claimStatus?.name);
  eq('claimAmountMinor', r.claimAmountMinor);
  if (e['hasPolicyRef'] == true && r.policyRefLast4 == null) {
    out.add('policy reference not read');
  }
  final inStatus = e['claimStatusIn'] as List?;
  if (inStatus != null && !inStatus.contains(r.claimStatus?.name)) {
    out.add(
      'claimStatus: expected one of $inStatus, got ${r.claimStatus?.name}',
    );
  }
  final inKind = e['policyKindIn'] as List?;
  if (inKind != null && !inKind.contains(r.policyKind.wire)) {
    out.add('policyKind: expected one of $inKind, got ${r.policyKind.wire}');
  }
  return out;
}

List<String> _depositProblems(Map<String, Object?> e, DepositAdvice? r) {
  if (r == null) return ['expected an advice, got none'];
  final out = <String>[];
  void eq(String key, Object? got) {
    if (e.containsKey(key) && '${e[key]}' != '$got') {
      out.add('$key: expected ${e[key]}, got $got');
    }
  }

  eq('kind', r.kind.name);
  eq('currency', r.currency);
  eq('principalMinor', r.principalMinor);
  eq('country', r.country);
  eq('last4', r.last4);
  final inKind = e['kindIn'] as List?;
  if (inKind != null && !inKind.contains(r.kind.name)) {
    out.add('kind: expected one of $inKind, got ${r.kind.name}');
  }
  return out;
}

void main() {
  test('real mailbox miss classes (report only)', () {
    final cases = (jsonDecode(
      File('test/fixtures/realmail_classes/cases.json').readAsStringSync(),
    ) as List).cast<Map<String, Object?>>();
    expect(cases, isNotEmpty);
    final report = StringBuffer('\nReal mailbox miss classes\n');
    var still = 0;
    for (final c in cases) {
      final e = (c['expect'] as Map).cast<String, Object?>();
      final from = c['from'] as String;
      final subject = c['subject'] as String;
      final body = c['body'] as String;
      final problems = c['reader'] == 'insurance'
          ? _insuranceProblems(
              e,
              detectInsuranceMail(
                from: from,
                subject: subject,
                body: body,
                receivedAt: DateTime.parse(c['receivedAt'] as String),
              ),
            )
          : _depositProblems(
              e,
              detectDepositAdvice(from: from, subject: subject, body: body),
            );
      if (problems.isNotEmpty) still++;
      report.writeln(
        '${c['class']}  ${problems.isEmpty ? 'OK  ' : 'MISS'}  '
        '${c['description']}'
        '${problems.isEmpty ? '' : '\n      ${problems.join('; ')}'}',
      );
    }
    report.writeln('$still of ${cases.length} classes still missed');
    // Report only: printed for tracking, never a failure.
    // ignore: avoid_print
    print(report);
  });
}
