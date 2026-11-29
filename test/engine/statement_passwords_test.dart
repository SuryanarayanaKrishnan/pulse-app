import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/statement_passwords.dart';
import 'package:pulse/data/statement_password_store.dart';

// Invented person: born 5 March 1980, mobile ending 4567.
const d = StatementDetails(
  birthDate: CalDate(1980, 3, 5),
  mobile: '+971 50 123 4567',
  firstName: 'Sara',
  cardLast6: '123456',
);

void main() {
  test('each bank builds its password its own way', () {
    expect(derivedPasswords('sib', d), ['050380']);
    expect(derivedPasswords('mashreq', d), ['05031980']);
    expect(derivedPasswords('enbd', d), ['sara0503', 'Sara0503']);
    expect(derivedPasswords('eib', d), ['sara0503', 'Sara0503']);
    expect(derivedPasswords('fab', d), ['19804567']);
    expect(derivedPasswords('hsbc', d), ['050380123456']);
  });

  test('long names use the first four letters', () {
    const long = StatementDetails(
      birthDate: CalDate(1980, 3, 5),
      firstName: 'Alexander',
    );
    expect(derivedPasswords('enbd', long).first, 'alex0503');
  });

  test(
    'missing details give nothing, and banks needing more are not guessed',
    () {
      expect(derivedPasswords('sib', const StatementDetails()), isEmpty);
      expect(
        derivedPasswords(
          'fab',
          const StatementDetails(birthDate: CalDate(1980, 3, 5)),
        ),
        isEmpty,
      );
      expect(
        derivedPasswords(
          'hsbc',
          const StatementDetails(birthDate: CalDate(1980, 3, 5)),
        ),
        isEmpty,
      );
    },
  );

  test('an unknown bank tries every pattern once', () {
    expect(
      derivedPasswords(null, d),
      containsAll(['050380', '05031980', 'sara0503', '19804567']),
    );
  });

  test('details round-trip through the device store', () async {
    final store = MemoryStatementPasswordStore();
    expect(await store.readDetails(), isNull);
    await store.saveDetails(d);
    final back = (await store.readDetails())!;
    expect(derivedPasswords('sib', back), ['050380']);
    expect(StatementDetails.fromJson(d.toJson()).birthDate, d.birthDate);
    await store.clearDetails();
    expect(await store.readDetails(), isNull);
  });
}
