/// Bank and wallet messages that no reader could read with confidence.
///
/// The rules, then the on-device AI (where it is on), get the first say. When
/// both pass on a message that still looks like money moved, it is never
/// dropped silently: it waits in a "Couldn't read" list with a best guess,
/// so the person can add it in one tap, and a later statement settles it.
library;

import 'sms_parser.dart';
import 'types.dart';
import 'wallet_parser.dart';

/// The raw message's status while it waits in the "Couldn't read" list.
const unreadStatus = 'unread';

/// The raw message's status once the person set it aside.
const unreadDismissedStatus = 'dismissed';

/// A transaction the person added from the "Couldn't read" list.
const addedFromUnreadTag = 'added_from_unread';

const _currencies =
    'AED|USD|EUR|GBP|SAR|INR|PKR|QAR|KWD|BHD|OMR|EGP|CHF|JPY|CAD|AUD|SGD|CNY|'
    'THB|TRY|LKR|PHP';

final _money = RegExp(
  '(?<![A-Za-z])(?:($_currencies|Dhs?\\.?|Rs\\.?|₹|د\\.إ)\\s?(\\d[\\d,]*(?:\\.\\d{1,3})?)'
  '|(\\d[\\d,]*(?:\\.\\d{1,3})?)\\s?($_currencies|Dhs?\\.?)(?![A-Za-z]))',
  caseSensitive: false,
);

final _debitVerbs = RegExp(
  r'\b(?:debited|deducted|spent|purchase[ds]?|paid|withdrawn|withdrawal|'
  r'sent|charged|transferred to|payment (?:of|to|for|made))\b',
  caseSensitive: false,
);

final _creditVerbs = RegExp(
  r'\b(?:credited|received|refund(?:ed)?|deposit(?:ed)?|reversed|reversal|'
  r'cash ?back|salary|topped up|added to your)\b',
  caseSensitive: false,
);

/// The direction the words say, or null when they say both or neither.
Direction? directionFromWords(String text) {
  final out = _debitVerbs.hasMatch(text);
  final into = _creditVerbs.hasMatch(text);
  if (out == into) return null;
  return out ? Direction.debit : Direction.credit;
}

/// A first guess at what the message says, for the one-tap add.
class UnreadGuess {
  const UnreadGuess({
    required this.amountMinor,
    required this.currency,
    required this.direction,
    this.last4,
  });

  final int amountMinor;
  final String currency;
  final Direction direction;
  final String? last4;
}

/// The first amount with its currency, and the direction the words say
/// (spending when they don't say). Null with no amount.
UnreadGuess? guessUnread(String text) {
  final m = _money.firstMatch(text);
  if (m == null) return null;
  final amt = m.group(2) ?? m.group(3)!;
  var cur = (m.group(1) ?? m.group(4)!).toUpperCase();
  if (cur.startsWith('DH') || cur == 'د.إ') cur = 'AED';
  if (cur.startsWith('RS') || cur == '₹') cur = 'INR';
  final minor = parseMinorUnits(amt);
  if (minor == null || minor <= 0) return null;
  final l4 = RegExp(
    r'(?:ending(?: with| in)?|x{2,}|\*{2,}|•{2,})\s?(\d{4})\b',
    caseSensitive: false,
  ).firstMatch(text)?.group(1);
  return UnreadGuess(
    amountMinor: minor,
    currency: cur,
    direction: directionFromWords(text) ?? Direction.debit,
    last4: l4,
  );
}

final _bankWords = RegExp(
  r'\b(?:card|a/c|acct|account|ending|debit(?:ed)?|credit(?:ed)?|'
  r'purchase[ds]?|spent|withdrawn|withdrawal|transaction|txn|paid|payment|'
  r'transfer(?:red)?|refund(?:ed)?|deposit(?:ed)?|received|salary|pos|atm|'
  r'wallet|apple ?pay|topped up|top.?up)\b',
  caseSensitive: false,
);

final _maskedDigits = RegExp(
  r'(?:ending|x{2,}|\*{2,}|•{2,})\s?\d{3,4}\b',
  caseSensitive: false,
);

/// True when [text] looks like a bank or wallet telling the person that
/// money moved, so it must not be dropped unread: an amount with its
/// currency, bank or wallet words, and none of the things that are never a
/// payment (one-time codes, adverts, notices, reminders, failed payments).
///
/// [knownSender] is true when the sender is a bank or wallet the app knows
/// (or the message came from a bank's own app or address). A message from
/// anyone else counts only when it names a masked card or account, or a
/// wallet, because shops and adverts quote prices too.
bool looksLikeUnreadMoneyMessage(String text, {required bool knownSender}) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.length < 15 || t.length > 1200) return false;
  if (!_money.hasMatch(t) || !_bankWords.hasMatch(t)) return false;
  if (isOtpMessage(t) ||
      isPaymentReminder(t) ||
      isNonTransactionNotice(t) ||
      isNoMoneyMoved(t)) {
    return false;
  }
  if (knownSender) return true;
  return _maskedDigits.hasMatch(t) || walletMentioned(t) != null;
}

/// A transaction the on-device AI read (no template did). Marked so the
/// statement check looks at it.
const aiReadTag = 'ai_read';

/// One message waiting in the "Couldn't read" list.
class UnreadMessage {
  const UnreadMessage({
    required this.id,
    required this.text,
    required this.receivedAt,
    this.sender,
    this.guess,
  });

  final String id;
  final String text;
  final String? sender;
  final DateTime receivedAt;
  final UnreadGuess? guess;
}
