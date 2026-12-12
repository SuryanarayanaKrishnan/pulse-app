import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/statement_import.dart';
import 'package:pulse/core/engine/statement_passwords.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/statement_password_store.dart';

/// Muse #261 and #262: which passwords a locked statement is tried with, what
/// the screen says when they fail, and the bank-published ADIB rule.
class RecordingExtractor implements PdfTextExtractor {
  final tried = <List<String>>[];
  @override
  Future<PdfReadResult> extract(Uint8List bytes, List<String> passwords) async {
    tried.add(List.of(passwords));
    return const PdfReadResult(PdfReadStatus.needsPassword);
  }
}

Uint8List _pdf() => Uint8List.fromList('%PDF-1.7 locked'.codeUnits);

void main() {
  late PulseDatabase db;
  late MemoryStatementPasswordStore passwords;
  late RecordingExtractor pdf;
  late LocalStatementService svc;

  setUp(() {
    db = PulseDatabase(NativeDatabase.memory());
    passwords = MemoryStatementPasswordStore();
    pdf = RecordingExtractor();
    svc = LocalStatementService(db: db, passwords: passwords, extractor: pdf);
  });
  tearDown(() => db.close());

  Future<StatementImportException> lockedUpload(String? institution) async {
    try {
      await svc.upload(
        bytes: _pdf(),
        filename: 'statement.pdf',
        institution: institution,
      );
    } on StatementImportException catch (e) {
      return e;
    }
    fail('a locked PDF should ask for its password');
  }

  test(
    'another bank\'s password is never tried on a known bank\'s statement',
    () async {
      await passwords.save('fab', 'fab-secret');
      await passwords.save('enbd', 'enbd-secret');
      await lockedUpload('enbd');
      expect(pdf.tried.single, ['enbd-secret']);
    },
  );

  test('only derived guesses failed: the screen asks, it does not blame a saved password', () async {
    await passwords.save('fab', 'fab-secret');
    await passwords.saveDetails(
      const StatementDetails(birthDate: CalDate(1980, 3, 5)),
    );
    final e = await lockedUpload('sib');
    expect(pdf.tried.single, ['050380']);
    expect(e.problem, StatementProblem.passwordNeeded);
  });

  test('a saved password for this bank failed: the screen says so', () async {
    await passwords.save('sib', 'old-one');
    final e = await lockedUpload('sib');
    expect(e.problem, StatementProblem.wrongPassword);
  });

  test('an unknown bank tries saved passwords, capped', () async {
    for (var i = 0; i < 20; i++) {
      await passwords.save('bank$i', 'pw$i');
    }
    await lockedUpload(null);
    expect(pdf.tried.single.length, maxUnlockAttempts);
  });

  test(
    'ADIB: first four letters of the name and DDMMYY, as adib.com publishes',
    () {
      expect(
        derivedPasswords(
          'adib',
          const StatementDetails(
            firstName: 'ALI AHMED',
            birthDate: CalDate(2001, 2, 1),
          ),
        ),
        ['alia010201'],
      );
      expect(
        derivedPasswords(
          'adib',
          const StatementDetails(
            firstName: 'Mohammed',
            birthDate: CalDate(1974, 10, 22),
          ),
        ),
        ['moha221074'],
      );
      expect(
        derivedPasswords(
          'adib',
          const StatementDetails(
            firstName: 'Ali',
            birthDate: CalDate(2001, 2, 1),
          ),
        ),
        isEmpty,
        reason: 'three letters is not enough to know the rest',
      );
    },
  );

  test('rules only third-party sites publish are not guessed', () {
    for (final bank in ['adcb', 'alhilal', 'dubaifirst']) {
      expect(derivableBanks, isNot(contains(bank)));
    }
  });

  test('the password sheet keeps the old password when a new one fails', () {
    final src = File('lib/features/statements/statements_screen.dart')
        .readAsStringSync();
    expect(src, contains('final previous = await store.read(_inst!);'));
    expect(src, contains('await store.save(_inst!, previous);'));
  });

  test('reset everything deletes locked statement files', () {
    final src = File('lib/core/privacy/reset_everything.dart')
        .readAsStringSync();
    expect(src, contains('PrivateLockedFileStore.wipeAll'));
  });

  test('locked statement files are kept out of iOS backup', () {
    final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(swift, contains('isExcludedFromBackup = true'));
    final dart = File('lib/data/local/statement_service.dart')
        .readAsStringSync();
    expect(dart, contains("'excludeFromBackup'"));
  });
}
