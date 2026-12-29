/// Mail that is never an insurance or deposit event, whatever policy, claim
/// or deposit number it quotes (#692): an out-of-office auto reply, and a
/// one-time code or verification code mail.
///
/// Pure, deterministic Dart: rules only. Shared by the insurance and fixed
/// deposit readers.
library;

/// An auto reply's subject: "Automatic reply: RE: Claim CLM-0000",
/// "Auto-Reply: ...", "Autoreply: ...", "Out of Office: ...", "[Out of
/// office]", "Abwesenheitsnotiz: ..." and the like. Only at the start of the
/// subject, after any "RE:" or "FW:" marks.
final _autoReplySubjectRe = RegExp(
  r'^\s*(?:(?:re|fwd?|fw|aw|wg|tr)\s*:\s*)*\[?\s*('
  r'automatic\s+(reply|response)|auto[\s\-]?(reply|response|responder)|'
  r'autoreply|autoresponse|out\s+of\s+(the\s+)?office|\booo\b|'
  r'away\s+from\s+(the\s+)?office|on\s+leave|on\s+vacation|'
  r'abwesenheitsnotiz|r[ée]ponse\s+automatique|absence\s+du\s+bureau|'
  r'respuesta\s+autom[aá]tica|risposta\s+automatica|رد تلقائي|خارج المكتب'
  r')\b',
  caseSensitive: false,
);

/// A person saying they are away, in the first person: "I am out of the
/// office until 28 December", "I'm currently out of office", "I will be away
/// from the office with limited access to email", "I am on annual leave and
/// will be back on 2 January". A notice the insurer or bank sends never says
/// this; "This is an auto-generated mail, please do not reply" is no auto
/// reply and is not matched.
final _awayRe = RegExp(
  r"\b(i\s+am|i'm|i’m|i\s+will\s+be|i'll\s+be|i\s+shall\s+be|i\s+would\s+be)\s+"
  r'(currently\s+|presently\s+|now\s+)?'
  r'(out\s+of\s+(the\s+)?office|away\s+from\s+(the\s+|my\s+)?(office|desk)|'
  r'(away\s+)?on\s+(annual\s+|sick\s+|medical\s+|maternity\s+|paternity\s+|'
  r'personal\s+|public\s+)?(leave|vacation|holiday))\b|'
  r'\bthis\s+is\s+an\s+(automatic|auto[\s\-]?)\s*(reply|response)\b|'
  r'\b(out\s+of\s+(the\s+)?office|away)\s+(until|till|from)\b[^\n]{0,60}'
  r'\b(limited|no)\s+access\b',
  caseSensitive: false,
);

/// A greeting or a thank-you line an auto reply opens with: "Hello,",
/// "Dear Sir/Madam,", "Thank you for your email."
final _openerRe = RegExp(
  r'^\W*(dear|hi|hello|hey|greetings|good (morning|afternoon|evening))\b'
  r'[^.\n]{0,40}$|'
  r'^\W*(thank you|thanks|many thanks) (very much )?for (your|the) '
  r'(e-?mail|mail|message|note)[.!,]?\s*$',
  caseSensitive: false,
);

/// True for an out-of-office or other automatic reply: by its subject, or
/// by a body that opens with a first-person away message ([lines] are the
/// mail's lines). Only the opening counts, so a person's real reply that
/// gives its news first and mentions leave later is still read.
bool isAutoReplyMail(String subject, Iterable<String> lines) {
  if (_autoReplySubjectRe.hasMatch(subject)) return true;
  final head = lines
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !_openerRe.hasMatch(l))
      .take(2);
  return head.any(_awayRe.hasMatch);
}

/// A code word: "OTP", "one-time password", "verification code".
const _codeWord =
    r'(\botp\b|\bone[\s\-]?time\s+(password|passcode|pin|code)\b|'
    r'\b(verification|security|authentication|login|log-in|sign-in|access|'
    r'confirmation)\s+code\b|\bpasscode\b)';

/// A one-time code subject. A plain "password" is not one: a policy
/// schedule is often sent as a password protected file.
final _codeSubjectRe = RegExp(_codeWord, caseSensitive: false);

