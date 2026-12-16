/// The parts of the app the assistant reaches that are not on the repository:
/// subscriptions, planned investing buys, and the Home dashboards. Plain data
/// in, plain data out, so the tools stay testable without Flutter. The real
/// implementation (Riverpod) is in `assistant_providers.dart`.
library;

import '../source/payment_source.dart' show SourceBook;
import '../engine/benefits_wallet.dart';
import '../engine/dates.dart';

/// A saving goal still being paid into, for answers that weigh a spend
/// against it.
class GoalBrief {
  const GoalBrief({required this.name, required this.monthlyMinor});
  final String name;

  /// What goes into it each month (planned or suggested), in fils.
  final int monthlyMinor;
}

/// Where one goal stands, for "how are my goals doing".
class GoalStatusLine {
  const GoalStatusLine({
    required this.name,
    required this.paydown,
    required this.currentMinor,
    required this.targetMinor,
    required this.pace,
    this.targetDate,
    this.projected,
  });
  final String name;

  /// A debt being paid off rather than money being saved.
  final bool paydown;

  /// Saved (or paid off) so far, and the whole target, in fils.
  final int currentMinor, targetMinor;

  /// One of done, paused, onTrack, behind, noDeadline, noPace.
  final String pace;
  final CalDate? targetDate, projected;
}

class SubLine {
  const SubLine({
    required this.key,
    required this.merchant,
    required this.cadence,
    required this.amountMinor,
    required this.nextOn,
    this.flags = const [],
    this.confirmed = false,
  });
  final String key, merchant, cadence, nextOn;
  final int amountMinor;
  final List<String> flags;
  final bool confirmed;
}

class InvestRuleLine {
  const InvestRuleLine({
    required this.id,
    required this.symbol,
    required this.amountMinor,
    required this.currency,
    required this.frequency,
    required this.day,
    required this.active,
    this.nextOn,
  });
  final String id, symbol, currency;

  /// `weekly` or `monthly`.
  final String frequency;
  final int amountMinor, day;
  final bool active;
  final String? nextOn;
}

class PendingBuyLine {
  const PendingBuyLine({
    required this.id,
    required this.symbol,
    required this.amountMinor,
    required this.currency,
    required this.due,
  });
  final String id, symbol, currency, due;
  final int amountMinor;
}

class DashboardLine {
  const DashboardLine({
    required this.id,
    required this.name,
    required this.active,
    required this.widgets,
  });
  final String id, name;
  final bool active;

  /// `kind_key:size` in order.
  final List<String> widgets;
}

abstract interface class AssistantServices {
  /// The one payment-source resolver the screens use (#512), so an answer
  /// names the same card or account as Activity does.
  Future<SourceBook> paymentSources();

  /// Every benefit of the held cards (catalog perks, derived points/cap,
  /// the user's vouchers), the same items the Benefits wallet shows.
  Future<List<BenefitItem>> benefits();

  // Subscriptions
  Future<List<SubLine>> subscriptions();

  /// [choice] is `confirmed`, `ignored`, or null to clear.
  Future<void> setSubscription(String key, String merchant, String? choice);

  // Investing rules and the buys they create
  Future<List<InvestRuleLine>> investRules();
  Future<void> addInvestRule({
    required String symbol,
    required int amountMinor,
    required String currency,
    required String frequency,
    required int day,
  });
  Future<void> updateInvestRule(
    String id, {
    int? amountMinor,
    int? day,
    String? frequency,
    bool? active,
  });
  Future<void> deleteInvestRule(String id);
  Future<List<PendingBuyLine>> pendingBuys();

  /// False when there is no price to record the buy at.
  Future<bool> confirmBuy(String id, {double? price});
  Future<void> skipBuy(String id);
  Future<void> remindBuyTomorrow(String id);

  /// Every goal with where it stands, in the order the Goals screen shows.
  Future<List<GoalStatusLine>> goalStatus();

  /// Saving goals that are active, not done and have a monthly amount,
  /// in the order the Goals screen shows them.
  Future<List<GoalBrief>> savingGoals();

  // Home dashboards
  Future<List<DashboardLine>> dashboards();
  Future<void> addHomeWidget(String kind);
  Future<void> removeHomeWidget(String kind);
  Future<void> resizeHomeWidget(String kind, {required bool compact});
  Future<void> moveHomeWidget(String kind, int toIndex);
  Future<void> createDashboard(String name);
  Future<void> switchDashboard(String id);
  Future<void> renameDashboard(String name);
  Future<void> deleteDashboard();
}
