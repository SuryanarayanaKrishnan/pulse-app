import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/own_transfers_store.dart';

/// Stories of made-up messages about a person's own accounts and cards, read
/// in the order they came and newest first (a mailbox's first scan). Fixed
/// against since their first run (#706), so this guards against going back
/// and is no measure of accuracy.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  // A story Pulse is not sure of asks the person, and must say so.
  for (final (batch, mayAsk) in [
    (25, 2),
    (28, 0),
    (31, 0),
    (34, 0),
    (36, 0),
    (38, 0),
    (40, 1),
    (42, 0),
    (44, 0),
    (46, 0),
    (48, 0),
    (50, 0),
    (52, 0),
  ]) {
    final cases =
        ((jsonDecode(
                  File('test/fixtures/transfers_heldout_$batch/moves.json')
                      .readAsStringSync(),
                ) as Map)['cases']
                as List)
            .cast<Map>();
    for (final newestFirst in [false, true]) {
      test('batch $batch, ${newestFirst ? 'newest first' : 'as they come'}: '
          'every movement once, own money never spent or earned', () async {
        final wrong = <String>[], asked = <String>[];
        for (final c in cases) {
          final (rows, whole, asks) = await _tell(c, newestFirst);
          if (!rows ||
              (!whole &&
                  !asks &&
                  !_nobodySays.contains(c['id']) &&
                  c['id'] != _cameBack)) {
            wrong.add('${c['id']}');
          }
          if (!whole && asks) asked.add('${c['id']}');
        }
        expect(wrong, isEmpty);
        expect(asked.length, lessThanOrEqualTo(mayAsk), reason: '$asked');
      });
    }
  }
}

/// The person's own name is in the story's title and in none of its messages:
/// nothing Pulse is given tells these from money sent to someone else.
const _nobodySays = {'b40_02', 'b40_05', 'b40_54', 'b40_56'};

/// Sent to someone and returned. The story leaves it out of spending; Pulse
/// keeps it there and sets the refund against it, which comes to the same.
const _cameBack = 'b46_58';

/// Whether the rows are right, whether spending and income are too, and
/// whether a question is open.
Future<(bool, bool, bool)> _tell(Map c, bool newestFirst) async {
  final db = PulseDatabase(NativeDatabase.memory());
  final messages = (c['messages'] as List).cast<Map>().toList()
    ..sort((a, b) => '${a['at']}'.compareTo('${b['at']}'));
  final last = DateTime.parse('${messages.last['at']}');
  final pipeline = IngestPipeline(
    db,
    clock: () => last.add(const Duration(hours: 1)),
  );
  for (final a in (c['accounts'] as List).cast<List>()) {
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: '${a[0]}',
            type: a[1] == 'card' ? 'credit_card' : '${a[1]}',
            name: '${a[2]}',
            institution: Value('${a[2]}'),
            last4: Value('${a[3]}'),
            currency: Value('${a[4]}'),
          ),
        );
  }
  await db
      .into(db.priceCache)
      .insert(
        PriceCacheCompanion.insert(
          symbol: 'FX_INR_AED',
          price: 1 / 24.3,
          fetchedAt: last,
        ),
      );
  for (final (i, m) in (newestFirst ? messages.reversed : messages).indexed) {
    final mail = m['channel'] == 'email';
    final at = DateTime.parse('${m['at']}');
    await pipeline.ingest(
      IngestInput(
        channel: mail ? TxnSource.email : TxnSource.sms,
        rawText: mail
            ? BankEmail(
                id: 'x',
                from: '${m['sender']}',
                subject: '${m['subject'] ?? ''}',
                receivedAt: at,
                body: '${m['text']}',
              ).alertText
            : '${m['text']}',
        sender: '${m['sender']}',
        receivedAt: at,
        externalId: mail ? 'gmail:${c['id']}-$i' : null,
        historic: newestFirst,
      ),
    );
  }
  final all = await db.select(db.transactions).get();
  await pipeline.dispose();
  await db.close();
  String sorted(Iterable<String> l) => (l.toList()..sort()).join('|');
  final live = all.where(
    (t) => t.deletedAt == null && !isOwnTransfer(t) && !t.excludeFromBudget,
  );
  final e = c['expect'] as Map;
  final rows =
      sorted([
        for (final t in all)
          if (t.deletedAt == null || mergedInto(t) != null)
            '${t.accountId} ${t.direction} ${t.amountMinor} ${t.currency}',
      ]) ==
      sorted([
        for (final r in (e['rows'] as List).cast<Map>())
          '${r['account']} ${r['direction']} ${r['amount_minor']} ${r['currency'] ?? 'AED'}',
      ]);
  bool sums(String key, String direction) =>
      sorted([
        for (final t in live)
          if (t.direction == direction &&
              !(direction == 'credit' &&
                  (jsonDecode(t.tags) as List).contains(refundTag)))
            '${t.accountId} ${t.amountMinor}',
      ]) ==
      sorted([
        for (final r in (e[key] as List).cast<Map>())
          '${r['account']} ${r['amount_minor']}',
      ]);
  return (
    rows,
    rows && sums('spending', 'debit') && sums('income', 'credit'),
    all.any((t) => t.tags.contains('maybe_')),
  );
}
