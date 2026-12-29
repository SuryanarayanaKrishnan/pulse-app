import 'package:material_ui/material_ui.dart';

import '../core/engine/card_art.dart';
import '../core/engine/rewards.dart' show wholeAed;

/// How a transaction entered the system. Automation is the norm.
enum TxSource {
  statement('Statement', Icons.description_rounded, true),
  sms('SMS', Icons.sms_rounded, true),
  walletNotification('Wallet', Icons.account_balance_wallet_rounded, true),
  applePayShortcut('Apple Pay', Icons.apple, true),
  email('Email', Icons.mail_rounded, true),

  /// A shop's receipt email booked before any card charge for it arrived.
  emailReceipt('Receipt email', Icons.receipt_long_rounded, true),
  manual('Manual', Icons.edit_rounded, false);

  const TxSource(this.label, this.icon, this.automatic);
  final String label;
  final IconData icon;
  final bool automatic;
}

enum CategoryKind { expense, income, transfer }

/// A budget category: one of the default set or a user-created one.
///
/// Ids of the defaults match the backend slugs. Equality is by [id].
@immutable
class SpendCategory {
  const SpendCategory(
    this.id,
    this.label, {
    this.kind = CategoryKind.expense,
    this.custom = false,
    this.iconKey,
  });

  /// A user-created category. [iconKey] is the glyph they picked from the
  /// category icon family (null: the generic tag).
  const SpendCategory.custom(
    this.id,
    this.label, {
    this.iconKey,
    this.kind = CategoryKind.expense,
  }) : custom = true;

  final String id;
  final String label;

  /// The chosen glyph of a custom category. Defaults ignore it: their glyph
  /// comes from the id (see `core/icons`).
  final String? iconKey;
  final CategoryKind kind;
  final bool custom;

  /// Stable key (analytics, routes). Same as [id].
  String get name => id;
  bool get isIncome => kind == CategoryKind.income;
  bool get isTransfer => kind == CategoryKind.transfer;

  static const salary = SpendCategory(
    'salary',
    'Salary',
    kind: CategoryKind.income,
  );
  static const groceries = SpendCategory('groceries', 'Groceries');
  static const dining = SpendCategory('dining', 'Dining & Delivery');
  static const transport = SpendCategory('transport', 'Transport & Fuel');
  static const carLoan = SpendCategory('car_loan', 'Car Loan');
  static const homeLoan = SpendCategory('home_loan', 'Home Loan');
  static const rent = SpendCategory('rent', 'Rent & Housing');
  static const utilities = SpendCategory('utilities', 'Utilities');
  static const telecom = SpendCategory('telecom', 'Telecom');
  static const fixedExpenses = SpendCategory(
    'fixed_expenses',
    'Fixed Expenses',
  );
  static const education = SpendCategory('education', 'Education Fees');
  static const health = SpendCategory('health', 'Health');
  static const shopping = SpendCategory('shopping', 'Shopping');
  static const travel = SpendCategory('travel', 'Travel');
  static const entertainment = SpendCategory('entertainment', 'Entertainment');
  static const family = SpendCategory('family', 'Family & Remittances');
  static const savings = SpendCategory('savings', 'Savings & Investments');
  static const cardPayments = SpendCategory(
    'cc_payment',
    'Credit Card Payments',
    kind: CategoryKind.transfer,
  );
  static const fees = SpendCategory('fees', 'Fees');
  static const other = SpendCategory('other', 'Other');

  /// The income bucket.
  static const income = salary;

  /// The default set, in display order.
  static const defaults = [
    salary,
    groceries,
    dining,
    transport,
    carLoan,
    homeLoan,
    rent,
    utilities,
    telecom,
    fixedExpenses,
    education,
    health,
    shopping,
    travel,
    entertainment,
    family,
    savings,
    cardPayments,
    fees,
    other,
  ];

  /// Alias of [defaults], for code that iterates "all categories" without a
  /// repository (custom ones come from `categoriesProvider`).
  static const values = defaults;

