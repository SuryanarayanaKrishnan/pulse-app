import 'institutions.dart' show normName;
import 'sms_parser.dart';
import 'types.dart';

/// A UAE e-money wallet: money held in the app itself, not on a bank card.
class EMoneyWallet {
  const EMoneyWallet(
    this.name, {
    this.senders = const [],
    this.markers = const [],
  });

  /// How the wallet is named on its account ("e& money").
  final String name;
  final List<String> senders;

  /// Words in the text that name this wallet (upper case).
  final List<String> markers;
}

const eMoneyWallets = [
  EMoneyWallet(
    'e& money',
    senders: ['e& money', 'eandmoney', 'e&money', 'emoney', 'EtisalatWallet'],
    markers: ['E& MONEY', 'E&MONEY', 'EAND MONEY', 'ETISALAT WALLET'],
  ),
  EMoneyWallet('Payit', senders: ['payit', 'FABpayit'], markers: ['PAYIT']),
  EMoneyWallet(
    'Careem Pay',
    senders: ['CareemPay', 'Careem Pay'],
    markers: ['CAREEM PAY'],
  ),
  EMoneyWallet('botim', senders: ['botim', 'botimPay'], markers: ['BOTIM']),
  EMoneyWallet('du Pay', senders: ['duPay', 'du Pay'], markers: ['DU PAY']),
];

/// The wallet a sender id belongs to ("e& money", "PAYIT"), or null.
EMoneyWallet? walletFromSender(String? sender) {
  final n = normName(sender ?? '');
  if (n.isEmpty) return null;
  for (final w in eMoneyWallets) {
    if (w.senders.map(normName).contains(n)) return w;
  }
  return null;
}

/// The wallet a name refers to (an account's institution, a parsed line's).
EMoneyWallet? walletNamed(String? name) {
  final n = normName(name ?? '');
  if (n.isEmpty) return null;
  for (final w in eMoneyWallets) {
    if (normName(w.name) == n || w.senders.map(normName).contains(n)) return w;
  }
  return null;
}

/// The wallet a text names by its brand ("E& MONEY TOP UP"), or null.
EMoneyWallet? walletMentioned(String text) => _walletInText(text);

EMoneyWallet? _walletInText(String text) {
  final up = text.toUpperCase();
  for (final w in eMoneyWallets) {
    if (w.markers.any(up.contains)) return w;
  }
  return null;
}

/// Payments, money received and top-ups in an e-money wallet's own messages
/// ("Payment of AED 45.50 made from your wallet to CARREFOUR"). The wallet has
/// no card number, so the line goes to the wallet's own account by name.
class EMoneyWalletParser implements MessageParser {
  @override
  String get institution => 'ewallet';

  static const _amt =
      r'(?<cur>AED|Dhs?\.?|USD|EUR|GBP|SAR|INR)\s?(?<amt>\d[\d,]*(?:\.\d{1,3})?)';
  static const _m =
      r"(?<m>[A-Za-z0-9&'.\-*/+@ ]{2,60}?)"
      r'(?=\s*(?:\.(?:\s|$)|[,;!]|\s(?:on|using|via|with|ref|reference|txn|'
      r'transaction|avl|avail|available|bal|balance|wallet|from|for|is|was|has|'
      r'successful|successfully|at \d)\b|\s\d{1,2}[/\-:]|$))';
  // "your wallet", "your e& money wallet", "Careem Pay wallet".
  static const _wallet = r"(?:your |the )?(?:[\w&']+ ){0,3}?wallet";