/// The code itself: "Your OTP for policy continuation is 482913", "One Time
/// Password (OTP) to verify your request for policy 30451287 is 112233",
/// "Verification code: 556677", "778899 is your one-time code". A warning
/// that only says "never share your OTP" carries no code and is not matched.
/// The words between the code word and the code never warn or give a
/// phone number: "never share your OTP ... call us on: 1800 266 9777" is no
/// code.
const _codeGap =
    r'(?:(?!\b(share|sharing|disclose|call|contact|helpline|toll|care|phone|'
    r'mobile|whatsapp|sms|dial|reach)\b)[^.\n]|\.(?=\d)){0,80}?';

/// A code of four to eight digits on its own: never part of an amount or
/// of a phone number written in groups ("1800 209 8800", "1800-209-8800").
const _code = r'(?<![\d,.])\d{4,8}(?![\d,.]?\d)(?![ \-/]\d)';

final _codeStatedRe = RegExp(
  '$_codeWord$_codeGap'
  r'(\bis\b|[:=\-])\s*'
  '$_code|'
  // "Use OTP 334455 to confirm", "Verification code 556677".
  '$_codeWord'
  r'\s*(\(otp\)\s*)?'
  '$_code|'
  '$_code'
  r'\s+is\s+(your|the)\s+'
  '$_codeWord',
  caseSensitive: false,
);

/// True for a one-time code or verification code mail: its subject names a
/// code, or its text states one.
bool isOneTimeCodeMail(String subject, Iterable<String> lines) {
  if (_codeSubjectRe.hasMatch(subject)) return true;
  return lines.any(_codeStatedRe.hasMatch);
}

/// A corporate expense tool (#715): SAP Concur, Expensify and the like
/// send "Your expense claim has been approved" for an employee's travel or
/// client costs. That claim is paid back by the employer through payroll,
/// never by an insurer.
const _expenseTools =
    // "Concur" alone is an English verb ("we concur with the surveyor").
    r'sap\s+concur|concursolutions|concur\s+(expense|travel)|expensify|zoho\s*expense|emburse|chrome\s*river|'
    r'rydoo|navan|tripactions|happay|fyle|pleo|spendesk|coupa|certify\s*expense|'
    r'expensein|expense\s*point|sap\s+expense|oracle\s+(cloud\s+)?expenses|'
    r'workday\s+expenses?|darwinbox\s+expense|keka\s+expense';

final _expenseToolRe = RegExp('\\b($_expenseTools)\\b', caseSensitive: false);

/// The sender's domain names an expense tool ("@concursolutions.com",
/// "@expensify.com").
final _expenseDomainRe = RegExp(
  r'@[^>\s]*\b(concur(solutions)?|expensify|emburse|chromeriver|rydoo|navan|'
  r'tripactions|happay|fyle|pleo|spendesk|coupa|certify)\b',
  caseSensitive: false,
);

/// An employee's expense report or claim on its way through approval:
/// "Expense report EXP-433332 has been approved", "Your expense claim was
/// approved by your line manager; reimbursement in the next payroll run".
/// A health or travel insurer's "medical expense claim", even one
/// "approved by our medical team", is not one: an expense claim counts only
/// beside an approver, a line manager, a payroll run or a cost centre.
final _expenseReportRe = RegExp(
  r'\bexpense (report|sheet|statement)s?\b|'
  r'\bexpense claims?\b[\s\S]{0,400}?\b(payroll|approver|line manager|reporting manager|cost cent(er|re)|business purpose)\b|'
  r'\b(payroll|approver|line manager|reporting manager|cost cent(er|re))\b[\s\S]{0,400}?\bexpense claims?\b',
  caseSensitive: false,
);

/// True for a corporate expense tool's mail ([lines] are its body lines):
/// by its sender, the tool it names with an expense, or an expense report
/// or claim on its way through approval. Never insurance or a deposit.
bool isCorporateExpenseMail(
  String from,
  String subject,
  Iterable<String> lines,
) {
  final text = '$subject\n${lines.join('\n')}';
  if (_expenseDomainRe.hasMatch(from)) return true;
  final expense = RegExp(
    r'\bexpense|\breimburse',
    caseSensitive: false,
  ).hasMatch(text);
  if (expense &&
      (_expenseToolRe.hasMatch(from) || _expenseToolRe.hasMatch(text))) {
    return true;
  }
  return _expenseReportRe.hasMatch(text);
}

