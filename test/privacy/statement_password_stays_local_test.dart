import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Statement PDF passwords live only in the phone's secure storage
/// (statement_password_store.dart). Nothing that talks to a server may take
/// one: no repository method, no API route, no upload of the PDF itself.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('no repository method carries a statement password', () {
    final repo = read('lib/data/repository.dart');
    expect(repo, isNot(contains('setStatementPassword')));
    expect(repo, isNot(contains('statementPasswords(')));
  });

  test('the network layer never names statement passwords', () {
    final apiFiles = Directory('lib/data/api')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in apiFiles) {
      final s = f.readAsStringSync();
      expect(s, isNot(contains('statement-password')), reason: f.path);
      expect(s, isNot(contains('StatementPasswordStore')), reason: f.path);
      expect(s, isNot(contains('statement_password_store')), reason: f.path);
    }
  });

  test('the on-device repository never sends a statement upstream', () {
    final local = read('lib/data/local/local_repository.dart');
    expect(local, isNot(contains('s.uploadStatement(')));
    expect(local, contains("'statement_local_only'"));
  });
}