  static SpendCategory? byId(String? id) {
    for (final c in defaults) {
      if (c.id == id) return c;
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is SpendCategory && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'SpendCategory($id)';
}

/// A payment read from a sheet the user brought, before it is stored.
class ImportedTransaction {
  const ImportedTransaction({
    required this.date,
    required this.merchant,
    required this.amountMinor,
    required this.category,
    this.isIncome = false,
    this.monthlyTotal = false,
    this.note = '',
    this.currency = 'AED',
  });
  final DateTime date;
  final String merchant;
  final int amountMinor;
  final SpendCategory category;
  final bool isIncome;

  /// ISO code of [amountMinor]'s currency. Foreign rows are shown in AED at
  /// the cached rate like any other foreign payment.
  final String currency;

  /// The sheet row's own words, preserved: comment, method, split id and
  /// source, so nothing the user recorded is lost on the way in.
  final String note;

  /// One figure for a whole month (a budget grid's Actual row), not a single
  /// payment.
  final bool monthlyTotal;
}

/// What an import would do with one row, before anything is written.
enum ImportVerdict {
  /// New: it will be added.
  add,

  /// An earlier import of the same file already brought it in.
  alreadyImported,

  /// Pulse already has this payment from a bank text, email, wallet tap,
  /// statement or typed entry.
  alreadyInPulse,
}

class ImportCheck {
  const ImportCheck(
    this.verdict, {
    this.matchMerchant,
    this.matchDate,
    this.matchSource,
  });
  final ImportVerdict verdict;

  /// For [ImportVerdict.alreadyInPulse]: the payment it matched, so the
  /// preview can say which one.
  final String? matchMerchant;
  final DateTime? matchDate;
  final String? matchSource;
}

class Transaction {
  const Transaction({
    required this.id,
    required this.merchant,
    required this.amount,
    required this.category,
    required this.date,
    required this.source,
    required this.cardId,
    required this.accountLabel,
    this.isIncome = false,
    this.excluded = false,
    this.rawDescription,
    this.reviewed = true,
    this.confidence = 1,
    this.receiptNotes,
    this.receiptRef,
    this.pendingHold = false,
    this.note,
    this.learned = false,
    this.guess = false,
    this.transferKind,
    this.currency = 'AED',
    this.othersShare = 0,
    this.foreign,
    this.refund = false,
    this.sources = const [],
    this.edited = false,
    this.categoryByYou = false,
    this.homeCurrency = 'AED',
    this.homeValue,
  });

  /// The person's home currency (#579), the one every total is in. AED
  /// unless they picked another, so a payment built without it reads exactly
  /// as before.
  final String homeCurrency;

  /// [amount] in [homeCurrency], set by the repository when [currency] is not
  /// the home currency and a rate exists. Null otherwise; read [homeAmount].
  final double? homeValue;

  /// [amount] in the home currency: [amount] itself when the payment is in
  /// it, the converted figure when a rate exists, else null (the payment is
  /// listed but cannot be added into any total).
  double? get homeAmount => currency == homeCurrency ? amount : homeValue;

  /// The payment can be added into home-currency totals.
  bool get inHome => homeAmount != null;

  /// What this payment was charged, in the currency it was charged in
  /// (#635). The ledger hands rows over converted to AED for the card
  /// engines ([currency] and [amount] are then the AED figure), with the
  /// original kept in [foreign]; this reads the original back. Unsigned,
  /// like [amount].
  String get chargedCurrency => foreign?.currency ?? currency;

  /// The amount of [chargedCurrency] that was charged (see there).
  double get chargedAmount => foreign?.amount ?? amount;

  /// The currency one payment is shown in, on every screen that shows a
  /// single payment (rows, its detail, the edit sheet, review, search):
  /// what was charged ([chargedCurrency]). With home currency AED it is
  /// [currency], the figure the app always showed (AED cards bill in AED),
  /// so an AED home reads exactly as before. Totals never use it: they add
  /// [homeAmount].
  String get shownCurrency =>
      homeCurrency == 'AED' ? currency : chargedCurrency;

  /// The amount in [shownCurrency], unsigned like [amount].
  double get shownAmount => homeCurrency == 'AED' ? amount : chargedAmount;

  /// [shownAmount] signed like [signed].
  double get shownSigned => isIncome ? shownAmount : -shownAmount;

  /// Of a split payment, what the others owe, in [shownCurrency] (in
  /// proportion when the payment is shown in another currency than
  /// [currency]).
  double get shownOthersShare {
    if (shownCurrency == currency || amount == 0) return othersShare;
    return othersShare * shownAmount / amount;
  }

  /// Every channel that saw this payment, as stored wire names
  /// (`email`, `sms`, `statement`, `import`...). More than one means dedupe
  /// merged them into this single row. Empty when the repository does not
  /// track it (the primary [source] then stands alone).
  final List<String> sources;

  /// You changed its name, amount or day by hand. Pulse keeps your fix: a
  /// later alert or statement line for it does not write over it.
  final bool edited;

  /// You picked this payment's category yourself (a fix, not Pulse's guess).
  /// It is shown as yours and later detection does not write over it.
  final bool categoryByYou;

  /// Money given back for an earlier purchase (a credit tagged as a refund).
  /// It lowers that category's spending instead of counting as income.
  final bool refund;

  /// Set when [amount] is the AED value of a payment made in another
  /// currency: what was actually charged, and whether the AED is an estimate
  /// at today's rate (until the bank's own AED figure arrives).
  final ForeignAmount? foreign;

  final String id;
  final String merchant;

  /// The currency [amount] is in. Every total in the app is in the home
  /// currency ([homeCurrency]): a payment in another currency counts at its
  /// converted [homeAmount], and one with no rate is listed but is not added
  /// into them.
  final String currency;

  /// Of a payment you split and paid for, what the others owe of it (in
  /// [currency], like [amount]).
  final double othersShare;

  /// What this payment adds to your spending, in the home currency: nothing
  /// when it cannot be converted, and only your own share when it was split.
  /// The one place that rule lives, so the Budget tab, Home, "why this
  /// number" and the pace chart cannot count the same payment differently.
  double get spendAmount {
    final home = homeAmount;
    if (home == null) return 0;
    if (refund) return -home;
    // The others' share in the home currency, in proportion to the payment.
    final others = currency == homeCurrency
        ? othersShare
        : (amount == 0 ? 0.0 : othersShare * home / amount);
    final mine = home - others;
    return mine < 0 ? 0 : mine;
  }

  /// `card_bill` or `own_account` when this line is money moving between your
  /// own accounts (paying a card, moving cash): not spending, kept out of
  /// budgets, and waiting for one tap to confirm. Null for ordinary lines.
  final String? transferKind;
  bool get isOwnTransfer => transferKind != null;

  /// The category was filled in from this person's own earlier choice for the
  /// same merchant (not a rule, not a default).
  final bool learned;

  /// The category is a best guess for a super-app (Noon, Careem...) and
  /// the row shows one-tap category chips until it is confirmed.
  final bool guess;

  /// Your own note on this payment. Null when there is none.
  final String? note;

  /// A card pre-authorisation still waiting for its final charge or release.
  /// Shown as pending and left out of budgets until it settles.
  final bool pendingHold;

  /// Item-level notes taken from a matched email receipt (extracted fields
  /// only), and the id of that email. Null when no receipt was matched.
  final String? receiptNotes;
  final String? receiptRef;

  /// Always positive; direction given by [isIncome].
  final double amount;
  final SpendCategory category;
  final DateTime date;
  final TxSource source;
  final String cardId;
  final String accountLabel;
  final bool isIncome;

  /// Hidden from budgets and totals (an automation rule excluded it).
  final bool excluded;

  /// The text as captured (SMS body line, statement description), before
  /// merchant clean-up.
  final String? rawDescription;

  /// You have looked at it and it is right (swipe-to-review).
  final bool reviewed;

  /// How sure Pulse is of the category, 0 to 1.
  final double confidence;
  String get description => rawDescription ?? merchant;

  double get signed => isIncome ? amount : -amount;

  Transaction copyWith({
    SpendCategory? category,
    String? merchant,
    bool? excluded,
    bool? reviewed,
    double? confidence,
    String? note,
    bool clearNote = false,
    bool clearTransfer = false,
    String? cardId,
    String? accountLabel,
    double? amount,
    DateTime? date,
    bool? edited,
    bool? categoryByYou,

    /// Drops [foreign] and makes the payment one in the home currency: its
    /// new amount was typed in the home currency (the edit sheet saves it
    /// so, #580). For AED home that is AED, as before (#635).
    bool clearForeign = false,
  }) => Transaction(
    id: id,
    merchant: merchant ?? this.merchant,
    amount: amount ?? this.amount,
    category: category ?? this.category,
    date: date ?? this.date,
    source: source,
    cardId: cardId ?? this.cardId,
    accountLabel: accountLabel ?? this.accountLabel,
    isIncome: isIncome,
    excluded: excluded ?? this.excluded,
    rawDescription: rawDescription,
    reviewed: reviewed ?? this.reviewed,
    confidence: confidence ?? this.confidence,
    receiptNotes: receiptNotes,
    receiptRef: receiptRef,
    pendingHold: pendingHold,
    guess: guess,
    note: clearNote ? null : (note ?? this.note),
    learned: learned,
    transferKind: clearTransfer ? null : transferKind,
    currency: clearForeign ? homeCurrency : currency,
    // Moved to the home currency: the others keep the same part of it.
    othersShare:
        clearForeign &&
            currency != homeCurrency &&
            amount != null &&
            this.amount != 0
        ? othersShare * amount / this.amount
        : othersShare,
    foreign: clearForeign ? null : foreign,
    refund: refund,
    sources: sources,
    edited: edited ?? this.edited,
    categoryByYou: categoryByYou ?? this.categoryByYou,
    homeCurrency: homeCurrency,
    // A new amount moves the converted figure in proportion. A payment now
    // in the home currency needs none ([homeAmount] is its amount).
    homeValue: clearForeign
        ? null
        : homeValue == null || amount == null || this.amount == 0
        ? homeValue
        : homeValue! * amount / this.amount,
  );
}

/// What [PulseRepository.editTransaction] needs to put a payment back exactly
/// as it was (the Undo). [before] is the repository's own copy of the
/// payment; only the repository that made it reads it.
class TxEditUndo {
  const TxEditUndo(this.txId, this.before);
  final String txId;
  final Object before;
}

/// A payment's original amount in another currency.
class ForeignAmount {
  const ForeignAmount(this.currency, this.amount, {required this.approximate});
  final String currency;
  final double amount;

  /// True when the AED figure is converted at a daily rate, not billed.
  final bool approximate;
}

/// How often pay lands.
enum PayFrequency {
  weekly('Weekly', 'a week', 52),
  fortnightly('Every two weeks', 'every two weeks', 26),
  monthly('Monthly', 'a month', 12),
  quarterly('Quarterly', 'a quarter', 4);

  const PayFrequency(this.label, this.per, this.perYear);
  final String label;

  /// "AED 5,000 a week".
  final String per;

  /// Paydays in a year.
  final int perYear;

  static PayFrequency parse(Object? s) => switch (s) {
    'weekly' => weekly,
    'fortnightly' => fortnightly,
    'quarterly' => quarterly,
    _ => monthly,
  };
}

/// A salary the user typed in: the amount each payday, how often it lands,
/// the day of the month it lands and (optionally) who pays it.
class ManualSalary {
  const ManualSalary({
    required this.amountMinor,
    required this.day,
    this.frequency = PayFrequency.monthly,
    this.employer,
  });

  /// What lands each payday.
  final int amountMinor;

  /// 1 to 31; shorter months use their last day. For pay that is not
  /// monthly, a day it landed on (the budget month still starts on it).
  final int day;
  final PayFrequency frequency;

  /// Who pays it ("Example Co"). Null when not given.
  final String? employer;

  /// The same pay as a monthly figure: what income projections and the debt
  /// burden use. AED 1,000 a week is about AED 4,333 a month.
  int get monthlyMinor => frequency == PayFrequency.monthly
      ? amountMinor
      : (amountMinor * frequency.perYear / 12).round();

  ManualSalary copyWith({int? amountMinor, int? day}) => ManualSalary(
    amountMinor: amountMinor ?? this.amountMinor,
    day: day ?? this.day,
    frequency: frequency,
    employer: employer,
  );

  /// As kept in the `salary.manual` setting. A monthly salary with no
  /// employer is written exactly as before (amount and day only).
  Map<String, Object?> toJson() => {
    'amountMinor': amountMinor,
    'day': day,
    if (frequency != PayFrequency.monthly) 'frequency': frequency.name,
    if (employer case final e? when e.trim().isNotEmpty) 'employer': e.trim(),
  };

  /// Reads [toJson], and the older `{amountMinor, day}`. Null when invalid.
  static ManualSalary? fromJson(Map<Object?, Object?> m) {
    final a = m['amountMinor'], d = m['day'];
    if (a is! int || d is! int || a <= 0 || d < 1 || d > 31) return null;
    final e = m['employer'];
    return ManualSalary(
      amountMinor: a,
      day: d,
      frequency: PayFrequency.parse(m['frequency']),
      employer: e is String && e.trim().isNotEmpty ? e.trim() : null,
    );
  }
}

/// One page of a cursor-paginated transaction listing.
class TxPage {
  const TxPage(this.items, {this.nextCursor});
  final List<Transaction> items;

  /// Opaque cursor for the next page; null when this is the last page.
  final String? nextCursor;
  bool get hasMore => nextCursor != null;
}

enum CardNetwork { visa, mastercard, amex }

/// What Pulse knows about a card's current bill. [unknown] is not [paid]:
/// no statement or due notice has said an amount for it yet.
enum BillState { owing, paid, unknown }

class CreditCard {
  const CreditCard({
    required this.id,
    required this.issuer,
    required this.name,
    required this.last4,
    required this.network,
    required this.gradient,
    required this.limit,
    required this.balance,
    required this.dueDate,
    required this.minDue,
    required this.rewardsLabel,
    required this.rewardPoints,
    required this.rewardValueAed,
    required this.categoryRates,
    this.annualFee = 0,
    this.owned = true,
    this.highlight = '',
    this.statementDate,
    this.statementBalance,
    this.minCovered = false,
    this.minMonthlySpend = 0,
    this.minSpendLeft = 0,
    this.baseRate = 0.5,
    this.caps = const {},
    this.rulesVerifiedOn,
    this.catalogId,
    this.art,
    this.hasDueDate = true,
    this.statementDay,
    this.dueDay,
    this.nickname,
    this.expiryMonth,
    this.expiryYear,
  });

  final String id;
  final String issuer;
  final String name;
  final String last4;
  final CardNetwork network;

  /// The person's own name for this card ("Travel card"), when they gave one.
  final String? nickname;

  /// False when the card has no due day set: [dueDate] is then a placeholder
  /// and must not be shown or counted in upcoming dues.
  final bool hasDueDate;

  /// Day of the month the statement closes and the payment falls due, when set.
  final int? statementDay, dueDay;

  /// Card expiry month (1-12) and 4-digit year, when scanned or known.
  /// Month/year only — never a PAN, CVV, name or photo (#394).
  final int? expiryMonth, expiryYear;

  /// `08/2029`, or null when expiry is not known.
  String? get expiryLabel => expiryMonth == null || expiryYear == null
      ? null
      : '${expiryMonth!.toString().padLeft(2, '0')}/$expiryYear';

  /// The catalog product this card is, when known; picks the card's art.
  final String? catalogId;

  /// Face art from the catalog (`perks.art`), when it has any.
  final CardArtSpec? art;
  final List<Color> gradient;
  final double limit;
  final double balance;
  final DateTime dueDate;
  final double minDue;
  final String rewardsLabel;
  final int rewardPoints;
  final double rewardValueAed;

  /// Cashback / reward rate (percent) by category.
  final Map<SpendCategory, double> categoryRates;
  final double annualFee;
  final bool owned;
  final String highlight;

  /// Last statement date; the due date follows it.
  final DateTime? statementDate;

  /// What is left to pay of the current bill (pay this to avoid interest);
  /// 0 once it is paid. Null while no bill is in for this card.
  final double? statementBalance;

  /// The statement's minimum is zero or already covered by payments.
  final bool minCovered;

  /// AED a month the card needs before it earns anything; 0 when it needs none.
  final double minMonthlySpend;

  /// AED still to spend this month to get there, when it is not on course to
  /// (#733). 0: reached, likely or not needed.
  final double minSpendLeft;
  bool get earnsNow => minSpendLeft <= 0;

  /// Rate (percent) for categories without a specific rate, and once a
  /// category's cap is used up.
  final double baseRate;

  /// Monthly reward caps by category, in AED of reward.
  final Map<SpendCategory, RewardCap> caps;

  /// When the reward rules above were last checked against the issuer's
  /// published terms.
  final DateTime? rulesVerifiedOn;

  double get utilisation => limit == 0 ? 0 : balance / limit;

  /// What to hold back for this card: the bill when it is in, else what is
  /// on the card so far. Only [billState] says whether it is a bill.
  double get totalDue => statementBalance ?? balance;

  BillState get billState => switch (statementBalance) {
    null => BillState.unknown,
    > 0 => BillState.owing,
    _ => BillState.paid,
  };
  bool get billKnown => billState != BillState.unknown;

  CreditCard copyWith({
    double? balance,
    Map<SpendCategory, RewardCap>? caps,
    bool? hasDueDate,
    String? last4,
    double? limit,
    bool? owned,
    int? statementDay,
    int? dueDay,
    Object? nickname = _keepNickname,
    int? expiryMonth,
    int? expiryYear,
  }) => CreditCard(
    id: id,
    issuer: issuer,
    name: name,
    last4: last4 ?? this.last4,
    network: network,
    gradient: gradient,
    limit: limit ?? this.limit,
    balance: balance ?? this.balance,
    dueDate: dueDate,
    minDue: minDue,
    rewardsLabel: rewardsLabel,
    rewardPoints: rewardPoints,
    rewardValueAed: rewardValueAed,
    categoryRates: categoryRates,
    annualFee: annualFee,
    owned: owned ?? this.owned,
    highlight: highlight,
    statementDate: statementDate,
    statementBalance: statementBalance,
    minCovered: minCovered,
    minMonthlySpend: minMonthlySpend,
    minSpendLeft: minSpendLeft,
    baseRate: baseRate,
    caps: caps ?? this.caps,
    rulesVerifiedOn: rulesVerifiedOn,
    catalogId: catalogId,
    art: art,
    hasDueDate: hasDueDate ?? this.hasDueDate,
    statementDay: statementDay ?? this.statementDay,
    dueDay: dueDay ?? this.dueDay,
    nickname: identical(nickname, _keepNickname)
        ? this.nickname
        : nickname as String?,
    expiryMonth: expiryMonth ?? this.expiryMonth,
    expiryYear: expiryYear ?? this.expiryYear,
  );

  static const _keepNickname = Object();
}

/// A monthly cap on the reward a card pays for a category (AED of reward).
class RewardCap {
  const RewardCap({required this.limit, this.used = 0});
  final double limit;
  final double used;
  double get remaining => (limit - used).clamp(0, limit).toDouble();
  bool get reached => remaining <= 0.005;
  double get progress => limit == 0 ? 1 : (used / limit).clamp(0, 1).toDouble();
  RewardCap add(double reward) => RewardCap(limit: limit, used: used + reward);
}

class BudgetLine {
  const BudgetLine({
    required this.category,
    required this.planned,
    required this.spent,
  });
  final SpendCategory category;
  final double planned;
  final double spent;
  double get progress => planned == 0 ? 0 : spent / planned;
}

class MerchantTotal {
  const MerchantTotal(this.merchant, this.category, this.total, this.count);
  final String merchant;
  final SpendCategory category;
  final double total;
  final int count;
}

class MonthlyTotal {
  const MonthlyTotal(this.label, this.spent, this.planned);
  final String label;
  final double spent;
  final double planned;
}

class BudgetOverview {
  const BudgetOverview({
    required this.planned,
    required this.spent,
    required this.daysLeft,
    required this.daysInMonth,
    required this.lines,
    required this.trend,
    required this.topMerchants,
    required this.byCard,
    required this.byAccount,
    this.sourceLabels = const {},
    required this.autoCaptured,
    required this.manual,
    this.spentToday = 0,
    this.paymentsToday = 0,
  });

  /// What today's payments that count as spending add up to, and how many
  /// there are. Safe to spend already takes them off.
  final double spentToday;
  final int paymentsToday;

  final double planned;
  final double spent;
  final int daysLeft;
  final int daysInMonth;
  final List<BudgetLine> lines;
  final List<MonthlyTotal> trend;
  final List<MerchantTotal> topMerchants;

  /// Spending by the account id it came from (cards, and other accounts).
  /// Screens name each id with the one source resolver (#512).
  final Map<String, double> byCard;
  final Map<String, double> byAccount;

  /// The label captured with the payments of each id, for an account that
  /// is not (or no longer) one of yours.
  final Map<String, String> sourceLabels;
  final int autoCaptured;
  final int manual;

  double get remaining => planned - spent;
  double get safePerDay =>
      daysLeft <= 0 ? 0 : (remaining < 0 ? 0 : remaining / daysLeft);
  double get progress => planned == 0 ? 0 : spent / planned;
  double get autoShare {
    final total = autoCaptured + manual;
    return total == 0 ? 1 : autoCaptured / total;
  }
}

enum AssetKind {
  cash('Bank and cash', Icons.account_balance_rounded, Color(0xFF2DD4BF)),
  fixedDeposit('Fixed deposits', Icons.savings_rounded, Color(0xFF60A5FA)),
  stocks('Stocks', Icons.show_chart_rounded, Color(0xFFA78BFA)),
  funds('Mutual funds', Icons.pie_chart_rounded, Color(0xFF34D399)),
  gold('Gold', Icons.diamond_rounded, Color(0xFFFBBF24)),
  realEstate('Real estate', Icons.apartment_rounded, Color(0xFFF472B6)),
  vehicle('Vehicles', Icons.directions_car_rounded, Color(0xFF22D3EE)),
  bonds('Bonds', Icons.receipt_long_rounded, Color(0xFF818CF8)),
  retirement('Retirement', Icons.elderly_rounded, Color(0xFFA3E635)),
  insuranceValue('Insurance value', Icons.umbrella_rounded, Color(0xFFFDBA74)),
  liability('You owe', Icons.credit_score_rounded, Color(0xFFFB7185)),
  other('Other', Icons.category_rounded, Color(0xFF94A3B8));

  const AssetKind(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

/// What kind of loan a debt is. [wire] is the `liabilities.kind` value.
enum LoanKind {
  personal('personal_loan', 'Personal'),
  auto('auto_loan', 'Car'),
  mortgage('mortgage', 'Home'),
  other('other', 'Other');

  const LoanKind(this.wire, this.label);
  final String wire;
  final String label;

  static LoanKind fromWire(String? w) =>
      values.where((k) => k.wire == w).firstOrNull ?? LoanKind.other;
}

/// The terms of a loan you entered: all optional but [kind]. Amounts in AED;
/// [interestRatePct] a yearly percentage (4.25 is 4.25%). Dates are days.
class LoanDetails {
  const LoanDetails({
    this.kind = LoanKind.other,
    this.lender,
    this.principal,
    this.interestRatePct,
    this.monthlyPayment,
    this.nextDueOn,
    this.endDate,
  });
  final LoanKind kind;
  final String? lender;
  final double? principal;
  final double? interestRatePct;
  final double? monthlyPayment;
  final DateTime? nextDueOn;
  final DateTime? endDate;
}

class Asset {
  const Asset({
    required this.id,
    required this.name,
    required this.kind,
    required this.value,
    this.note = '',
    this.editable = false,
    this.originalMinor,
    this.originalCurrency,
    this.fxApprox = false,
    this.addedAt,
  });
  final String id;
  final String name;
  final AssetKind kind;

  /// The amount as held and its currency ([value] is that amount in the
  /// home currency, converted at the cached rate when the two differ). Null
  /// for AED holdings while the home currency is AED.
  final int? originalMinor;
  final String? originalCurrency;

  /// True when [value] came from a cached or bundled rate rather than a live
  /// one, so the UI can say "about".
  final bool fxApprox;

  /// When it was put into Pulse, so a new holding is "added", never a gain.
  /// Null when not known.
  final DateTime? addedAt;

  /// True for things the user typed in (a manual asset, loan or account
  /// balance): they can be edited and deleted. Priced holdings, cards and
  /// the like are managed elsewhere.
  final bool editable;

  /// Positive number in the home currency (#582); liabilities are subtracted
  /// by [AssetKind.liability].
  final double value;
  final String note;
  bool get isLiability => kind == AssetKind.liability;
}

class NetWorth {
  const NetWorth({
    required this.total,
    required this.series,
    required this.changePct,
    required this.changeAed,
    this.addedAed = 0,
    this.hasEarlier = true,
    this.labels = const [],
    this.updatedAt,
    this.prices = const [],
    this.pricesLive = true,
    this.currency = 'AED',
    this.pastConverted = false,
  });

  /// In [currency], the home currency (#582), like [series] and [changeAed].
  final double total;

  /// The home currency code the figures are in.
  final String currency;

  /// True when some past value was saved in another home currency and is
  /// shown converted at today's rate.
  final bool pastConverted;

  /// False when the prices are cached or the bundled demo values (offline).
  final bool pricesLive;

  /// Month-end values, oldest first; the last point is now.
  final List<double> series;

  /// Short month label per [series] point.
  final List<String> labels;

  /// How the total moved since the last month Pulse saw, leaving out what was
  /// added since ([addedAed]). Both 0 without an earlier month.
  final double changePct;
  final double changeAed;

  /// Worth of the holdings put into Pulse this month, less the debts.
  final double addedAed;

  /// False when Pulse saved no total before this month: there is nothing to
  /// compare with, which is not the same as "no change".
  final bool hasEarlier;

  /// When the valuations were last refreshed.
  final DateTime? updatedAt;

  /// Live inputs to the valuation (gold, FX, property index).
  final List<PriceInput> prices;
}

/// A market price that revalues assets automatically.
class PriceInput {
  const PriceInput({
    required this.name,
    required this.value,
    required this.source,
    required this.updatedAt,
    this.changePct = 0,
  });
  final String name;

  /// Display value, e.g. "AED 312.40 / g".
  final String value;
  final String source;
  final DateTime updatedAt;
  final double changePct;
}

class Member {
  const Member(
    this.id,
    this.name,
    this.color, {
    this.phone,
    this.onPulse = false,
    this.ibanTail,
    this.personId,
  });
  final String id;
  final String name;
  final Color color;

  /// The [Friend] this member is (one person across many groups). Null for
  /// you, and on builds without the on-device ledger (sample data).
  final String? personId;

  /// Last digits of the member's IBAN, for matching Aani transfers.
  final String? ibanTail;

  /// E.164 mobile number, when the member was added from contacts.
  final String? phone;

  /// The member has a Pulse account (matched by phone hash).
  final bool onPulse;
  String get initial => name.isEmpty ? '?' : name[0];
}

enum SettlementStatus {
  /// The payer says they paid (e.g. via Aani); the payee has not confirmed.
  awaitingConfirmation,

  /// The payee confirmed the money arrived. Counts towards balances.
  confirmed,
}

/// A recorded payment between two members of a group.
class SettlementRecord {
  const SettlementRecord({
    required this.id,
    required this.from,
    required this.to,
    required this.amount,
    required this.date,
    this.status = SettlementStatus.confirmed,
    this.method = 'aani',
  });
  final String id;
  final String from;
  final String to;
  final double amount;
  final DateTime date;
  final SettlementStatus status;
  final String method;

  SettlementRecord copyWith({SettlementStatus? status}) => SettlementRecord(
    id: id,
    from: from,
    to: to,
    amount: amount,
    date: date,
    status: status ?? this.status,
    method: method,
  );
}

/// Id of the transaction that records your share of an expense someone else
/// paid. Derived from the expense, so syncing the same expense twice never
/// adds a second one.
String splitShareTxId(String expenseId) => 'split_$expenseId';

class SplitExpense {
  const SplitExpense({
    required this.id,
    required this.title,
    required this.paidBy,
    required this.amount,
    required this.participants,
    required this.date,
    this.shares,
    this.transactionId,
    this.originalAmount,
    this.originalCurrency,
  });
  final String id;
  final String title;
  final String paidBy;

  /// What was paid when it was paid in another currency than the group's
  /// (#632). [amount] is that converted to the group's currency at the
  /// payment's own rate; both are shown. Null for an expense in the group's
  /// currency.
  final double? originalAmount;
  final String? originalCurrency;

  /// It was paid in another currency and converted (see [originalAmount]).
  bool get converted => originalAmount != null && originalCurrency != null;

  /// The payment in your own transactions this split was started from (you
  /// paid). Null when typed in by hand, or when someone else paid: then your
  /// share has a transaction of its own, see [linkedTransactionId].
  final String? transactionId;

  /// Id of your own transaction this split ties to: the payment you split, or
  /// (someone else paid) the one recording your share. Null when you paid and
  /// nothing was linked.
  String? get linkedTransactionId =>
      transactionId ?? (paidBy == 'me' ? null : splitShareTxId(id));
  final double amount;

  /// Member ids sharing equally (when [shares] is null).
  final List<String> participants;
  final DateTime date;

  /// Optional explicit share amounts by member id.
  final Map<String, double>? shares;
}

/// Someone you split with, apart from any group (Splitwise's "friend"). One
/// person can be in many groups; their balance with you adds up across all.
class Friend {
  const Friend({
    required this.id,
    required this.name,
    required this.color,
    this.phone,
  });
  final String id;
  final String name;
  final Color color;

  /// E.164, when picked from contacts.
  final String? phone;
  String get initial => name.isEmpty ? '?' : name[0];

  /// This friend drawn the way a group member is (avatar, colour).
  Member get asMember => Member(id, name, color, phone: phone, personId: id);
}

/// Whether a [SplitGroup] is a group you made, or the hidden holder of
/// splits with people outside any group.
enum SplitGroupKind { group, direct }

class SplitGroup {
  const SplitGroup({
    required this.id,
    required this.name,
    required this.emoji,
    required this.members,
    required this.expenses,
    this.settlements = const [],
    this.kind = SplitGroupKind.group,
    this.currency = 'AED',
  });
  final String id;
  final String name;
  final String emoji;

  /// The currency every amount in the group is in (#632): its expenses,
  /// balances, settle-up and total. AED or INR; picked when it is made
  /// (the home currency to start with). Groups from before are AED.
  final String currency;

  /// A group you made, or `direct`: splits with one or more people that
  /// belong to no group. Direct ones show under People, never under Groups.
  final SplitGroupKind kind;
  bool get isDirect => kind == SplitGroupKind.direct;

  /// What to call it: a group by its name; a direct split by the people in
  /// it ("Ali", "Ali & Sara"), so it reads right on every phone.
  String get title {
    if (!isDirect) return name;
    final names = [
      for (final m in members)
        if (m.id != 'me') m.name,
    ];
    if (names.isEmpty) return name;
    return names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} & ${names.last}';
  }

  final List<Member> members;
  final List<SplitExpense> expenses;
  final List<SettlementRecord> settlements;

  Member? member(String id) {
    for (final m in members) {
      if (m.id == id) return m;
    }
    return null;
  }

  SplitGroup copyWith({
    List<Member>? members,
    List<SplitExpense>? expenses,
    List<SettlementRecord>? settlements,
  }) => SplitGroup(
    id: id,
    name: name,
    emoji: emoji,
    members: members ?? this.members,
    expenses: expenses ?? this.expenses,
    settlements: settlements ?? this.settlements,
    kind: kind,
    currency: currency,
  );

  double get total => expenses.fold(0, (a, e) => a + e.amount);
}

enum BankAccountKind {
  current('Current'),
  savings('Savings'),
  wallet('Wallet'),
  cash('Cash');

  const BankAccountKind(this.label);
  final String label;
}

/// The money pot setup fills with "what is in your bank now": bank money and
/// cash in one figure, so it is never called cash on hand.
const bankAndCashName = 'Bank and cash';

/// A bank account or wallet, shown as a card in the wallet stack.
class BankAccount {
  const BankAccount({
    required this.id,
    required this.bank,
    required this.name,
    required this.kind,
    required this.balance,
    required this.gradient,
    this.last4,
    this.monthIn = 0,
    this.monthOut = 0,
    this.matchLabels = const [],
    this.updatedAt,
    this.currency = 'AED',
  });
  final String id;
  final String bank;
  final String name;
  final BankAccountKind kind;

  /// The account's own currency (#632): [balance], [monthIn] and [monthOut]
  /// are in it. AED or INR; accounts from before are AED.
  final String currency;
  final String? last4;
  final double balance;
  final List<Color> gradient;
  final double monthIn;
  final double monthOut;

  /// Transaction account labels that belong to this account.
  final List<String> matchLabels;
  final DateTime? updatedAt;

  double get monthNet => monthIn - monthOut;
  String get label => '$bank $name'.trim();

  /// The kind under the account's name. The pot from setup holds bank money
  /// too, so it says what is known: you entered it.
  String get kindLabel =>
      bank == bankAndCashName ? 'Balance you entered' : kind.label;
}

/// One row of a best-card answer for a purchase.
class BestCardPick {
  const BestCardPick({
    required this.name,
    required this.ratePct,
    this.cardId,
    this.estimate = 0,
    this.hitsCap = false,
    this.verified = false,
    this.minLeft = 0,
  });
  final String? cardId;
  final String name;
  final double ratePct;
  final double estimate;
  final bool hitsCap;
  final bool verified;

  /// AED still to spend on it this month before it earns anything, when it is
  /// not on course to get there (#733). 0: it earns.
  final double minLeft;
  bool get earnsNow => minLeft <= 0;

  /// The words that must stand beside this pick when it does not earn yet.
  String get minNote =>
      'earns nothing this month until you spend ${wholeAed((minLeft * 100).round())} more on it';
}
