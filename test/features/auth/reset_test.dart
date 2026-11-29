import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/statement_password_store.dart';
import 'package:pulse/features/auth/reset.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('wipeLocalData clears ledger rows, saved passwords and flags', () async {
    SharedPreferences.setMockInitialValues({'pulse.session.onboarded': '1'});
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO accounts (id, name, kind) VALUES ('a1','Test','bank')",
    ).catchError((_) {});
    final pw = MemoryStatementPasswordStore();
    await pw.save('sib', 'secret');

    await wipeLocalData(db: db, passwords: pw);

    expect(await pw.saved(), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
    final rows = await db.customSelect('SELECT COUNT(*) c FROM accounts').get();
    expect(rows.single.read<int>('c'), 0);
    // Default categories are seeded again for the next start.
    final cats = await db.customSelect('SELECT COUNT(*) c FROM categories').get();
    expect(cats.single.read<int>('c'), greaterThan(0));
  });
}
