import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/widgets/primary_button.dart';
import 'package:pulse/core/widgets/widgets.dart' show Pill;
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/features/insurance/claim_sheet.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';

import '../journeys/journey_kit.dart';
import 'messy_kit.dart';

/// What a person could type into each new sheet, through Add to Wealth in
/// the real app: negatives (with a plain and a typographic minus), zero,
/// letters, rates over 100%, terms that end before they start, and an
/// amount too big to store. Each sheet must refuse what makes no sense
/// (its save button stays off) and never store something other than what
/// was typed.
bool _canSave(WidgetTester t, String key) =>
    t.widget<PrimaryButton>(find.byKey(Key(key))).onPressed != null;

/// Types [text] into [field] and records a problem when the save button's
/// state is not [expectSave].
Future<void> _expect(
  Journey j,
  List<String> problems,
  String sheet,
  String field,
  String text,
  String save, {
  required bool expectSave,
}) async {
  await j.type(field, text);
  final can = _canSave(j.tester, save);
  if (can != expectSave) {
    problems.add(
      '$sheet: typing "$text" in $field ${can ? 'lets it save' : 'blocks saving'}'
      '${expectSave ? ' (should save)' : ' (should be refused)'}',
    );
  }
}

void _report(List<String> problems) {
  final (fresh, known) = splitKnown(problems);
  // ignore: avoid_print
  if (known.isNotEmpty) print('KNOWN:\n${known.join('\n')}');
  expect(fresh, isEmpty, reason: fresh.join('\n'));
}

/// Twenty digits: too big to store, refused by every money field (#611).
const _tooBig = '99999999999999999999';

const _negatives = ['-5000', '−5000', '0', '0.00', 'abc', '', _tooBig];