/// A membership or subscription: a gym, a club, a streaming or app plan.
final _membershipRe = RegExp(
  r'\b(membership|member id|members?\x27|subscription|subscriber|gym|fitness|health club|sports club|\bclub\b|streaming|season pass|loyalty)\b',
  caseSensitive: false,
);

/// The words of an insurance cover.
final _coverWordRe = RegExp(
  r'insur|takaful|assuranc|\b(accident|medical|health|life|travel|device|gadget|injury) (cover|protection)\b',
  caseSensitive: false,
);

/// A cover the membership includes, from someone else (#745): "Your plan
/// includes ... the members' accident cover from our partner insurer",
/// "comes with complimentary personal accident insurance".
final _perkCoverRe = RegExp(
  r'\b(includes?|including|included|comes with|come with|bundled|complimentary|free|bonus|benefits? of)\b[^.\n]{0,120}(insur|takaful|cover|protection)|'
  r'\b(our |a |the )?partner(ed)? (insurer|insurance|company|provider)\b|\bfrom (our|a|the) partners?\b|\bprovided by (our|a|the) partner',
  caseSensitive: false,
);

/// The facts of a policy of the person's own: its number or premium.
final _ownPolicyFactRe = RegExp(
  r'\bpolicy\s*(no\.?|number|#)|\bpremium\b|\bsum (insured|assured)\b|\bclaim (no\.?|number|#|ref)',
  caseSensitive: false,
);

/// True for a non-insurance membership or subscription mail (a gym, a
/// club, a streaming plan) whose only insurance words speak of a cover it
/// includes from a partner (#745): "Your annual membership (member ID
/// 2896367) will auto renew on 26/12/2026 ... Your plan includes ... the
/// members' accident cover from our partner insurer". Its renewal is the
/// membership's, never a policy's. A mail that prints a policy number,
/// a premium, a sum insured or a claim number is never this.
bool isPartnerCoverPerkMail(String subject, Iterable<String> lines) {
  final text = '$subject\n${lines.join('\n')}';
  if (!_membershipRe.hasMatch(text)) return false;
  if (_ownPolicyFactRe.hasMatch(text)) return false;
  final sentences = text
      .split(RegExp(r'(?<=[.!?])\s+|\n'))
      .where((s) => _coverWordRe.hasMatch(s))
      .toList();
  if (sentences.isEmpty) return false;
  return sentences.every(_perkCoverRe.hasMatch);
}

/// A membership's or a loyalty programme's own words (#758): a gym, a
/// club, a streaming or shopping plan, a loyalty tier.
final _membershipOwnRe = RegExp(
  r'\b(membership|member (id|no|number)|members?\x27|subscription|subscriber|'
  r'gym|fitness|health club|sports club|club|streaming|season pass|loyalty|'
  r'rewards? (programme|program|tier|club)|prime|frequent flyer|'
  r'tier (status|membership|benefits?))\b|\bmember\s*#',
  caseSensitive: false,
);

/// Words that put a membership mail under insurance after all: an
/// insurer, takaful, a policy, a cover, a sum insured or a claim. "Premium"
/// alone is not one ("premium benefits", "premium membership", "premium
/// tier").
final _insuranceNamedRe = RegExp(
  r'insur|takaful|assuranc|\bpolic(y|ies)\b|\bcover(ed|age)?\b|'
  r'\bsum (insured|assured)\b|\bclaims?\b|mediclaim|\btpa\b|'
  r'تأمين|تكافل|وثيقة',
  caseSensitive: false,
);

