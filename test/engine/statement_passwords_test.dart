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
    expect(derivedPasswords('enbd', d), ['sara0503', 'Sara0503', 'SARA0503']);
    expect(derivedPasswords('eib', d), ['sara0503', 'Sara0503', 'SARA0503']);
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

  test('embossed characters, not just letters, are tried (EI wording)', () {
    String? hit(String name, String want) =>
        derivedPasswords(
          'eib',
          StatementDetails(birthDate: CalDate(1990, 3, 5), firstName: name),
        ).contains(want)
        ? want
        : null;
    expect(hit('AHMED', 'AHME0503'), 'AHME0503');
    expect(hit('AL-SAYED', 'AL-S0503'), 'AL-S0503');
    expect(hit("O'BRIEN", "O'BR0503"), "O'BR0503");
    expect(hit('MARY ANN', 'MARY0503'), 'MARY0503');
  });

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