  static final _debits = [
    // "Payment of AED 45.50 made from your wallet to CARREFOUR"
    RegExp(
      '\\b(?:payment|purchase|transaction) of $_amt (?:has been |was |is )?'
      '(?:successfully )?(?:made |paid |done )?(?:from|using|via|through) '
      '$_wallet (?:to|at|for) $_m',
      caseSensitive: false,
    ),
    // "AED 25.00 paid from your wallet to TALABAT"
    RegExp(
      '$_amt (?:has been |was |is )?(?:successfully )?'
      '(?:paid|sent|spent|debited|deducted|transferred) (?:from|using|via) '
      '$_wallet (?:to|at|for|towards) $_m',
      caseSensitive: false,
    ),
    // "You have paid AED 60.00 to ADNOC from your payit wallet"
    RegExp(
      '\\b(?:you )?(?:have )?(?:successfully )?(?:paid|sent|spent) $_amt '
      '(?:to|at) $_m (?:from|using|via|through) $_wallet',
      caseSensitive: false,
    ),
    // "Wallet payment of AED 18.75 to UBER successful"
    RegExp(
      '\\bwallet (?:payment|purchase|transaction) of $_amt (?:to|at) $_m',
      caseSensitive: false,
    ),
  ];
  static final _received = RegExp(
    '\\b(?:you have |you )?received $_amt (?:in|into|to|on) $_wallet '
    '(?:from) $_m',
    caseSensitive: false,
  );
  static final _refund = RegExp(
    '$_amt (?:has been |was )?(?:refunded|reversed|returned) (?:to|in|into) '
    '$_wallet(?: (?:from|by) $_m)?',
    caseSensitive: false,
  );
  static final _topUp = RegExp(
    '$_amt (?:cashback )?(?:has been |was )?(?:successfully )?'
    '(?:added|credited|loaded|topped up|deposited) '
    '(?:to|in|into|on) $_wallet',
    caseSensitive: false,
  );
  static final _failed = RegExp(
    r'\b(?:declined|failed|unsuccessful|rejected|insufficient|could not be|'
    r'was not|cancelled|canceled)\b',
    caseSensitive: false,
  );
  static final _walletWording = RegExp(
    '(?:from|using|via|through|in|into|to) $_wallet\\b|\\bwallet '
    '(?:payment|purchase|transaction) of\\b',
    caseSensitive: false,
  );

  /// Words a top-up line is known by, for own-transfer detection.
  static const topUpMerchant = 'Wallet top-up';

  @override
  bool matches(String? sender, String text) =>
      walletFromSender(sender) != null ||
      (_walletWording.hasMatch(text) &&
          (_walletInText(text) != null ||
              _debits.any((r) => r.hasMatch(text)) ||
              _received.hasMatch(text) ||
              _topUp.hasMatch(text)));

  /// [sender] names the wallet when the text does not.
  ParsedTransaction? parseFrom(
    String text, {
    String? sender,
    DateTime? receivedAt,
  }) {
    final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty || isOtpMessage(t) || _failed.hasMatch(t)) return null;
    final wallet = walletFromSender(sender) ?? _walletInText(t);

    ParsedTransaction? make(RegExpMatch m, Direction d, {String? merchant}) {
      final minor = parseMinorUnits(m.namedGroup('amt')!);
      if (minor == null || minor <= 0) return null;
      final cur = m.namedGroup('cur')!.toUpperCase();
      final shop = (merchant ?? _named(m, 'm') ?? '').trim();
      return ParsedTransaction(
        amountMinor: minor,
        currency: cur.startsWith('DH') ? 'AED' : cur,
        direction: d,
        merchantRaw: shop.isEmpty ? null : shop,
        postedAt: receivedAt,
        institution: wallet?.name ?? 'Wallet',
        confidence: 0.9,
      );
    }

    for (final r in _debits) {
      final m = r.firstMatch(t);
      if (m != null) return make(m, Direction.debit);
    }
    var m = _received.firstMatch(t);
    if (m != null) return make(m, Direction.credit);
    m = _refund.firstMatch(t);
    if (m != null) return make(m, Direction.credit);
    m = _topUp.firstMatch(t);
    if (m != null) {
      // Cashback landing in a wallet is money earned, not the person's own
      // top-up: naming it topUpMerchant would fold it as an own transfer.
      final cashback = t.toLowerCase().contains('cashback');
      return make(
        m,
        Direction.credit,
        merchant: cashback ? 'Cashback' : topUpMerchant,
      );
    }
    return null;
  }

  @override
  ParsedTransaction? parse(String text, {DateTime? receivedAt}) =>
      parseFrom(text, receivedAt: receivedAt);

  static String? _named(RegExpMatch m, String name) {
    try {
      final v = m.namedGroup(name);
      if (v == null) return null;
      return v.replaceAll(RegExp(r'^[\s.,-]+|[\s.,-]+$'), '');
    } on ArgumentError {
      return null;
    }
  }
}
