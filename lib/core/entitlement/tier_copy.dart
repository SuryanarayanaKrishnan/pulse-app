/// The words the app uses for its plans (#675).
///
/// The paid tier is called Pulse Pro. Its name lives here only, so the
/// films and any copy built on them change with one line if the name ever
/// does (it was renamed from "Pulse Plus" on Dec 23). Prices never live here: they are not
/// decided, and nothing that explains a plan shows one.
library;

/// The paid tier's full name, as in "More with Pulse Pro".
const kPaidTierName = 'Pulse Pro';

/// The paid tier's name after it has been said once, as in "See what Pro
/// adds": the last word of [kPaidTierName].
final String kPaidTierShortName = kPaidTierName.substring(
  kPaidTierName.lastIndexOf(' ') + 1,
);

/// What never needs the paid tier, said in full so nobody wonders what gets
/// locked later. The paywall lists these, and the Plus film's last chapter
/// shows them, so the two can never disagree.
const kAlwaysFree = [
  'Budget and your number for today',
  'Payments from bank texts, Wallet taps and statements',
  'Bank and card alerts from Gmail, from the last 30 days on',
  'Cards, due dates and which card to use',
  'Everyday card combos and welcome bonuses',
  'Splits with friends',
  'Gold, funds, property and net worth',
  'Encrypted backup to a new phone',
];

/// Short forms of [kAlwaysFree], in the same order, for places with little
/// room such as a film's side-by-side picture.
const kAlwaysFreeShort = [
  'Your budget',
  'Texts, taps and statements',
  'Bank and card alerts',
  'Cards and due dates',
  'Everyday card advice',
  'Splits with friends',
  'Net worth',
  'Encrypted backup',
];

/// The line every explanation of the paid tier ends on.
const kStaysFreeLine = 'Budgeting, cards and everyday card advice stay free.';
