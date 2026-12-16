import '../../data/models.dart';
import '../../data/repository.dart' show cashAccountKey;
import '../engine/tabby_instalments.dart' show InstalmentPlan;

/// What kind of thing a payment came from.
enum SourceKind {
  card,
  bank,
  wallet,
  cash,
  payLater,

  /// Named by the bank text or email, but not one of your accounts yet.
  captured,
  unknown,
}

/// The one place a payment's source is named (#512). Every screen, widget,
/// export and Ask Pulse answer that says which card, bank account, wallet,
/// cash or pay-later plan a payment came from asks a [SourceBook], so the
/// same payment can never name one card here and another card there.
///
/// The rule, in order:
/// 1. the payment's own account id, when it is one of your cards, bank
///    accounts, wallets or your cash;
/// 2. for a pay-later account (Tabby and the like), the card that pays it
///    rides along as [PaymentSource.paidWith] (#506);
/// 3. else the card the bank text or email named, as captured with the
///    payment (its stored label), shown as it was read;
/// 4. else nothing known. A name is never used to guess an account.
class PaymentSource {
  const PaymentSource({
    required this.kind,
    required this.name,
    required this.issuer,
    this.id,
    this.last4,
    this.paidWith,
  });

  /// The account id, when the source is one of yours.
  final String? id;
  final SourceKind kind;

  /// "Mashreq Cashback", "Emirates NBD Current", "Cash", "Tabby Card".
  final String name;

  /// Whose logo leads it (a [BankMark]'s issuer).
  final String issuer;
  final String? last4;

  /// The card that pays a pay-later account or plan ("paid with SIB").
  final PaymentSource? paidWith;

  /// True when nothing real is known about where it came from.
  bool get unknown => kind == SourceKind.unknown;

  /// [name] with its last four digits: "Mashreq Cashback ••1234".
  String get withLast4 {
    final l = last4?.trim() ?? '';
    if (l.isEmpty || l == '----' || name.contains('••')) return name;
    return '$name ••$l';
  }

  /// [name], and for pay-later the card that pays it:
  /// "Tabby Card, paid with SIB Cashback".
  String get label {
    final p = paidWith;
    return p == null ? name : '$name, paid with ${p.name}';
  }

  @override
  String toString() => 'PaymentSource($kind, $label)';
}

/// The unknown source: nothing names one.
const unknownSource = PaymentSource(
  kind: SourceKind.unknown,
  name: 'Account',
  issuer: '',
);

/// The cash source.
const cashSource = PaymentSource(
  id: cashAccountKey,
  kind: SourceKind.cash,
  name: 'Cash',
  issuer: 'Cash',
);

/// A card's name: your own nickname when you gave one, else the issuer and
/// product, without saying the issuer twice ("Tabby Card", not
/// "Tabby Tabby Card"). The repository and every screen use this one rule.
String sourceCardName({
  String? nickname,
  required String issuer,
  required String name,
}) {
  final nick = nickname?.trim() ?? '';
  if (nick.isNotEmpty) return nick;
  final i = issuer.trim(), n = name.trim();
  if (i.isEmpty) return n;
  if (n.isEmpty) return i;
  final li = i.toLowerCase(), ln = n.toLowerCase();
  if (ln == li || ln.startsWith('$li ')) return n;
  return '$i $n';
}

/// A bank account's or wallet's name ("Emirates NBD Current"), the same rule:
/// the bank once, then the account.
String sourceBankName({required String bank, required String name}) =>
    sourceCardName(issuer: bank, name: name);

/// [CreditCard]'s name by [sourceCardName].
String cardSourceName(CreditCard c) =>
    sourceCardName(nickname: c.nickname, issuer: c.issuer, name: c.name);

/// [CreditCard]'s name with its last four digits: "Mashreq Cashback ••1234".
String cardLabelOf(CreditCard c) => PaymentSource(
  kind: SourceKind.card,
  name: cardSourceName(c),
  issuer: c.issuer,
  last4: c.last4,
).withLast4;

const _payLaterWords = ['tabby', 'tamara', 'postpay', 'cashew', 'spotii'];

