import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/emailed_statements.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/data/statement_password_store.dart';
import 'package:pulse/data/statements.dart';

import 'plan_support.dart';

/// The gate decisions behind the free and Plus split of Gmail (#576).

EmailConnection _conn(String id, {String status = 'active'}) =>
    EmailConnection(id: id, email: '$id@example.com', status: status);

class _CountingReader implements GmailReader {
  var searches = 0;
  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    searches++;
    return const GmailPage([], null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async => const {};
}

class _Files implements StatementFileSource {
  final fetched = <String>[];
  @override
  Future<Uint8List> statementFile(String id) async {
    fetched.add(id);
    return Uint8List.fromList(
      utf8.encode(
        'Sample Bank - Account statement\nAccount Number,XXXX1234\n\n'
        'Date,Description,Debit,Credit,Balance\n'
        '03/03/2026,Carrefour Marina,120.50,,5879.50\n',
      ),
    );
  }
}

const _emailed = Statement(
  id: 's1',
  institution: null,
  accountLabel: 'x',
  parse: ParseStatus.parsed,
  recon: ReconStatus.pending,
  source: 'gmail',
  filename: 'march.csv',
);

PulseDatabase _db() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return db;
}

void main() {
  tearDown(() => MailGate.current = MailAccess.free);

  group('features and labels', () {
    test(
      'each Gmail part is its own Plus feature, labelled in plain words',
      () {
        const mail = [
          PlusFeature.mailFullHistory,
          PlusFeature.mailAnySender,
          PlusFeature.mailStatements,
          PlusFeature.secondMailbox,
          PlusFeature.mailReminders,
        ];
        for (final f in mail) {
          expect(f.label, isNotEmpty);
          expect(f.label, isNot(contains('-')), reason: 'no dashes in UI text');
          expect(f.label[0], f.label[0].toUpperCase(), reason: 'sentence case');
          expect(const Entitlement.free().allows(f), isFalse);
          expect(const Entitlement(Plan.plus).allows(f), isTrue);
        }
      },
    );

    test('free reads alerts only; Plus reads every part', () {
      expect(MailAccess.of(const Entitlement.free()), MailAccess.free);
      expect(MailAccess.of(const Entitlement(Plan.plus)), MailAccess.plus);
      expect(freeMailFirstScanDays, 30);
      expect(gmailFirstFillDays, greaterThan(freeMailFirstScanDays));
    });
  });

  group('mailboxes', () {
    test('free reads the first working mailbox; Plus reads every one', () {
      final all = [_conn('a'), _conn('b'), _conn('c')];
      expect(mailboxesToRead(all, MailAccess.free).map((c) => c.id), ['a']);
      expect(mailboxesToRead(all, MailAccess.plus).map((c) => c.id), [
        'a',
        'b',
        'c',
      ]);
      expect(mailboxesToRead(const [], MailAccess.free), isEmpty);
    });
  });

  group('the plan reaches code outside the widget tree', () {
    test('MailGate follows purchase and cancel; loaded() waits for the '
        'saved plan', () async {
      final svc = FixedEntitlementService(Plan.plus);
      final c = ProviderContainer(
        overrides: [entitlementServiceProvider.overrideWithValue(svc)],
      );
      addTearDown(c.dispose);
      c.read(entitlementProvider);
      expect(MailGate.current, MailAccess.free, reason: 'free until loaded');
      final loaded = await c.read(entitlementProvider.notifier).loaded();
      expect(loaded.isPlus, isTrue);
      expect(c.read(entitlementProvider.notifier).hasLoaded, isTrue);
      expect(MailGate.current, MailAccess.plus);
      await c.read(entitlementProvider.notifier).cancel();
      expect(MailGate.current, MailAccess.free);
      await c.read(entitlementProvider.notifier).purchase(plusOffers.first);
      expect(MailGate.current, MailAccess.plus);
    });
  });

  group('receipts from any sender', () {
    GmailBackedReceiptSource source(
      _CountingReader reader,
      MailAccess Function() plan,
    ) => GmailBackedReceiptSource(
      connections: () async => [_conn('a'), _conn('b')],
      access: (id) async => GmailAccess(
        token: id,
        email: '$id@example.com',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
      readerFor: (_) => reader,
      plan: plan,
    );

    test('free: not configured and nothing is searched', () async {
      final reader = _CountingReader();
      final src = source(reader, () => MailAccess.free);
      expect(src.isConfigured, isFalse);
      expect(await src.fetch(since: DateTime.utc(2026, 12)), isEmpty);
      expect(reader.searches, 0);
    });

    test('Plus: both mailboxes searched', () async {
      final reader = _CountingReader();
      final src = source(reader, () => MailAccess.plus);
      expect(src.isConfigured, isTrue);
      await src.fetch(since: DateTime.utc(2026, 12));
      expect(reader.searches, 2);
    });

    test('with no plan given, the source follows MailGate', () async {
      final reader = _CountingReader();
      final src = GmailBackedReceiptSource(
        connections: () async => [_conn('a')],
        access: (id) async => null,
        readerFor: (_) => reader,
      );
      expect(src.isConfigured, isFalse);
      MailGate.current = MailAccess.plus;
      expect(src.isConfigured, isTrue);
    });

    test('a free scan leaves receipt marks alone; Plus after a pause reads '
        'the year again once', () async {
      final db = _db();
      // Never scanned: free just skips, nothing noted.
      expect(await receiptsMayScan(db, MailAccess.free), isFalse);
      expect(await db.setting(receiptsPausedKey), isNull);
      // Scanned on Plus, then Plus ended.
      await db.putSetting(ReceiptService.lastScanKey, '2026-11-01T00:00:00Z');
      await db.putSetting(ReceiptService.lookbackKey, '2025-11-01T00:00:00Z');
      expect(await receiptsMayScan(db, MailAccess.free), isFalse);
      expect(await db.setting(receiptsPausedKey), '1');
      expect(await db.setting(ReceiptService.lastScanKey), isNotNull);
      // Back on Plus: marks cleared so the stretch skipped is read.
      expect(await receiptsMayScan(db, MailAccess.plus), isTrue);
      expect(await db.setting(ReceiptService.lastScanKey), isNull);
      expect(await db.setting(ReceiptService.lookbackKey), isNull);
      expect(await db.setting(receiptsPausedKey), isNull);
      // Only once.
      await db.putSetting(ReceiptService.lastScanKey, '2026-12-20T00:00:00Z');
      expect(await receiptsMayScan(db, MailAccess.plus), isTrue);
      expect(await db.setting(ReceiptService.lastScanKey), isNotNull);
    });
  });

  group('emailed statements', () {
    test('free: nothing downloaded or marked; Plus then imports it', () async {
      final db = _db();
      final svc = LocalStatementService(
        db: db,
        passwords: MemoryStatementPasswordStore(),
      );
      final files = _Files();
      expect(
        await pullEmailedStatements(
          db: db,
          service: svc,
          files: files,
          remote: const [_emailed],
          plan: MailAccess.free,
        ),
        0,
      );
      expect(files.fetched, isEmpty);
      expect(await db.select(db.statements).get(), isEmpty);
      // Default: whatever MailGate says, here Plus.
      MailGate.current = MailAccess.plus;
      expect(
        await pullEmailedStatements(
          db: db,
          service: svc,
          files: files,
          remote: const [_emailed],
        ),
        1,
      );
      expect(files.fetched, ['s1']);
    });
  });
}