void main() {
  testWidgets('car sheet: refuses bad prices, stores what was typed', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await j.addFromWealth('vehicle');
      await j.type('vehicle-name', 'Messy car');
      await j.tapKey('vehicle-date');
      await j.pickToday();
      for (final v in _negatives) {
        await _expect(
          j,
          problems,
          'car',
          'vehicle-price',
          v,
          'vehicle-save',
          expectSave: false,
        );
      }
      // The largest amount the sweep uses saves exactly.
      await _expect(
        j,
        problems,
        'car',
        'vehicle-price',
        '9,999,999,999.99',
        'vehicle-save',
        expectSave: true,
      );
      await j.tapKey('vehicle-save');
      final car = (await j.holdings('vehicle')).single;
      expect(car.vehicle!.purchasePriceMinor, 999999999999);

      // Too big to store: 20 digits must be refused, not saved as some
      // other number.
      await j.addFromWealth('vehicle');
      await j.type('vehicle-name', 'Too big car');
      await j.tapKey('vehicle-date');
      await j.pickToday();
      await j.type('vehicle-price', '99999999999999999999');
      if (_canSave(tester, 'vehicle-save')) {
        await j.tapKey('vehicle-save');
        final big = (await j.holdings('vehicle'))
            .where((h) => h.name == 'Too big car')
            .firstOrNull;
        if (big != null) {
          problems.add(
            'car: a 20 digit price saves as ${big.vehicle?.purchasePriceMinor} fils, '
            'not what was typed (should be refused)',
          );
          final total = await j.total();
          if (!total.isFinite || total < 0) {
            problems.add('car: net worth reads $total after a 20 digit price');
          }
        }
      } else {
        // Refused, as it should be: the sheet stays open with nothing
        // saved. Close it.
        expect(
          (await j.holdings('vehicle')).where((h) => h.name == 'Too big car'),
          isEmpty,
        );
        Navigator.of(tester.element(find.byKey(const Key('vehicle-save'))))
            .pop();
        await j.settle(4);
      }
      // Bought after today: the date picker should not offer it.
      await j.addFromWealth('vehicle');
      await j.type('vehicle-name', 'Future car');
      await j.type('vehicle-price', '50000');
      await j.tapKey('vehicle-date');
      final dialog = find.byType(DatePickerDialog);
      final picker = tester.widget<DatePickerDialog>(dialog);
      final last = picker.lastDate;
      if (CalDate(last.year, last.month, last.day) > journeyToday) {
        problems.add(
          'car: purchase date picker goes up to ${last.year}-${last.month}-${last.day}, '
          'after today (a purchase in the future)',
        );
      }
      await tester.tap(find.text('Cancel'));
      await j.settle(2);
    });
    _report(problems);
  });

  testWidgets('deposit sheet: refuses bad principal, rate and term', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await j.addFromWealth('deposit');
      await j.type('fd_bank', 'Messy Bank');
      await j.type('fd_rate', '5');
      await j.type('fd_months', '12');
      for (final v in _negatives) {
        await _expect(
          j,
          problems,
          'deposit',
          'fd_principal',
          v,
          'fd_save',
          expectSave: false,
        );
      }
      await j.type('fd_principal', '100000');
      for (final (v, ok) in [
        ('-1', false),
        ('0', false),
        ('101', false),
        ('99', true),
        ('0.01', true),
      ]) {
        await _expect(
          j,
          problems,
          'deposit',
          'fd_rate',
          v,
          'fd_save',
          expectSave: ok,
        );
      }
      for (final (v, ok) in [
        ('0', false),
        ('-3', false),
        ('601', false),
        ('600', true),
      ]) {
        await _expect(
          j,
          problems,
          'deposit',
          'fd_months',
          v,
          'fd_save',
          expectSave: ok,
        );
      }
      // A maturity date before the start is refused.
      await j.tap(find.widgetWithText(Pill, 'Maturity date'));
      await j.tapKey('fd_maturity');
      await j.pickDate(const CalDate(2026, 1, 1));
      if (_canSave(tester, 'fd_save')) {
        problems.add('deposit: a maturity date before the start saves');
      }
    });
    _report(problems);
  });

  testWidgets('bond sheet: refuses bad face value, units and coupon', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await j.addFromWealth('bond');
      await j.type('bond-issuer', 'Messy Finance');
      await j.type('bond-units', '10');
      await j.type('bond-rate', '6');
      await j.tapKey('bond-maturity');
      await j.pickDate(const CalDate(2030, 1, 1));
      for (final v in _negatives) {
        await _expect(
          j,
          problems,
          'bond',
          'bond-face',
          v,
          'bond-save',
          expectSave: false,
        );
      }
      await j.type('bond-face', '1000');
      for (final v in ['-1', '0', 'abc']) {
        await _expect(
          j,
          problems,
          'bond',
          'bond-units',
          v,
          'bond-save',
          expectSave: false,
        );
      }
      await j.type('bond-units', '1000');
      for (final (v, ok) in [
        ('-1', false),
        ('101', false),
        ('0', false),
        ('99', true),
      ]) {
        await _expect(
          j,
          problems,
          'bond',
          'bond-rate',
          v,
          'bond-save',
          expectSave: ok,
        );
      }
    });
    _report(problems);
  });

  testWidgets('retirement sheet: refuses a negative balance, keeps the rate', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await j.addFromWealth('retirement');
      await j.tapKey('retirement-scheme-ppf');
      await j.tap(find.text('Use today'));
      for (final v in ['-5000', '−5000', 'abc', '', _tooBig]) {
        await _expect(
          j,
          problems,
          'retirement',
          'retirement-balance',
          v,
          'retirement-save',
          expectSave: false,
        );
      }
      // A new account can hold nothing yet.
      await _expect(
        j,
        problems,
        'retirement',
        'retirement-balance',
        '0',
        'retirement-save',
        expectSave: true,
      );
      // A rate the sheet will not use must stop the save, not vanish.
      final rate = find.byKey(const Key('retirement-rate'));
      if (rate.evaluate().isEmpty) await j.tap(find.text('More details'));
      if (rate.evaluate().isEmpty) await j.reveal(rate);
      expect(rate, findsOneWidget, reason: 'PPF shows a rate field');
      {
        await _expect(
          j,
          problems,
          'retirement',
          'retirement-rate',
          '150',
          'retirement-save',
          expectSave: false,
        );
      }
    });
    _report(problems);
  });

  testWidgets('policy sheet: a negative premium is refused, not dropped', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await j.addFromWealth('policy');
      await j.tap(find.widgetWithText(Pill, 'Health'));
      await j.type('policy-insurer', '');
      if (_canSave(tester, 'policy-save')) {
        problems.add('policy: saves with no insurer');
      }
      await j.type('policy-insurer', 'Messy Insurance');
      await j.tapKey('policy-date');
      await j.pickToday();
      final premium = find.byKey(const Key('policy-premium'));
      if (premium.evaluate().isEmpty) await j.tapKey('policy-more');
      await _expect(
        j,
        problems,
        'policy',
        'policy-premium',
        '-500',
        'policy-save',
        expectSave: false,
      );
      await _expect(
        j,
        problems,
        'policy',
        'policy-premium',
        _tooBig,
        'policy-save',
        expectSave: false,
      );
      if (find.text('That amount is too big').evaluate().isEmpty) {
        problems.add(
          'policy: a 20 digit premium is refused without saying why',
        );
      }
      final sum = find.byKey(const Key('policy-sum'));
      if (sum.evaluate().isEmpty) await j.reveal(sum);
      if (sum.evaluate().isNotEmpty) {
        await j.type('policy-premium', '500');
        await _expect(
          j,
          problems,
          'policy',
          'policy-sum',
          '-1000000',
          'policy-save',
          expectSave: false,
        );
      }
    });
    _report(problems);
  });

  testWidgets('gratuity sheet: refuses a negative or zero salary', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      await j.addFromWealth('gratuity');
      await j.tapKey('gratuity_joined');
      await j.pickDate(const CalDate(2019, 3, 1));
      for (final v in ['-10000', '−10000', '0', 'abc', '', _tooBig]) {
        await _expect(
          j,
          problems,
          'gratuity',
          'gratuity_basic',
          v,
          'gratuity_save',
          expectSave: false,
        );
      }
      await _expect(
        j,
        problems,
        'gratuity',
        'gratuity_basic',
        '15000',
        'gratuity_save',
        expectSave: true,
      );
    });
    _report(problems);
  });

  testWidgets('claim sheet: refuses a bad amount; approved over claimed', (
    tester,
  ) async {
    final problems = <String>[];
    await journey(tester, (j) async {
      final policy = await j.app.real(
        () => j.app.container
            .read(insuranceServiceProvider)
            .savePolicy(
              const InsurancePolicy(
                id: '',
                kind: PolicyKind.health,
                insurer: 'Messy Health',
                renewsOn: CalDate(2027, 6, 1),
              ),
            ),
      );
      await j.app.go('/insurance');
      // ignore: unawaited_futures
      openClaimSheet(tester.element(find.byType(Scaffold).last), policy);
      await j.settle(4);
      for (final v in _negatives) {
        await _expect(
          j,
          problems,
          'claim',
          'claim-amount',
          v,
          'claim-save',
          expectSave: false,
        );
      }
      await j.type('claim-amount', '1000');
      await j.tapKey('claim-status-paid');
      final approved = find.byKey(const Key('claim-approved'));
      if (approved.evaluate().isEmpty) await j.reveal(approved);
      await _expect(
        j,
        problems,
        'claim',
        'claim-approved',
        '5000',
        'claim-save',
        expectSave: false,
      );
      await j.type('claim-approved', '1000');
      final paid = find.byKey(const Key('claim-paid'));
      if (paid.evaluate().isEmpty) await j.reveal(paid);
      await _expect(
        j,
        problems,
        'claim',
        'claim-paid',
        '9000',
        'claim-save',
        expectSave: false,
      );
    });
    _report(problems);
  });
}
