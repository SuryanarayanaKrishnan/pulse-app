import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/utils/money.dart';

/// The example household the intro film's scenes draw from (#673, #674).
///
/// Every figure here is synthetic. The cards carry the demo household's own
/// digits, limits and balances (`lib/data/demo_seed.dart`, checked by
/// `test/film/film_demo_test.dart`), so the film and the in-app demo tell
/// the same story. Their faces carry plain names rather than the catalog's
/// bank names: the film may be recorded for store listings (#678), where a
/// bank's brand has no place.
///
/// Scenes and their screen-reader descriptions both read from here, so what
/// a screen reader hears always matches what is drawn.

/// One example card.
@immutable
class FilmDemoCard {
  const FilmDemoCard({
    required this.name,
    required this.last4,
    required this.limit,
    required this.owed,
    required this.dueInDays,
    required this.cashback,
    required this.tintSlot,
  });

  /// The name printed on the card face.
  final String name;

  /// Synthetic digits, the demo household's.
  final String last4;

  /// Credit limit and what is owed now, in AED.
  final double limit;
  final double owed;

  /// Days until the bill is due.
  final int dueInDays;

  /// Cashback earned this statement cycle, in AED.
  final double cashback;

  /// -1 for the theme accent, otherwise a chart series slot.
  final int tintSlot;

  /// The face colour in this theme. [FilmMiniCard] darkens it as needed so
  /// its white type reads at 4.5:1.
  Color tint(PulseColors c) => tintSlot < 0 ? c.accent : c.seriesAt(tintSlot);

  /// "due in 3 days", "due tomorrow".
  String get dueLabel => switch (dueInDays) {
    0 => 'Due today',
    1 => 'Due tomorrow',
    _ => 'Due in $dueInDays days',
  };

  /// Due within three days: shown in the warning tone.
  bool get dueSoon => dueInDays <= 3;
}

/// The demo household's three cards, in the order the film shows them.
const filmCards = <FilmDemoCard>[
  FilmDemoCard(
    name: 'Cashback card',
    last4: '4821',
    limit: 25000,
    owed: 3190,
    dueInDays: 3,
    cashback: 42.80,
    tintSlot: -1,
  ),
  FilmDemoCard(
    name: 'Rewards card',
    last4: '1093',
    limit: 15000,
    owed: 1240,
    dueInDays: 11,
    cashback: 16.50,
    tintSlot: 0,
  ),
  FilmDemoCard(
    name: 'Pay-later card',
    last4: '7710',
    limit: 5000,
    owed: 640,
    dueInDays: 18,
    cashback: 6.40,
    tintSlot: 5,
  ),
];

// ---------------------------------------------------------------------------
// Chapter 1: payments fill themselves in
// ---------------------------------------------------------------------------

/// Where a payment was seen.
enum FilmSource {
  sms('Bank SMS', 'SMS', Icons.sms_outlined),
  email('Email', 'Email', Icons.mail_outline_rounded),
  wallet('Wallet', 'Wallet', Icons.contactless_outlined),
  statement('Statement', 'Statement', Icons.description_outlined);

  const FilmSource(this.label, this.short, this.icon);

  /// Under the source's icon.
  final String label;

  /// In a row's "came from" line, as Activity writes it ("SMS + Email").
  final String short;
  final IconData icon;
}

/// One payment as the capture scene lists it.
@immutable
class FilmPayment {
  const FilmPayment({
    required this.merchant,
    required this.category,
    required this.amount,
    required this.sources,
    required this.icon,
  });
  final String merchant;
  final String category;

  /// AED; negative for money out.
  final double amount;

  /// Every channel that saw it. Two or more merge into one row.
  final List<FilmSource> sources;
  final IconData icon;

  /// "−214.50", "+22,000": the amount as a row shows it.
  String get amountLabel {
    final whole = amount == amount.roundToDouble();
    final body = Money.number(amount.abs(), decimals: !whole);
    return '${amount < 0 ? '\u2212' : '+'}$body';
  }

  /// "Groceries · SMS + Email".
  String get cameFrom =>
      '$category · ${sources.map((s) => s.short).join(' + ')}';
}

/// The three payments the capture scene ends on. The first was seen twice,
/// in a bank text and in an email, and is one row.
const filmPayments = <FilmPayment>[
  FilmPayment(
    merchant: 'Supermarket',
    category: 'Groceries',
    amount: -214.50,
    sources: [FilmSource.sms, FilmSource.email],
    icon: Icons.shopping_basket_outlined,
  ),
  FilmPayment(
    merchant: 'Taxi',
    category: 'Transport',
    amount: -38,
    sources: [FilmSource.wallet],
    icon: Icons.local_taxi_outlined,
  ),
  FilmPayment(
    merchant: 'Salary',
    category: 'Income',
    amount: 22000,
    sources: [FilmSource.statement],
    icon: Icons.payments_outlined,
  ),
];

// ---------------------------------------------------------------------------
// Chapter 3: your number for today
// ---------------------------------------------------------------------------

/// The demo current account's balance, in AED.
const filmBalance = 14800.0;

/// Days until payday.
const filmDaysLeft = 14;

/// Bills and goals that come off before payday, in AED.
const filmBills = 760.0;
const filmGoals = 1000.0;

/// Card bills that fall before payday: every card due within
/// [filmDaysLeft], so the figure agrees with the card scenes.
double get filmCardDues => filmCards
    .where((k) => k.dueInDays <= filmDaysLeft)
    .fold(0.0, (a, k) => a + k.owed);

/// What is free until payday once everything above comes off.
double get filmFree => filmBalance - filmBills - filmCardDues - filmGoals;

/// Safe pace per day: what is free, spread over the days left.
double safePerDay(double free) => free / filmDaysLeft;

// ---------------------------------------------------------------------------
// Chapter 4: the right card
// ---------------------------------------------------------------------------

/// A supermarket shop, and what each card earns on it.
const filmShopAmount = 186.0;

/// The card that earns most at a supermarket, and its rate there.
const filmBestCard = 0; // index into [filmCards]
const filmBestRate = 0.05;

/// What another card in the wallet would have earned.
const filmOtherRate = 0.01;

double get filmBestEarn => filmShopAmount * filmBestRate;
double get filmOtherEarn => filmShopAmount * filmOtherRate;

/// "AED 3,190", whole dirhams.
String aedWhole(num v) => Money.aed(v, decimals: false);

/// "AED 9.30", with fils.
String aedFils(num v) => Money.aed(v);