/// True for a membership, club or loyalty renewal or receipt that names
/// no insurance at all (#758): "Your gym membership (member ID M6611554)
/// will renew automatically on 29th March 2027 ... Your premium benefits
/// continue". Its "premium" is a tier of the membership, its member ID no
/// policy number. A mail that names an insurer, takaful, a policy, a
/// cover, a sum insured or a claim is never this.
bool isMembershipOnlyMail(String subject, Iterable<String> lines) {
  final text = '$subject\n${lines.join('\n')}';
  if (!_membershipOwnRe.hasMatch(text)) return false;
  return !_insuranceNamedRe.hasMatch(text);
}

// ---- channel normalising (#749) -------------------------------------------------

/// Pictographs and emoji (the Misc Symbols, Dingbats, Supplemental Arrows,
/// emoji planes), variation selectors, zero width joiners and the
/// keycap mark. "✓" and "✔" after a verified business name too.
final _pictographRe = RegExp(
  '[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}'
  '\u{2300}-\u{23FF}\u{FE00}-\u{FE0F}\u{200D}\u{20E3}\u{E0020}-\u{E007F}]',
  unicode: true,
);

/// WhatsApp's marks around a run of words: *bold*, _italic_, ~strike~.
/// The mark must touch text on its inner side and stand apart from
/// letters on its outer side, so masks ("******6552"), file names
/// ("Policy_Schedule.pdf") and footnote stars ("*T&C apply") stay.
final _waMarkRe = RegExp(
  r'(?<![\w*_~])([*_~])(?=[^\s*_~])([^*_~\n]{1,120}?)(?<=[^\s*_~])\1(?![\w*_~])',
);

final _dotMaskRe = RegExp(
  r'(?<=^|[\s(:#])(?:\.{2,4}|…)(?=\d{3,8}(?![\d,.]?\d))',
  multiLine: true,
);

/// One way of writing a message, whatever channel brought it (#749): a
/// WhatsApp business message's *bold* and _italic_ marks and its emoji go,
/// an arrow between two dates reads "to", and a "•" or "|" run of SMS
/// fields is left to the readers' own table rules. Plain text without
/// these marks comes back unchanged.
String plainChannelText(String s) {
  if (s.isEmpty) return s;
  var t = s;
  // "31 October 2026 → 30 October 2027".
  t = t.replaceAllMapped(RegExp(r'[ \t]*(?:→|⟶|➔|➜|➝)[ \t]*'), (_) => ' to ');
  if (_pictographRe.hasMatch(t)) {
    t = t.replaceAll(_pictographRe, ' ');
    // A line that held only an emoji and a space keeps no stray blanks.
    t = t.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
    t = t.replaceAll(RegExp(r'^[ \t]+|[ \t]+$', multiLine: true), '');
  }
  // "policy ...9756", "Pol …0140": dots touching the last digits are a
  // mask, never a dotted leader (which leaves a space before its value).
  t = t.replaceAllMapped(_dotMaskRe, (_) => 'XXXX');
  // A text message's short words (#749): "Amt ₹27,071", "Due
  // 24-Jan-2027", "Dt 12/01/2027" read as a mail writes them ("Amount",
  // "Due date: 24-Jan-2027", "Date").
  t = t
      .replaceAllMapped(
        RegExp(r'\b(amt)\b\.?', caseSensitive: false),
        (m) => m[1]![0] == 'A' ? 'Amount' : 'amount',
      )
      .replaceAllMapped(
        RegExp(r'\b(dt)\b\.?(?=\s*[:\-]?\s*\d)', caseSensitive: false),
        (m) => m[1]![0] == 'D' ? 'Date' : 'date',
      )
      .replaceAllMapped(
        RegExp(
          r'\b(due)\s+(?=\d{1,2}[\s\-/.](?:\d|[a-z]{3}))',
          caseSensitive: false,
        ),
        (m) => '${m[1]} date: ',
      );
  for (var guard = 0; guard < 3 && _waMarkRe.hasMatch(t); guard++) {
    t = t.replaceAllMapped(_waMarkRe, (m) => m[2]!);
  }
  return t;
}

