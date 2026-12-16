import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/statement_import.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_statements.dart';
import 'package:pulse/data/statements.dart';

Map<String, Object?> _statementMail(String id, {List<Object?>? parts}) => {
  'id': id,
  'payload': {
    'mimeType': 'multipart/mixed',
    'headers': [
      {'name': 'From', 'value': 'Emirates NBD <estatements@emiratesnbd.com>'},
      {'name': 'Subject', 'value': 'Your credit card e-statement'},
    ],
    'parts':
        parts ??
        [
          {
            'mimeType': 'text/plain',
            'body': {'size': 20},
          },
          {
            'mimeType': 'application/pdf',
            'filename': 'Statement_$id.pdf',
            'body': {'attachmentId': 'att-$id', 'size': 1000},
          },
        ],
  },
};

/// A mailbox faked at Gmail's API.
class _Mailbox implements GmailFileReader {
  final messages = <String, Map<String, Object?>>{};
  final queries = <String>[];
  final downloaded = <String>[];
  final failOnce = <String>{};

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    queries.add(query);
    return GmailPage(messages.keys.toList(), null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async {
    if (failOnce.remove(id)) throw StateError('offline');
    return messages[id]!;
  }

  @override
  Future<Uint8List> attachment(String messageId, String attachmentId) async {
    downloaded.add(attachmentId);
    return Uint8List.fromList([1, 2, 3]);
  }
}

void main() {
  late PulseDatabase db;
  late _Mailbox box;
  late List<(String, String?)> uploaded;
  late Set<String> locked;
  late GmailStatementPull pull;
  const conn = EmailConnection(
    id: 'device:me@gmail.com',
    email: 'me@gmail.com',
    status: 'active',
  );
  Future<GmailAccess?> access(String _) async => GmailAccess(
    token: 't',
    email: 'me@gmail.com',
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
  );

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    box = _Mailbox();
    uploaded = [];
    locked = {};
    pull = GmailStatementPull(
      db: db,
      readerFor: (_) => box,
      upload: (bytes, filename, institution) async {
        if (locked.contains(filename)) {
          throw StatementImportException.couldNotOpen;
        }
        uploaded.add((filename, institution));
        return true;
      },
    );
  });

  test('a statement PDF is downloaded and read on the phone', () async {
    box.messages['m1'] = _statementMail('m1');
    expect(await pull.pull(conn, access), 1);
    expect(uploaded.single.$1, 'Statement_m1.pdf');
    // The bank comes from the sender's address.
    expect(uploaded.single.$2, isNotNull);
    expect(box.queries.single, contains('filename:pdf'));
    expect(box.queries.single, contains('from:emiratesnbd.com'));
  });

  test('each email is read once, however often it runs', () async {
    box.messages['m1'] = _statementMail('m1');
    await pull.pull(conn, access);
    expect(await pull.pull(conn, access), 0);
    expect(box.downloaded, ['att-m1']);
  });

  test('a locked or unreadable file is not fetched again', () async {
    box.messages['m1'] = _statementMail('m1');
    locked.add('Statement_m1.pdf');
    expect(await pull.pull(conn, access), 0);
    await pull.pull(conn, access);
    expect(box.downloaded, ['att-m1']);
  });

  test('offline emails are tried again next time', () async {
    box.messages['m1'] = _statementMail('m1');
    box.failOnce.add('m1');
    expect(await pull.pull(conn, access), 0);
    expect(await db.setting(GmailStatementPull.markKey(conn.email)), isNull);
    expect(await pull.pull(conn, access), 1);
    expect(await db.setting(GmailStatementPull.markKey(conn.email)), isNotNull);
  });

  test('a mailbox that needs signing in again is skipped quietly', () async {
    box.messages['m1'] = _statementMail('m1');
    Future<GmailAccess?> none(String _) async => null;
    final failing = GmailStatementPull(db: db, upload: (_, _, _) async => true);
    expect(await failing.pull(conn, none), 0);
  });

  test('PDFs nested in parts are found; other files are not', () {
    final msg = _statementMail(
      'm2',
      parts: [
        {
          'mimeType': 'multipart/alternative',
          'parts': [
            {
              'mimeType': 'text/html',
              'body': {'size': 5},
            },
          ],
        },
        {
          'mimeType': 'multipart/mixed',
          'parts': [
            {
              'mimeType': 'application/octet-stream',
              'filename': 'CARD.PDF',
              'body': {'attachmentId': 'a1'},
            },
            {
              'mimeType': 'image/png',
              'filename': 'logo.png',
              'body': {'attachmentId': 'a2'},
            },
          ],
        },
      ],
    );
    final files = pdfAttachments(msg);
    expect(files.map((f) => (f.filename, f.attachmentId)), [
      ('CARD.PDF', 'a1'),
    ]);
  });

  test('the search asks for statements since the given day', () {
    final q = statementEmailQuery(DateTime.utc(2026, 3, 5), domains: ['x.ae']);
    expect(q, startsWith('(from:x.ae) filename:pdf'));
    expect(q, contains('after:2026/03/05'));
    expect(q, contains('-category:promotions'));
  });
}
