import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:pulse/core/engine/receipts/receipt_source.dart'
    show receiptSenderDomains;
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/emailed_statements.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_lookback.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/data/statement_password_store.dart';
import 'package:pulse/data/statements.dart';

import '../../flows/flow_harness.dart';
import 'plan_support.dart';

/// Journey (#576), on the app's own provider graph and ledger: a free user
/// connects two Gmails and gets bank and card alerts from the last 30 days
/// of the first one only, no receipts and no statements. They buy Plus: the
/// rest of the year is read once, the second Gmail and the receipts are
/// read, and the emailed statement opens with its saved password. Plus ends:
/// everything brought in stays, and only new bank alerts are read.
/// Every email and statement here is synthetic.

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

Map<String, Object?> _gmail(
  String id,
  DateTime at,
  String body, {
  required String from,
  String subject = 'Transaction alert',
  bool html = false,
}) => {
  'id': id,
  'internalDate': '${at.millisecondsSinceEpoch}',
  'payload': {
    'mimeType': html ? 'text/html' : 'text/plain',
    'headers': [
      {'name': 'From', 'value': from},
      {'name': 'Subject', 'value': subject},
    ],
    'body': {'data': _b64(body)},
  },
};

String _alert(double amount, String merchant) =>
    'Dear Customer, Purchase of AED ${amount.toStringAsFixed(2)} with Credit '
    'Card ending 1234 at $merchant, DUBAI. If you did not make this '
    'transaction, call 600 54 0000.';

Map<String, Object?> _bank(String id, DateTime at, double amount, String m) =>
    _gmail(
      id,
      at,
      _alert(amount, m),
      from: 'Emirates NBD <alerts@emiratesnbd.com>',
    );

/// One Gmail mailbox faked at the API. The bank-alert search (which names
/// the bank senders) finds only bank mail; the receipt search finds the
/// rest. Both honour `after:` and `before:` and answer newest first.
class _Mailbox implements GmailReader {
  final messages = <String, Map<String, Object?>>{};
  final bankQueries = <String>[];
  final receiptQueries = <String>[];
  final read = <String>[];

  void add(Map<String, Object?> m) => messages[m['id']! as String] = m;

