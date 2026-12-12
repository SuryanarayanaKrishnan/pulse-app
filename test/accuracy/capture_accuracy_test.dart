@Tags(['accuracy'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

import 'accuracy_report.dart';

/// Capture accuracy per source and issuer, on the synthetic set from
/// `tool/gen_capture_set.py` (bank SMS and alert emails filled from wordings
/// found on public bank pages and open-source parsers, Wallet Shortcut
/// input, voice phrases, and arrivals of one purchase through several
/// sources). Every number is counted here; nothing is estimated.
///
/// A case is right when the outcome (booked or ignored), amount, currency,
/// direction, card digits and the merchant's first word all match. A dedupe
/// scenario is right when the person ends up with exactly the expected
/// number of transactions.
///
/// Rules only: this runs with no on-device model (CI has none).
void main() {
  final data = jsonDecode(
    File('test/fixtures/accuracy/capture.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final cases = [
    for (final c in data['cases']! as List) Map<String, Object?>.from(c as Map),
  ];

  String? check(ParsedTransaction? p, Map<String, Object?> e) {
    if (e['outcome'] == 'skip') {
      return p == null ? null : 'booked ${p.amountMinor} but should be ignored';
    }
    if (p == null) return 'not booked';
    final why = <String>[];
    if (p.amountMinor != e['amt']) why.add('amount ${p.amountMinor}');
    if (p.currency != e['cur']) why.add('currency ${p.currency}');
    if (p.direction.name != e['dir']) why.add('direction ${p.direction.name}');
    if (e['l4'] != null && p.last4 != e['l4']) why.add('card ${p.last4}');
    final m = e['merchant'] as String?;
    if (m != null && !(p.merchantRaw ?? '').toLowerCase().contains(m)) {
      why.add('merchant "${p.merchantRaw}"');
    }
    return why.isEmpty ? null : why.join(', ');
  }

  ParsedTransaction? fromWallet(String text, DateTime at) {
    final w = text.startsWith('pulse://')
        ? ShortcutTransaction.tryParse(Uri.parse(text), now: at)
        : ShortcutTransaction.fromWalletText(text, now: at);
    if (w == null) return null;
    return ParsedTransaction(
      amountMinor: w.amountMinor,
      currency: w.currency,
      direction: w.direction == 'credit' ? Direction.credit : Direction.debit,
      merchantRaw: w.merchant,
      last4: w.last4,
    );
  }

  String emailText(Map<String, Object?> c, DateTime at) => BankEmail(
    id: 'x',
    from: c['sender']! as String,
    subject: (c['subject'] ?? '') as String,
    receivedAt: at,
    body: htmlToText(c['text']! as String),
  ).alertText;

  test('capture accuracy per source and issuer', () async {
    final bySource = Tally('Capture: right answers by source');
    final bySourceIssuer = <String, Tally>{};
    final byTemplate = Tally('Capture: right answers by wording');

    for (final c in cases) {
      final source = c['source']! as String;
      final issuer = c['issuer']! as String;
      final text = c['text']! as String;
      final e = Map<String, Object?>.from(c['expect']! as Map);
      final at = DateTime.tryParse('${c['at']}') ?? DateTime.utc(2026, 11, 5);
      String? why;
      switch (source) {
        case 'sms':
          why = check(
            defaultParserRegistry.parse(
              text,
              sender: c['sender'] as String?,
              receivedAt: at,
            ),
            e,
          );
        case 'email':
          why = check(
            defaultParserRegistry.parse(
              emailText(c, at),
              sender: c['sender'] as String?,
              receivedAt: at,
            ),
            e,
          );
        case 'wallet tap':
          why = check(fromWallet(text, at), e);
        case 'voice':
          final v = parseVoiceEntry(text);
          final w = <String>[];
          final amt = v.amount == null ? null : (v.amount! * 100).round();
          if (amt != e['amt']) w.add('amount $amt');
          final m = e['merchant'] as String?;
          if (m != null && !(v.merchant ?? '').toLowerCase().contains(m)) {
            w.add('merchant "${v.merchant}"');
          }
          if (v.income != e['income']) w.add('income ${v.income}');
          if (v.daysAgo != e['days']) w.add('days ago ${v.daysAgo}');
          why = w.isEmpty ? null : w.join(', ');
      }
      final ok = why == null;
      final label = '$issuer: ${c['template']}';
      bySource.one(source, ok);
      (bySourceIssuer[source] ??= Tally(
        '$source by issuer and wording',
      )).one(label, ok, '${text.replaceAll('\n', ' / ')} -> $why');
      byTemplate.one('$source / $label', ok);
    }

    // ---- cross-source duplicates, through the real ingest pipeline ----
    final dedupe = Tally('Duplicates: scenarios that end with the right count');
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    for (final s in data['dedupe']! as List) {
      final sc = Map<String, Object?>.from(s as Map);
      final db = PulseDatabase(NativeDatabase.memory());
      final pipe = IngestPipeline(db, clock: () => DateTime.utc(2026, 12, 20));
      var n = 0;
      for (final a in sc['arrivals']! as List) {
        final ar = Map<String, Object?>.from(a as Map);
        final at = DateTime.parse(ar['at']! as String);
        final text = ar['text']! as String;
        final id = 'x${(ar['kind'], text, ar['at']).hashCode}';
        n++;
        switch (ar['kind']) {
          case 'sms':
            await pipe.ingest(
              IngestInput(
                channel: TxnSource.sms,
                rawText: text,
                sender: ar['sender'] as String?,
                receivedAt: at,
                externalId: id,
              ),
            );
          case 'email':
            await pipe.ingest(
              IngestInput(
                channel: TxnSource.email,
                rawText: emailText(ar, at),
                sender: ar['sender'] as String?,
                title: ar['subject'] as String?,
                receivedAt: at,
                externalId: id,
              ),
            );
          case 'wallet':
            final w = ShortcutTransaction.fromWalletText(text, now: at)!;
            await pipe.ingest(
              IngestInput(
                channel: TxnSource.appleShortcut,
                receivedAt: at,
                externalId: id,
                fields: IngestFields(
                  amountMinor: w.amountMinor,
                  currency: w.currency,
                  merchant: w.merchant,
                  last4: w.last4,
                  postedAt: at,
                ),
              ),
            );
        }
      }
      final live = await (db.select(
        db.transactions,
      )..where((t) => t.deletedAt.isNull())).get();
      dedupe.one(
        sc['name']! as String,
        live.length == sc['expect'],
        '${sc['name']}: $n arrivals gave ${live.length}, expected '
        '${sc['expect']} (${live.map((t) => '${t.source} ${t.amountMinor} ${t.merchantRaw}').join('; ')})',
      );
      pipe.dispose();
      await db.close();
    }

    final b = StringBuffer('## Capture\n\n')
      ..writeln(bySource.table(groupHeader: 'Source'));
    for (final t in bySourceIssuer.values) {
      b.writeln(t.table(groupHeader: 'Issuer: wording'));
    }
    b.writeln(dedupe.table(groupHeader: 'Scenario'));
    b.writeln('### What failed (first 15 per source)\n');
    for (final e in bySourceIssuer.entries) {
      b.writeln('**${e.key}** (${e.value.fails.length})\n');
      for (final f in e.value.fails.take(15)) {
        b.writeln('- $f');
      }
      b.writeln();
    }
    b.writeln('**Duplicates** (${dedupe.fails.length})\n');
    for (final f in dedupe.fails.take(20)) {
      b.writeln('- $f');
    }
    writeReport('capture', b.toString());
    expect(bySource.all, cases.length);

    // Floors at what this fixed set measures today (rules only), so a change
    // that captures worse fails CI. Raise them as fixes land; never lower
    // them to make a change pass.
    expect(bySource.rate('sms'), greaterThanOrEqualTo(0.95));
    expect(bySource.rate('email'), greaterThanOrEqualTo(1.0));
    expect(bySource.rate('wallet tap'), greaterThanOrEqualTo(0.95));
    expect(bySource.rate('voice'), greaterThanOrEqualTo(1.0));
    expect(dedupe.overall, greaterThanOrEqualTo(0.95));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