/// A pay-later provider's card or account (Tabby and the like): its debt is
/// with the provider and another card pays it.
bool isPayLaterIssuer(String issuer) {
  final i = issuer.toLowerCase();
  return _payLaterWords.any(i.contains);
}

/// Answers "where did this payment come from?" from your cards, accounts and
/// pay-later plans. Build one per screen from the same lists (see
/// `paymentSourcesProvider`), or in a repository from its own rows.
class SourceBook {
  SourceBook({
    List<CreditCard> cards = const [],
    List<BankAccount> banks = const [],
    this.plans = const [],
  }) {
    for (final c in cards) {
      _byId[c.id] = PaymentSource(
        id: c.id,
        kind: isPayLaterIssuer(c.issuer)
            ? SourceKind.payLater
            : SourceKind.card,
        name: cardSourceName(c),
        issuer: c.issuer,
        last4: c.last4,
      );
    }
    for (final b in banks) {
      if (_byId.containsKey(b.id)) continue;
      _byId[b.id] = b.kind == BankAccountKind.cash
          ? PaymentSource(
              id: b.id,
              kind: SourceKind.cash,
              name: cashSource.name,
              issuer: cashSource.issuer,
            )
          : PaymentSource(
              id: b.id,
              kind: b.kind == BankAccountKind.wallet
                  ? SourceKind.wallet
                  : SourceKind.bank,
              name: sourceBankName(bank: b.bank, name: b.name),
              issuer: b.bank,
              last4: b.last4,
            );
    }
  }

  final _byId = <String, PaymentSource>{};

  /// The pay-later plans that say which card pays a pay-later account.
  final List<InstalmentPlan> plans;

  /// Every known source, cards first.
  Iterable<PaymentSource> get all => _byId.values;

  /// The account [id], with its paying card when it is pay-later. Not one of
  /// yours: the label captured with the payment ([captured]), else unknown.
  PaymentSource account(String? id, {String captured = ''}) {
    if (id == null || id == cashAccountKey) {
      return id == null && captured.trim().isNotEmpty
          ? _captured(captured)
          : cashSource;
    }
    final known = _byId[id];
    if (known != null) {
      if (known.kind != SourceKind.payLater) return known;
      final payer = _payerOf(id);
      return payer == null
          ? known
          : PaymentSource(
              id: known.id,
              kind: known.kind,
              name: known.name,
              issuer: known.issuer,
              last4: known.last4,
              paidWith: payer,
            );
    }
    return _captured(captured);
  }

  /// Where [t] came from.
  PaymentSource ofTx(Transaction t) =>
      account(t.cardId, captured: t.accountLabel);

  /// A pay-later plan: the provider, paid with the plan's own card.
  PaymentSource ofPlan(InstalmentPlan p) {
    final payer = p.paidWithCardId == null ? null : _byId[p.paidWithCardId];
    final provider = p.merchant.toLowerCase() == 'tabby'
        ? 'Tabby'
        : 'Tabby · ${p.merchant}';
    return PaymentSource(
      kind: SourceKind.payLater,
      name: provider,
      issuer: 'Tabby',
      paidWith: payer,
    );
  }

  /// The card that pays pay-later account [id]: the paying card of the
  /// newest plan that has one (#506). Never guessed from a name.
  PaymentSource? _payerOf(String id) {
    final k = payLaterPayerId(plans, id, known: _byId.containsKey);
    return k == null ? null : _byId[k];
  }

  /// The id of the card that pays pay-later account [id]: the paying card
  /// of the newest plan that names one [known] (#506). The repository uses
  /// this too, so Wealth and every screen agree.
  static String? payLaterPayerId(
    List<InstalmentPlan> plans,
    String id, {
    required bool Function(String id) known,
  }) {
    for (final p in plans.reversed) {
      final k = p.paidWithCardId;
      if (k == null || k == id || !known(k)) continue;
      return k;
    }
    return null;
  }

  static PaymentSource _captured(String label) {
    final l = label.trim();
    if (l.isEmpty || l == 'Account') return unknownSource;
    if (l.toLowerCase() == 'cash') return cashSource;
    return PaymentSource(kind: SourceKind.captured, name: l, issuer: l);
  }
}
