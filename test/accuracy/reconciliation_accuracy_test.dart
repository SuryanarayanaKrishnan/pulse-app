@Tags(['accuracy'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/statement_password_store.dart';

import 'accuracy_report.dart';

/// Statement as the final check: what Pulse captured during the month meets
/// the bank's statement. Measured on the 64 synthetic statements
/// (`tool/gen_accuracy_set.py`), each with a made-up month of captures:
///
///  * captured as is (SMS a day or two before the bank posts it, merchant
///    written differently): must link to the statement line, no second row;
///  * captured in the foreign currency (the bank bills AED): must link;
///  * captured with a different amount (tip, hotel deposit settled lower):
///    must link or be offered as "same purchase", never two silent rows;
///  * never captured: must be added from the statement;
///  * captured but not on the statement: must be listed as such.
///
/// Every number is counted here; nothing is estimated.
void main() {
  final all = [
    for (final s in jsonDecode(
      File('test/fixtures/accuracy/statements.json').readAsStringSync(),
    ) as List)
      Map<String, Object?>.from(s as Map),
  ];

  test('statement reconciliation per case and issuer', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final byCase = Tally('Reconciliation: statement lines handled right');
    final byIssuer = Tally('Reconciliation by issuer');
    final noDup = Tally('Statements that end with no duplicate rows');
    final mismatchHow = Tally('Different amount: what Pulse did (count)');

    for (var si = 0; si < all.length; si++) {
      final s = all[si];
      final id = s['id']! as String;
      final issuer = s['issuer']! as String;
      final exp = Map<String, Object?>.from(s['expected']! as Map);
      final last4 = exp['last4'] as String?;
      final lines = [
        for (final l in exp['lines']! as List)
          Map<String, Object?>.from(l as Map),
      ];
      final rnd = Random(si);
      final db = PulseDatabase(NativeDatabase.memory());
      final pipe = IngestPipeline(db, clock: () => DateTime.utc(2027, 2, 1));
      final svc = LocalStatementService(
        db: db,
        passwords: MemoryStatementPasswordStore(),
        extractor: const PdfrxTextExtractor(initialize: pdfrxInitialize),
        pipeline: pipe,
      );
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: 'card',
              type: 'credit_card',
              name: 'Card',
              institution: Value(issuer),
              last4: Value(last4),
            ),
          );

      // ---- a month of captures ----
      final kind = <int, String>{};
      final capturedId = <int, String>{};
      var n = 0;
      Future<String?> capture(
        int minor,
        String merchant,
        DateTime at, {
        String currency = 'AED',
      }) async {
        final o = await pipe.ingest(
          IngestInput(
            channel: TxnSource.sms,
            externalId: 'cap-$id-${n++}',
            receivedAt: at,
            fields: IngestFields(
              amountMinor: minor,
              currency: currency,
              merchant: merchant,
              last4: last4,
              postedAt: at,
            ),
          ),
        );
        return o.transactionId;
      }

      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (l['dir'] != 'debit') {
          kind[i] = 'credit (not captured)';
          continue;
        }
        final day = DateTime.parse(l['d']! as String);
        final at = DateTime.utc(
          day.year,
          day.month,
          day.day,
          9 + rnd.nextInt(12),
        ).subtract(Duration(days: rnd.nextInt(3)));
        final desc = l['desc']! as String;
        final words = desc.split(' ');
        final shown = words
            .take(2)
            .map((w) => w.isEmpty ? w : w[0] + w.substring(1).toLowerCase())
            .join(' ');
        final amt = l['amt']! as int;
        final r = rnd.nextDouble();
        if (l['fa'] != null) {
          kind[i] = 'captured in foreign currency';
          capturedId[i] = (await capture(
            l['fa']! as int,
            shown,
            at,
            currency: l['fc']! as String,
          ))!;
        } else if (r < 0.5) {
          kind[i] = 'captured as is';
          capturedId[i] = (await capture(amt, shown, at))!;
        } else if (r < 0.62) {
          kind[i] = 'captured, different amount';
          final changed = (amt * (rnd.nextBool() ? 1.08 : 0.9)).round();
          capturedId[i] = (await capture(changed, shown, at))!;
        } else {
          kind[i] = 'never captured';
        }
      }
      // One payment Pulse saw that the bank does not list.
      final first = DateTime.parse(lines.first['d']! as String);
      final extraId = (await capture(
        123457 + si,
        'Zz Extra Shop',
        DateTime.utc(first.year, first.month, first.day + 5, 12),
      ))!;

      // ---- the statement arrives ----
      final up = await svc.upload(
        bytes: utf8.encode(s['text']! as String),
        filename: '$id.txt',
      );
      final rec = await svc.reconciliation(up.id);
      final rows = await (db.select(
        db.statementLines,
      )..where((t) => t.statementId.equals(up.id))).get();
      final live = await (db.select(
        db.transactions,
      )..where((t) => t.deletedAt.isNull())).get();
      final liveIds = {for (final t in live) t.id};
      final mergeCaptured = {
        for (final m in rec.merges) m.captured.transactionId,
      };

      final used = <int>{};
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final k = kind[i]!;
        if (k.startsWith('credit')) continue;
        // The bank may post a line up to a few days after the purchase date
        // the test set records, so match on amount and the nearest date.
        final want = DateTime.parse(l['d']! as String);
        var rowIx = -1;
        var best = 99;
        for (var r = 0; r < rows.length; r++) {
          if (used.contains(rows[r].lineNo) ||
              rows[r].amountMinor != l['amt']) {
            continue;
          }
          final gap = DateTime.parse(rows[r].postedOn)
              .difference(want)
              .inDays
              .abs();
          if (gap <= 3 && gap < best) {
            best = gap;
            rowIx = r;
          }
        }
        String? why;
        if (rowIx < 0) {
          why = 'line not read';
        } else {
          final row = rows[rowIx];
          used.add(row.lineNo);
          final cap = capturedId[i];
          switch (k) {
            case 'captured as is':
            case 'captured in foreign currency':
              if (row.transactionId != cap) {
                why = 'not linked to the captured payment';
              }
            case 'captured, different amount':
              final linked = row.transactionId == cap;
              final offered = mergeCaptured.contains(cap);
              final gone = !liveIds.contains(cap);
              final listed = rec.capturedOnly.any(
                (c) => c.transactionId == cap,
              );
              if (!linked && !offered && !gone && !listed) {
                why = 'two rows, not offered, not listed';
              }
              mismatchHow.one(
                linked || gone
                    ? 'linked (bank amount kept)'
                    : offered
                    ? 'offered as same purchase'
                    : listed
                    ? 'listed as captured, not on statement'
                    : 'not flagged',
                true,
              );
            case 'never captured':
              final t = live.where((t) => t.id == row.transactionId);
              if (t.isEmpty) why = 'not added';
          }
        }
        byCase.one(k, why == null, '$id ${l['desc']} ${l['amt']}: $why');
        byIssuer.one(issuer, why == null);
      }
      final extraListed = rec.capturedOnly.any(
        (c) => c.transactionId == extraId,
      );
      byCase.one(
        'captured, not on the statement',
        extraListed,
        '$id extra payment not listed as captured-only',
      );
      byIssuer.one(issuer, extraListed);

      // Rows that are the same purchase twice, with no offer to merge.
      final dupes = <String>[];
      final seen = <String, String>{};
      for (final t in live) {
        final key =
            '${t.amountMinor}|${t.postedAt.toUtc().toIso8601String().substring(0, 10)}';
        final other = seen[key];
        if (other != null &&
            !mergeCaptured.contains(t.id) &&
            !mergeCaptured.contains(other)) {
          dupes.add('${t.merchantRaw} ${t.amountMinor}');
        }
        seen[key] = t.id;
      }
      noDup.one(issuer, dupes.isEmpty, '$id duplicates: ${dupes.join(', ')}');

      pipe.dispose();
      await db.close();
    }

    final b = StringBuffer('## Statement reconciliation\n\n')
      ..writeln(byCase.table(groupHeader: 'Case'))
      ..writeln(byIssuer.table(groupHeader: 'Issuer'))
      ..writeln(noDup.table(groupHeader: 'Issuer'))
      ..writeln(mismatchHow.table(groupHeader: 'Outcome'))
      ..writeln('### What failed (first 300)\n');
    for (final f in byCase.fails.take(300)) {
      b.writeln('- $f');
    }
    b.writeln('\n**Duplicates** (${noDup.fails.length})\n');
    for (final f in noDup.fails.take(20)) {
      b.writeln('- $f');
    }
    writeReport('reconciliation', b.toString());

    // Floors sit at today's measured numbers, so any slip fails the build.
    expect(byCase.overall, greaterThanOrEqualTo(0.995), reason: '$b');
    for (final c in [
      'captured as is',
      'never captured',
      'captured in foreign currency',
      'captured, not on the statement',
    ]) {
      expect(byCase.rate(c), 1.0, reason: c);
    }
    expect(
      byCase.rate('captured, different amount'),
      greaterThanOrEqualTo(0.97),
    );
    expect(noDup.overall, 1.0, reason: noDup.fails.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 8)));
}