/// An HTML mail's shell without what no reader shows (#749): comments
/// (Outlook's "<!--[if mso]><table>...<![endif]-->" wrappers hold half a
/// table), the head, styles and scripts, and a hidden preheader
/// ("display:none") whose text is no fact of the mail.
String cleanHtmlShell(String html) {
  var s = html
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
      .replaceAll(
        RegExp(
          r'<(head|style|script|title)\b[^>]*>.*?</\1\s*>',
          caseSensitive: false,
          dotAll: true,
        ),
        ' ',
      );
  s = s.replaceAll(
    RegExp(
      r'''<(div|span|p|td)\b[^>]*style\s*=\s*["'][^"']*display\s*:\s*none[^"']*["'][^>]*>[^<]*</\1\s*>''',
      caseSensitive: false,
    ),
    ' ',
  );
  // A field laid out as a card (#749): a block holding a label block over
  // a value block, no colon ("<div><div>Biller Name</div><div>Care Health
  // Insurance</div></div>"), the way a gateway or an app prints it, reads
  // "Biller Name: Care Health Insurance" like a mail's field line.
  s = s.replaceAllMapped(_cardFieldRe, (m) {
    final label = _innerText(m[2]!);
    final value = _innerText(m[3]!);
    if (!_cardLabelRe.hasMatch(label) || value.isEmpty) return m[0]!;
    return '<p>$label: $value</p>';
  });
  return s;
}

/// A block of exactly two leaf blocks (only inline tags inside each).
final _cardFieldRe = RegExp(
  r'<(div|p|li)\b[^>]*>\s*'
  r'<(?:div|p|span|dt|strong|b|label)\b[^>]*>((?:(?!</?(?:div|p|li|table|tr|td|br)\b)[\s\S]){1,80}?)</(?:div|p|span|dt|strong|b|label)\s*>\s*'
  r'<(?:div|p|span|dd)\b[^>]*>((?:(?!</?(?:div|p|li|table|tr|td|br)\b)[\s\S]){1,200}?)</(?:div|p|span|dd)\s*>\s*'
  r'</\1\s*>',
  caseSensitive: false,
);

/// A label: a few words, no figure, not ending a sentence, no colon of
/// its own.
final _cardLabelRe = RegExp(
  r'^[A-Za-z\u0600-\u06ff][A-Za-z\u0600-\u06ff ./()&\x27\-]{1,38}$',
);

String _innerText(String html) => html
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _barSepRe = RegExp(r'\s+[|¦]\s+');

/// A text message's fields joined by bars on one line (#749): "Pol
/// ...0140 | Due 24-Jan-2027 | Amt ₹27,071 | Renew: ..." reads as one
/// field per line, the way a mail prints them. Only a line with two or
/// more spaced bars that stands alone: a run of bar lines is a table (its
/// header over its rows), and so is a line that starts or ends with a bar.
String splitBarFields(String text) {
  if (!text.contains('|') && !text.contains('¦')) return text;
  final lines = text.split(RegExp(r'\r?\n'));
  bool barred(int i) =>
      i >= 0 && i < lines.length && RegExp(r'[|¦]').hasMatch(lines[i]);
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final t = l.trim();
    if (_barSepRe.allMatches(t).length >= 2 &&
        !t.startsWith('|') &&
        !t.endsWith('|') &&
        !barred(i - 1) &&
        !barred(i + 1)) {
      out.addAll(t.split(_barSepRe).map((p) => p.trim()));
      continue;
    }
    out.add(l);
  }
  return out.join('\n');
}

/// A masked number in any grouping (#760): "XXXX XXXX 1234", "xxxx-xxxx-
/// 1234", "•••• 1234", "**** **** 1234" read as one token, its mask run
/// together with its visible digits ("XXXXXXXX1234", "••••1234"), the way
/// "XXXXXX1234" is printed. Only mask groups of two or more mask
/// characters before three to six digits; nothing else changes.
String collapseMaskedDigits(String s) {
  if (!_maskGroupRe.hasMatch(s)) return s;
  return s.replaceAllMapped(
    _maskGroupRe,
    (m) => '${m[1]!.replaceAll(RegExp(r'[\s\-]'), '')}${m[2]}',
  );
}

final _maskGroupRe = RegExp(
  r'(?<![A-Za-z0-9*•])((?:[xX*•]{2,}[ \-]){1,4}[xX*•]*)(\d{3,6})(?![\d])',
);
