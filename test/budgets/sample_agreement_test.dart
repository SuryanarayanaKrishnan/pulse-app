import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/budget_plan_service.dart';
import 'package:pulse/data/local/budget_plan_store.dart';
import 'package:pulse/data/mock_repository.dart';

/// #439: on sample data the Budget tab, Plan details and the monthly
/// review (which reads the plan service) disagreed — Budget counted the
/// two history months as this month's spend and planned 15,150, the plan
/// planned 20,850 (dining 900 not 1,200, plus a 6,000/mo education
/// sinking fund with no Budget line), and the trend claimed 14,000.
void main() {
  for (final now in [DateTime(2026, 12, 14), DateTime(2026, 12, 1)]) {
    test('sample Budget and Plan agree on ${now.day} Dec', () async {
      final repo = MockPulseRepository(now: now, latency: Duration.zero);
      final overview = await repo.budgetOverview();
      final plan = await BudgetPlanService(
        store: demoBudgetPlanStore(now: now),
        transactions: repo.transactions,
        clock: () => now,
      ).view(DateTime(now.year, now.month, 1));

      expect(
        (overview.planned * 100).round(),
        plan.plannedMinor,
        reason: 'planned: Budget vs Plan/monthly review',
      );
      expect(
        (overview.spent * 100).round(),
        plan.spentMinor,
        reason: 'spent: Budget vs Plan/monthly review',
      );
      expect(overview.trend.last.planned, overview.planned);
      expect(overview.trend.last.spent, overview.spent);
      // Per-category lines agree too, not just the totals.
      for (final line in overview.lines) {
        final row = plan.row(line.category.id);
        expect(row, isNotNull, reason: line.category.id);
        expect(
          (line.planned * 100).round(),
          row!.plannedMinor,
          reason: '${line.category.id} planned',
        );
        expect(
          (line.spent * 100).round(),
          row.spentMinor,
          reason: '${line.category.id} spent',
        );
      }
    });
  }
}
