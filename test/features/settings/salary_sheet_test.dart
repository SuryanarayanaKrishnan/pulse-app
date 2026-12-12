import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/settings/salary_sheet.dart';

class _SalaryRepo extends MockPulseRepository {
  _SalaryRepo() : super(latency: Duration.zero);
  ManualSalary? saved;

  @override
  Future<ManualSalary?> manualSalary() async => saved;

  @override
  Future<void> setManualSalary(ManualSalary? salary) async => saved = salary;
}

void main() {
  Future<_SalaryRepo> pump(WidgetTester tester, {ManualSalary? current}) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = _SalaryRepo()..saved = current;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: Scaffold(body: SalarySheet(current: current)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    return repo;
  }

  testWidgets('monthly by default, as before', (tester) async {
    final repo = await pump(tester);
    final monthly = tester.widget<ChoiceChip>(
      find.byKey(const Key('salary_freq_monthly')),
    );
    expect(monthly.selected, isTrue);
    await tester.enterText(find.byKey(const Key('salary_amount')), '15000');
    await tester.pump();
    expect(find.byKey(const Key('salary_monthly_equiv')), findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(repo.saved!.amountMinor, 1500000);
    expect(repo.saved!.day, 25);
    expect(repo.saved!.frequency, PayFrequency.monthly);
    expect(repo.saved!.employer, isNull);
  });

  testWidgets('weekly pay with an employer, and its monthly figure', (
    tester,
  ) async {
    final repo = await pump(tester);
    await tester.tap(find.byKey(const Key('salary_freq_weekly')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('salary_amount')), '1200');
    await tester.enterText(find.byKey(const Key('salary_day')), '4');
    await tester.enterText(
      find.byKey(const Key('salary_employer')),
      ' Example Co ',
    );
    await tester.pump();
    expect(find.text('About AED 5,200 a month'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(repo.saved!.frequency, PayFrequency.weekly);
    expect(repo.saved!.employer, 'Example Co');
    expect(repo.saved!.amountMinor, 120000);
    expect(repo.saved!.day, 4);
  });

  testWidgets('it opens on what was saved', (tester) async {
    await pump(
      tester,
      current: const ManualSalary(
        amountMinor: 900000,
        day: 10,
        frequency: PayFrequency.quarterly,
        employer: 'Example Co',
      ),
    );
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('salary_freq_quarterly')))
          .selected,
      isTrue,
    );
    expect(find.text('Example Co'), findsOneWidget);
    expect(find.text('9000'), findsOneWidget);
  });

  group('salarySummary (the Settings row)', () {
    test('monthly reads as before', () {
      expect(
        salarySummary(const ManualSalary(amountMinor: 1500000, day: 25)),
        'AED 15,000 on the 25th',
      );
      expect(
        salarySummary(const ManualSalary(amountMinor: 1500050, day: 1)),
        'AED 15,000.50 on the 1st',
      );
    });

    test('other frequencies and the employer', () {
      expect(
        salarySummary(
          const ManualSalary(
            amountMinor: 120000,
            day: 4,
            frequency: PayFrequency.weekly,
            employer: 'Example Co',
          ),
        ),
        'AED 1,200 a week · Example Co',
      );
      expect(
        salarySummary(
          const ManualSalary(
            amountMinor: 900000,
            day: 12,
            frequency: PayFrequency.quarterly,
          ),
        ),
        'AED 9,000 a quarter',
      );
    });
  });
}
