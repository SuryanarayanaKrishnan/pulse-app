@Tags(['accuracy'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/ocr_statement.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/statement_passwords.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/statement_service.dart';

import 'accuracy_report.dart';

/// Statement accuracy, measured on the synthetic set built by
/// tool/gen_accuracy_set.py (64 card statements from 16 UAE issuers, every
/// value made up):
///
///  * email statement: the statement PDF as a bank emails it, half of them
///    locked with the issuer's password rule;
///  * uploaded scan / uploaded photo: what real OCR read off a clean scan
///    and a tilted, blurred phone photo of the same page, put back into rows
///    by `ocr_statement.dart`.
///
/// A statement line counts as right only when its amount, direction, date
/// (posting may trail the purchase by up to 3 days) and merchant all match.
/// A line Pulse invents counts against it too.
void main() {
  final cases = [
    for (final e in jsonDecode(
      File('test/fixtures/accuracy/statements.json').readAsStringSync(),
    ) as List)
      Map<String, Object?>.from(e as Map),
  ];
  final ocr = <String, Map<String, Object?>>{};
  for (final f in Directory('test/fixtures/accuracy/ocr').listSync()) {
    if (f is! File || !f.path.endsWith('.json')) continue;
    final m = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    for (final e in m.entries) {
      ocr[e.key] = Map<String, Object?>.from(e.value! as Map);
    }
  }

  final summaryFails = <String>[];
  String norm(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// (right, expected, extra) for one parsed statement.
  (int, int, int, List<String>) score(
    List<ParsedStatement> parsed,
    Map<String, Object?> exp,
  ) {
    final want = [
      for (final l in exp['lines']! as List)
        Map<String, Object?>.from(l as Map),
    ];
    final got = [for (final p in parsed) ...p.lines];
    final used = <int>{};
    var right = 0;
    final miss = <String>[];
    for (final w in want) {
      final d = parseDate(w['d']! as String)!;
      final dir = w['dir'] == 'credit' ? Direction.credit : Direction.debit;
      final key = norm(w['desc']! as String);
      var hit = -1;
      for (var i = 0; i < got.length; i++) {
        if (used.contains(i)) continue;
        final g = got[i];
        final lag = g.postedOn.daysSince(d);
        if (g.amountMinor != w['amt'] ||
            g.direction != dir ||
            lag < 0 ||
            lag > 3) {
          continue;
        }
        final gd = norm(g.description);
        final firstWord = norm((w['desc']! as String).split(' ').first);
        if (!(gd.contains(firstWord) || key.contains(gd) && gd.length >= 4)) {
          continue;
        }
        hit = i;
        break;
      }
      if (hit >= 0) {
        used.add(hit);
        right++;
      } else {
        miss.add('${w['d']} ${w['desc']} ${w['amt']} ${w['dir']}');
      }
    }
    final extra = got.length - used.length;
    for (var i = 0; i < got.length; i++) {
      if (!used.contains(i)) {
        final g = got[i];
        miss.add(
          'EXTRA ${g.postedOn.toIso()} ${g.description} ${g.amountMinor} '
          '${g.direction.name}',
        );
      }
    }
    return (right, want.length, extra, miss);
  }

  /// Summary facts the app shows: due date, amount due, minimum due, card.
  (int, int) summaryScore(
    List<ParsedStatement> parsed,
    Map<String, Object?> e,
  ) {
    if (parsed.isEmpty) return (0, 4);
    final p = parsed.first;
    var ok = 0;
    final why = <String>[];
    void check(String name, Object? got, Object? want) {
      if (got == want) {
        ok++;
      } else {
        why.add('$name $got != $want');
      }
    }

    check('due', p.dueDate?.toIso(), e['due_date']);
    check('closing', p.closingMinor, e['closing']);
    check('min', p.minDueMinor, e['min_due']);
    check('last4', p.last4, e['last4']);
    if (why.isNotEmpty) summaryFails.add(why.join(', '));
    return (ok, 4);
  }

  final lineBy = <String, Tally>{
    'email statement': Tally('Email statement PDF: lines by issuer'),
    'uploaded scan': Tally('Uploaded scan (OCR): lines by issuer'),
    'uploaded photo': Tally('Uploaded phone photo (OCR): lines by issuer'),
    'photo, OCR order (no row rebuild)': Tally(
      'Phone photo read in recogniser order, without the row rebuild',
    ),
  };
  final summary = Tally('Summary facts (due date, amount due, minimum, card)');
  final unlock = Tally('Locked PDFs opened from the details asked once');
  final balanced = Tally(
    'Statements whose lines add up to the printed balance',
  );

  test('statement accuracy per source and issuer', () async {
    expect(cases.length, greaterThanOrEqualTo(60));
    const extractor = PdfrxTextExtractor(initialize: pdfrxInitialize);
    for (final c in cases) {
      final id = c['id']! as String;
      final issuer = c['issuer']! as String;
      final exp = Map<String, Object?>.from(c['expected']! as Map);

      void record(String source, List<ParsedStatement> parsed) {
        final (r, n, x, miss) = score(parsed, exp);
        lineBy[source]!.add(issuer, ok: r, all: n + x);
        for (final m in miss) {
          lineBy[source]!.fails.add('[$issuer $id] $m');
        }
        if (source != 'photo, OCR order (no row rebuild)') {
          final before = summaryFails.length;
          final (so, sn) = summaryScore(parsed, exp);
          if (summaryFails.length > before) {
            summaryFails.last = '[$source $id] ${summaryFails.last}';
          }
          summary.add(source, ok: so, all: sn);
          if (parsed.isNotEmpty) {
            balanced.one(
              source,
              statementBalances(parsed.first) ?? false,
              '$id gap ${balanceGap(parsed.first)} opening '
              '${parsed.first.openingMinor} closing ${parsed.first.closingMinor}',
            );
          }
        }
      }

      // ---- email statement PDF ----
      final pw = Map<String, Object?>.from(c['password']! as Map);
      final det = Map<String, Object?>.from(pw['details']! as Map);
      final details = StatementDetails(
        birthDate: parseDate(det['dob']! as String),
        mobile: det['mobile']! as String,
        firstName: det['name']! as String,
        cardLast6: det['card6']! as String,
      );
      final bytes = Uint8List.fromList(
        File('test/fixtures/accuracy/pdf/$id.pdf').readAsBytesSync(),
      );
      final key = detectStatementIssuer(c['text']! as String);
      var read = await extractor.extract(bytes, const []);
      if (pw['locked'] == true) {
        final rule = pw['rule']! as String;
        final auto = await extractor.extract(
          bytes,
          derivedPasswords(c['parser_key'] as String?, details),
        );
        if (rule != 'typed') {
          unlock.one(
            issuer,
            auto.status == PdfReadStatus.read,
            '$id rule $rule not derived',
          );
        }
        // A password the user typed once opens it from then on.
        read = auto.status == PdfReadStatus.read
            ? auto
            : await extractor.extract(bytes, [pw['value']! as String]);
      }
      expect(read.status, PdfReadStatus.read, reason: id);
      record('email statement', parseStatements(read.text, institution: key));

      // ---- uploads read by OCR ----
      final o = ocr[id]!;
      List<OcrPage> pages(String which) => [
        OcrPage([
          for (final l in o[which]! as List)
            OcrLine.fromJson(Map<String, Object?>.from(l as Map)),
        ]),
      ];
      for (final (source, which) in [
        ('uploaded scan', 'scan'),
        ('uploaded photo', 'photo'),
      ]) {
        final text = ocrStatementText(pages(which));
        record(
          source,
          parseStatements(text, institution: detectStatementIssuer(text)),
        );
      }
      final raw = [
        for (final l in o['photo']! as List) (l as Map)['t'] as String,
      ].join('\n');
      record(
        'photo, OCR order (no row rebuild)',
        parseStatements(raw, institution: detectStatementIssuer(raw)),
      );
    }

    final b = StringBuffer('## Statements\n\n');
    final sources = Tally('Statement lines by source');
    for (final e in lineBy.entries) {
      // The no-rebuild baseline is a comparison, not a way Pulse reads.
      if (e.key.contains('no row rebuild')) continue;
      sources.add(e.key, ok: e.value.ok, all: e.value.all);
    }
    b.writeln(sources.table(groupHeader: 'Source'));
    for (final t in lineBy.values) {
      b.writeln(t.table(groupHeader: 'Issuer'));
    }
    b.writeln(summary.table(groupHeader: 'Source'));
    b.writeln(balanced.table(groupHeader: 'Source'));
    b.writeln(unlock.table(groupHeader: 'Issuer'));
    b.writeln('### What failed (first 60 per source)\n');
    for (final e in lineBy.entries) {
      b.writeln('**${e.key}** (${e.value.fails.length})\n');
      for (final f in e.value.fails.take(60)) {
        b.writeln('- $f');
      }
      b.writeln();
    }
    b.writeln('**Summary facts** (${summaryFails.length})\n');
    for (final f in summaryFails) {
      b.writeln('- $f');
    }
    b.writeln('\n**Balance check** (${balanced.fails.length})\n');
    for (final f in balanced.fails) {
      b.writeln('- $f');
    }
    b.writeln('\n**Unlock** (${unlock.fails.length})\n');
    for (final f in unlock.fails) {
      b.writeln('- $f');
    }
    writeReport('statements', b.toString());

    // Floors at what this fixed set measures today, so a change that reads
    // statements worse fails CI instead of slipping through. Raise them as
    // the numbers improve; never lower them to make a change pass.
    expect(lineBy['email statement']!.overall, greaterThanOrEqualTo(0.995));
    expect(lineBy['uploaded scan']!.overall, greaterThanOrEqualTo(0.99));
    expect(lineBy['uploaded photo']!.overall, greaterThanOrEqualTo(0.97));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
