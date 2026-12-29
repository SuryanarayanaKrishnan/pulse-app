/// The person's own name, as their banks greet them, and whether a message
/// names it at the other end of a transfer. Money to or from an account in
/// one's own name is neither spending nor income (#702).
///
/// Pure Dart, no Flutter and no I/O.
library;

final _greeting = RegExp(
  r'\b(?:dear|hello|hi|hey|assalamu alaikum)\s+(?:(?:valued )?customer\s+(?=[A-Za-z]))?(?:(?:mr|mrs|ms|miss|dr)\b\.?\s*)?(?<n>[A-Za-z][A-Za-z .\x27\-]{4,60}?)\s*(?:[,:!]|\b(?:we|your|you|thank|remittance|transfer|the|this|an?|kindly|please)\b|\b[A-Z]{3} ?\d)',
  caseSensitive: false,
);
const _nobody = {
  'customer', 'valued', 'client', 'cardholder', 'cardmember', 'member', //
  'sir', 'madam', 'user', 'team', 'colleague', 'banker', 'all', 'there',
  'account', 'holder', 'bank',
};

List<String> _words(String s) => [
  for (final w in s.toLowerCase().split(RegExp('[^a-z]+')))
    if (w.length > 1) w,
];

/// "Dear OSCAR LINDQVIST," as "oscar lindqvist". One word alone, or a word for
/// anybody, is no name.
String? greetedName(String text) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  final m =
      _yourself.firstMatch(flat) ??
      _slip.firstMatch(flat) ??
      _greeting.firstMatch(flat) ??
      _nameFirst.firstMatch(flat);
  if (m == null) return null;
  final w = _words(m.namedGroup('n')!);
  if (w.length < 2 || w.length > 5 || w.any(_nobody.contains)) return null;
  return w.join(' ');
}

/// "You're sending 60,725.00 INR to NOOR TESTA (yourself)": a remittance firm
/// names the person outright.
final _yourself = RegExp(
  r'\bto (?<n>[A-Za-z][A-Za-z .\x27\-]{4,40}?) \((?:yourself|you|self)\)',
  caseSensitive: false,
);

/// A slip with one name on both ends: "Sender: NOOR TESTA Receiver: NOOR TESTA",
/// "Customer name NOOR TESTA Receiver name NOOR TESTA".
final _slip = RegExp(
  r'\b(?:sender|remitter|customer)(?: name)?\s*[:\-]?\s*(?<n>[A-Za-z][A-Za-z .\x27\-]{4,40}?)\s+(?:receiver|beneficiary|recipient)(?: name)?\s*[:\-]?\s*\k<n>\b',
  caseSensitive: false,
);

/// "Joseph Demo, you've received INR 1,000.00 in your Account".
final _nameFirst = RegExp(
  r"^(?<n>[A-Z][a-z]+(?: [A-Z][a-z.]*){1,3}), (?:you.ve received|(?:INR|AED|Rs\.?) ?[\d,.]+ was sent from your)\b",
);

/// What stands before the name at the other end: "transfer to", "NEFT Cr-SBIN-",
/// "INWARD UAEFTS".
final _otherEnd = RegExp(
  r'(?:\b(?:to|from|by|via|beneficiary|beneficiary name|payee|sender|payer|o/b|on behalf of|exch(?:ange)?|remitter|recipient|receiver|receiver name|ordering customer|info|trf|transfer|remittance|rem|uaefts|ipp|aani|swift|neft|rtgs|imps|upi|inward|outward|desc|description|details|narration|remarks)\b|/|-\d*)[^.!?]{0,45}$',
  caseSensitive: false,
);
final _justAName = RegExp(
  r'\b(?:dear|hi|hello|mr|mrs|ms|dr|account name|customer name|(?<!\b(?:beneficiary|payee|recipient|sender|remitter)(?:\x27s)? )name|cardholder|statement of)\b[\s.:]*$',
  caseSensitive: false,
);

/// "ANAND DEMO will receive INR 97,240.00 in HDFC BANK".
final _gets = RegExp(
  r'^ (?:will (?:get|receive|have)|gets|receives|should now have|has (?:received|got))\b',
  caseSensitive: false,
);

/// The person a bank greets is also the one it says was paid.
bool namesOwnPayee(String text) {
  final me = greetedName(text);
  return me != null && otherEndIs(text, me);
}

/// The name a message greets stands in it a second time, or it says the money
/// goes to an account in the same name.
bool paysTheGreeted(String text) {
  final me = greetedName(text);
  if (me == null) return false;
  // Named as the sender only: "Dear JOEL FERNANDO … Sender JOEL FERNANDO
  // Beneficiary RUWAN JAYASEKARA" goes to somebody else.
  text = text
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(
        RegExp(
          '\\b(?:sender|remitter|customer|ordering customer)(?: name)?\\s*[:\\-]?\\s*${me.split(' ').map(RegExp.escape).join(r'[ .\-]+(?:[A-Za-z]\.?[ ]+)?')}\\b',
          caseSensitive: false,
        ),
        '',
      );
  if (otherEndIs(text, me) ||
      RegExp(
        r'\b(?:in|under) (?:the same|your own) name\b',
        caseSensitive: false,
      ).hasMatch(text)) {
    return true;
  }
  final re = RegExp(
    me.split(' ').map(RegExp.escape).join(r'[ .\-]+(?:[A-Za-z]\.?[ ]+)?'),
    caseSensitive: false,
  );
  return re.allMatches(text.replaceAll(RegExp(r'\s+'), ' ')).length > 1;
}

/// [text] names [owner] as the one who was paid or who paid.
bool otherEndIs(String text, String owner) {
  final w = _words(owner);
  if (w.length < 2) return false;
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  // Banks print the surname first as often as last.
  final orders = [
    w,
    if (w.length == 2) [w[1], w[0]] else [w.last, ...w.take(w.length - 1)],
  ];
  final re = RegExp(
    '(?<![A-Za-z])(?:${[for (final o in orders) o.join('[ .\\-]+(?:[A-Za-z]\\.?[ ]+)?')].join('|')})(?![A-Za-z])',
    caseSensitive: false,
  );
  return re.allMatches(t).any((m) {
    final before = t.substring(m.start < 60 ? 0 : m.start - 60, m.start);
    return !_justAName.hasMatch(before) &&
        (_otherEnd.hasMatch(before) || _gets.hasMatch(t.substring(m.end)));
  });
}