  static DateTime? _day(String q, String word) {
    final m = RegExp('$word:(\\d{4})/(\\d{2})/(\\d{2})').firstMatch(q);
    return m == null
        ? null
        : DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    // The bank-alert search starts with its sender list; the receipt
    // search with its grouped subject words.
    final receipt = query.startsWith('((');
    (receipt ? receiptQueries : bankQueries).add(query);
    final after = _day(query, 'after')!;
    final before = _day(query, 'before');
    final hits =
        messages.values.where((m) {
          final at = DateTime.fromMillisecondsSinceEpoch(
            int.parse('${m['internalDate']}'),
            isUtc: true,
          );
          final from =
              '${((m['payload']! as Map)['headers'] as List).first['value']}';
          final domain = from.split('@').last.replaceAll('>', '');
          final isBank = domain == 'emiratesnbd.com';
          return !at.isBefore(after) &&
              (before == null || at.isBefore(before)) &&
              (receipt ? !isBank : query.contains('from:$domain'));
        }).toList()..sort(
          (x, y) => '${y['internalDate']}'.compareTo('${x['internalDate']}'),
        );
    return GmailPage([for (final m in hits) m['id']! as String], null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async {
    read.add(id);
    return messages[id]!;
  }
}

class _ByToken implements GmailReader {
  _ByToken(this.token, this.boxes);
  final Future<String> Function({bool fresh}) token;
  final Map<String, _Mailbox> boxes;
  @override
  Future<GmailPage> search(String q, {String? pageToken}) async =>
      boxes[await token()]!.search(q, pageToken: pageToken);
  @override
  Future<Map<String, Object?>> message(String id) async =>
      boxes[await token()]!.message(id);
}

/// The emailed statement as the server keeps it: still locked.
class _Files implements StatementFileSource {
  final fetched = <String>[];
  @override
  Future<Uint8List> statementFile(String id) async {
    fetched.add(id);
    return File('test/fixtures/statements/synthetic_card_locked.pdf')
        .readAsBytesSync();
  }
}

Statement _emailed(String id) => Statement(
  id: id,
  institution: null,
  accountLabel: 'Card',
  parse: ParseStatus.parsed,
  recon: ReconStatus.pending,
  source: 'gmail',
  filename: '$id.pdf',
);

/// The password the person saved for this bank, on this phone.
const _savedPassword = '19804567';

void main() {
  tearDown(() => MailGate.current = MailAccess.free);

  test('free reads 30 days of bank alerts from one Gmail; Plus back-fills '
      'once and reads everything; ending Plus keeps what came in', () async {
    final now = dubai(2026, 12, 20, 12);
    final plan = FixedEntitlementService(Plan.free);
    final boxes = {'c1': _Mailbox(), 'c2': _Mailbox()};
    final conns = [
      const EmailConnection(
        id: 'c1',
        email: 'me@example.com',
        status: 'active',
      ),
      const EmailConnection(
        id: 'c2',
        email: 'statements@example.com',
        status: 'active',
      ),
    ];
    GmailAccess access(String id) => GmailAccess(
      token: id,
      email: conns.firstWhere((c) => c.id == id).email,
      expiresAt: now.add(const Duration(days: 30)),
    );
    final passwords = MemoryStatementPasswordStore();
    await passwords.save('enbd', _savedPassword);

    final f = await Flow.open(
      now: now,
      overrides: [
        entitlementServiceProvider.overrideWithValue(plan),
        emailConnectionsProvider.overrideWith((ref) async => List.of(conns)),
        gmailFillServiceProvider.overrideWith(
          (ref) => GmailFillService(
            db: ref.watch(localDatabaseProvider)!,
            pipeline: ref.watch(ingestPipelineProvider)!,
            access: (id) async => access(id),
            readerFor: (t) => _ByToken(t, boxes),
          ),
        ),
        // Production's source, faked only at Gmail's API; its plan comes
        // from MailGate exactly as in the app.
        receiptSourceProvider.overrideWith(
          (ref) => GmailBackedReceiptSource(
            connections: () async => List.of(conns),
            access: (id) async => access(id),
            readerFor: (t) => _ByToken(t, boxes),
          ),
        ),
        statementPasswordStoreProvider.overrideWithValue(passwords),
        localStatementServiceProvider.overrideWith(
          (ref) => LocalStatementService(
            db: ref.watch(localDatabaseProvider)!,
            passwords: ref.watch(statementPasswordStoreProvider),
            extractor: const PdfrxTextExtractor(initialize: pdfrxInitialize),
            pipeline: ref.watch(ingestPipelineProvider),
          ),
        ),
      ],
      seed: (f) => f.repo.addCard(
        catalogId: 'enbd-skywards-infinite',
        last4: '1234',
        limit: 20000,
      ),
    );
    DateTime ago(int days) => now.subtract(Duration(days: days));
    boxes['c1']!
      ..add(_bank('b5', ago(5), 45, 'CARREFOUR'))
      ..add(_bank('b20', ago(20), 60, 'ENOC'))
      ..add(_bank('b90', ago(90), 120, 'NOON.COM'))
      ..add(_bank('b300', ago(300), 75, 'LULU HYPERMARKET'));
    // A receipt from a shop that sends no card alert (synthetic DubaiPay).
    final receipt = File(
      'test/fixtures/receipts/synthetic/dubaipay_salik_receipt.html',
    ).readAsStringSync().split('\n');
    boxes['c1']!.add(
      _gmail(
        'r3',
        ago(3),
        receipt.skip(2).join('\n'),
        from: receipt[0].substring(5).trim(),
        subject: receipt[1].substring(8).trim(),
        html: true,
      ),
    );
    expect(
      receiptSenderDomains,
      isNot(contains('emiratesnbd.com')),
      reason: 'the fake tells bank mail from receipts by sender',
    );
    boxes['c2']!.add(_bank('s2', ago(2), 30, 'ADNOC'));

    final files = _Files();
    Future<int> pullStatements(List<Statement> remote) => pullEmailedStatements(
      db: f.db,
      service: f.c.read(localStatementServiceProvider)!,
      files: files,
      remote: remote,
    );
    Future<List<double>> amounts() async {
      f.refresh();
      return [
        for (final t in await f.c.read(transactionsProvider.future)) t.amount,
      ]..sort();
    }

    // 1. Free: connect and read.
    final fill = f.c.read(gmailFillProvider.notifier);
    final ent = await f.c.read(entitlementProvider.notifier).loaded();
    expect(ent.isPlus, isFalse);
    await fill.start(force: true);
    expect(await amounts(), [
      45.0,
      60.0,
    ], reason: 'bank alerts from the last 30 days only');
    expect(boxes['c1']!.bankQueries, hasLength(1));
    expect(
      boxes['c1']!.bankQueries.single,
      contains('after:${_gmailDay(ago(freeMailFirstScanDays))}'),
    );
    expect(boxes['c1']!.read, isNot(contains('r3')), reason: 'no receipt');
    expect(boxes['c1']!.receiptQueries, isEmpty);
    expect(boxes['c2']!.bankQueries, isEmpty, reason: 'a second Gmail is Plus');
    expect(fill.state!.fullHistory, isFalse);
    expect(await pullStatements([_emailed('st1')]), 0);
    expect(files.fetched, isEmpty, reason: 'statement PDFs are Plus');
    expect(await f.db.select(f.db.statements).get(), isEmpty);
    // The free scan marks the oldest day it read, for an upgrade later.
    expect(await GmailLookback(f.db).reached('me@example.com'), isNotNull);

    // 2. Buy Plus: the rest is read at once.
    await f.c.read(entitlementProvider.notifier).purchase(plusOffers.first);
    expect(fill.upgradeFill, isNotNull, reason: 'an upgrade reads at once');
    await fill.upgradeFill;
    expect(await amounts(), [
      30.0,
      45.0,
      50.0,
      60.0,
      75.0,
      120.0,
    ], reason: 'full year, second Gmail, the receipt as its own payment');
    final c1Older = boxes['c1']!.bankQueries
        .where((q) => q.contains('before:'))
        .toList();
    expect(c1Older, hasLength(1), reason: 'the older months, read once');
    expect(
      c1Older.single,
      contains('before:${_gmailDay(ago(freeMailFirstScanDays - 1))}'),
      reason: 'starts right below what the free scan read',
    );
    expect(boxes['c1']!.read, contains('r3'));
    expect(boxes['c2']!.bankQueries, isNotEmpty);
    expect(fill.state!.fullHistory, isTrue);
    expect(await pullStatements([_emailed('st1')]), 1);
    expect(files.fetched, ['st1']);
    final st = await f.db.select(f.db.statements).getSingle();
    expect(st.source, 'gmail');
    expect(
      await f.db.select(f.db.statementLines).get(),
      isNotEmpty,
      reason: 'opened with the saved password',
    );

    // The statement's own lines are payments now too.
    final withStatement = await amounts();
    expect(withStatement.length, greaterThan(6));

    // 3. The back-fill happens once: a later read is only what is new.
    f.setNow(now.add(const Duration(hours: 4)));
    final olderBefore = boxes['c1']!.bankQueries
        .where((q) => q.contains('before:'))
        .length;
    await fill.start();
    expect(
      boxes['c1']!.bankQueries.where((q) => q.contains('before:')).length,
      olderBefore,
    );
    expect(await amounts(), withStatement, reason: 'nothing new, none twice');

    // 4. Plus ends: what came in stays, new Pro reading stops.
    await f.c.read(entitlementProvider.notifier).cancel();
    boxes['c1']!.add(
      _bank('b0', now.add(const Duration(hours: 5)), 15, 'ZOOM'),
    );
    boxes['c2']!.add(
      _bank('s0', now.add(const Duration(hours: 5)), 99, 'AMAZON.AE'),
    );
    f.setNow(now.add(const Duration(hours: 9)));
    final c2Searches = boxes['c2']!.bankQueries.length;
    final receiptSearches = boxes['c1']!.receiptQueries.length;
    await fill.start();
    expect(
      await amounts(),
      [...withStatement, 15.0]..sort(),
      reason: 'everything kept; the first Gmail still reads new alerts',
    );
    expect(boxes['c2']!.bankQueries.length, c2Searches);
    expect(boxes['c1']!.receiptQueries.length, receiptSearches);
    expect(await pullStatements([_emailed('st1'), _emailed('st2')]), 0);
    expect(files.fetched, ['st1'], reason: 'no new statement downloaded');
    expect(await f.db.select(f.db.statements).get(), hasLength(1));
  });
}

String _gmailDay(DateTime t) {
  final d = t.add(const Duration(hours: 4)); // Dubai day, as the fill uses
  return '${d.year}/${d.month.toString().padLeft(2, '0')}/'
      '${d.day.toString().padLeft(2, '0')}';
}
