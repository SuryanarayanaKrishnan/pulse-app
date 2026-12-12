import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/insights.dart';
import 'package:pulse/features/home/dashboard/dashboard_tiles.dart'
    show nothingPromised;

SafeToSpend _s({double bills = 0, double dues = 0, double goals = 0}) =>
    SafeToSpend(
      today: 100,
      available: 1000,
      bills: bills,
      cardDues: dues,
      goals: goals,
      daysLeft: 10,
    );

void main() {
  test('all three at zero reads as nothing promised', () {
    expect(nothingPromised(_s()), isTrue);
  });

  test('any one of them keeps the three figures', () {
    expect(nothingPromised(_s(bills: 540)), isFalse);
    expect(nothingPromised(_s(dues: 1)), isFalse);
    expect(nothingPromised(_s(goals: 250)), isFalse);
  });
}
