import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/subscriptions.dart';
import 'package:pulse/data/models.dart';

/// Synthetic only: no real people, cards or amounts. "Today" is Saturday
/// 12 December 2026; weeks start on Monday.
const foundToday = CalDate(2026, 12, 12);

DateTime _at(int daysAgo, [int hour = 13]) {
  final d = foundToday.addDays(-daysAgo);
  // Dubai noon-ish, as UTC, so the Dubai calendar day is [d].
  return DateTime.utc(d.year, d.month, d.day, hour - 4);
}

Transaction foundTx(
  String id,
  String merchant,
  double amount,
  SpendCategory category,
  int daysAgo, {
  List<String> sources = const ['sms'],
  TxSource source = TxSource.sms,
  bool income = false,
  bool reviewed = true,
  double confidence = 1,
  bool guess = false,
  bool refund = false,
}) => Transaction(
  id: id,
  merchant: merchant,
  amount: amount,
  category: category,
  date: _at(daysAgo),
  source: source,
  cardId: 'card-1',
  accountLabel: 'Test Cashback ••0001',
  isIncome: income,
  reviewed: reviewed,
  confidence: confidence,
  guess: guess,
  refund: refund,
  sources: sources,
);

/// A month of synthetic history as Gmail, texts, a wallet, a statement and
/// a sheet would bring it in, with two entries Pulse is unsure about.
List<Transaction> foundFixture() => [
  foundTx(
    'carrefour-1',
    'Carrefour',
    312.40,
    SpendCategory.groceries,
    1,
    sources: ['sms', 'email', 'walletNotification'],
  ),
  foundTx(
    'talabat-1',
    'Talabat',
    64,
    SpendCategory.dining,
    2,
    sources: ['walletNotification', 'sms'],
  ),
  foundTx(
    'noon-1',
    'Noon',
    219,
    SpendCategory.shopping,
    3,
    sources: ['email'],
    reviewed: false,
    confidence: 0.5,
    guess: true,
  ),
  foundTx(
    'pos-1',
    'POS 4471 AL QUOZ',
    145,
    SpendCategory.other,
    4,
    sources: ['sms', 'statement'],
    reviewed: false,
    confidence: 0.3,
  ),
  foundTx(
    'careem-1',
    'Careem',
    28.50,
    SpendCategory.transport,
    5,
    sources: ['email'],
  ),
  foundTx(
    'netflix-1',
    'Netflix',
    55,
    SpendCategory.entertainment,
    8,
    sources: ['statement'],
  ),
  foundTx(
    'dewa-1',
    'DEWA',
    540,
    SpendCategory.utilities,
    9,
    sources: ['email', 'statement'],
  ),
  foundTx(
    'spinneys-1',
    'Spinneys',
    96,
    SpendCategory.groceries,
    10,
    sources: ['sms'],
  ),
  foundTx(
    'carrefour-2',
    'Carrefour',
    188,
    SpendCategory.groceries,
    11,
    sources: ['sms', 'statement'],
  ),
  foundTx(
    'salary-1',
    'Salary',
    15000,
    SpendCategory.salary,
    12,
    income: true,
    sources: ['sms'],
  ),
  foundTx(
    'enoc-1',
    'ENOC',
    120,
    SpendCategory.transport,
    16,
    sources: ['walletNotification'],
  ),
  foundTx(
    'amazon-1',
    'Amazon',
    89,
    SpendCategory.shopping,
    20,
    sources: ['import'],
  ),
  foundTx(
    'starbucks-1',
    'Starbucks',
    24,
    SpendCategory.dining,
    22,
    sources: ['manual'],
    source: TxSource.manual,
  ),
  // Outside the 30 days: never shown.
  foundTx(
    'old-1',
    'Old shop',
    999,
    SpendCategory.shopping,
    45,
    sources: ['statement'],
  ),
];

/// Two subscriptions renewing within the week: one still to decide, one
/// already kept.
List<SubItem> foundRenewals() => [
  SubItem(
    key: 'spotify',
    merchant: 'Spotify',
    cadence: 'monthly',
    amountMinor: 2199,
    nextOn: foundToday.addDays(1),
    flags: const [SubFlag.renewsSoon],
    confirmed: false,
  ),
  SubItem(
    key: 'netflix',
    merchant: 'Netflix',
    cadence: 'monthly',
    amountMinor: 5500,
    nextOn: foundToday.addDays(4),
    flags: const [SubFlag.renewsSoon],
    confirmed: true,
  ),
];
