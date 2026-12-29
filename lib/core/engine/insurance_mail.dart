/// Insurance mail detector (#554): reads an email from ANY sender and says
/// whether it is about one of the user's insurance policies, and if so what
/// it says: a renewal is due, a policy (or its renewal) was issued, a premium
/// was paid, or a claim moved on.
///
/// Pure, deterministic Dart: rules only, no network, no model. It sees the
/// sender, the subject and the email's own text (HTML is stripped first).
/// Nothing it reads is stored: callers keep the fields and drop the body.
///
/// It NEVER produces a spend. A premium receipt here only suggests or updates
/// a policy; the money itself is booked by the card, bank or receipt path.
/// The sum insured is kept apart from the premium and is never an amount
/// paid.
///
/// It returns null for promotions, quotes, cross sell offers, newsletters,
/// card benefit adverts, bank mail and anything without a clear policy
/// reference (a policy number, a certificate or member number, or for a
/// claim a claim number).
///
/// UAE (AED, "Dhs", "UAE Dirham") and Indian (INR, "Rs.", "₹", lakh grouping
/// and the words lakh and crore) insurers, English with a few Arabic
/// keywords; a figure printed in US dollars, euros or pounds keeps that
/// currency. Numeric dates are read day first (01/03/2027 is 1 March 2027);
/// month names may be spelled, cut short, run together ("03FEB2027") or
/// follow a weekday. Tables are read whatever their layout (#642): HTML,
/// pipes, tabs or plain text columns split by wide gaps, as label and value
/// rows or as a header row over value rows.
///
/// Field sources rank (#647): the mail's own labelled lines first, then
/// the subject's parts, footer segments and attachment file names, which
/// are read for a field only when no line gives it. An image's alt text is
/// read as a line. Each field is picked from all its candidates by label
/// strength and consistency (a figure also written in words, the first of
/// several listed policies); a premium's paid date is the day the mail came
/// only when no paid date is printed anywhere.
///
/// What a mail is (#680) is decided by what it says happened: disclaimers
/// and conditional sentences ("may", "is subject to", "in case of", "only
/// after", "quotation only") never decide its kind, and a quote is never a
/// receipt or a policy. When two values are equally likely for a field
/// (two premiums under one label, a broker's two prices for the insurer)
/// the field is left empty rather than guessed. A claims administrator
/// (TPA) is never taken for the insurer from its own domain, and its member
/// ID is never a policy number.
library;

import '../../data/insurance_models.dart'
    show ClaimStatus, PolicyEndReason, PolicyKind;

// Why a policy ended lives with the policy (#627); kept visible to every
// file that reads it from here.
export '../../data/insurance_models.dart' show PolicyEndReason;
import 'dates.dart' show CalDate, toDubaiDate;
import 'institutions.dart' show institutions;
import 'mail_noise.dart'
    show
        cleanHtmlShell,
        collapseMaskedDigits,
        isAutoReplyMail,
        isCorporateExpenseMail,
        isOneTimeCodeMail,
        isPartnerCoverPerkMail,
        isMembershipOnlyMail,
        plainChannelText,
        splitBarFields;
import 'receipts/receipt_parsers.dart' show htmlToLines;

enum InsuranceMailKind {
  /// A renewal or premium is coming due (notice, reminder, lapse warning).
  renewalDue('renewal_due'),

  /// A new policy, or a renewed one, was issued (schedule, certificate,
  /// welcome kit, renewal confirmation).
  policyIssued('policy_issued'),

  /// A premium payment was received (receipt, payment confirmation).
  premiumPaid('premium_paid'),

  /// A claim was registered, asked for more papers, approved, paid or
  /// rejected.
  claimUpdate('claim_update'),

  /// The policy has ended for good: surrendered, cancelled or terminated,
  /// or lapsed with no way back offered. See [InsuranceMailResult.endReason].
  /// Its reminders can stop, but only when the person says so.
  policyEnded('policy_ended');

  const InsuranceMailKind(this.wire);

  /// snake_case name used in fixtures and stored suggestions.
  final String wire;

  static InsuranceMailKind? fromWire(String? s) {
    for (final k in values) {
      if (k.wire == s || k.name == s) return k;
    }
    return null;
  }
}

/// What [detectInsuranceMail] found. Money is in minor units (fils, paise).
class InsuranceMailResult {
  const InsuranceMailResult({
    required this.kind,
    required this.insurer,
    required this.policyKind,
    required this.confidence,
    this.renewsOn,
    this.graceEndsOn,
    this.startOn,
    this.paidOn,
    this.premiumMinor,
    this.currency,
    this.sumInsuredMinor,
    this.sumInsuredCurrency,
    this.policyRefMasked,
    this.policyRefLast4,
    this.claimRefMasked,
    this.claimStatus,
    this.claimAmountMinor,
    this.endReason,
    this.reason = '',
  });

  final InsuranceMailKind kind;

  /// Insurer name ("Daman", "HDFC ERGO"); a broker is never the insurer.
  final String insurer;

  /// Best guess from the words in the mail; [PolicyKind.other] when unsure.
  final PolicyKind policyKind;

  /// Renewal, expiry or next premium due date (policy end for a schedule).
  /// For a premium in its grace period this is the printed due date, not
  /// the end of the grace period.
  final CalDate? renewsOn;

  /// The last day of a grace period, when the mail prints one: the policy
  /// lapses if the premium is still unpaid after it. Kept apart from
  /// [renewsOn].
  final CalDate? graceEndsOn;

  /// Start of the period of cover, when a schedule shows one.
  final CalDate? startOn;

  /// When a premium was paid (receipt date, else the day the mail came).
  final CalDate? paidOn;

  /// The premium due (renewal notice), charged (schedule) or received
  /// (receipt). Null for claim updates.
  final int? premiumMinor;

  /// "AED" or "INR" (or "USD", "EUR", "GBP" as printed) for [premiumMinor]
  /// or [claimAmountMinor]; null when no amount was found.
  final String? currency;

  /// Sum insured or sum assured. Never an amount paid.
  final int? sumInsuredMinor;
  final String? sumInsuredCurrency;

  /// The policy reference with all but its last four characters hidden
  /// ("•••• 1234"), matching InsurancePolicy.maskedNumber.
  final String? policyRefMasked;

  /// Last four characters of the policy reference, to match a saved policy.
  final String? policyRefLast4;

  final String? claimRefMasked;
  final ClaimStatus? claimStatus;
  final int? claimAmountMinor;

  /// Set only for [InsuranceMailKind.policyEnded].
  final PolicyEndReason? endReason;

  /// 0 to 1: how sure the detector is. Callers suggest, never apply
  /// silently, whatever this says.
  final double confidence;

  /// Short note on why it decided this (for debugging and tests).
  final String reason;

  @override
  String toString() =>
      'InsuranceMailResult(${kind.wire}, $insurer, ${policyKind.wire}, '
      'renews $renewsOn, premium $premiumMinor $currency, '
      'sum insured $sumInsuredMinor, ref $policyRefMasked, '
      'claim $claimStatus${endReason == null ? '' : ', ended ${endReason!.word}'}, '
      'conf ${confidence.toStringAsFixed(2)})';
}

// ---- entry point ---------------------------------------------------------------

/// Reads one email. Returns null unless it clearly concerns one of the
/// user's own policies or claims.

InsuranceMailResult? detectInsuranceMail({
  required String from,
  required String subject,
  required String body,
  DateTime? receivedAt,
}) {
  // Every channel is read as one kind of text (#749): a WhatsApp message's
  // *bold* marks and emoji, and an HTML mail's comments, styles and hidden
  // preheader, go before any rule below looks at it.
  // A WhatsApp message has no subject: its bold first line is its
  // headline ("🔔 *Home renewal due 12-Jan-2027 | AED 4,266.00*"), read
  // the way a mail's subject is.
  if (subject.trim().isEmpty) {
    final head = RegExp(r'^\s*([^\n]*)(\n|$)').firstMatch(body);
    final first = head?.group(1) ?? '';
    if (RegExp(r'^[^\w*]*\*[^*\n]{3,160}\*[^\w*]*$').hasMatch(first)) {
      subject = first;
      body = body.substring(head!.end);
    }
  }
  return _detect(
    from: plainChannelText(from),
    subject: plainChannelText(subject),
    body: _channelBody(body),
    receivedAt: receivedAt,
  );
}

final _htmlBodyRe = RegExp(
  r'<\s*(html|body|p|div|table|tr|td|br|span)\b',
  caseSensitive: false,
);

String _channelBody(String body) {
  if (_htmlBodyRe.hasMatch(body)) return plainChannelText(cleanHtmlShell(body));
  final plain = plainChannelText(body);
  // A text message's short words are written out once (#761), and its
  // run-together fields read one label to a line, before any rule below
  // looks at it.
  return splitBarFields(_smsShaped(plain) ? _smsCompact(plain) : plain);
}

// ---- text messages read by label position (#761) ---------------------------

/// Whether [t] is a text message's shape: one or two short lines, no
/// column table.
bool _smsShaped(String t) {
  final s = t.trim();
  if (s.isEmpty || s.length > 640) return false;
  if (RegExp(r'\S {3,}\S|\t').hasMatch(s)) return false;
  return s.split('\n').where((l) => l.trim().isNotEmpty).length <= 2;
}

const _smsCur = r'(?:rs\.?|inr|₹|aed|dhs?\.?|usd|us\$|\$)';
const _smsCurCased =
    r'(?:[Rr][Ss]\.?|INR|inr|₹|AED|aed|[Dd][Hh][Ss]?\.?|USD|usd|US\$|\$)';
const _smsDateAhead =
    r'(?=\s*[:\-]?\s*(?:on\s+)?(?:\d{1,4}[\-/.]\d|\d{1,2}(?:st|nd|rd|th)?[\s\-]*'
    '$_mon'
    r'\b|'
    '$_mon'
    r'\.?\s+\d))';

/// A text message's short words, written out once so every rule after
/// reads one spelling (#761): "Pol" is "Policy", "Prem" "Premium", "SI"
/// before a figure "Sum Insured", "Clm" "Claim", "Appr"/"Apprvd"
/// "approved", "Amt" "Amount", "Dt" "Date", "Recd" "received", "Ins"
/// "insurance", "exp"/"ends" before a date "expires on", "Exp dt" "Expiry
/// Date", "@ Rs" "for Rs", "w.e.f." "with effect from", "TPA" stays. A
/// short word's dot that ends its sentence stays ("Your home Ins Pol.
/// Pol D5407 ...").
final _smsShortWords = <(RegExp, String)>[
  (RegExp(r'\bw\.\s?e\.\s?f\b\.?', caseSensitive: false), 'with effect from'),
  (
    RegExp(
      r'\bpol\b(?:\.(?!\s*$|\s+(?!No\b|Rs\b|Dt\b|Amt\b|Date\b)[A-Z][a-z]))?',
      caseSensitive: false,
    ),
    'Policy',
  ),
  (
    RegExp(
      r'\bprem\b(?:\.(?!\s*$|\s+(?!No\b|Rs\b|Dt\b|Amt\b|Date\b)[A-Z][a-z]))?',
      caseSensitive: false,
    ),
    'Premium',
  ),
  (
    RegExp(r'\bSI\b\.?(?=\s*(?:of\s*)?[:\-]?\s*' + _smsCurCased + r'\s*\d)'),
    'Sum Insured',
  ),
  (
    RegExp(
      r'\bclm\b(?:\.(?!\s*$|\s+(?!No\b|Rs\b|Dt\b|Amt\b|Date\b)[A-Z][a-z]))?',
      caseSensitive: false,
    ),
    'Claim',
  ),
  (
    RegExp(
      r'\bappr(?:vd|d|oved)?\b(?:\.(?!\s*$|\s+(?!No\b|Rs\b|Dt\b|Amt\b|Date\b)[A-Z][a-z]))?',
      caseSensitive: false,
    ),
    'approved',
  ),
  (
    RegExp(
      r'\bamt\b(?:\.(?!\s*$|\s+(?!No\b|Rs\b|Dt\b|Amt\b|Date\b)[A-Z][a-z]))?',
      caseSensitive: false,
    ),
    'Amount',
  ),
  (
    RegExp(r'\bexp(?:y|iry)?\.?\s*(?:dt\b\.?|date\b)', caseSensitive: false),
    'Expiry Date',
  ),
  (
    RegExp(
      r'\bdt\b(?:\.(?!\s*$|\s+(?!No\b|Rs\b|Dt\b|Amt\b|Date\b)[A-Z][a-z]))?',
      caseSensitive: false,
    ),
    'Date',
  ),
  (
    RegExp(
      r'\b(?:recd|rcvd)\b(?:\.(?!\s*$|\s+(?!No\b|Rs\b|Dt\b|Amt\b|Date\b)[A-Z][a-z]))?',
      caseSensitive: false,
    ),
    'received',
  ),
  (
    RegExp(r'\bins\b(?:\.(?!\s*$|\s+[A-Z][a-z]))?(?=\s)', caseSensitive: false),
    'insurance',
  ),
  (
    RegExp(
      r'\b(?:exp(?:s|g)?\b\.?|ends\b)(?:\s+on\b)?' + _smsDateAhead,
      caseSensitive: false,
    ),
    'expires on',
  ),
  (RegExp(r'@\s*(?=' + _smsCur + r'\s*\d)', caseSensitive: false), 'for '),
];

/// [t] as the reader reads a text message (#761): short words written
/// out, run-together fields one "Label: value" to a line. Public for
/// tests only.
String insuranceSmsLines(String t) => _smsShaped(t) ? _smsCompact(t) : t;

String _smsCompact(String t) {
  var s = t;
  for (final (re, w) in _smsShortWords) {
    s = s.replaceAll(re, w);
  }
  return _smsLabelLines(s);
}

/// What a field's value must start with to be bound to its label.
enum _SmsValue { ref, money, date, period, word, text }

/// The field labels a terse text message runs together, after its short
/// words are written out, with the value each must hold and the label it
/// reads as on its own line (#761).
final _smsLabels = <(RegExp, _SmsValue, String)>[
  (
    RegExp(
      r'\b(?:policy|certificate|cert\.?)(?:\s*(?:no\.?|number|num|#))?(?=\s*[:\-]?\s*[A-Za-z0-9*•][A-Za-z0-9*•/\-]*\d)',
      caseSensitive: false,
    ),
    _SmsValue.ref,
    'Policy No',
  ),
  (
    RegExp(
      r'\bclaim(?:\s*(?:no\.?|number|id|#))?(?=\s*[:\-]?\s*[A-Za-z0-9][A-Za-z0-9/\-]*\d)',
      caseSensitive: false,
    ),
    _SmsValue.ref,
    'Claim No',
  ),
  (
    RegExp(r'\bclaim(?:ed)? amount\b', caseSensitive: false),
    _SmsValue.money,
    'Claim Amount',
  ),
  (
    RegExp(r'\bapproved amount\b', caseSensitive: false),
    _SmsValue.money,
    'Approved Amount',
  ),
  (
    RegExp(r'\b(?:paid|settled) amount\b', caseSensitive: false),
    _SmsValue.money,
    'Amount Paid',
  ),
  (
    RegExp(
      r'\b(?:renewal |total )?premium(?: amount)?\b',
      caseSensitive: false,
    ),
    _SmsValue.money,
    'Premium',
  ),
  (
    RegExp(r'\bsum insured\b', caseSensitive: false),
    _SmsValue.money,
    'Sum Insured',
  ),
  (
    RegExp(r'\bpaid on\b|\bpayment date\b', caseSensitive: false),
    _SmsValue.date,
    'Paid on',
  ),
  (
    RegExp(
      r'\bstart(?: date)?\b|\bwith effect from\b|\bcommencement(?: date)?\b',
      caseSensitive: false,
    ),
    _SmsValue.date,
    'Start Date',
  ),
  (
    RegExp(r'\bperiod\b', caseSensitive: false),
    _SmsValue.period,
    'Policy Period',
  ),
  (
    RegExp(r'\bexpiry date\b|\bexpires on\b', caseSensitive: false),
    _SmsValue.date,
    'Expiry Date',
  ),
  (
    RegExp(r'\b(?:next )?due(?: date| on)?\b', caseSensitive: false),
    _SmsValue.date,
    'Due Date',
  ),
  (RegExp(r'\bstatus\b', caseSensitive: false), _SmsValue.word, 'Status'),
  (RegExp(r'\bplan(?: name)?\b', caseSensitive: false), _SmsValue.text, 'Plan'),
];

const _smsDateStart =
    r'^(?:(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*,?\s+)?(?:\d{1,4}[\-/.]\d{1,2}[\-/.]\d{2,4}|'
    r'\d{1,2}(?:st|nd|rd|th)?[\s\-]*'
    '$_mon'
    r'[a-z]*\.?[\s\-,]*\d{2,4}|'
    '$_mon'
    r'[a-z]*\.?\s+\d{1,2}(?:st|nd|rd|th)?,?\s+\d{4})';

/// The end of the value of [kind] at the start of [v], or -1 when [v]
/// does not start with one.
int _smsValueEnd(_SmsValue kind, String v) {
  Match? m(String p) => RegExp(p, caseSensitive: false).matchAsPrefix(v);
  const money =
      _smsCur +
      r'\s*\d[\d,]*(?:\.\d+)?(?:\s*(?:lakhs?|lacs?|crores?|cr)\b)?(?:/-)?';
  final hit = switch (kind) {
    _SmsValue.ref => m(r'[A-Za-z0-9*•][A-Za-z0-9/\-*•]*\d[A-Za-z0-9/\-]*'),
    _SmsValue.money => m(money),
    _SmsValue.date => m(_smsDateStart),
    _SmsValue.period => m(
      '$_smsDateStart'
      r'(?:\s*(?:-|–|to|till|until)\s*'
      '${_smsDateStart.substring(1)})?',
    ),
    _SmsValue.word => m(
      r'[A-Za-z]{3,}(?:\s+[A-Za-z]{3,}){0,2}?(?=\s*(?:[.,;!]|$))',
    ),
    _SmsValue.text => null,
  };
  return hit?.end ?? -1;
}

/// A text message's fields read by where their labels stand (#761): "Pol
/// 81690147 Prem INR 83,300.00 Paid on 03.12.2026 Due December 3, 2027",
/// its short words written out, reads one "Label: value" per line, after
/// the message's own words. A label counts only when nothing but its
/// value (a policy's number, a figure, a date) stands between it and the
/// next label or its sentence's end, so a sentence ("Premium Rs.24,987
/// received for policy 2395 on 15/12/2026") is never cut; and only when
/// three or more do. A message whose colons already part its fields stays
/// as it is.
String _smsLabelLines(String t) {
  // A sender's tag ("LIC: ...") parts no field.
  // Nor does the colon [plainChannelText] puts after a due day ("Due
  // date: 24-Jan-2027").
  final untagged = t
      .replaceFirst(RegExp(r'^[A-Za-z][\w&.\- ]{0,20}:\s'), '')
      .replaceAll(RegExp(r'\bdue date:', caseSensitive: false), '');
  // Two or more spaced bars part the fields already ([splitBarFields]).
  if (RegExp(r'\s[|¦]\s').allMatches(t).length >= 2 ||
      ':'.allMatches(untagged).length >= 2) {
    return t;
  }
  final cands = <({int start, int end, _SmsValue kind, String label})>[];
  for (final (re, kind, label) in _smsLabels) {
    for (final m in re.allMatches(t)) {
      if (cands.any((h) => m.start < h.end && m.end > h.start)) continue;
      cands.add((start: m.start, end: m.end, kind: kind, label: label));
    }
  }
  // A label word inside brackets ("Policy 8169 (Life Insurance Plan)")
  // belongs to the bracket.
  bool bracketed(int at) {
    final pre = t.substring(0, at);
    return '('.allMatches(pre).length > ')'.allMatches(pre).length;
  }

  cands.removeWhere((c) => bracketed(c.start));
  if (cands.length < 3) return t;
  cands.sort((a, b) => a.start.compareTo(b.start));
  // Dots that end no sentence: "Rs.", "No.", a decimal point, "incl.".
  String endless(String v) => v.replaceAllMapped(
    RegExp(
      r'(?<=\b(?:rs|dhs?|inr|aed|usd|no|incl|excl|mr|ms|dr))\.|\.(?=\d)',
      caseSensitive: false,
    ),
    (_) => '\u0000',
  );
  final lead = RegExp(r'^\s*(?:is|of|on)?\s*[:\-]?\s*', caseSensitive: false);
  // What may follow a value before the next label: a bracket ("(Life
  // Insurance Plan)", "(incl. GST)"), a tax note, a comma.
  final after = RegExp(
    r'^\s*(?:\([^()]{0,60}\)|\b(?:incl\.?|excl\.?|including|excluding|inclusive of|exclusive of)\s+[a-z ]{2,20}?)?\s*,?\s*$',
    caseSensitive: false,
  );
  final fields = <({int start, int valueStart, int valueEnd, String label})>[];
  // A field starts the message, a sentence, or right after the field
  // before it: a label inside a sentence ("Premium received for Policy
  // 8539") is the sentence's word.
  var lastEnd = 0;
  for (var i = 0; i < cands.length; i++) {
    final c = cands[i];
    if (c.start < lastEnd) continue;
    final before = t.substring(lastEnd, c.start);
    final prefix = t.substring(0, c.start).trimRight();
    final opens =
        before.trim().isEmpty ||
        prefix.isEmpty ||
        RegExp(r'[.!?:;)]$').hasMatch(endless(prefix));
    if (!opens) continue;
    // A plan's name runs to the next field that is no plan word ("Plan
    // International Health Plan, Prestige").
    var next = i + 1;
    while (c.kind == _SmsValue.text &&
        next < cands.length &&
        cands[next].kind == _SmsValue.text) {
      next++;
    }
    final to = next < cands.length ? cands[next].start : t.length;
    var seg = t.substring(c.end, to);
    // The sender's sign-off after the last field ("... AED 976.00 -The
    // New India Assurance Co. Ltd.") is no part of its value.
    var signed = false;
    if (next >= cands.length) {
      final sign = RegExp(r'\s+-\s*[A-Z][^\n]{1,80}$').firstMatch(seg);
      if (sign != null &&
          !RegExp(r'[.;!]\s').hasMatch(endless(seg.substring(0, sign.start)))) {
        seg = seg.substring(0, sign.start);
        signed = true;
      }
    }
    final cut = signed
        ? null
        : RegExp(r'[.;!](?:\s|$)').firstMatch(endless(seg));
    if (cut != null) seg = seg.substring(0, cut.start);
    final l = lead.matchAsPrefix(seg)!.end;
    final e = c.kind == _SmsValue.text
        ? (seg.substring(l).trimRight().length <= 60
              ? seg.substring(l).trimRight().length
              : -1)
        : _smsValueEnd(c.kind, seg.substring(l));
    if (e <= 0) continue;
    final vs = c.end + l;
    final own = seg.substring(l + e);
    if (!after.hasMatch(own)) continue;
    final keep = own.trim().isNotEmpty;
    final ve = keep ? vs + e + own.length : vs + e;
    fields.add((start: c.start, valueStart: vs, valueEnd: ve, label: c.label));
    lastEnd = ve;
  }
  if (fields.length < 3) return t;
  final pieces = <String>[];
  final tails = <String>[];
  for (var i = 0; i < fields.length; i++) {
    final f = fields[i];
    final to = i + 1 < fields.length ? fields[i + 1].start : t.length;
    final value = t
        .substring(f.valueStart, f.valueEnd)
        .replaceFirst(RegExp(r'[\s,]+$'), '');
    // A due day after a payment the message reports is the next one
    // ("Paid on 15/12/2026 ... Due 15/06/2027").
    final label =
        f.label == 'Due Date' &&
            (fields.any((x) => x.label == 'Paid on') ||
                RegExp(
                  r'\bnext\s*$',
                  caseSensitive: false,
                ).hasMatch(t.substring(0, f.start)))
        ? 'Next Due Date'
        : f.label;
    pieces.add('$label: $value');
    final tail = t
        .substring(f.valueEnd, to)
        .replaceFirst(RegExp(r'^[\s.;!,]+'), '')
        .trim();
    if (tail.isNotEmpty) tails.add(tail);
  }
  final head = t.substring(0, fields.first.start).trim();
  return [if (head.isNotEmpty) head, ...pieces, ...tails].join('\n');
}

/// A policy's label followed by only its last digits, in any words
/// (#760): "Policy No.: ending 5283", "Policy Number - ending with 6402",
/// "policy no. (last 4 digits) 1234", "Contract no: last four digits
/// 4846", read as "Policy No.: XXXX5283". Masks in groups run together
/// first ("XXXX XXXX 4700"). Only a policy, certificate or contract
/// label: a card's or an account's ending stays as it is, and so does a
/// claim's.
String _canonPolicyMask(String l) {
  final c = collapseMaskedDigits(l);
  return c.replaceAllMapped(_policyEndingRe, (m) => '${m[1]}: XXXX${m[2]}');
}

final _policyEndingRe = RegExp(
  r'(?<![a-z])((?:policy|pol\.?|certificate|contract)(?:\s*(?:no\.?|number|num\.?|#))?)\s*[:\-–]?\s*\(?\s*'
  r'(?:ending(?: with| in)?|ends (?:with|in)|(?:with )?last (?:4|four) digits(?: of)?(?: are| is)?|last 4)\s*\)?\s*[:\-–]?\s*(?:[xX*•]+\s*)?(\d{4,6})(?![\d,.]?\d)',
  caseSensitive: false,
);

/// A short reply over a quoted mail ("Received, thank you." over "On
/// 21/12/2026, Orient Insurance `<care@orient.example>` wrote:"), read as
/// the mail it quotes (#760), the way a forward is: its sender wrote
/// what the reply carries. Only when the person's own lines above the
/// quote are few.
String? _quotedSender(String body) {
  final text = body
      .replaceAll(
        RegExp(r'<\s*(br|/p|/div|/tr)\b[^>]*>', caseSensitive: false),
        '\n',
      )
      .replaceAll(
        RegExp(
          r'</?(p|div|br|span|a|b|strong|i|em|td|tr|th|table|tbody|blockquote|font|html|body|head|meta|style)\b[^>]*>',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');
  var own = 0;
  for (final raw in text.split(RegExp(r'\r?\n')).take(40)) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    final m = RegExp(
      r'^on\s.{4,120}?,\s*([^,<>]{2,80}?<[^<>\s@]+@[^<>\s]+>)\s*wrote\s*:?$',
      caseSensitive: false,
    ).firstMatch(t);
    if (m != null) return own <= 3 ? m.group(1) : null;
    if (t.startsWith('>')) return null;
    if (++own > 3) return null;
  }
  return null;
}

InsuranceMailResult? _detect({
  required String from,
  required String subject,
  required String body,
  DateTime? receivedAt,
}) {
  final prep = _prepare(body);
  // A forwarded mail is read as the mail it forwards: its sender, not the
  // person who forwarded it, says who wrote it.
  final fwd = _unforward(prep.lines);
  // A reply quotes the insurer only when the reply itself is not the
  // insurer's: an insurer answering the person quotes the person.
  final sender =
      fwd.from ??
      (_insurerBySender(from) == null &&
              !_brokerDomains.any(_domainOf(from).contains)
          ? _quotedSender(body)
          : null) ??
      from;
  // A bank's mail is read only when it is about a policy the bank sold for
  // a named insurer (#688); see [_bankSoldInsurer].
  final bankSender =
      _isBankSender(sender) ||
      _isBankSender(from) ||
      _bankDebitSms(sender, body) ||
      _bankDebitSms(from, body);

  // Every masked policy number reads as one token, bound to its label
  // (#760): "Policy Number: XXXX XXXX 4700", "Policy No. - ending 6402",
  // "Policy number (last 4 digits): 1234".
  final lines = [for (final l in fwd.lines) _canonPolicyMask(l)];
  final history = {
    for (final i in prep.history)
      if (fwd.index[i] != null) fwd.index[i]!,
  };
  // The subject is read with the body's spellings ("Premium AED. 2873.51",
  // "Due 5th Jan'27").
  final subj = _canonPolicyMask(
    _clean(_normaliseText(_decodeEntities(subject, html: false))),
  );
  final all = [if (subj.isNotEmpty) subj, ...lines];
  final off = subj.isNotEmpty ? 1 : 0;
  // A bank's debit alert, a UPI AutoPay run or a payment gateway's receipt
  // whose payee or note names a known insurer (#740): "debited for
  // Rs.2,894.00 by ECS/NACH (ICICI LOMBARD PREM 4016/...)", "AutoPay
  // mandate for Life Insurance Corporation of India executed".
  final payee = _insurerPayee(all);
  // An out-of-office auto reply from a claims handler quotes the claim or
  // policy it answers, and a one-time code mail ("Your OTP for policy
  // continuation is 482913") may print the policy's table: neither is
  // news about the policy (#692).
  if (isAutoReplyMail(subj, lines) ||
      isAutoReplyMail(subject, const []) ||
      isOneTimeCodeMail(subj, lines) ||
      // "Your expense claim has been approved" from SAP Concur (#715): an
      // employer's expense tool, never an insurer.
      isCorporateExpenseMail(sender, subj, lines) ||
      isCorporateExpenseMail(from, subj, lines) ||
      // A gym's, club's or streaming plan's renewal that only says the
      // plan includes a partner's accident cover (#745): never an
      // insurer's mail.
      (_insurerBySender(sender) == null &&
          !_brokerDomains.any(_domainOf(sender).contains) &&
          (isPartnerCoverPerkMail(subj, lines) ||
              // A gym's, club's or loyalty plan's renewal whose only
              // insurance-like word is its "premium benefits" (#758).
              isMembershipOnlyMail(subj, [...lines, ...prep.footer])))) {
    return null;
  }
  final lower = all.map((l) => l.toLowerCase()).toList();
  final text = lower.join('\n');
  // Footer and disclaimer lines name the insurer and say "insurance", but
  // carry none of this mail's facts.
  final footerText = prep.footer.join('\n').toLowerCase();

  // Lower priority sources (#647): read for a field only when the mail's
  // own lines do not give it.
  final aux = _auxLines(subject, body, prep.footer);
  // "Certificate No.: C626234419" over "Policy No.: EGP/MV/09487093" on
  // a UAE motor certificate (#740): the policy's own number wins wherever
  // both are printed.
  final ownRef =
      _groupCoverRef(all) ??
      _findRef(all, _policyOnlyRefRe, earlier: false) ??
      _findRef(all, _policyNotMemberRefRe, earlier: false);
  // A member ID, or an earlier policy's number, that the mail's own lines
  // print yields to the policy number its subject, footer or attachment
  // gives (#680).
  final weakRef = ownRef == null ? _findRef(all, _policyRefRe) : null;
  final auxOwnRef = weakRef == null || aux.isEmpty
      ? null
      : _findRef(aux, _policyNotMemberRefRe, earlier: false);
  final policyRef =
      ownRef ??
      auxOwnRef ??
      weakRef ??
      _findRef(all, _parenRefRe) ??
      _findRef(all, _endingRefRe) ??
      _findRef(all, _coverMaskRefRe) ??
      _proseRef(all) ??
      (aux.isEmpty ? null : _findRef(aux, _policyRefRe)) ??
      (payee == null ? null : _payeeNoteRef(all, payee));
  final claimRef =
      _findRef(all, _claimRefRe) ??
      (aux.isEmpty ? null : _findRef(aux, _claimRefRe));

  // Must be about insurance at all: its words, or a policy number.
  if (!_insuranceContextRe.hasMatch('$text\n$footerText') &&
      policyRef == null &&
      payee == null) {
    return null;
  }

  // "This is not an insurance claim": the mail says so itself (an
  // airline's baggage compensation, a shop's refund).
  if (_notInsuranceRe.hasMatch('$text\n$footerText')) return null;

  // A bank's deposit, Islamic or not, is never insurance (#752): a
  // Murabaha, Wakala or Mudaraba deposit's renewal prints a contract
  // number, an amount and a profit rate, like a policy's schedule. Only a
  // mail that also names takaful, insurance, a policy or a cover is read.
  if (_bankDepositRe.hasMatch(text) && !_coverNamedRe.hasMatch(text)) {
    return null;
  }

  // An extended warranty or a device protection membership is a shop's or
  // a service company's promise to repair, not an insurance policy
  // (#688): "Your Extended Warranty (2 years) for LG washing machine is
  // now active", "Your OneAssist Mobile Protection Plan is active". It is
  // dropped when the warranty is what the mail is about (its subject or
  // its first lines), or when nothing else in it speaks of insurance; a
  // motor policy that lists an extended warranty among its add-ons is
  // still read. A mail that calls the cover insurance itself, on the same
  // line, is read on.
  if (_warrantyRe.hasMatch(text)) {
    final insuredRe = RegExp(r'insur|takaful|assuranc');
    final insuredLine = lower.any(
      (l) => _warrantyRe.hasMatch(l) && insuredRe.hasMatch(l),
    );
    final greeting = RegExp(r'^\W*(dear|hi|hello|hey|greetings)\b');
    final head = [
      if (off == 1) lower.first,
      ...lower
          .skip(off)
          .where((l) => l.trim().isNotEmpty && !greeting.hasMatch(l))
          .take(2),
    ];
    final aboutWarranty = head.any(_warrantyRe.hasMatch);
    final insuranceElsewhere = lower.any(
      (l) => !_warrantyRe.hasMatch(l) && insuredRe.hasMatch(l),
    );
    if (!insuredLine && (aboutWarranty || !insuranceElsewhere)) return null;
  }

  // Lines that only say "ignore this if you already paid" say nothing
  // about what happened, and rows of a payment history say nothing about
  // today.
  // Only the "ignore if already paid" sentence goes: a text message run
  // together on one line keeps its facts (#680).
  final cueLines = <String>[
    for (var i = 0; i < lower.length; i++)
      if (!_debitOfferRe.hasMatch(lower[i]) && !history.contains(i - off))
        _withoutSentences(lower[i], _ignoreLineRe)
      else
        '',
  ];
  final cueText = cueLines.where((l) => l.isNotEmpty).join('\n');
  // What a mail says may happen, or happens only if or after something
  // else, says nothing about what did happen (#680): disclaimers and
  // conditional sentences never decide its kind.
  // A quote's or an offer's own validity ("Complete your purchase before
  // the quote expires on 31 Dec 2026", "Your quote is valid till 31 Dec")
  // is no policy's renewal (#696).
  final kindLines = [
    for (final l in cueLines)
      _withoutSentences(_withoutConditional(l), _quoteExpiryRe),
  ];
  final eventText = kindLines.where((l) => l.isNotEmpty).join('\n');
  // A statement or certificate the mail only points to ("The premium paid
  // certificate is available on our portal") does not make it one.
  final statementMail = [
    for (var i = 0; i < kindLines.length; i++)
      if (i < off || !_docPointerRe.hasMatch(kindLines[i])) kindLines[i],
  ].any(_statementRe.hasMatch);

  final received = receivedAt == null ? null : toDubaiDate(receivedAt);
  final money = _money(all);
  final dates = _dates(all, received);
  final auxMoney = aux.isEmpty
      ? const <_Money>[]
      : [
          for (final m in _money([...all, ...aux]))
            if (m.line >= all.length) m,
        ];
  final auxDates = aux.isEmpty
      ? const <_Date>[]
      : [
          for (final d in _dates([...all, ...aux]))
            if (d.line >= all.length) d,
        ];
  // Figures in a table of past payments are not this mail's premium.
  final current = [
    for (final m in money)
      if (!history.contains(m.line - off)) m,
  ];

  // A completed payment to a known insurer is a premium paid even where
  // no premium words say so (#740): "debited by Rs.2,250.00 ... Info:
  // NACH-DR-SBILIFE-77120933".
  final kind =
      _kindOf(
        eventText,
        claimRef != null,
        paidEvidence:
            _paidEvidence(kindLines, money, dates) == 0 &&
                _receiptSubjectRe.hasMatch(subj.toLowerCase()) &&
                policyRef != null &&
                _paidLineAt(kindLines)
            // "Your payment was successful" over "Thank you for your payment.
            // Policy number 44532105.": a receipt with no figures.
            ? 1
            : _paidEvidence(kindLines, money, dates),
        premiumAsk: _premiumAskWithFacts(kindLines, money, dates),
        debitAhead: _debitAhead(kindLines, dates),
        receiptFirst: _receiptLeads(subj.toLowerCase(), kindLines, money),
        statement: statementMail,
      ) ??
      (payee != null && !statementMail ? InsuranceMailKind.premiumPaid : null);
  // A quote is never a receipt or a policy (#680): "This is a quotation
  // only", "Quoted premium", "Quote valid until".
  if ((kind == InsuranceMailKind.premiumPaid ||
          kind == InsuranceMailKind.policyIssued) &&
      _quoteMailRe.hasMatch(text)) {
    return null;
  }
  if (kind == null) return null;

  // A bank's own debit alert counts only when its note says premium or
  // policy, or prints the policy's number (#688, #740): "debited ...
  // towards Sukoon Insurance" alone is a transfer, not policy news.
  final paidInsurer =
      kind == InsuranceMailKind.premiumPaid &&
          payee != null &&
          (!bankSender ||
              _payeeNoteRef(all, payee) != null ||
              _premiumNoteRe.hasMatch(text) ||
              // A government insurance scheme's yearly debit is its
              // premium (#749).
              _schemeDebitRe.hasMatch(text))
      ? payee
      : null;
  final bankSold = bankSender
      ? paidInsurer?.name ??
            _bankSoldInsurer(sender, [
              ...all,
              ...prep.footer,
            ], ownRef ?? auxOwnRef ?? _proseRef(all))
      : null;
  if (bankSender && bankSold == null) return null;
  final insurer =
      bankSold ??
      (paidInsurer != null && _insurerBySender(sender) == null
          ? paidInsurer.name
          : _insurerOf(sender, subj, [...lines, ...prep.footer]));
  // Without a policy number, only the insurer's own mail, or a broker's
  // that names a known insurer, can be about a policy.
  // A text or WhatsApp message has no domain: a broker signs it with its
  // brand ("Team Policybazaar", "Souqalmal.com - licensed insurance
  // broker", #749).
  final viaBroker =
      _brokerDomains.any(_domainOf(sender).contains) ||
      (_domainOf(sender).isEmpty &&
          _brokerDomains.any(
            '${sender.toLowerCase()}\n${[...all, ...prep.footer].join('\n').toLowerCase()}'
                .replaceAll(RegExp(r'[\s.\-]+'), '')
                .contains,
          ));
  final noRefOk =
      _insurerBySender(sender) != null ||
      paidInsurer != null ||
      (viaBroker &&
          _insurerInText([...all, ...prep.footer].join('\n')) != null);
  if (kind == InsuranceMailKind.claimUpdate) {
    // A claim letter with no number at all counts only from the insurer's
    // own address ("Your claim has been paid", "Deficiency letter").
    // "Your refund claim for PNR AB12 has been approved": an airline's,
    // a travel site's or a shop's refund, not an insurance claim. A refund
    // or booking claim counts only when the mail says insurance and comes
    // under a policy or from an insurer.
    final insuranceWords = RegExp(
      r'insur|takaful|assur|\bpolic(y|ies)\b|mediclaim|cashless|\btpa\b|hospital|تأمين|تكافل',
    );
    if (_refundClaimRe.hasMatch(text) &&
        (!insuranceWords.hasMatch('$text\n$footerText') ||
            (policyRef == null && _insurerBySender(sender) == null))) {
      return null;
    }
    // It must state its own claim's news with the claim's figure.
    // A claims administrator (TPA) writing for an insurer it names ("on
    // behalf of Dubai Insurance") counts like the insurer (#688).
    final forInsurer =
        _insurerBySender(sender) != null ||
        (_isTpaSender(sender) &&
            _insurerInText(
                  [...all, ...prep.footer].join('\n'),
                  skipTpa: true,
                ) !=
                null);
    if (claimRef == null &&
        policyRef == null &&
        (!forInsurer ||
            !(_ownClaimNewsRe.hasMatch(cueText) || _preauthNews(eventText)) ||
            _pickClaimAmount(current) == null ||
            _promoScore(cueText) > 0)) {
      return null;
    }
  } else if (policyRef == null && !noRefOk) {
    return null;
  }

  int? premium;
  String? currency;
  int? claimAmount;
  if (kind == InsuranceMailKind.claimUpdate) {
    final c = _pickClaimAmount(current) ?? _pickClaimAmount(auxMoney);
    claimAmount = c?.minor;
    currency = c?.currency;
  } else if (kind == InsuranceMailKind.policyEnded) {
    // An ended policy (#760): the premium it still owed ("Premium due:
    // Rs.1,09,500.88") is its premium; the money a refund, a surrender or
    // a maturity paid back says only the currency.
    final e = _endedMoney(current);
    premium = e.premium?.minor;
    currency = e.premium?.currency ?? e.other?.currency;
  } else {
    final pool = _withoutGroupTotal(current, money);
    // A mail listing several policies under their own numbers is read for
    // the first one: its premium, not a later policy's or their total.
    final blockEnd = _firstPolicyBlockEnd(all);
    final p =
        (blockEnd == null
            ? null
            : _pickPremium(
                [
                  for (final m in pool)
                    if (m.line < blockEnd) m,
                ],
                kind,
                insurer: insurer,
              )) ??
        _pickPremium(pool, kind, insurer: insurer) ??
        _pickPremium(auxMoney, kind, insurer: insurer);
    premium = p?.minor;
    currency = p?.currency;
  }
  var sumInsured = _pickSumInsured(money) ?? _pickSumInsured(auxMoney);
  // A travel cover's limit in dollars beside a premium in dirhams is the
  // cover's limit, not the sum insured of this policy (#647), unless the
  // mail names it as the sum insured or the trip's medical cover (#745).
  if (sumInsured != null &&
      currency != null &&
      kind != InsuranceMailKind.claimUpdate &&
      sumInsured.currency != currency &&
      !(sumInsured.currency == 'INR' || sumInsured.currency == 'AED') &&
      !money.any(
        (m) =>
            m.minor == sumInsured!.minor &&
            m.currency == sumInsured.currency &&
            (RegExp(r'sum (insured|assured)|basic sum|sum covered')
                    .hasMatch(m.label) ||
                _medicalCoverRe.hasMatch(m.label.trim())),
      )) {
    sumInsured = null;
  }
  // A schedule that prints only the sum insured still says its currency.
  // A cover limit in dollars or euros beside figures in rupees or dirhams
  // is a travel cover's limit, not the premium's currency (#696).
  final foreignLimit =
      sumInsured != null &&
      !(sumInsured.currency == 'INR' || sumInsured.currency == 'AED') &&
      current.any(
        (m) =>
            m.currency != sumInsured!.currency &&
            (m.currency == 'INR' || m.currency == 'AED'),
      );
  if (currency == null &&
      sumInsured != null &&
      !foreignLimit &&
      kind != InsuranceMailKind.claimUpdate) {
    currency = sumInsured.currency;
  }

  CalDate? renewsOn;
  CalDate? graceEndsOn;
  CalDate? startOn;
  CalDate? paidOn;
  var dateLabelled = false;
  if (kind != InsuranceMailKind.claimUpdate &&
      kind != InsuranceMailKind.policyEnded) {
    final r =
        _pickRenewal(dates, kind, received) ??
        (auxDates.isEmpty ? null : _pickRenewal(auxDates, kind, null));
    renewsOn = r?.date;
    graceEndsOn = r?.graceEnd;
    dateLabelled = r != null && r.labelled;
    startOn = _pickStart(dates, kind) ?? _pickStart(auxDates, kind);
  } else if (kind == InsuranceMailKind.policyEnded &&
      _expiredGoneRe.hasMatch(eventText)) {
    // A policy that expired unrenewed (#749): its expiry date is the day
    // it would have renewed, for the person to buy cover again from.
    renewsOn = _pickRenewal(
      dates,
      InsuranceMailKind.renewalDue,
      received,
    )?.date;
  }
  if (kind == InsuranceMailKind.premiumPaid) {
    // The day the mail came only when no paid date is printed anywhere.
    paidOn =
        _pickPaidOn(dates) ??
        _pickPaidOn(auxDates) ??
        _solePastDate(dates, received) ??
        received;
  } else if (kind == InsuranceMailKind.policyIssued) {
    // "Premium received on: 08-Dec-2026" in a renewed policy's mail.
    paidOn = _pickPaidOn(dates) ?? _pickPaidOn(auxDates);
  }

  // Promotions and cross sell: a reference alone does not make a mail about
  // the policy when it sells something and carries none of its facts.
  final promo = _promoScore(cueText);
  if (kind != InsuranceMailKind.claimUpdate &&
      kind != InsuranceMailKind.policyEnded) {
    final facts = (premium != null ? 1 : 0) + (dateLabelled ? 1 : 0);
    if (promo >= 2 && facts == 0) return null;
    if (promo >= 4 && facts < 2) return null;
    // With no policy number, only the insurer's own mail with the facts of
    // a policy (what to pay and by when, or what was paid) counts.
    // The insurer's own mail with no figure to pay still carries a
    // policy's facts when it prints its period (an issued policy's start
    // and end) or its labelled due day and cover (#760), and sells
    // nothing.
    if (policyRef == null) {
      final own = _insurerBySender(sender) != null && promo == 0;
      final ownFacts =
          own &&
          ((kind == InsuranceMailKind.policyIssued &&
                  startOn != null &&
                  renewsOn != null) ||
              (kind == InsuranceMailKind.renewalDue &&
                  dateLabelled &&
                  sumInsured != null));
      if (promo > (viaBroker ? 0 : 2) || (premium == null && !ownFacts)) {
        return null;
      }
      if (kind == InsuranceMailKind.renewalDue && !dateLabelled) return null;
      // An issued policy's papers with its premium and its end date, from
      // the insurer itself, need no printed start.
      if (kind == InsuranceMailKind.policyIssued &&
          startOn == null &&
          !(own && premium != null && dateLabelled)) {
        return null;
      }
    }
  }

  // Banners that sell another cover say nothing about this policy.
  final kindText = [
    for (final l in cueText.split('\n'))
      if (!_promoCues.any((r) => r.hasMatch(l))) l,
  ].join('\n');
  // The line that prints the policy's own number names its cover ("[21
  // Sep] Renewal due: Bike policy ••••6399 expires on Oct 14") over a
  // digest's other lines (#745).
  final refKey = policyRef?.toLowerCase();
  final refLines = refKey == null || refKey.length < 4
      ? const <String>[]
      : [
          for (final l in kindText.split('\n'))
            if (l.contains(refKey)) l,
        ];
  final pk = _policyKindOf(
    subj.toLowerCase(),
    kindText,
    insurer,
    all,
    refLines: refLines,
  );
  final status = kind == InsuranceMailKind.claimUpdate
      ? _claimStatusOf(cueText)
      : null;

  var conf = 0.45;
  if (policyRef != null || claimRef != null) conf += 0.15;
  if (renewsOn != null) conf += dateLabelled ? 0.15 : 0.05;
  if (premium != null || claimAmount != null) conf += 0.15;
  if (_knownInsurer(insurer)) conf += 0.1;
  conf -= 0.05 * promo;
  conf = conf.clamp(0.05, 0.99);

  // A claims administrator's (TPA's) member ID names the person on the
  // cover, not the policy (#680): its claim letter that prints only a
  // member ID gives no policy number.
  final memberOnly =
      ownRef == null &&
      auxOwnRef == null &&
      weakRef != null &&
      policyRef == weakRef &&
      _findRef(all, _policyNotMemberRefRe) == null;
  final ref =
      kind == InsuranceMailKind.claimUpdate &&
          memberOnly &&
          _isTpaSender(sender)
      ? null
      : policyRef;
  return InsuranceMailResult(
    kind: kind,
    insurer: insurer,
    policyKind: pk,
    confidence: conf,
    renewsOn: renewsOn,
    graceEndsOn: graceEndsOn,
    startOn: startOn,
    paidOn: paidOn,
    premiumMinor: premium,
    currency: currency,
    sumInsuredMinor: sumInsured?.minor,
    sumInsuredCurrency: sumInsured?.currency,
    policyRefMasked: ref == null ? null : _mask(ref),
    policyRefLast4: ref == null ? null : _last4(ref),
    claimRefMasked: claimRef == null ? null : _mask(claimRef),
    claimStatus: status,
    claimAmountMinor: claimAmount,
    endReason: kind == InsuranceMailKind.policyEnded
        ? _endReasonOf(cueText)
        : null,
    reason: 'kind ${kind.wire}; promo $promo',
  );
}

/// True for a renewal or premium due notice from an insurer, even when
/// [detectInsuranceMail] cannot read its details (#629). Such a mail is
/// never a subscription renewal, so the receipt reader keeps it out of
/// Subscriptions. The insurer is a known one by its sender's domain, a
/// sender whose name says insurance, assurance, takaful or life, or a known
/// insurer named in the subject.
bool isInsurerRenewalNotice({
  required String from,
  required String subject,
  required String body,
}) {
  final prep = _prepare(body);
  final fwd = _unforward(prep.lines);
  final sender = fwd.from ?? from;
  if (_isBankSender(sender) || _isBankSender(from)) return false;
  final lt = sender.indexOf('<');
  final display = lt > 0 ? sender.substring(0, lt) : '';
  final insurerish =
      _insurerBySender(sender) != null ||
      RegExp(
        r'insurance|assurance|takaful|\blife\b|\bgeneral\b',
        caseSensitive: false,
      ).hasMatch(display) ||
      RegExp(r'insur|assur|takaful|life').hasMatch(_domainOf(sender)) ||
      _insurerInText(subject) != null;
  if (!insurerish) return false;
  final text = [subject, ...fwd.lines].join('\n').toLowerCase();
  final withFooter = [text, ...prep.footer].join('\n').toLowerCase();
  // "Premium" alone also names gym and app plans: insurance words only.
  if (!RegExp(
    r'insur|takaful|assurance|\bpolic(y|ies)\b|sum (insured|assured)|mediclaim|تأمين|تكافل',
  ).hasMatch(withFooter)) {
    return false;
  }
  return _renewalStrongRe.hasMatch(text) || _renewalRe.hasMatch(text);
}

// ---- text ----------------------------------------------------------------------

String _clean(String s) =>
    s.replaceAll(RegExp(r'[\s\u00a0\u200b]+'), ' ').trim();

/// Marks a line that came from a table of past payments.
const _histMark = '\uE000';

/// The mail's lines, with tables turned into "label: value" lines, which
/// of them are rows of a history table (past premiums, receipts), and the
/// footer and disclaimer lines kept apart (#644): those name the insurer
/// but never carry this mail's facts.
({List<String> lines, Set<int> history, List<String> footer}) _prepare(
  String body,
) {
  final isHtml = RegExp(
    r'<\s*(html|body|p|div|table|tr|td|br|span)\b',
    caseSensitive: false,
  ).hasMatch(body);
  // A plain text table kept in an HTML mail's paragraphs ("| Base premium
  // | 17,595.50 |", or "Policy No. | Product | Sum Insured" over its row)
  // is read like one in a plain text mail (#688).
  // So is a run of "Policy No. | 656305215945" field rows (#749): an
  // HTML mail's lines go through the plain text table rules too.
  List<String> htmlLines(List<String> l) => l.any((x) => x.contains('|'))
      ? _flattenPipeTables(_markPipeTables(l))
      : l;
  // "Sum insured ....... AED 63,000", "Policy No . . . . 5257": a dotted
  // leader between a label and its value reads as "label: value" in HTML
  // and plain mail alike (#745), before lines are joined or split.
  final raw = isHtml
      ? htmlLines([
          for (final l in htmlToLines(
            _flattenHtmlTables(
              _imageAltText(_decodeEntities(body, html: true)),
            ),
          ))
            _leaderPair(l),
        ])
      : _flattenPipeTables([
          for (final l in _flattenColumnTables(
            _rejoinBrokenLabels(
              _markPipeTables(
                _reflow([
                  for (final l in _decodeEntities(
                    body,
                    html: false,
                  ).split(RegExp(r'\r?\n')))
                    _leaderPair(l),
                ]),
              ),
            ),
          ))
            _tabPair(l),
        ]);
  final kept = <({String text, bool hist})>[];
  for (final l in _unrunLines(raw)) {
    final hist = l.contains(_histMark);
    var t = _clean(
      _normaliseText(_decodeEntities(l.replaceAll(_histMark, ''), html: false)),
    );
    // A quoted reply's lines are read as they stand ("> Your premium is
    // due"), its header ("On 10 Dec 2026, X wrote:") not at all.
    t = t.replaceFirst(RegExp(r'^(>\s*)+'), '').trim();
    if (t.isEmpty || _quoteHeaderRe.hasMatch(t)) continue;
    // An attachment's file name is read on its own, below every line of
    // the mail (#647): its words ("Cancellation_Policy_1.pdf") say nothing
    // of what happened.
    if (_attachmentLineRe.hasMatch(t)) continue;
    // A PDF cut a slashed reference after a slash ("HME/26/" over
    // "004417 has been cancelled"): one line again.
    if (kept.isNotEmpty &&
        _refCutRe.hasMatch(kept.last.text) &&
        RegExp(r'^[A-Za-z0-9]').hasMatch(t)) {
      final last = kept.removeLast();
      kept.add((text: '${last.text}$t', hist: last.hist || hist));
      continue;
    }
    kept.add((text: t, hist: hist));
  }
  final footerAt = _footerLines([for (final k in kept) k.text]);
  final lines = <String>[];
  final history = <int>{};
  final footer = <String>[];
  for (var i = 0; i < kept.length; i++) {
    if (footerAt.contains(i)) {
      // A text message or a mail run together on one line puts the facts
      // and "For any help, call us" in the same line (#647): only its
      // footer sentences go to the footer.
      final parts = _sentences(kept[i].text);
      final facts = [
        for (final p in parts)
          if (!_footerLineRe.hasMatch(p)) p,
      ];
      if (facts.isNotEmpty &&
          facts.length < parts.length &&
          _footerLineRe.hasMatch(kept[i].text)) {
        footer.addAll([
          for (final p in parts)
            if (_footerLineRe.hasMatch(p)) p,
        ]);
        if (kept[i].hist) history.add(lines.length);
        lines.add(facts.join(' '));
        continue;
      }
      footer.add(kept[i].text);
      continue;
    }
    if (kept[i].hist) history.add(lines.length);
    lines.add(kept[i].text);
  }
  return (
    lines: _dropMailHeaders(lines, history),
    history: history,
    footer: footer,
  );
}

// ---- normalising (#644) ---------------------------------------------------------

const _namedEntities = {
  'nbsp': ' ',
  'amp': '&',
  'quot': '"',
  'apos': "'",
  'lsquo': "'",
  'rsquo': "'",
  'ldquo': '"',
  'rdquo': '"',
  'ndash': '–',
  'mdash': '—',
  'hellip': '…',
  'bull': '•',
  'middot': '·',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'euro': '€',
  'pound': '£',
  'rupee': '₹',
  'inr': '₹',
  'times': '×',
  'zwnj': '',
  'zwj': '',
  'shy': '',
  'lt': '<',
  'gt': '>',
};

/// "&#8377;", "&#x20B9;", "&amp;", "&nbsp;": entities as the characters
/// they stand for. Before an HTML body is taken apart, "<" and ">" stay
/// escaped so text never turns into a tag.
String _decodeEntities(String s, {required bool html}) {
  if (!s.contains('&')) return s;
  // "&amp;#8377;": an entity escaped once more.
  s = s.replaceAllMapped(
    RegExp(r'&amp;(#x?[0-9a-f]+|[a-z]{2,8});', caseSensitive: false),
    (m) => '&${m[1]};',
  );
  return s.replaceAllMapped(
    RegExp(r'&(#x[0-9a-f]{1,6}|#\d{1,7}|[a-z]{2,8});', caseSensitive: false),
    (m) {
      final e = m[1]!;
      if (e.startsWith('#')) {
        final code = e[1] == 'x' || e[1] == 'X'
            ? int.tryParse(e.substring(2), radix: 16)
            : int.tryParse(e.substring(1));
        if (code == null || code <= 0 || code > 0x10ffff) return m[0]!;
        if (html && (code == 60 || code == 62)) return m[0]!;
        return String.fromCharCode(code);
      }
      final name = e.toLowerCase();
      if (html && (name == 'lt' || name == 'gt')) return m[0]!;
      return _namedEntities[name] ?? m[0]!;
    },
  );
}

/// Arabic-Indic and Persian digits as 0-9, "INR." and "Rs ." before a figure
/// as a plain currency, and "13 Dec'27", "03-Dec-'26" with a four digit
/// year, so every reader below sees one way of writing them.
String _normaliseText(String s) {
  if (RegExp(r'[\u0660-\u0669\u06f0-\u06f9]').hasMatch(s)) {
    s = s.replaceAllMapped(RegExp(r'[\u0660-\u0669\u06f0-\u06f9]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return String.fromCharCode(48 + (c >= 0x06f0 ? c - 0x06f0 : c - 0x0660));
    });
    // Arabic decimal and thousands separators between digits.
    s = s
        .replaceAllMapped(RegExp(r'(?<=\d)\u066b(?=\d)'), (_) => '.')
        .replaceAllMapped(RegExp(r'(?<=\d)\u066c(?=\d)'), (_) => ',');
  }
  s = s.replaceAllMapped(
    RegExp(r'\b(INR|Rs|AED|Dhs)\s*\.\s*(?=\d)', caseSensitive: false),
    (m) => '${m[1]} ',
  );
  // "Dec'27", "Dec ’27", "Dec-'27".
  s = s.replaceAllMapped(
    RegExp(
      '(?<!\\d)(\\d{1,2})(?:st|nd|rd|th)?[\\s\\-]*$_mon\\.?[\\s\\-]*[\'\u2019\u2018`](\\d{2})(?!\\d)',
      caseSensitive: false,
    ),
    (m) => '${m[1]} ${m[2]} 20${m[3]}',
  );
  return s;
}

/// "On Thursday, 10 December 2026 at 9:48, X (x@y.com) wrote:": the header
/// of a quoted reply, whose date is not the mail's.
final _quoteHeaderRe = RegExp(
  r'^(on\s.{4,160}\bwrote\s*:?|.{0,80}\bwrote on\b.{4,80}:)$',
  caseSensitive: false,
);

/// Mail header lines of a quoted or forwarded mail ("From:", "Sent:",
/// "Date:", "To:", "Cc:" in a run of two or more): their dates and names
/// are not this mail's facts. "From:" stays for the forward reader;
/// [history] is renumbered.
List<String> _dropMailHeaders(List<String> lines, Set<int> history) {
  final head = RegExp(
    r'^(from|sent|date|to|cc|bcc|subject)\s*:',
    caseSensitive: false,
  );
  final drop = <int>{};
  for (var i = 0; i < lines.length; i++) {
    if (!head.hasMatch(lines[i])) continue;
    var j = i;
    while (j + 1 < lines.length && head.hasMatch(lines[j + 1])) {
      j++;
    }
    if (j > i) {
      final run = lines.sublist(i, j + 1).map((l) => l.toLowerCase());
      // A real header names who sent it or who got it.
      if (run.any((l) => l.startsWith('from') || l.startsWith('to')) &&
          run.any(
            (l) =>
                l.contains('@') ||
                l.startsWith('sent') ||
                l.startsWith('subject'),
          )) {
        for (var k = i; k <= j; k++) {
          if (RegExp(
            r'^(sent|date|to|cc|bcc)\s*:',
            caseSensitive: false,
          ).hasMatch(lines[k])) {
            drop.add(k);
          }
        }
      }
    }
    i = j;
  }
  if (drop.isEmpty) return lines;
  final out = <String>[];
  final hist = <int>{};
  for (var i = 0; i < lines.length; i++) {
    if (drop.contains(i)) continue;
    if (history.contains(i)) hist.add(out.length);
    out.add(lines[i]);
  }
  history
    ..clear()
    ..addAll(hist);
  return out;
}

/// A footer or disclaimer line: company registration (paid up capital,
/// CIN, UIN, IRDAI or licence numbers), care numbers, app and tax
/// certificate notes, confidentiality and unsubscribe text.
final _footerLineRe = RegExp(
  r'paid[- ]?up (share )?capital|(share|authori[sz]ed) capital|\bcin\s*(no\.?|number)?\s*[:\-]?\s*[lu]\d|\buin\s*(no\.?)?\s*[:\-]|'
  r'\birdai?\b[^.\n]{0,30}\b(reg|registration|licen[cs]e)|irdai is not involved|commercial registration|trade licen[cs]e|'
  r'licensed by|regulated by the|reg(d|istered)\.? office|corporate office|registration no\.?\s*\d|'
  r'toll[- ]?free|\bcall (us|our)\b|\b24\s*[x/]\s*7\b(?![/.\-]?\d)|whatsapp|customer care (no|number)|helpline|'
  r'download (our|the) app|\bapp store\b|google play|\d(\.\d)? rating|'
  r'(download|get|generate) (the |your )?(premium|tax|80 ?[cd])[^.\n]{0,40}certificate|for (income )?tax (purposes|benefits?|savings)|section 80 ?[cd]|'
  r'unsubscribe|manage (your )?(email )?preferences|privacy (policy|notice)|all rights reserved|©|\bcopyright\b|'
  r'this (e-?mail|message|communication)[^.\n]{0,60}(confidential|intended)|received (it|this)[^.\n]{0,20}in error|transmission cannot be guaranteed|'
  r'beware of spurious|fictitious|subject matter of solicitation|risk factors|'
  r'\bp\.?\s?o\.?\s?box\b|computer generated (document|receipt|letter|statement)|does not require (a |any )?signature|'
  r'^page \d+ of \d+$|^(this is an? )?(auto(mated|matic)|system) (generated )?(mail|e-?mail|message)|do not reply|'
  r'رسالة آلية|يرجى عدم الرد',
  caseSensitive: false,
);

/// A rule line that starts a footer block ("------", "_____").
final _footerRuleRe = RegExp(r'^[\-_=*~]{8,}$');

/// Which of [lines] are footer or disclaimer lines: each line that reads as
/// one, and every line after a rule in the second half of the mail when the
/// lines under the rule read as a footer.
Set<int> _footerLines(List<String> lines) {
  final out = <int>{};
  for (var i = 0; i < lines.length; i++) {
    if (_footerLineRe.hasMatch(lines[i])) out.add(i);
  }
  // After the sign off, a line that sells something is a footer banner.
  final signOff = lines.lastIndexWhere(
    (l) => RegExp(
      r'^(warm |kind |best )?regards\b|^sincerely\b|^thanks?( you)?,?$|^team [a-z]|^thank(s| you) for choosing\b',
      caseSensitive: false,
    ).hasMatch(l),
  );
  if (signOff > 0) {
    for (var i = signOff + 1; i < lines.length; i++) {
      final l = lines[i].toLowerCase();
      if (_promoCues.any((r) => r.hasMatch(l)) ||
          RegExp(r'\bearn\b|\bpoints\b|offer (valid|ends)').hasMatch(l)) {
        out.add(i);
      }
    }
  }
  for (var i = lines.length ~/ 2; i < lines.length; i++) {
    if (!_footerRuleRe.hasMatch(lines[i])) continue;
    final next = [for (var k = i + 1; k < lines.length && k <= i + 3; k++) k];
    if (next.isNotEmpty && next.any(out.contains)) {
      for (var k = i; k < lines.length; k++) {
        out.add(k);
      }
      break;
    }
  }
  return out;
}

/// Words that end a label split over two lines by a PDF ("Sum : INR 3 /
/// Insured", "Receipt : R1 / No.").
final _labelTailRe = RegExp(
  r'^(no\.?|number|holder|insured|assured|status|reference|name|admission|transfer|to|via|debited|payable|paid|'
  r'frequency|date|amount|premium|value|term|id|details|period|on|from|received|credited|due|type|mode|'
  r'claimed|pending|member|approved|settled|required|raised|transferred|reimbursed|covered|excess|deductible|end|start)$',
  caseSensitive: false,
);

/// Words that start a label split over two lines by a PDF ("Next /
/// Premium Due  15.03.2027", "Sum / Assured  Rs 8,00,000").
final _labelHeadRe = RegExp(
  r'^(next|due|sum|life|payment|policy|premium|amount|total|net|gross|claim|transaction|realisation|realization|date|'
  r'receipt|instrument|mode|plan|start|end|expiry|renewal|settled|maturity|member|insured|approved|paid|billed|'
  r'deposit|period|certificate|vehicle|commencement|inception|issue|effective|risk|cover|sum)$',
  caseSensitive: false,
);

/// "Plan Name |Policy No" over "-----+-----" over "iProtect |251667704":
/// a table drawn with bars between its cells but none at its edges, written
/// with edge bars so the pipe table reader takes it.
List<String> _markPipeTables(List<String> raw) {
  raw = _pipePairs(raw);
  final out = [...raw];
  final rule = RegExp(r'^\s*[\-=]{2,}[\-=+|]*[+|][\-=+|]*$');
  int bars(String l) => '|'.allMatches(l.trim()).length;
  for (var i = 0; i + 1 < raw.length; i++) {
    final h = raw[i].trim();
    if (h.startsWith('|') || bars(h) < 1) continue;
    // "Policy No. | Product | Sum Insured | Expiry Date" right over
    // "26136868 | Care Freedom | Rs 15 Lacs | 29/12/2026" (#680): a header
    // of three or more column names with no rule under it still heads the
    // rows below it that have as many cells and carry figures.
    if (!rule.hasMatch(raw[i + 1])) {
      final cells = h.split('|').map((c) => c.trim()).toList();
      bool valueRow(String l) {
        final t = l.trim();
        if (t.startsWith('|') || bars(t) != cells.length - 1) return false;
        final v = t.split('|').map((c) => c.trim()).toList();
        return v.where((c) => c.isNotEmpty).length * 2 > v.length &&
            v.where(_digitRe.hasMatch).length >= 2;
      }

      if (cells.length < 3 ||
          !cells.every(_headerCellish) ||
          !valueRow(raw[i + 1])) {
        continue;
      }
      out[i] = '|$h|';
      var j = i + 1;
      while (j < raw.length && valueRow(raw[j])) {
        out[j] = '|${raw[j].trim()}|';
        j++;
      }
      i = j - 1;
      continue;
    }
    final n = bars(h);
    out[i] = '|$h|';
    out[i + 1] = '|${raw[i + 1].trim()}|';
    var j = i + 2;
    while (j < raw.length &&
        raw[j].trim().isNotEmpty &&
        !raw[j].trim().startsWith('|') &&
        bars(raw[j]) == n) {
      out[j] = '|${raw[j].trim()}|';
      j++;
    }
    i = j - 1;
  }
  return out;
}

/// "Policy No. | 33345468471" over "Policy issuance date | 24-Nov-26" in
/// a welcome kit (#741): a run of two or more rows, each one label, a bar
/// and its value, is a list of fields, read as "Policy No.: 33345468471".
List<String> _pipePairs(List<String> raw) {
  final pairRe = RegExp(
    r"^\s*([A-Za-z\u0600-\u06ff][A-Za-z\u0600-\u06ff .()/&'\-]{1,44}?)\s*\|\s*([^|]*\S)\s*$",
  );
  final rule = RegExp(r'^\s*[\-=_+|:~\s]{3,}$');
  bool pair(int i) =>
      i >= 0 &&
      i < raw.length &&
      !raw[i].trim().startsWith('|') &&
      pairRe.hasMatch(raw[i]);
  final out = [...raw];
  var i = 0;
  while (i < raw.length) {
    if (!pair(i)) {
      i++;
      continue;
    }
    var j = i;
    while (pair(j + 1)) {
      j++;
    }
    final run = [for (var k = i; k <= j; k++) pairRe.firstMatch(raw[k])!];
    // Rows under a rule, or under a header of two column names ("Plan |
    // Premium"), are a table's rows, not fields.
    final underRule = i > 0 && rule.hasMatch(raw[i - 1]);
    final header =
        !_digitRe.hasMatch(run.first.group(2)!) &&
        _headerCellish(run.first.group(1)!) &&
        _headerCellish(run.first.group(2)!) &&
        run.skip(1).every((m) => _digitRe.hasMatch(m.group(2)!));
    if (j > i && !underRule && !header) {
      for (var k = i; k <= j; k++) {
        out[k] =
            '${run[k - i].group(1)!.trim()}: ${run[k - i].group(2)!.trim()}';
      }
    }
    i = j + 1;
  }
  return out;
}

/// A PDF turned into text breaks labels over lines: "Sum : INR 3,00,000 /
/// Insured", "Policy / Number   123", "Amount / (indented) AED 500",
/// "Paid / on  21 Nov 2026". Joins them back into "label: value" lines.
List<String> _rejoinBrokenLabels(List<String> raw) {
  final bare = RegExp(
    r'^ {0,2}([A-Za-z][A-Za-z.&/]*(?: [A-Za-z][A-Za-z.&/]*)?)\s*$',
  );
  final colon = RegExp(
    r'^(\s*)([A-Za-z][A-Za-z ./&()\-]{0,40}?)\s*(:-|:)\s*(\S.*)$',
  );
  final gap = RegExp(r'^ {0,2}[A-Za-z][A-Za-z./&() ]{0,40}?\S {2,}\S');
  bool indented(String l) => RegExp(r'^ {6,}\S').hasMatch(l);
  final out = <String>[];
  // Lines this joined are whole: they take no more of a label.
  final joined = <int>{};
  for (var i = 0; i < raw.length; i++) {
    final l = raw[i];
    final b = bare.firstMatch(l);
    if (b == null || l.trim().length > 22) {
      out.add(l);
      continue;
    }
    final w = b.group(1)!;
    final next = i + 1 < raw.length ? raw[i + 1] : '';
    final prev = out.isNotEmpty ? out.last : '';
    final pc = colon.firstMatch(prev);
    final prevLabelOk =
        pc != null &&
        !joined.contains(out.length - 1) &&
        pc.group(2)!.trim().split(' ').length <= 4;
    if (indented(next) && !colon.hasMatch(next)) {
      // "Amount" over an indented "AED 1,161.00".
      joined.add(out.length);
      out.add('$w: ${next.trim()}');
      i++;
    } else if ((RegExp(r'^\s*[a-z]').hasMatch(next) ||
            // In a mail written in capitals: "AUTHORISED" over "AMOUNT
            // AED 16,143.24", the next line's first word ending the label.
            (w == w.toUpperCase() &&
                !_labelHeadRe.hasMatch(w) &&
                _labelTailRe.hasMatch(
                  RegExp(r'^\s*([A-Z]{2,})\b').firstMatch(next)?.group(1) ??
                      '-',
                ))) &&
        RegExp(r'\d').hasMatch(next) &&
        next.trim().length < 80) {
      // "Paid" over "on      21 November 2026".
      joined.add(out.length);
      out.add('$w ${next.trimLeft()}');
      i++;
    } else if (prevLabelOk &&
        (_labelTailRe.hasMatch(w) ||
            // "Next installment : May 26th, 2027" over "due on".
            w.split(' ').every(_labelTailRe.hasMatch) ||
            // "Trip : 04-Dec-2026" over "Start Date".
            (w.contains(' ') && !pc.group(2)!.trim().contains(' ')))) {
      out[out.length - 1] =
          '${pc.group(1)}${pc.group(2)!.trim()} $w: ${pc.group(4)}';
    } else if (!w.contains(' ') &&
        _labelHeadRe.hasMatch(w) &&
        (gap.hasMatch(next) || colon.hasMatch(next)) &&
        RegExp(r'^\s*[A-Z]').hasMatch(next)) {
      // "Next" over "Premium Due       15.03.2027".
      joined.add(out.length);
      out.add('$w ${next.trimLeft()}');
      i++;
    } else {
      out.add(l);
    }
  }
  return out;
}

final _digitRe = RegExp(r'\d');

/// "Policy No", a tab, "1234": a label and its value split by tabs, as a plain
/// text table prints them, become "Policy No: 1234".
/// A leader of dots, spaced dots, middle dots, an ellipsis, underscores or
/// dashes between a label and its value.
final _leaderRe = RegExp(
  r'^(\s*[A-Za-z\u0600-\u06ff][^:_.…·]{0,40}?(?:\.(?! ?\.)[^:_.…·]{0,30}?)?)\s*'
  r'(?:\.{3,}|(?:\. ?){3,}|_{3,}|…+\.*|·{3,}|(?<=\s)-{4,}(?=\s))\s*:?\s*(?=\S)',
);

/// "Premium amount ........ AED 1,200", "Policy No . . . . 52579761":
/// "Premium amount: AED 1,200".
String _leaderPair(String l) {
  final m = _leaderRe.firstMatch(l);
  if (m == null) return l;
  final label = m.group(1)!.trim();
  if (!RegExp(r'[A-Za-z\u0600-\u06ff]{2,}').hasMatch(label)) return l;
  return '${m[1]!.trimRight()}: ${l.substring(m.end)}';
}

String _tabPair(String l) {
  // "Premium amount ........ AED 1,200": dot or underscore leaders.
  l = _leaderPair(l);
  final m = RegExp(r'^\s*([^\t:|]{2,40}?)[ ]*\t+\s*(\S.*)$').firstMatch(l);
  if (m == null) return l;
  final label = m.group(1)!.trim();
  if (label.isEmpty ||
      l.split('\t').where((c) => c.trim().isNotEmpty).length != 2) {
    return l;
  }
  // The label must read as one ("GST @18%" does, "123 456" does not).
  if (_digitRe.hasMatch(
        label.replaceAll(RegExp(r'@?\s*\d+(\.\d+)?\s*%'), ''),
      ) ||
      !RegExp(r'[A-Za-z\u0600-\u06ff]{2,}').hasMatch(label)) {
    return l;
  }
  // "Claim Reference<TAB>: CLM1": the colon after the tab is no part of
  // the value.
  final value = m.group(2)!.trim().replaceFirst(RegExp(r'^(:-|:|=)\s*'), '');
  if (value.isEmpty) return l;
  return '$label: $value';
}

/// Words above a table that say its rows are a history, not today's news.
final _historyHeadingRe = RegExp(
  r'history|details of (the )?(premiums?|payments?)|premiums? (paid|received) (so far|till|to date|details)|'
  r'payments? (made|received) (so far|till|to date)|past (payments|premiums)|previous (payments|premiums)|'
  r'premium(s)? paid\s*$|transactions?\s*$',
  caseSensitive: false,
);

/// Lines for a run of table rows, each row a list of cells. A row of
/// labels followed by rows of values (a header table) gives
/// "label: value" lines for each value row; a two cell row gives
/// "label: value".
List<String> _tableRowsToLines(
  List<List<String>> rows,
  String heading, {
  Set<int> headRows = const {},
}) {
  final out = <String>[];
  var i = 0;
  // A rate in a header ("GST @18%") still makes it a label.
  bool labelish(String c) =>
      c.isNotEmpty &&
      !_digitRe.hasMatch(c.replaceAll(RegExp(r'@?\s*\d+(\.\d+)?\s*%'), '')) &&
      RegExp(r'[A-Za-z\u0600-\u06ff]{2,}').hasMatch(c) &&
      c.length <= 48;
  // A value with a stray bar in it ("1800 123 | Visit us") makes a row
  // longer than its header: the extra cells belong to the last column.
  List<String> fit(List<String> row, int n) => row.length <= n || n < 2
      ? row
      : [...row.sublist(0, n - 1), row.sublist(n - 1).join(' ')];
  while (i < rows.length) {
    final r = rows[i];
    final next = i + 1 < rows.length ? fit(rows[i + 1], r.length) : null;
    // An HTML row of header cells (<th>) over a row of data cells with the
    // same count (#758): "Underwritten by | Claim ID | ... | Claim
    // Amount" over "HDFC ERGO | CLM-2026-3005072 | ... | INR 1,13,226.00".
    // The markup itself says which row names the columns.
    final thHeader =
        headRows.contains(i) &&
        !headRows.contains(i + 1) &&
        r.length >= 3 &&
        r.every(labelish) &&
        next != null &&
        next.length == r.length &&
        next.any(_digitRe.hasMatch) &&
        // One row of the mail's own facts: rows of other insurers' plans
        // under "Insurer | Plan | Premium" are a comparison, never this
        // policy's fields.
        (i + 2 >= rows.length || fit(rows[i + 2], r.length).length != r.length);
    final header =
        thHeader ||
        r.length >= 2 &&
            (r.every(labelish) || (r.length >= 3 && r.every(_headerCellish))) &&
            next != null &&
            next.length == r.length &&
            // "Plan | Medical Insurance" over "VAT 5% | AED 570.62" (#696): two
            // label and value rows, not a header over a row of values.
            ((_digitRe.hasMatch(next.first) &&
                    !(r.length == 2 && labelish(next.first))) ||
                (r.length >= 3 &&
                    next.where(_digitRe.hasMatch).length >= 2 &&
                    next.where(_digitRe.hasMatch).length * 3 >= next.length) ||
                // "Plan Name | Policy No | Proposer | Mode" over a row whose
                // policy number is its only figure.
                (r.length >= 3 &&
                    r.every(labelish) &&
                    [
                      for (var k = 0; k < r.length; k++)
                        if (RegExp(
                              r'^(policy|certificate|contract)\b.*\b(no\.?|number)$',
                              caseSensitive: false,
                            ).hasMatch(r[k].trim()) &&
                            _digitRe.hasMatch(next[k]) &&
                            !next[k].contains(' '))
                          k,
                    ].isNotEmpty));
    if (header) {
      final values = <List<String>>[];
      var j = i + 1;
      while (j < rows.length &&
          fit(rows[j], r.length).length == r.length &&
          rows[j].any(_digitRe.hasMatch)) {
        values.add(fit(rows[j], r.length));
        j++;
      }
      // A row per policy ("Policy No | Plan | Amount" over two policies):
      // the first policy is the mail's, the rest are kept out like a
      // history so their figures are not mixed in.
      final refCol = r.indexWhere(
        (c) => RegExp(
          r'^(policy|certificate|contract|member(ship)?)\b.*(\bno\.?|\bnumber|#|\bid)$|^policy$',
          caseSensitive: false,
        ).hasMatch(c.trim()),
      );
      // "The details of premium(s) falling due under your policies are
      // given below": premiums still to pay are no history (#680).
      final pastHeading =
          _historyHeadingRe.hasMatch(heading) &&
          !RegExp(
            r'\b(falling|fall|falls|becoming|coming|now) due\b|\bdue (date|on|for)\b|\bpayable\b|\bupcoming\b|\bto be paid\b',
            caseSensitive: false,
          ).hasMatch(heading);
      final perPolicy =
          refCol >= 0 &&
          values.length >= 2 &&
          !pastHeading &&
          values.map((v) => v[refCol].trim()).toSet().length == values.length;
      final hist =
          !perPolicy && r.length >= 3 && (values.length >= 2 || pastHeading);
      for (var vi = 0; vi < values.length; vi++) {
        final v = values[vi];
        final mark = hist || (perPolicy && vi > 0) ? _histMark : '';
        for (var k = 0; k < r.length; k++) {
          if (v[k].isEmpty) continue;
          out.add('$mark${r[k]}: ${v[k]}');
        }
      }
      i = j;
      continue;
    }
    final cells = [
      for (final c in r)
        if (c.isNotEmpty) c,
    ];
    if (cells.length == 1) {
      out.add(cells.single);
    } else if (cells.length == 2) {
      out.add(
        RegExp(r'[:：]\s*$').hasMatch(cells[0])
            ? '${cells[0]} ${cells[1]}'
            : '${cells[0]}: ${cells[1]}',
      );
    } else if (cells.length.isEven &&
        [for (var k = 0; k < cells.length; k += 2) cells[k]].every(labelish)) {
      for (var k = 0; k < cells.length; k += 2) {
        out.add('${cells[k]}: ${cells[k + 1]}');
      }
    } else if (cells.isNotEmpty) {
      out.add(cells.join(' '));
    }
    i++;
  }
  return out;
}

final _tableRe = RegExp(
  r'<table\b[^>]*>((?:(?!<table\b).)*?)</table\s*>',
  caseSensitive: false,
  dotAll: true,
);
final _rowRe = RegExp(
  r'<tr\b[^>]*>(.*?)</tr\s*>',
  caseSensitive: false,
  dotAll: true,
);
final _cellRe = RegExp(
  r'<t[dh]\b[^>]*>(.*?)</t[dh]\s*>',
  caseSensitive: false,
  dotAll: true,
);

String _escape(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/// Replaces each table (innermost first) with its lines, so that a label
/// and its value end up on one line whatever the table's shape.
String _flattenHtmlTables(String html) {
  var s = html;
  for (var guard = 0; guard < 12; guard++) {
    var changed = false;
    s = s.replaceAllMapped(_tableRe, (m) {
      changed = true;
      final before = m.input.substring(0, m.start);
      final tail = htmlToLines(
        before.length > 400 ? before.substring(before.length - 400) : before,
      );
      final heading = tail.length > 2
          ? tail.sublist(tail.length - 2).join(' ')
          : tail.join(' ');
      final out = <String>[];
      final run = <List<String>>[];
      final headRows = <int>{};
      void flush() {
        if (run.isEmpty) return;
        out.addAll(_tableRowsToLines(run, heading, headRows: {...headRows}));
        run.clear();
        headRows.clear();
      }

      for (final row in _rowRe.allMatches(m[1]!)) {
        final cells = [
          for (final c in _cellRe.allMatches(row[1]!)) htmlToLines(c[1]!),
        ];
        if (cells.isEmpty) continue;
        if (cells.any((c) => c.length > 1)) {
          // A layout row: its cells hold paragraphs, not one value each.
          flush();
          for (final c in cells) {
            out.addAll(c);
          }
          continue;
        }
        final rawCells = _cellRe.allMatches(row[1]!).toList();
        if (rawCells.every(
          (c) => RegExp(r'^<th\b', caseSensitive: false).hasMatch(c[0]!),
        )) {
          headRows.add(run.length);
        }
        run.add([for (final c in cells) c.isEmpty ? '' : c.single]);
      }
      flush();
      return '<br>${out.map(_escape).join('<br>')}<br>';
    });
    if (!changed) break;
  }
  return s;
}

/// Turns runs of text table rows ("| Policy No | 123 |") into lines.
List<String> _flattenPipeTables(List<String> raw) {
  final out = <String>[];
  final run = <List<String>>[];
  final headRows = <int>{};
  var heading = '';
  void flush() {
    if (run.isEmpty) return;
    out.addAll(_tableRowsToLines(run, heading, headRows: {...headRows}));
    run.clear();
    headRows.clear();
  }

  for (final l in raw) {
    final t = l.trim();
    if (t.startsWith('|') && t.indexOf('|', 1) > 0) {
      if (run.isEmpty) {
        final prev = [
          for (final o in out.reversed)
            if (o.trim().isNotEmpty) o,
        ];
        heading = prev.take(2).toList().reversed.join(' ');
      }
      var inner = t.substring(1);
      if (inner.endsWith('|')) inner = inner.substring(0, inner.length - 1);
      final cells = [for (final c in inner.split('|')) _clean(c)];
      // A separator row ("|---|---|") carries nothing but says the row
      // above it, the table's first, names the columns (#758).
      if (cells.every((c) => RegExp(r'^[\s:\-=+]*$').hasMatch(c))) {
        if (run.length == 1 && cells.any((c) => c.contains('-'))) {
          headRows.add(0);
        }
        continue;
      }
      run.add(cells);
      continue;
    }
    flush();
    out.add(l);
  }
  flush();
  return out;
}

/// A header cell of a table: words that name a column. Unlike a label it
/// may carry a small number ("Renew online in 2 minutes") but never reads
/// as a value (an amount, a date or a reference).
bool _headerCellish(String c) {
  // A rate in a header ("GST @18%") still makes it a header.
  final t = c.replaceAll(RegExp(r'@?\s*\d+(\.\d+)?\s*%'), '').trim();
  if (t.isEmpty || t.length > 48) return false;
  if (!RegExp(r'[A-Za-z\u0600-\u06ff]{2,}').hasMatch(t)) return false;
  final digits = _digitRe.allMatches(t).length;
  final letters = RegExp(r'[A-Za-z\u0600-\u06ff]').allMatches(t).length;
  if (digits > 2 || letters < 3 * digits) return false;
  if (_moneyRe.hasMatch(t) || _dateRe.hasMatch(t)) return false;
  // A value has a run of digits at its edge ("POL 1234", "12 Lakh").
  if (RegExp(r'^\d|\d$').hasMatch(t)) return false;
  return true;
}

/// A rule under a header ("-----", "=== ===", "|---|").
final _ruleLineRe = RegExp(r'^\s*[\-=_+|:~]{3,}[\-=_+|:~\s]*$');

/// The cells of a plain text table row: text split by tabs or by runs of
/// two or more spaces, each with where it starts and ends on the line.
List<({int start, int end, String text})> _columnCells(String line) {
  final out = <({int start, int end, String text})>[];
  if (line.contains('\t')) {
    var at = 0;
    for (final part in line.split('\t')) {
      final t = part.trim();
      if (t.isNotEmpty) out.add((start: at, end: at + part.length, text: t));
      at += part.length + 1;
    }
    return out;
  }
  for (final m in RegExp(r'\S+(?: \S+)*').allMatches(line)) {
    out.add((start: m.start, end: m.end, text: m[0]!));
  }
  return out;
}

/// The value cells of [row] lined up under the header [header]: each cell
/// goes to the column it overlaps most, so a missing value leaves its
/// column empty and a value split by a wide gap stays in one column.
List<String> _alignRow(
  List<({int start, int end, String text})> header,
  List<({int start, int end, String text})> row,
  bool tabs,
) {
  final n = header.length;
  if (row.length == n) return [for (final c in row) c.text];
  if (tabs) return const [];
  final cols = List<List<String>>.generate(n, (_) => []);
  for (final c in row) {
    var best = -1;
    var bestOverlap = -1;
    for (var k = 0; k < n; k++) {
      final lo = header[k].start;
      final hi = k + 1 < n ? header[k + 1].start : 1 << 20;
      final ov = (c.end < hi ? c.end : hi) - (c.start > lo ? c.start : lo);
      if (ov > bestOverlap) {
        best = k;
        bestOverlap = ov;
      }
    }
    // A cell that starts before the first column still belongs to it.
    if (bestOverlap <= 0) best = c.start < header.first.start ? 0 : best;
    cols[best].add(c.text);
  }
  return [for (final c in cols) c.join(' ')];
}

/// Turns plain text tables into "label: value" lines: a header row of
/// three or more column names (cells split by tabs or wide gaps),
/// optionally a rule, then rows of values lined up under it; and a lone
/// "Label      value" row split by a wide gap.
List<String> _flattenColumnTables(List<String> raw) {
  final out = <String>[];
  var i = 0;
  while (i < raw.length) {
    final l = raw[i];
    // A row of a table drawn with bars is the pipe table reader's.
    final lt = l.trim();
    if (lt.startsWith('|') && lt.indexOf('|', 1) > 0) {
      out.add(l);
      i++;
      continue;
    }
    final tabs = l.contains('\t');
    final head = _columnCells(l);
    // Two column names make a header only over a row whose first value
    // reads as one ("Claim No    Policy No" over "CL-123    P-456").
    bool twoColHeader() {
      if (head.length != 2) return false;
      var k = i + 1;
      while (k < raw.length && _ruleLineRe.hasMatch(raw[k])) {
        k++;
      }
      if (k >= raw.length || raw[k].contains('\t') != tabs) return false;
      final v = _columnCells(raw[k]);
      return v.length == 2 &&
          _digitRe.hasMatch(v.first.text) &&
          !_headerCellish(v.first.text) &&
          !raw[k].contains(':');
    }

    if ((head.length >= 3 || twoColHeader()) &&
        !l.contains(':') &&
        head.every((c) => _headerCellish(c.text))) {
      var j = i + 1;
      while (j < raw.length && _ruleLineRe.hasMatch(raw[j])) {
        j++;
      }
      final rows = <List<String>>[];
      while (j < raw.length && raw[j].trim().isNotEmpty) {
        if (_ruleLineRe.hasMatch(raw[j])) {
          j++;
          continue;
        }
        final cells = _columnCells(raw[j]);
        if (cells.length < 2 || (raw[j].contains('\t') != tabs)) break;
        final row = _alignRow(head, cells, tabs);
        final filled = row.where((c) => c.isNotEmpty).toList();
        if (row.isEmpty ||
            filled.length * 2 < head.length ||
            filled.where(_digitRe.hasMatch).isEmpty) {
          break;
        }
        rows.add(row);
        j++;
      }
      if (rows.isNotEmpty) {
        final prev = [
          for (final o in out.reversed)
            if (o.trim().isNotEmpty) o,
        ];
        final heading = prev.take(2).toList().reversed.join(' ');
        out.addAll(
          _tableRowsToLines([
            [for (final c in head) c.text],
            ...rows,
          ], heading),
        );
        i = j;
        continue;
      }
    }
    // "Policy No: 123      Due date: 05/03/2027": pairs side by side.
    if (head.length >= 2 &&
        head.every(
          (c) =>
              RegExp(r'^[A-Za-z\u0600-\u06ff][^:]{1,40}(:-|:|=)\s*\S')
                  .hasMatch(c.text),
        )) {
      out.addAll([for (final c in head) c.text]);
      i++;
      continue;
    }
    // "Policy Type   Prime Savings Plan      Amount Payable   Rs.4,792":
    // a PDF's two columns of label and value pairs side by side (#752).
    // Each pair is read as "label: value" when every label reads as one
    // and a value is a figure, a date or a reference.
    if ((head.length == 4 || head.length == 6) &&
        !l.contains(':') &&
        _sideBySidePairs(head)) {
      for (var k = 0; k < head.length; k += 2) {
        out.add('${head[k].text}: ${head[k + 1].text}');
      }
      i++;
      continue;
    }
    // "Policy No      12345": a label and its value split by a wide gap.
    if (head.length == 2 &&
        !tabs &&
        !l.contains(':') &&
        head[1].start - head[0].end >= 3) {
      final label = head[0].text;
      if (label.length <= 40 &&
          RegExp(r'^[A-Za-z\u0600-\u06ff]').hasMatch(label) &&
          !RegExp(r'[.!?,;]$').hasMatch(label) &&
          !_digitRe.hasMatch(label) &&
          label.split(' ').length <= 6) {
        out.add('$label: ${head[1].text}');
        i++;
        continue;
      }
    }
    out.add(l);
    i++;
  }
  return out;
}

bool _pairLabel(String label) =>
    label.length <= 32 &&
    RegExp(r'^[A-Za-z\u0600-\u06ff]').hasMatch(label) &&
    !RegExp(r'[.!?,;]$').hasMatch(label) &&
    !_digitRe.hasMatch(label) &&
    label.split(' ').length <= 4;

/// Cells that alternate label and value, at least one value a figure, a
/// date or a reference, and each pair set apart from the next by a wider
/// gap than lies inside it.
bool _sideBySidePairs(List<({int start, int end, String text})> cells) {
  var valueSeen = false;
  for (var k = 0; k < cells.length; k += 2) {
    if (!_pairLabel(cells[k].text)) return false;
    final v = cells[k + 1].text;
    if (_digitRe.hasMatch(v) && !_headerCellish(v)) valueSeen = true;
    if (k > 0 &&
        cells[k].start - cells[k - 1].end <
            cells[k - 1].start - cells[k - 2].end) {
      return false;
    }
  }
  return valueSeen;
}

final _fwdMarkRe = RegExp(
  r'^-*\s*(begin forwarded message|forwarded message|original message)\s*:?\s*-*$',
  caseSensitive: false,
);
final _fwdHeaderRe = RegExp(
  r'^(from|sent|date|to|cc|subject)\s*:\s*(.*)$',
  caseSensitive: false,
);

/// For a forwarded mail: its own sender, and its lines without the
/// forward header. [index] maps each kept line's old index to its new one.
({List<String> lines, String? from, Map<int, int> index}) _unforward(
  List<String> lines,
) {
  final mark = lines.indexWhere(_fwdMarkRe.hasMatch);
  final index = {for (var i = 0; i < lines.length; i++) i: i};
  if (mark < 0 || mark > 30) return (lines: lines, from: null, index: index);
  String? sender;
  final drop = <int>{mark};
  final keep = <String>[];
  for (var i = mark + 1; i < lines.length && i <= mark + 8; i++) {
    final h = _fwdHeaderRe.firstMatch(lines[i]);
    if (h == null) break;
    drop.add(i);
    final field = h.group(1)!.toLowerCase();
    if (field == 'from') sender ??= h.group(2);
    if (field == 'subject' && h.group(2)!.trim().isNotEmpty) {
      keep.add(h.group(2)!.trim());
    }
  }
  if (sender == null || !sender.contains('@')) {
    return (lines: lines, from: null, index: index);
  }
  final out = <String>[...keep];
  final map = <int, int>{};
  for (var i = 0; i < lines.length; i++) {
    if (drop.contains(i)) continue;
    map[i] = out.length;
    out.add(lines[i]);
  }
  return (lines: out, from: sender, index: map);
}

final _insuranceContextRe = RegExp(
  r'insur|takaful|assurance|policy ?holder|premium|sum (insured|assured)|'
  r'\bclaim|mediclaim|تأمين|تكافل|وثيقة',
);

/// A bank deposit's own words (#752): an Islamic deposit (Murabaha,
/// Wakala, Mudaraba, Tawarruq), a term, fixed or investment deposit, or a
/// deposit's profit rate.
final _bankDepositRe = RegExp(
  r'\b(murabah?ah?|wakalah?|mudarabah?|tawarruq|qard)\b|'
  r'\b(fixed|term|time|investment|wakala|murabaha|mudaraba)\s+deposits?\b|'
  r'\b(indicative |expected |anticipated )?profit rate\b|'
  r'\b(indicative|expected|anticipated) profit\b|وديعة|مرابحة|وكالة',
);

/// Words that put a deposit mail back under insurance: takaful, insurance,
/// assurance, a policy, a cover, a premium or a sum insured.
final _coverNamedRe = RegExp(
  r'takaful|insur|assuranc|\bpolic(y|ies)\b|\bcover(age)?\b|\bpremiums?\b|'
  r'sum (insured|assured)|تأمين|تكافل|وثيقة',
);

final _ignoreLineRe = RegExp(
  r'(if|in case) (you have )?(already )?(paid|renewed|made the payment)|'
  r'please (ignore|disregard)|kindly (ignore|disregard)|ignore this (mail|email|message|reminder)',
);

// ---- senders -------------------------------------------------------------------

const _indianBankDomains = [
  'hdfcbank.net',
  'hdfcbank.com',
  'icicibank.com',
  'sbi.co.in',
  'onlinesbi.com',
  'sbicard.com',
  'axisbank.com',
  'kotak.com',
  'yesbank.in',
  'idfcfirstbank.com',
  'indusind.com',
  'aubank.in',
  'federalbank.co.in',
  'rblbank.com',
  'bankofbaroda.com',
  'pnb.co.in',
  'canarabank.com',
  'unionbankofindia.co.in',
  'americanexpress.com',
  'aexp.com',
  'enbd.com',
  'ajman.bank',
];

String _domainOf(String from) {
  final at = from.lastIndexOf('@');
  if (at < 0) return '';
  return from
      .substring(at + 1)
      .split('>')
      .first
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9.\-]'), '');
}

/// A bank's own text message about a debit or credit on the person's
/// account, signed by the bank (#741): "Rs 15,654.46 has been debited
/// from your A/c XX9060 ... towards premium payment to STAR HEALTH
/// INSURANCE ... -ICICI Bank". Its header ("VK-ICICI") may look like an
/// insurer of the same group; the payee it names is the insurer.
bool _bankDebitSms(String from, String body) {
  if (_domainOf(from).isNotEmpty || !_smsHeaderRe.hasMatch(from)) return false;
  final t = body.toLowerCase();
  return RegExp(
        r'\b(a/c|acct|account|card)\b[^.\n]{0,40}\b(debited|credited|charged)\b|'
        r'\b(debited|credited|charged|deducted)\b[^.\n]{0,20}\b(from|to|on|in) (your )?(a/c|acct|account|card)\b',
      ).hasMatch(t) &&
      RegExp(r'[\-\s]\s*([a-z]+ ){0,3}bank( ltd| limited)?\.?\s*$')
          .hasMatch(t.trim());
}

bool _isBankSender(String from) {
  if (institutions.fromEmailAddress(from) != null) return true;
  final d = _domainOf(from);
  if (d.isEmpty) return false;
  for (final b in _indianBankDomains) {
    if (d == b || d.endsWith('.$b')) return true;
  }
  return false;
}

// ---- insurers ------------------------------------------------------------------

class _Insurer {
  const _Insurer(this.name, this.aliases, this.domains, [this.defaultKind]);
  final String name;

  /// Lower-case names as they appear in text (matched on word edges).
  final List<String> aliases;

  /// Tokens found in the sender's domain.
  final List<String> domains;
  final PolicyKind? defaultKind;
}

const _insurers = <_Insurer>[
  // UAE
  _Insurer(
    'Daman',
    ['daman', 'national health insurance company'],
    ['damanhealth', 'daman'],
    PolicyKind.health,
  ),
  _Insurer('GIG Gulf', ['gig gulf', 'axa gulf'], ['gig-gulf', 'giggulf']),
  _Insurer('AXA', ['axa insurance', 'axa'], ['axa-gulf', 'axa']),
  _Insurer(
    'Orient Insurance',
    // "Claim R1 on Orient policy HC-1" (#761): the brand alone.
    ['orient insurance', 'orient'],
    ['orientinsurance', 'orient-insurance', 'orientuae'],
  ),
  _Insurer('Sukoon', ['sukoon', 'oman insurance'], ['sukoon', 'tameen']),
  _Insurer('ADNIC', ['adnic', 'abu dhabi national insurance'], ['adnic']),
  _Insurer(
    'Abu Dhabi National Takaful',
    ['abu dhabi national takaful'],
    ['takaful.ae', 'adntc'],
  ),
  _Insurer('Salama', ['salama', 'islamic arab insurance'], ['salama']),
  _Insurer('Takaful Emarat', ['takaful emarat'], ['takafulemarat']),
  _Insurer(
    'Dubai Insurance',
    ['dubai insurance'],
    ['dubins', 'dubaiinsurance'],
  ),
  _Insurer(
    'Dubai National Insurance',
    ['dubai national insurance', 'dnirc'],
    ['dnirc'],
  ),
  _Insurer('Al Sagr', ['al sagr', 'alsagr'], ['alsagr']),
  _Insurer('Watania', ['watania'], ['watania']),
  _Insurer('Tokio Marine', ['tokio marine'], ['tokiomarine']),
  _Insurer('Union Insurance', ['union insurance'], ['unioninsurance']),
  _Insurer('Al Ain Ahlia', ['al ain ahlia'], ['alainahlia', 'alaininsurance']),
  _Insurer('Emirates Insurance', ['emirates insurance'], ['eminsco']),
  _Insurer('Fidelity United', ['fidelity united'], ['fidelityunited']),
  _Insurer('Liva', ['liva insurance', 'liva'], ['livainsurance', 'liva']),
  _Insurer(
    'RSA',
    ['rsa insurance', 'royal & sun alliance', 'rsa'],
    ['rsadirect'],
  ),
  _Insurer('Noor Takaful', ['noor takaful'], ['noortakaful']),
  _Insurer('Methaq Takaful', ['methaq takaful', 'methaq'], ['methaq']),
  _Insurer('Cigna', ['cigna'], ['cigna'], PolicyKind.health),
  _Insurer('Bupa', ['bupa global', 'bupa'], ['bupa'], PolicyKind.health),
  _Insurer('MetLife', ['metlife'], ['metlife'], PolicyKind.lifeTerm),
  // Zurich's international life company (Dubai), not Zurich's general
  // insurer: its full name wins over the shared prefix (#696).
  _Insurer(
    'Zurich International Life',
    ['zurich international life', 'zurich international', 'zurich intl'],
    [
      'zurich-intl',
      'zurichintl',
      'zurichinternational',
      'zurich-international',
    ],
  ),
  _Insurer('Zurich', ['zurich'], ['zurich']),
  _Insurer(
    'Allianz Care',
    ['allianz care'],
    ['allianzcare'],
    PolicyKind.health,
  ),
  _Insurer('NEXtCARE', ['nextcare'], ['nextcare'], PolicyKind.health),
  _Insurer(
    'Al Wathba',
    [
      'al wathba national insurance',
      'al wathba insurance',
      'al wathba',
      'awnic',
    ],
    ['awnic', 'alwathba'],
  ),
  // The brand it prints today: "QIC Insurance" (#745).
  _Insurer(
    'QIC Insurance',
    ['qatar insurance', 'qic'],
    ['qic', 'qatarinsurance'],
  ),
  _Insurer(
    'Al Buhaira',
    ['al buhaira national insurance', 'al buhaira'],
    ['albuhaira'],
  ),
  _Insurer('Insurance House', ['insurance house'], ['insurancehouse']),
  _Insurer(
    'RAK Insurance',
    ['ras al khaimah national insurance', 'rak insurance'],
    ['rakinsurance'],
  ),
  _Insurer(
    'Sharjah Insurance',
    ['sharjah insurance'],
    ['shjins', 'sharjahinsurance'],
  ),
  _Insurer(
    'Al Fujairah National Insurance',
    ['al fujairah national insurance', 'afnic'],
    ['afnic'],
  ),
  _Insurer('Arabia Insurance', ['arabia insurance'], ['arabiainsurance']),
  _Insurer(
    'Dubai Islamic Insurance',
    ['dubai islamic insurance', 'aman insurance'],
    ['aman-diir', 'amanins'],
  ),
  _Insurer(
    'National General Insurance',
    ['national general insurance', 'ngi'],
    ['ngi.ae'],
  ),
  _Insurer('Adamjee Insurance', ['adamjee insurance'], ['adamjee']),
  _Insurer('Al Khazna', ['al khazna insurance'], ['alkhazna']),
  _Insurer(
    'Friends Provident International',
    ['friends provident international', 'friends provident'],
    ['fpinternational', 'fpiom'],
  ),
  _Insurer('Hayah Insurance', ['hayah insurance', 'hayah'], ['hayah']),
  _Insurer(
    'Aetna International',
    ['aetna international', 'aetna'],
    ['aetnainternational', 'aetna'],
    PolicyKind.health,
  ),
  _Insurer(
    'Now Health International',
    ['now health international', 'now health'],
    ['now-health', 'nowhealth'],
    PolicyKind.health,
  ),
  _Insurer(
    'William Russell',
    ['william russell'],
    ['william-russell', 'williamrussell'],
    PolicyKind.health,
  ),
  // India
  _Insurer(
    'LIC',
    ['life insurance corporation of india', 'lic of india', 'lic'],
    ['licindia'],
    PolicyKind.lifeSavings,
  ),
  _Insurer('HDFC Life', ['hdfc life'], ['hdfclife']),
  _Insurer('HDFC ERGO', ['hdfc ergo'], ['hdfcergo']),
  _Insurer(
    'ICICI Prudential Life',
    ['icici prudential life', 'icici prudential', 'icici pru'],
    ['iciciprulife', 'icicipru'],
  ),
  _Insurer('ICICI Lombard', ['icici lombard'], ['icicilombard']),
  _Insurer('SBI Life', ['sbi life'], ['sbilife']),
  _Insurer('SBI General', ['sbi general'], ['sbigeneral']),
  _Insurer(
    'Axis Max Life',
    ['axis max life', 'max life'],
    ['axismaxlife', 'maxlifeinsurance', 'maxlife'],
  ),
  // Bajaj Allianz Life now trades as Bajaj Life (#749).
  _Insurer(
    'Bajaj Allianz Life',
    ['bajaj allianz life', 'bajaj life'],
    ['bajajallianzlife', 'bajajlife'],
  ),
  _Insurer(
    'Bajaj Allianz',
    ['bajaj allianz general', 'bajaj allianz', 'bajaj general'],
    ['bajajallianz', 'bajajgeneral'],
  ),
  _Insurer('Tata AIA', ['tata aia'], ['tataaia']),
  _Insurer('Tata AIG', ['tata aig'], ['tataaig']),
  _Insurer('Star Health', ['star health'], ['starhealth'], PolicyKind.health),
  _Insurer(
    'Niva Bupa',
    ['niva bupa', 'max bupa'],
    ['nivabupa', 'maxbupa'],
    PolicyKind.health,
  ),
  _Insurer(
    'Care Health',
    ['care health', 'religare health'],
    ['careinsurance', 'carehealth', 'religarehealth'],
    PolicyKind.health,
  ),
  _Insurer(
    'Aditya Birla Health',
    ['aditya birla health'],
    ['adityabirlahealth', 'abhicl'],
    PolicyKind.health,
  ),
  _Insurer(
    'Aditya Birla Sun Life Insurance',
    // "ABSLI", its own short name (#749).
    ['aditya birla sun life', 'absli'],
    ['adityabirlasunlife', 'abslife'],
  ),
  _Insurer('New India Assurance', ['new india assurance'], ['newindia']),
  _Insurer(
    'United India Insurance',
    ['united india insurance', 'united india'],
    ['uiic'],
  ),
  _Insurer('Oriental Insurance', ['oriental insurance'], ['orientalinsurance']),
  _Insurer(
    'National Insurance',
    ['national insurance company', 'national insurance'],
    ['nationalinsurance', 'nic.co.in'],
  ),
  _Insurer('Kotak Life', ['kotak life', 'kotak mahindra life'], ['kotaklife']),
  _Insurer('Kotak General', ['kotak general'], ['kotakgeneral']),
  // Kotak General's name since 2024 (#688); not Zurich International.
  _Insurer('Zurich Kotak', ['zurich kotak'], ['zurichkotak']),
  _Insurer('PNB MetLife', ['pnb metlife'], ['pnbmetlife']),
  _Insurer('Reliance General', ['reliance general'], ['reliancegeneral']),
  _Insurer(
    'Digit',
    ['go digit', 'digit insurance', 'digit general'],
    ['godigit'],
  ),
  _Insurer('Acko', ['acko'], ['acko']),
  _Insurer(
    'ManipalCigna',
    ['manipalcigna', 'manipal cigna'],
    ['manipalcigna'],
    PolicyKind.health,
  ),
  _Insurer('Royal Sundaram', ['royal sundaram'], ['royalsundaram']),
  _Insurer('IFFCO Tokio', ['iffco tokio', 'iffco-tokio'], ['iffcotokio']),
  _Insurer('Future Generali', ['future generali'], ['futuregenerali']),
  _Insurer(
    'Bharti AXA Life',
    ['bharti axa life', 'bharti axa'],
    ['bharti-axalife', 'bhartiaxa'],
  ),
  _Insurer(
    'Canara HSBC Life',
    ['canara hsbc life', 'canara hsbc'],
    ['canarahsbclife'],
  ),
  _Insurer('Chola MS', ['chola ms', 'cholamandalam ms'], ['cholams']),
  _Insurer(
    'Edelweiss Life',
    ['edelweiss tokio life', 'edelweiss life'],
    ['edelweisslife', 'edelweisstokio'],
  ),
  _Insurer('Zuno', ['zuno general', 'zuno'], ['hizuno']),
  _Insurer('Universal Sompo', ['universal sompo'], ['universalsompo']),
  _Insurer(
    'Liberty General',
    ['liberty general', 'liberty videocon'],
    ['libertyinsurance', 'libertygeneral'],
  ),
  _Insurer('Magma HDI', ['magma hdi', 'magma general'], ['magmahdi']),
  _Insurer('Shriram General', ['shriram general'], ['shriramgi']),
  _Insurer(
    'Galaxy Health',
    ['galaxy health'],
    ['galaxyhealth'],
    PolicyKind.health,
  ),
  _Insurer('Aegon Life', ['aegon life'], ['aegonlife']),
  _Insurer('Shriram Life', ['shriram life'], ['shriramlife']),
  _Insurer('IndiaFirst Life', ['indiafirst life'], ['indiafirstlife']),
  _Insurer(
    'Star Union Dai-ichi',
    ['star union dai-ichi', 'sud life'],
    ['sudlife'],
  ),
  _Insurer('Ageas Federal Life', ['ageas federal'], ['ageasfederal']),
  _Insurer('Bandhan Life', ['bandhan life'], ['bandhanlife']),
  _Insurer('Pramerica Life', ['pramerica life'], ['pramericalife']),
  _Insurer('Navi General', ['navi general'], ['navi.com', 'naviinsurance']),
];

/// Brokers and aggregators: they send for an insurer, never are one.
const _brokerDomains = [
  'policybazaar',
  'insurancemarket',
  'yallacompare',
  'coverfox',
  'turtlemint',
  'renewbuy',
  'insurancedekho',
  'policyx',
  'souqalmal',
];

final _aliasIndex = () {
  final out = <(String, _Insurer)>[
    for (final i in _insurers)
      for (final a in i.aliases) (a, i),
  ];
  out.sort((a, b) => b.$1.length.compareTo(a.$1.length));
  return out;
}();

bool _knownInsurer(String name) => _insurers.any((i) => i.name == name);

_Insurer? _byName(String name) =>
    _insurers.where((i) => i.name == name).firstOrNull;

/// The insurer named in [text] at the earliest position, longest name
/// first at that position.
_Insurer? _insurerInText(String text, {bool skipTpa = false}) {
  // A name wrapped over two lines ("..., Oriental" / "Insurance") is still
  // the name (#688).
  // A PDF's doubled spaces ("The Oriental  Insurance Company") too (#696).
  final t = text
      .toLowerCase()
      .replaceAll(RegExp(r'[ \t]*\n[ \t]*'), ' ')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  _Insurer? best;
  var bestAt = 1 << 30;
  var bestLen = 0;
  for (final (alias, ins) in _aliasIndex) {
    if (skipTpa && _tpaNames.contains(ins.name)) continue;
    final m = RegExp('(?<![a-z0-9])${RegExp.escape(alias)}(?![a-z0-9])')
        .firstMatch(t);
    if (m == null) continue;
    if (m.start < bestAt || (m.start == bestAt && alias.length > bestLen)) {
      best = ins;
      bestAt = m.start;
      bestLen = alias.length;
    }
  }
  return best;
}

/// Nothing but a table's column headings ("Plan  Premium", "Product |
/// Sum Insured | Price").
final _columnHeadingRe = RegExp(
  r'^(?:[\s|:\-/]*(?:plans?|premiums?|products?|cover(?:age)?|sum (?:insured|assured)|price|amount|idv|'
  r'policy|type|name|details|benefits?|features?|ratings?|claim(?:s)? (?:ratio|settlement)|annual|total|'
  r'network|hospitals?|garages?|deductible|excess|co-?pay|tenure|term|add-?ons?|quote|rs\.?|inr|aed|\(.{1,8}\)))+[\s|:\-/]*$',
  caseSensitive: false,
);

final _insurerLabelRe = RegExp(
  r'^[\-•*►▪·]*\s*(?:insurer|insurance company|insurer name|underwritten by|insured with|issued by)\s*(?::-|[:\-=])?\s*(.*)$',
  caseSensitive: false,
);

final _genericInsurerRe = RegExp(
  r"\b((?:[A-Z][A-Za-z&'\-]+[ \t]+){1,3}(?:General[ \t]+|Life[ \t]+|Health[ \t]+)?(?:Insurance|Takaful|Assurance))(?:[ \t]+(?:Company|Co\.?|Limited|Ltd\.?|PJSC|P\.?S\.?C\.?))?\b",
);

/// Sender domains shared by a group's insurers (a life and a health arm):
/// the mail's own words say which one, else the group's name.
const _groupDomains = {'adityabirlacapital': 'Aditya Birla Capital'};

/// An Indian text message's sender header: "VK-GODIGT", "JK-LICIND",
/// "AD-LICIND-S".
final _smsHeaderRe = RegExp(
  // A UAE sender ID stands bare, with no operator prefix ("QIC",
  // "CHLIFE", "AlSagr", #749).
  r'^\s*(?:[A-Z]{2}-([A-Z0-9]{4,9})(?:-[A-Z])?|([A-Z][A-Z0-9]{2,10}))\s*$',
  caseSensitive: false,
);

/// The code of a text message's sender header: "SBILIF" in "VM-SBILIF",
/// "CHLIFE" for a bare UAE sender ID.
String? _smsHeaderCode(String from) {
  final h = _smsHeaderRe.firstMatch(from);
  return h == null ? null : (h.group(1) ?? h.group(2));
}

/// True when the sender header's code is the domain token [d] cut to fit
/// (#715): "LICIND" is "licindia" cut short and "GODIGT" is "godigit"
/// without a vowel. Only vowels may be left out before the code's last
/// letter, so "ICICIB" (a bank's header) is not "icicilombard".
bool _headerFits(String code, String d) {
  if (code.length < 5 || d.length < code.length || code[0] != d[0]) {
    return false;
  }
  var j = 0;
  for (var k = 0; k < code.length; k++) {
    while (j < d.length && d[j] != code[k]) {
      if (!'aeiou'.contains(d[j])) return false;
      j++;
    }
    if (j >= d.length) return false;
    j++;
  }
  return true;
}

/// Every known insurer a text message's sender header fits, the exact
/// code first: "VM-TATAAI" fits both Tata AIA and Tata AIG (#745).
List<_Insurer> _headerInsurers(String from, {bool exactOnly = false}) {
  final raw = _smsHeaderCode(from);
  if (raw == null || _domainOf(from).isNotEmpty) return const [];
  final code = raw.toLowerCase();
  final exact = <_Insurer>[];
  final fits = <_Insurer>[];
  for (final i in _insurers) {
    for (final d in i.domains) {
      if (d.contains('.')) continue;
      final t = d.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (t == code) {
        if (!exact.contains(i)) exact.add(i);
      } else if (_headerFits(code, t)) {
        if (!fits.contains(i)) fits.add(i);
      }
    }
  }
  if (exactOnly) return exact;
  // A code cut from a word every insurer uses ("INSURA", "TAKAFU",
  // "GENERA", #749) fits many insurers and names none.
  if (exact.isEmpty &&
      RegExp(r'^(insur|takaf|assur|gener|healt|lifei|medic|motor|secur|prote)')
          .hasMatch(code)) {
    return const [];
  }
  return [
    ...exact,
    for (final i in fits)
      if (!exact.contains(i)) i,
  ];
}

/// The known insurer the sender's own domain belongs to, never a broker's.
_Insurer? _insurerBySender(String from) {
  // A WhatsApp business message relayed by mail (#760): "Orient Insurance
  // via WhatsApp <whatsapp-noreply@...>". The business's verified name is
  // the sender; the relay's address says nothing.
  if (RegExp(r'whats\s?app', caseSensitive: false).hasMatch(from)) {
    final name = from
        .split('<')
        .first
        .replaceAll(
          RegExp(
            r'\b(via|on|from|through)\s+whats\s?app\b.*|\(?whats\s?app( business)?\)?|✓',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll('"', ' ')
        .trim();
    final byName = name.isEmpty ? null : _insurerInText(name);
    if (byName != null) return byName;
  }
  final domain = _domainOf(from);
  if (domain.isEmpty) {
    // A text message from the insurer's own header (#715).
    final byHeader = _headerInsurers(from).firstOrNull;
    if (byHeader != null) return byHeader;
    // A WhatsApp business message or a chat app shows the business's
    // verified name, not an address (#749): "Niva Bupa ✓ <WhatsApp
    // Business>", "Tata AIG (WhatsApp Business) <+91 79271 43646>".
    final name = from
        .split('<')
        .first
        .replaceAll(RegExp(r'\([^)]*\)'), ' ')
        .trim();
    if (name.isEmpty) return null;
    return _insurerInText(name);
  }
  if (_brokerDomains.any(domain.contains)) return null;
  // Longest token first, so "bajajallianzlife" beats "bajajallianz"; a
  // token that starts a part of the domain beats one inside it, so
  // "nextcarehealth" is NEXtCARE's, not Care Health's (#680).
  _Insurer? hit;
  var hitRank = 0;
  for (final i in _insurers) {
    for (final d in i.domains) {
      var rank = 0;
      if (d.contains('.')) {
        if (domain == d || domain.endsWith('.$d')) rank = 1000 + d.length;
      } else {
        for (final part in domain.split('.')) {
          final at = part.indexOf(d);
          if (at < 0) continue;
          final r = (at == 0 ? 1000 : 0) + d.length;
          if (r > rank) rank = r;
        }
      }
      if (rank > hitRank) {
        hit = i;
        hitRank = rank;
      }
    }
  }
  return hit;
}

/// The insurer of a policy a bank sold or arranged and writes about
/// (#688): "your home insurance arranged through Emirates NBD and
/// underwritten by Orient Insurance PJSC", "Insurer: Oman Insurance
/// Company (now Sukoon Insurance PJSC)", or a bank address whose sender
/// name is the group's insurer ("Kotak Life"). Only with the policy's own
/// number: a bank's offer, statement or card benefit names an insurer too,
/// but no policy of the person's.
String? _bankSoldInsurer(String sender, List<String> lines, String? ownRef) {
  if (ownRef == null) return null;
  final lt = sender.indexOf('<');
  final display = lt > 0 ? sender.substring(0, lt).replaceAll('"', '') : '';
  final byName = _insurerInText(display);
  if (byName != null) return byName.name;
  final text = lines.join('\n');
  final soldRe = RegExp(
    r'\bunderwritten by\b|(?<![^\n])\s*(insurer|insurance company|insurance provider|underwriter)( name)?\s*(:-|[:=\-])|'
    r'\b(corporate|insurance) agent (of|for)\b|\binsured (with|by)\b|'
    // A notice that names the insurer inside a sentence (#752): "The
    // insurance company is Axis Max Life."
    r'\b(insurer|insurance company|insurance partner|insurance provider|underwriter)( name)?'
    r'( (for|of) (this|your|the) (policy|plan|cover))? (is|was)\b|'
    // "This policy was issued by HDFC Life."
    r'\b(policy|plan|cover)\b[^.\n]{0,30}?\b(issued|underwritten|provided) by\b',
    caseSensitive: false,
  );
  final m = soldRe.firstMatch(text);
  if (m == null) return _billerInsurer(lines);
  // The insurer the selling clause names, else the first one named.
  final after = text.substring(m.start);
  final named =
      _insurerInText(after.split('\n').take(2).join('\n')) ??
      _insurerInText(text);
  return named?.name;
}

/// A payment made: a debit, a card spend, a UPI AutoPay or mandate run, or
/// a gateway's "payment ... successful" (#740).
final _payDoneRe = RegExp(
  r'\b(debited|deducted|charged|spent|paid|sent)\b|'
  r'\b(payment|transaction|txn|transfer|remittance)\b(?:[^.\n]|(?<=\d)\.(?=\d)){0,120}?\b(was |is |has been )?(successful|successfully|completed|done|received)\b|'
  // A transaction alert's table: "Type: Debit" (#740).
  r'(?<![^\n])\s*(transaction |txn )?type\s*(:-|[:=\-])\s*(debit|dr)\b|'
  r'\bautopay\b[^\n]{0,120}?\b(executed|successful|processed|completed)\b|'
  r'\bmandate\b[^\n]{0,120}?\bexecuted\b',
  caseSensitive: false,
);

/// A payment that did not happen, is still to happen, came back, or only
/// set a mandate up.
final _payNotDoneRe = RegExp(
  r'\b(will be|to be|would be|shall be|will have|would have|shall have|scheduled|upcoming|due (on|date|by)|failed|unsuccessful|declined|'
  r'reversed|reversal|refund\w*|bounced|returned|insufficient|not been|could not|cancel\w*|registered|'
  r'created|set up|setup|pending|cashback|credited|quote|offer|'
  // "Dependant premium is ₹10,021 per member per year, deducted from
  // payroll" (#740): a rule for what is taken, not a payment made.
  r'per (member|person|employee|head|month|year|annum|day|week)|enrol\w*|payroll|salary|every (month|year))\b',
  caseSensitive: false,
);

/// The known insurer a completed payment's own line names as its payee or
/// in its note (#740): a bank's debit alert ("debited for Rs.2,894.00 by
/// ECS/NACH (ICICI LOMBARD PREM 4016/...)"), a UPI AutoPay run ("AutoPay
/// mandate for Life Insurance Corporation of India executed
/// successfully"), or a gateway's receipt ("Your payment of ₹21,925 to
/// Axis Max Life Insurance Limited was successful"). The line must say the
/// money went, and say nothing of a failure, a refund, a credit, a due
/// date or an offer: a card statement's rows and a bank's cross sell
/// name insurers too.
/// India's government insurance schemes, whose yearly premium a bank
/// debits as the scheme's "enrolment" or "renewal" (#749): "Rs 436.00
/// debited ... towards PMJJBY enrolment, insurer Life Insurance
/// Corporation of India".
final _schemeDebitRe = RegExp(
  r'\b(pmjjby|pmsby|pm-?jjby|pm-?sby|pradhan mantri (jeevan jyoti|suraksha) bima yojana)\b\s*(enrol\w*|renewal|premium|auto[- ]?renewal)?',
  caseSensitive: false,
);

_Insurer? _insurerPayee(List<String> lines) {
  for (var l in lines) {
    l = l.replaceAll(_schemeDebitRe, 'scheme premium');
    if (!_payDoneRe.hasMatch(l) || _payNotDoneRe.hasMatch(l)) continue;
    if (!_moneyRe.hasMatch(l)) continue;
    if (_promoCues.any((r) => r.hasMatch(l.toLowerCase()))) continue;
    final ins = _insurerInText(l) ?? _insurerByToken(l);
    if (ins != null) return ins;
  }
  // A gateway's receipt laid out as cards (#749): "Payment Successful" /
  // "Rs.32,701.00/-" / "Paid to IFFCO-Tokio General Insurance Co. Ltd.",
  // the figure alone on its line and the payee on one of the two lines
  // under it, in plain text and HTML alike. Some line must say the
  // payment went through.
  if (lines.any((l) => _payDoneRe.hasMatch(l) && !_payNotDoneRe.hasMatch(l))) {
    for (var i = 0; i < lines.length; i++) {
      final mm = _moneyRe.firstMatch(lines[i]);
      if (mm == null ||
          RegExp(r'[A-Za-z0-9]').hasMatch(
            lines[i].replaceRange(mm.start, mm.end, '').replaceAll('/-', ''),
          )) {
        continue;
      }
      for (var j = i + 1; j <= i + 2 && j < lines.length; j++) {
        final m = RegExp(
          r'^\W*(paid|payment|sent|transferred|remitted) (to|towards)\b(.{2,90})$',
          caseSensitive: false,
        ).firstMatch(lines[j]);
        if (m == null) continue;
        if (_payNotDoneRe.hasMatch(lines[j])) break;
        final ins = _insurerInText(m.group(3)!) ?? _insurerByToken(m.group(3)!);
        if (ins != null) return ins;
      }
    }
  }
  // A transaction alert laid out as a table (#740): "Amount: INR 2,250.00"
  // / "Type: Debit" / "Description: NACH/SBILIFE PREM/77120933". The
  // insurer stands in the payee or note field, the debit and the sum on
  // lines of their own; nothing in the mail says it failed, is still to
  // come or came back.
  if (lines.any((l) => _payDoneRe.hasMatch(l) && !_payNotDoneRe.hasMatch(l)) &&
      lines.any(_moneyRe.hasMatch) &&
      !lines.any(_payNotDoneRe.hasMatch)) {
    for (final l in lines) {
      final m = _payNoteFieldRe.firstMatch(l);
      if (m == null) continue;
      final v = m.group(1)!;
      final ins = _insurerInText(v) ?? _insurerByToken(v);
      if (ins != null) return ins;
    }
  }
  return null;
}

/// A transaction's payee or note field.
final _payNoteFieldRe = RegExp(
  r'^[\-•*►▪·\s]*(?:description|narration|remarks?|particulars|details|info|merchant(?: name)?|payee(?: name)?|paid to|beneficiary(?: name)?|biller(?: name)?|transaction (?:details|info|remarks|description))\s*(?::-|[:=\-])\s*(.+)$',
  caseSensitive: false,
);

/// A known insurer written as one run-together token in a bank's debit
/// note ("NACH-HDFCLIFE-22041187", "SI TATAAIA PREM", #740): its domain
/// token, when long enough to name no one else.
_Insurer? _insurerByToken(String line) {
  final low = line.toLowerCase();
  for (final ins in _insurers) {
    for (final d in ins.domains) {
      if (d.length < 7 || !RegExp(r'^[a-z]+$').hasMatch(d)) continue;
      if (RegExp('(?<![a-z])${RegExp.escape(d)}(?![a-z])').hasMatch(low)) {
        return ins;
      }
    }
  }
  return null;
}

/// A debit's note that says what it paid: a premium or a policy.
final _premiumNoteRe = RegExp(r'\bprem(ium)?\b|\bpolicy\b|\bpol\b');

/// The policy number a debit's note prints right after the insurer it
/// pays (#740): "ECS/NACH (ICICI LOMBARD PREM 4016/4635757344/00/000)",
/// "(ICICI PRUDENTIAL LIFE PREM 99525372)". Only a token with five digits
/// or more, after nothing but premium or policy words.
String? _payeeNoteRef(List<String> lines, _Insurer payee) {
  for (final l in lines) {
    if (!_payDoneRe.hasMatch(l) || _payNotDoneRe.hasMatch(l)) continue;
    final low = l.toLowerCase();
    for (final a in payee.aliases) {
      final m = RegExp(
        '(?<![a-z0-9])${RegExp.escape(a)}(?![a-z0-9])'
        r'(?:\s+(?:life|general|insurance|ins|co|ltd|prem|premium|pol|policy|renewal|no\.?|number|ref|[-:#]))*'
        r'\s+([a-z0-9][a-z0-9/\-]{4,34})(?![a-z0-9/\-])',
      ).firstMatch(low);
      if (m == null) continue;
      final v = m.group(1)!.replaceAll(RegExp(r'[\-/]+$'), '');
      if (RegExp(r'\d').allMatches(v).length < 5) continue;
      // A date or an amount is no policy number.
      if (RegExp(r'^\d{1,2}[/\-]\d{1,2}[/\-]\d{2,4}$').hasMatch(v)) continue;
      final start = m.end - m.group(1)!.length;
      return l.substring(start, start + v.length);
    }
  }
  return null;
}

/// A payment's biller or merchant line ("Biller: ICICI Prudential Life
/// Insurance", "Merchant: Care Health Insurance Limited") on a bank's
/// BillPay or a payment gateway's receipt (#696).
final _billerLabelRe = RegExp(
  r'^[\-•*►▪·\s]*(?:biller|biller name|merchant|merchant name|payee|payee name|paid to|beneficiary|beneficiary name)\s*(?::-|[:=\-])\s*(.*)$',
  caseSensitive: false,
);

/// The insurer a payment's biller or merchant line names: a known insurer,
/// or a name that says insurance, assurance or takaful. Anything else (a
/// gateway, a shop, a utility) is no insurer.
String? _billerInsurer(List<String> lines) {
  for (var i = 0; i < lines.length; i++) {
    final m = _billerLabelRe.firstMatch(lines[i]);
    if (m == null) continue;
    var v = m.group(1)!.trim();
    if (v.isEmpty && i + 1 < lines.length) v = lines[i + 1].trim();
    final known = _insurerInText(v);
    if (known != null) return known.name;
    if (v.isNotEmpty &&
        v.length <= 60 &&
        RegExp(
          r'insurance|assurance|takaful',
          caseSensitive: false,
        ).hasMatch(v)) {
      return _tidyName(v);
    }
  }
  return null;
}

/// A claims administrator's (TPA's) own domain: it writes for an insurer
/// and is never the insurer itself (#680).
final _tpaDomainRe = RegExp(
  r'tpa|nextcare|mednet|mediassist|medi-assist|mdindia|fhpl|fmcnetwork|nasadmin|neuron|'
  r'inayah|aafiya|almadallah|vipulmed|ericson|heritagehealth|parkmediclaim|healthindia',
);

/// A claims administrator (TPA) writes this mail: its domain is a known
/// TPA's, or its sender name says TPA or claims administrator (#688).
bool _isTpaSender(String from) {
  if (_tpaDomainRe.hasMatch(_domainOf(from))) return true;
  final lt = from.indexOf('<');
  final display = lt > 0 ? from.substring(0, lt) : '';
  return RegExp(
    r'\btpa\b|claims? administrat|third party administrat|healthcare management',
    caseSensitive: false,
  ).hasMatch(display);
}

/// Claims administrators (TPAs) that write for the insurer: the insurer
/// the mail names wins over the TPA's own name.
const _tpaNames = {'NEXtCARE'};

String _insurerOf(String from, String subject, List<String> lines) {
  final domain = _domainOf(from);
  final isBroker = _brokerDomains.any(domain.contains);
  final bySender = _insurerBySender(from);
  if (bySender != null && _tpaNames.contains(bySender.name)) {
    // "Your claim under policy UV/48/1 (Sukoon Insurance PJSC)" from
    // NEXtCARE, "Claims administrator on behalf of Sukoon".
    final named = _insurerInText([subject, ...lines].join('\n'), skipTpa: true);
    return (named ?? bySender).name;
  }
  // A sender header that fits two insurers whose names differ by a letter
  // ("VM-TATAAI": Tata AIA or Tata AIG) is the one the message names
  // (#745).
  final heads = _headerInsurers(from);
  if (heads.length > 1) {
    final named = _insurerInText([subject, ...lines].join('\n'));
    if (named != null && heads.contains(named)) return named.name;
  }
  // A header that only fits an insurer's domain, letters left out, yields
  // to the insurer the message itself names (#749): the text's brand over
  // a guess from the sender.
  if (heads.isNotEmpty && _headerInsurers(from, exactOnly: true).isEmpty) {
    final named = _insurerInText([subject, ...lines].join('\n'));
    if (named != null && !heads.contains(named)) return named.name;
  }
  if (bySender != null) {
    // "Zurich International Life <renewals@zurich.ae>" (#715): a group's
    // shared domain, with a sender name that names the group's own company
    // more fully, is that company's mail.
    final lt = from.indexOf('<');
    final display = lt > 0 ? from.substring(0, lt).replaceAll('"', '') : '';
    final byName = display.isEmpty ? null : _insurerInText(display);
    if (byName != null &&
        byName != bySender &&
        byName.aliases.any(
          (a) => bySender.aliases.any(
            (b) =>
                a != b &&
                RegExp('(?<![a-z0-9])${RegExp.escape(b)}(?![a-z0-9])')
                    .hasMatch(a),
          ),
        )) {
      return byName.name;
    }
    return bySender.name;
  }
  final group = _groupDomains.entries
      .where((e) => domain.split('.').any((p) => p.contains(e.key)))
      .firstOrNull;
  if (group != null) {
    final named = _insurerInText([subject, ...lines].join('\n'));
    return named?.name ?? group.value;
  }
  // "Insurer: Orient Insurance" (brokers), label and value on one line or two.
  for (var i = 0; i < lines.length; i++) {
    final m = _insurerLabelRe.firstMatch(lines[i]);
    if (m == null) continue;
    var v = m.group(1)!.trim();
    if (v.isEmpty && i + 1 < lines.length) v = lines[i + 1];
    final known = _insurerInText(v);
    if (known != null) return known.name;
    // "Insurer  Plan  Premium" (#740): a comparison table's heading row
    // names its columns, not an insurer.
    if (_columnHeadingRe.hasMatch(v)) continue;
    // "Underwritten by: Claim ID" (#758): a header row read over its own
    // next header cell names a column, never an insurer.
    if (RegExp(
      r'^(claim|policy|certificate|member(ship)?|reference|ref|receipt|proposal|card)\s*(id|no\.?|number|#|ref\.?)$|'
      r'^(policy ?holder|plan name|patient name|insured( name| person)?|claim amount|hospital|status|date)$',
      caseSensitive: false,
    ).hasMatch(v.trim())) {
      continue;
    }
    if (v.isNotEmpty && v.length <= 60) return _tidyName(v);
  }
  final biller = _billerInsurer(lines);
  if (biller != null) return biller;
  final inSubject = _insurerInText(subject);
  if (inSubject != null) return inSubject.name;
  final inBody = _insurerInText(lines.join('\n'));
  // "Nextcare · Claim R1 on Orient policy HC-1" in an app digest (#761):
  // the claims administrator handles the claim; the insurer the text also
  // names carries the policy.
  if (inBody != null && _tpaNames.contains(inBody.name)) {
    return (_insurerInText(lines.join('\n'), skipTpa: true) ?? inBody).name;
  }
  if (inBody != null) return inBody.name;
  // "2. Digit · claim RR-1 settled · INR 1,91,724.00" in a broker's app
  // digest (#758): the insurer's own name leads the item, ahead of the
  // broker's brand that signs the digest.
  for (final l in lines) {
    final m = RegExp(
      r'^\s*(?:\d{1,2}[.)]\s*|[•\-*]\s*)?([A-Za-z][A-Za-z&.\- ]{1,40}?)\s+·\s+(claim|policy|pol|renewal|premium|cover)\b',
      caseSensitive: false,
    ).firstMatch(l);
    if (m == null) continue;
    final name = m.group(1)!.trim().toLowerCase();
    final hit = _insurers
        .where((i) => i.name.toLowerCase() == name || i.aliases.contains(name))
        .firstOrNull;
    if (hit != null) return hit.name;
  }
  // "Trade logo displayed above ... is used by Digit under licence": the
  // brand the mail itself goes by.
  for (final l in lines) {
    final m = RegExp(
      r"\bused by ([A-Z][A-Za-z&'.\-]*(?:[ \t]+[A-Z][A-Za-z&'.\-]*){0,4}) under licen[cs]e",
    ).firstMatch(l);
    if (m != null) return _tidyName(m.group(1)!);
  }
  // The sender's display name: "Crescent Shield Insurance <renewals@...>".
  final lt = from.indexOf('<');
  if (lt > 0) {
    final dn = from.substring(0, lt).replaceAll('"', '').trim();
    if (RegExp(
      r'insurance|takaful|assurance|\blife\b|general',
      caseSensitive: false,
    ).hasMatch(dn)) {
      return _tidyName(dn);
    }
  }
  final g = _genericInsurerRe.firstMatch([subject, ...lines].join('\n'));
  if (g != null) return _tidyName(g.group(1)!);
  if (domain.isNotEmpty && !isBroker && !_isTpaSender(from)) {
    final parts = domain.split('.');
    final core = parts.length >= 2 ? parts[parts.length - 2] : parts.first;
    if (core.isNotEmpty) return core[0].toUpperCase() + core.substring(1);
  }
  return '';
}

// "Crescent Shield Insurance Company Limited": every legal suffix goes
// (#696).
String _tidyName(String s) => s
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .replaceAll(
      RegExp(
        r'(\s+(company|co\.?|limited|ltd\.?|pjsc|p\.?s\.?c\.?))+$',
        caseSensitive: false,
      ),
      '',
    )
    .replaceAll(RegExp(r'[\s.,;:]+$'), '')
    .trim();

// ---- references ----------------------------------------------------------------

/// What may follow a policy number's last short digit group ("... 81 00")
/// for that group to belong to the number (#740): the end of the field,
/// a bar or a stop, or any word but a unit, a month, a currency or a
/// count's "of" ("12345678 25 days", "2311 2045 4639 7620 12 Dec").
const _spacedTail =
    r'(?![\dA-Z])(?=\s*$|\s*[|,;:)\]]|\.(?:\s|$)|\s+[\-–—]\s|\s+(?!(?:years?|yrs?|days?|months?|weeks?|hours?|hrs?|lakhs?|lacs?|crores?|cr|l|k|of|x|inr|aed|rs|usd|dhs?|gbp|eur|rupees|dirhams?|jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b)[a-z(])';

final _policyRefRe = RegExp(
  [
    // "Policy/Contract No.", "Certificate of Insurance No.", "Policy Number:
    // - 4972/782561/01/3878".
    // "Policy/Proposal No: 25491124" on a payment gateway's receipt (#696).
    r'(?<![a-z])(?<!master )(?<!group )(?:policy(?:\s*/\s*(?:contract|certificate|proposal))?|pol\.|pol(?![a-z])|plan(?=\s*(?:no\b|no\.|number|num\.|#))|certificate(?: of insurance)?|cert\.|membership|member|e-?card|contract)\s*'
        // "your policy bearing number DJM-EB-074791" (#740).
        r'(?:(?:bearing|with|having)\s+(?:the\s+)?(?=no\b|no\.|number|num\.|#))?'
        r'(?:no\.?|number|num\.?|#|id|ref(?:erence)?(?:\s*(?:no\.?|number))?)?\s*'
        // "Consumer No. (Policy No.): 76521645" on a bank's BillPay receipt.
        r'(?:\)\s*)?'
        // "Policy No. / رقم الوثيقة: SAL-MT-8725984" (#688): the label again in
        // Arabic.
        r'(?:/\s*[\u0600-\u06FF][\u0600-\u06FF\s]*?\s*)?'
        // "3043 8815 4340 6495 000" (#680): a short last group that ends the
        // field, or its sentence's subject ("Policy No. 2311 1835 3729 1764 000
        // is issued", #688), is part of the number. So are the short groups
        // after a long run of digits ("02902945 81 00", "6200518885 00 000",
        // #740), unless a unit, a month or a currency follows ("12345678 25
        // days"): see [_spacedTail].
        r'(?:(?:is|:-|:|-|–|#|\.|=)\s*){0,2}(\d{4}(?: \d{4}){2,4}(?: \d{2,3}){0,2}',
    _spacedTail,
    r'|\d{4}(?: \d{4}){2,4}(?![A-Z0-9])|\d{6,12}(?: \d{2,3}){1,2}',
    _spacedTail,
    // "HDFC LIFE Policy ...7766" in a bank's debit alert (#745): dots as
    // the mask.
    r'|[*•xX]{2,}\s[A-Z0-9]{3,8}(?![A-Z0-9])|(?:\.{2,}|…)\s?\d{3,8}(?![A-Z0-9])|[A-Z0-9*•][A-Z0-9/\-*•xX]{4,34})',
  ].join(),
  caseSensitive: false,
);

/// [_policyRefRe] without a member or membership number: a policy,
/// certificate, card or contract number wins over a member ID wherever
/// the two stand (#680).
final _policyNotMemberRefRe = RegExp(
  _policyRefRe.pattern.replaceFirst('|membership|member|', '|'),
  caseSensitive: false,
);

/// [_policyRefRe] for a policy's own number only: no certificate, card,
/// contract or member number (#740).
final _policyOnlyRefRe = RegExp(
  _policyRefRe.pattern.replaceFirst(
    r'|certificate(?: of insurance)?|cert\.|membership|member|e-?card|contract)',
    ')',
  ),
  caseSensitive: false,
);

/// "your Travel Insurance (022754409829)": a number in brackets right
/// after the cover's name.
final _parenRefRe = RegExp(
  r'(?:insurance|policy|plan|cover|takaful|\byour [a-z][a-z ]{2,40}?)\s*\(\s*(?:no\.?\s*)?'
  // "Your Sample Sedan (HR43RB2432)" (#715): an Indian vehicle
  // registration in brackets is the car's plate, not a policy number.
  r'(?![A-Z]{2}[ \-]?\d{1,2}[ \-]?[A-Z]{1,3}[ \-]?\d{4}\s*\))'
  r'([*•xX]{2,}\s?[A-Z0-9]{3,8}|[A-Z0-9][A-Z0-9/\-]{5,30})\s*\)',
  caseSensitive: false,
);

/// "Your motor policy ending 0141 expires on 09/01/2027" (#696): a text
/// message gives only the policy number's last digits. Never a card's or an
/// account's ("card ending 3192").
final _endingRefRe = RegExp(
  r'(?<![a-z])(?:policy|pol\.?|certificate|contract)\s*(?:no\.?\s*|number\s*)?(?:ending|ending with|ending in|ends with|ending no\.?)\s*[:\-]?\s*(?:x+|\*+|•+)?\s*(\d{4,6})(?![\d,.]?\d)',
  caseSensitive: false,
);

/// "Private Car Insurance XXXXXXXX6844 (TS42Q8522) is expiring" (#745):
/// a masked number right after the cover's name, with no "policy no."
/// label.
final _coverMaskRefRe = RegExp(
  r'(?<![a-z])(?:insurance|policy|plan|cover|takaful|ulip|mediclaim)\s*(?:no\.?|number|#)?\s*[:\-]?\s*((?:[*•]{2,}|[xX]{3,}|[xX]{2}(?=\d)|\.{3,}|…)\s?\d{3,8})(?![\dA-Z])',
  caseSensitive: false,
);

final _claimRefRe = RegExp(
  r'(?<![a-z])(?:claim|intimation|pre-?auth(?:ori[sz]ation)?)\s*'
  r'(?:no\.?|number|id|ref(?:erence)?(?:\s*(?:no\.?|number))?)?\s*'
  r'(?:is|:-|:|-|#|\.|=)?\s*([A-Z0-9][A-Z0-9/\-]{4,30})',
  caseSensitive: false,
);

/// "Group policy number: GMC/2026/638361" in an employer's mail about the
/// group cover it placed: the employee's policy is the group's.
final _groupPolicyRefRe = RegExp(
  r'(?<![a-z])group (?:medical |health |mediclaim |life |term )?(?:insurance )?policy\s*'
  r'(?:no\.?|number|num\.?|#|id)?\s*(?:(?::-|:|-|–|#|\.|=)\s*){0,2}(\d{4}(?: \d{4}){2,4}(?: \d{2,3}){0,2}(?![A-Z0-9])|[A-Z0-9][A-Z0-9/\-]{4,34})',
  caseSensitive: false,
);

/// An employer's group cover: the group's own words and the insurer (or
/// the TPA that runs it) named on a line of its own.
final _groupCoverRe = RegExp(
  r'\bgroup (medical|health|mediclaim|life|term|personal accident)?\s*(insurance|cover|policy|mediclaim|scheme)\b|\b(gmc|gpa|gtl)\b',
);

String? _groupCoverRef(List<String> lines) {
  final t = lines.join('\n').toLowerCase();
  if (!_groupCoverRe.hasMatch(t)) return null;
  final named = lines.any(
    (l) => RegExp(
      r'^[\-•*►▪·\s]*(insurer|insurance company|underwritten by|tpa)\b',
      caseSensitive: false,
    ).hasMatch(l),
  );
  // "has been enrolled with HDFC ERGO General Insurance Company Limited"
  // (#740): a known insurer the employer's mail names in its prose.
  if (!named && _insurerInText(t) == null) return null;
  // The member's own policy or certificate number wins when printed.
  final own = _findRef(lines, _ownPolicyRefRe);
  if (own != null) return own;
  return _findRef(lines, _groupPolicyRefRe);
}

final _ownPolicyRefRe = RegExp(
  r'(?<![a-z])(?<!master )(?<!group )(?:policy|pol\.|certificate(?: of insurance)?|cert\.)\s*'
  r'(?:no\.?|number|num\.?|#|ref(?:erence)?(?:\s*(?:no\.?|number))?)\s*'
  r'(?:/\s*[\u0600-\u06FF][\u0600-\u06FF\s]*?\s*)?'
  r'(?:(?:is|:-|:|-|–|#|\.|=)\s*){0,2}([A-Z0-9][A-Z0-9/\-]{4,34})',
  caseSensitive: false,
);

/// A line that ends with a reference's label and nothing after it.
final _labelAtEndRe = RegExp(
  r'(?<![a-z])(policy|certificate|contract|pol\.|claim)(\s*(no\.?|number|num\.?|#|ref(erence)?))?\s*[:#\-]?\s*$',
  caseSensitive: false,
);

/// A line that ends inside a slashed or dashed reference ("P/80/2026/").
final _refCutRe = RegExp(
  r'(?<![A-Za-z0-9])[A-Z0-9]{1,8}([/\-][A-Z0-9]{1,10}){1,5}[/\-]$',
);

/// The first value labelled by [re] that looks like a reference: at least
/// four visible digits or letters at its end, three digits in all.
String? _findRef(List<String> lines, RegExp re, {bool earlier = true}) {
  // A table puts the label in one cell and the value in the next line.
  // A PDF wraps "... for policy" and "MOT/AUH/26/1915255 was not paid"
  // over two lines, or cuts "P/80/2026/" from "559871".
  final candidates = <String>[
    for (var i = 0; i < lines.length; i++)
      if (i + 1 < lines.length &&
          (!RegExp(r'\d').hasMatch(lines[i]) ||
              _labelAtEndRe.hasMatch(lines[i])))
        '${lines[i]} ${lines[i + 1]}'
      else if (i + 1 < lines.length &&
          _refCutRe.hasMatch(lines[i]) &&
          RegExp(r'^[A-Za-z0-9]').hasMatch(lines[i + 1]))
        '${lines[i]}${lines[i + 1]}'
      else
        lines[i],
  ];
  // "Previous Policy No.: 5309/..." over "Policy No.: 7532/..." (#680):
  // an earlier policy's number is read only when no other is printed.
  String? earlierRef;
  for (final l in candidates) {
    // Try each place a label starts, so "Health Policy policy 1234/56"
    // still finds the number after the second "policy".
    final starts = <(int, RegExpMatch)>[];
    for (var pos = 0; pos < l.length;) {
      final m = re.firstMatch(l.substring(pos));
      if (m == null) break;
      starts.add((pos + m.start, re.firstMatch(l.substring(pos + m.start))!));
      pos += m.start + 1;
    }
    for (final (at, m) in starts) {
      var v = m.group(1)!;
      // "your approved claim is 100000.00 INR": a sum, not a reference.
      if (RegExp(r'^\d+$').hasMatch(v) &&
          RegExp(
            r'^(\.\d{1,2}(?!\d)|,\d|\s*(inr|aed|rs\b|dhs?\b|usd|/-|lakhs?|crores?))',
            caseSensitive: false,
          ).hasMatch(l.substring(at + m.end))) {
        continue;
      }
      v = v.replaceAll(RegExp(r'[\-/.]+$'), '');
      final digits = RegExp(r'\d').allMatches(v).length;
      if (digits < 3) continue;
      if (_last4(v) == null) continue;
      // A date or a phone number is not a reference.
      if (RegExp(r'^\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}$').hasMatch(v)) continue;
      if (RegExp(
        r"\b(previous|old|prior|earlier|expired|past|last year\x27?s?)\s*$",
        caseSensitive: false,
      ).hasMatch(l.substring(0, at))) {
        earlierRef ??= v;
        continue;
      }
      return v;
    }
  }
  return earlier ? earlierRef : null;
}

String? _last4(String ref) {
  final m = RegExp(r'([A-Za-z0-9]{4})$')
      .firstMatch(ref.replaceAll(RegExp(r'[\s/\-]'), ''));
  final v = m?.group(1);
  if (v == null || RegExp(r'^[xX]+$').hasMatch(v)) return null;
  return v.toUpperCase();
}

String _mask(String ref) {
  final l4 = _last4(ref);
  return l4 == null ? '••••' : '•••• $l4';
}

// ---- kind ----------------------------------------------------------------------

final _claimWordRe = RegExp(
  r'\bclaims?\b(?!\s+(your|now|free|this offer|the offer|cashback|reward|a free|up to|upto))',
);
final _claimCueRe = RegExp(
  r'claim (has been |is |was )?(registered|approved|settled|rejected|repudiated|received|intimated|processed|paid|submitted|lodged|declined|under review|on hold|sanctioned|authori[sz]ed)|'
  r'claim (status|update|intimation|settlement|reference|ref\b|number|no\b|id\b|payment advice|payment letter|decision)|'
  r'cashless (request|approval|authori[sz]ation)|pre-?auth(ori[sz]ation)? (approved|request|status)|'
  // "The cashless final bill request received from the hospital has been
  // approved", "We are reviewing your claim 289481976" (#696).
  r'\bcashless\b[^.\n]{0,40}\b(request|claim|bill)\b[^.\n]{0,60}\b(has been |is |was )?(approved|authori[sz]ed|sanctioned|rejected|denied|settled)\b|'
  r'\b(reviewing|assessing|processing|examining) (your |the )?claim\b|'
  // "We regret that we are unable to accept your claim" (#715).
  r'\b(unable|not able|not in a position) to (accept|admit|entertain|honou?r|approve|settle|pay|consider) (your |the |this )?claim\b(?![^.\n]{0,60}\b(until|unless|till|pending|without|before)\b)|'
  r'\b(cannot|can ?not|could not|will not|shall not) (accept|admit|entertain|honou?r|approve|settle|pay) (your |the |this )?claim\b(?![^.\n]{0,60}\b(until|unless|till|pending|without|before)\b)|'
  r'reimbursement (claim|request)|(additional|pending|missing) documents|documents? (required|pending)|query (has been )?raised|deficiency|'
  // An app digest's or a text message's claim line, its number then its
  // news (#758): "SBI General · claim RR-1 documents needed · ₹ 2,86,574",
  // "Claim CLM-1 under GIG Gulf Pol TKF/1 for AED17579.50 is not
  // admissible", "Claim 3118677016 (Future Generali): ₹1,94,810.00
  // credited to your a/c". Never a promise ("will be credited").
  r'\bclaim\s*(no\.?|number|id|ref\.?)?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*\s+(documents?|papers?|information|info|details) (needed|required|awaited|pending|requested)\b|'
  r'\bclaim\s*(no\.?|number|id|ref\.?)?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*\b(?:[^.\n]|\.(?=\d)|(?<=\b(rs|no|inr|dhs?))\.){0,120}?\b(is|was|has been|stands) (not payable|not admissible|inadmissible|not tenable|not maintainable|repudiated|rejected|declined)\b|'
  r'\bclaim\s*(no\.?|number|id|ref\.?)?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*\b(?:[^.\n]|\.(?=\d)|(?<=\b(rs|no|inr|dhs?))\.){0,80}?(?<!\b(will|shall|would|to|can|could|may|might|must|be|being|not) (have been |be )?)\b(credited|paid|transferred|remitted|reimbursed) (to|into|in) (your|the|a/?c|account|bank)\b|'
  // "Additional information required for your claim", "please upload
  // cancelled cheque to continue" under a claim's own number (#696).
  r'(additional|further|more|pending|missing) (information|info|details)( is| are)? (required|needed|requested|pending)|'
  r'\b(please|kindly) (upload|submit|provide|send|share|furnish)\b[^.\n]{0,60}\b(documents?|cheque|bills?|reports?|invoices?|prescriptions?|discharge|proof|forms?|certificates?|receipts?|kyc|letter|copy|statement|photos?|pictures?|images?)\b|'
  // "Reimbursement processed: the claim amount was credited via NEFT",
  // "Status update on your claim", "Net Amount Transferred".
  r'claim amount (was |has been |is )?(credited|paid|transferred|approved|settled|released|remitted)|'
  r'reimbursement (has been |was )?(processed|approved|paid|credited|settled)|claim payment (has been |was )?(processed|made|released|credited)|'
  // "Your claim on policy 2311..." over "Status: approved and settled"
  // (#749): a status line of its own under the claim.
  r'(?<![^\n])\s*(claim )?status\s*(:-|[:=\-])\s*((?!not\b)[a-z]+ ){0,2}(approved|settled|paid|rejected|repudiated|declined|registered|sanctioned|under review|on hold)\b|'
  // An app digest's claim line (#752): "Claim CLM1 | Policy P-1 |
  // Status Awaiting documents", "...; Status: Pending".
  r'(?:(?<![^\n])|[;|•]|\.\s)\s*(claim )?status\s*(:-|[:=\-])?\s*((?!not\b)[a-z]+ ){0,2}(approved|authori[sz]ed|settled|paid|rejected|repudiated|declined|registered|sanctioned|under (review|process)|on hold|pending|awaited|awaiting|requested|raised|received|in progress|submitted)\b|'
  r'update on your claim|credited (to your account )?via (neft|imps|rtgs|bank transfer)|net amount (transferred|paid|credited|payable)|'
  // "We have settled your claim CLM123", "your claim CLM/9 under policy
  // P-1 for AED 500 has been rejected": the claim's own news, with its
  // number and figures in between.
  r'(settled|approved|rejected|repudiated|declined|registered|received|processed|sanctioned|paid) (your |the )?claim\b|'
  r'(?<!no )(?<!no-)\bclaim\b(?:[^.\n]|\.(?=\d)){1,100}?\b(has been |is |was |stands |been )?(registered|approved|settled|rejected|repudiated|declined|sanctioned)\b|'
  // "Your claim for treatment abroad has been paid": paid only with its
  // verb, so "to claim, the premium must be paid" is no claim news.
  r'(?<!no )(?<!no-)\bclaim\b(?:[^.\n]|\.(?=\d)){1,100}?\b(has been|was|stands|have been) (paid|credited|reimbursed|remitted)\b|'
  // "Claim 2403190668 under policy ******6552 is paid for ₹33,000.00" in
  // a text message (#749): the claim, its number, then "is paid".
  r'\bclaim( (no\.?|number|id|ref\.?))?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*( (under|for|on|against) [^.\n]{1,60}?)? is (now )?(paid|settled|credited|reimbursed|approved)\b|'
  // "Claim R1452 on Orient policy HC-2027-88: received for AED 2,428.00"
  // in an app digest (#761): the claim, its number and policy, then its
  // status after a colon or dash.
  r'\bclaim( (no\.?|number|id|ref\.?))?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*( (under|for|on|against) [^.\n:]{1,60}?)?\s*[:\-–]\s*(received|registered|approved|settled|paid|rejected|declined|under review|in process|submitted)\b|'
  // A claim decision letter (#741): "Sub: Repudiation of claim 70588514Y",
  // "Claim CLM1: repudiation letter", "the claim is not payable", "we
  // regret that your claim is not admissible".
  // A rule about claims ("claims during the grace period are not
  // payable") is no decision on one.
  r'\brepudiat\w*\b[^.\n]{0,40}\bclaim\b(?! (form|process|procedure|rules?|polic))|(?<!no )(?<!no-)\bclaim\b[^.\n]{0,60}\brepudiat(ed|ion)\b|'
  r'\b(your|the|this|said|above|subject|above[- ]mentioned) ((reimbursement|cashless|health|motor|medical|hospitali[sz]ation|travel|home|death|maturity) )?claim\b(?:[^.\n]|(?<=\b(rs|no|dhs?))\.|(?<=\d)\.(?=\d)){0,100}?\b(is|was|has been|stands) (not payable|not admissible|inadmissible|not tenable|not maintainable)\b|'
  r'\bregret\w*\b[^.\n]{0,80}\b(your|the|this) claim\b|\b(your|the|this) claim\b[^.\n]{0,80}\bregret',
);

/// A claims administrator's (TPA's) or insurer's decision on a hospital
/// stay or treatment that names no "claim" (#688): "Final cashless
/// approval", "has issued the final authorisation for your
/// hospitalisation", "We are pleased to authorise cashless treatment",
/// "Pre-approval status: APPROVED". A hospital's network list or a loan's
/// "pre-approved" offer is none of these.
final _preauthNewsRe = RegExp(
  r'\b(final|initial|interim|enhanced?|additional) (cashless )?(approval|authori[sz]ation)\b(?! (form|process|procedure|request form))|'
  r'\bcashless (approval|authori[sz]ation)\b(?! (form|process|procedure|request form|facility))|'
  r'\bauthori[sz]e (the )?(cashless|planned )?(treatment|hospitali[sz]ation|admission|procedure|surgery)\b|'
  r'\bauthori[sz]ed? (the )?cashless\b|'
  r'\bpre-?(approval|authori[sz]ation|auth)\b[^.\n]{0,30}\b(status\s*(:-|[:=\-])?\s*)?(approved|granted|rejected|declined|denied)\b|'
  // "The cashless final bill request from the hospital has been approved"
  // (#696).
  r'\bcashless\b[^.\n]{0,40}\b(request|bill)\b[^.\n]{0,60}\b(has been|is|was) (approved|authori[sz]ed|sanctioned|rejected|declined|denied)\b|'
  // "Cashless request CL1 (policy XXXX3541, insurer Niva Bupa) APPROVED
  // for Rs.25,986" in a claims administrator's text message (#761): the
  // decision as a bare status word, ending its clause or before its
  // figure.
  r'\b(cashless|pre-?auth(ori[sz]ation)?) (request|claim|authori[sz]ation|pre-?auth)\b[^.\n]{0,80}?\b(approved|authori[sz]ed|sanctioned|rejected|declined|denied)(?=\s*(for\b|of\b|[.,:;!)]|$))',
);

/// [_preauthNewsRe] about a hospital stay or treatment: an underwriter's
/// "final approval" of a proposal, or a loan's, is no claim.
bool _preauthNews(String t) =>
    _preauthNewsRe.hasMatch(t) &&
    RegExp(
      r'hospital|treatment|admission|admitted|discharge|cashless|provider|surgery|patient|\bccn\b|pre-?(approval|authori[sz]ation|auth)\b',
    ).hasMatch(t);

/// A refund claimed from an airline, a travel site or a shop. Baggage
/// claims count here too: an airline's delayed or lost bag compensation is
/// not insurance unless an insurer writes about a policy.
final _refundClaimRe = RegExp(
  // "Your cashback claim #9366190 for Rs. 194/- has been approved" (#740):
  // a shop's, a card's or a rewards programme's claim.
  r'\b(cashback|cash back|reward|rewards|points?|voucher|coupon|gift card|loyalty|miles|offer|promo|referral|bonus|price ?match|missing (cashback|points))\s+claims?\b|'
  r'\bclaim (for|of) (your |the |a )?(cashback|reward|points?|voucher|coupon|miles)\b|'
  r'refund claim|claim (for|of) (a |your )?refund|\bpnr\b|booking (ref(erence)?|id|no)|order (no|id|number|#)|\bflight\b|e-?ticket|cancel+ed (flight|booking|order)|'
  r'\b(baggage|luggage)\b|\bbags? (was |were |has been |is )?(delayed|lost|damaged|mishandled|missing)\b|\b(delayed|lost|damaged|mishandled) (bag|bags|suitcase)\b|property irregularity',
);

/// An extended warranty or a device or appliance protection plan or
/// membership (#688).
final _warrantyRe = RegExp(
  r'\bextended warranty\b|\bwarranty (certificate|plan|extension|card|registration|cover)\b|\bext\.? warranty\b|'
  // "Your warranty claim WC-9077254 for iPhone 15 screen repair has been
  // registered" (#760): a shop's or a maker's repair under its warranty.
  r'\b(warranty|guarantee) (claim|repair|service|request|ticket|job)s?\b|\bclaim (under|against|on) (the |your )?(manufacturer\x27?s? |product |store )?warranty\b|'
  r'\b(device|mobile|phone|smartphone|gadget|appliance|laptop|screen|electronics?|tv|wearable)( damage)? (protection|protect|care|assist|secure|shield)( plan| pack| membership| program+e?)?\b(?! insurance)|'
  r'\bprotection (plan |pack )?membership\b|\b(applecare|samsung care|oneassist|onsitego)\b',
);

/// The mail says itself that it is not about insurance.
final _notInsuranceRe = RegExp(
  r'\b(this|it) (is|was) not an? insurance (claim|policy|product)\b',
);

/// A claim letter's own news about the reader's claim ("your claim has
/// been paid", "Claimed amount", "Deficiency letter").
final _ownClaimNewsRe = RegExp(
  r'\b(your|the|this) claim\b[^.\n]{0,60}\b(has been|is|was|stands|cannot|could not|will)\b|'
  r'claim(ed)? amount|amount claimed|deficiency|claim (settled|approved|rejected|paid|processed)|'
  // "Additional documents required for your claim" (#696).
  r'(documents?|information|details) (are |is )?(required|needed|pending|requested) (for|on|against) (your|the|this) claim\b',
);

/// Says the policy (or its card) was issued or renewed: enough alone.
final _issuedStrongRe = RegExp(
  // "Your motor certificate has been issued" (#740); never a premium
  // paid or tax certificate, which is a statement.
  r'(policy|plan|cover|(?<!(paid|tax|premium|interest|80d|80c|income|balance|unit) )certificate)( (no\.?|number)?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*)? (has been|is|was) (successfully )?(issued|renewed|generated)(?! (soon|shortly|later|once|after|on payment))|'
  r'(has|have) been (successfully )?renewed|successfully renewed|renewal (confirmation|confirmed|successful)|'
  // "Get your policy issued instantly" is a selling point (#740).
  r'policy is (now )?active|\bpolicy (issued|generated|renewed)\b(?! (instantly|immediately|in minutes|within minutes|in (a few|\d+) (minutes|mins|seconds)|on the spot))|(is|are) now active|'
  r'cover (is|has) (now )?(active|started|begun)|welcome (to|aboard)|thank you for (buying|purchasing|renewing)|'
  // "We are pleased to confirm the issuance of your Secure Personal
  // Accident Policy" (#752).
  r'\b(confirm|confirming|confirmation of) (the )?(issuance|issue) of (your|the)\b(?! (claim|payment|premium|refund|quote|quotation|request))|'
  r'new policy (details|is ready|document)|your new policy\b|(?<!(instant|quick|fast|easy|paperless|hassle[- ]free|digital|same[- ]day|immediate) )policy issuance|issued (your|the) policy|'
  // "Your renewal is complete. Please find the renewed policy document
  // attached", "Certificate of insurance attached".
  r'renewal (is|has been) (complete|completed|done|processed)|renewed policy (document|schedule|certificate)|'
  r'(certificate of insurance|insurance certificate|policy (document|schedule|certificate)) (is )?(attached|enclosed)|'
  r'(health|e-?|insurance|member(ship)?|medical|takaful) ?cards? (has|have|is|are|was|were) (been )?(issued|generated|activated|ready)|'
  r'(e-?cards?|health cards?) (issued|generated|attached)|'
  r'(cover|policy|plan|insurance) (is )?now in force|(cover|policy|plan) has (now )?commenced|'
  // "Your motor insurance policy is ready", "Motor policy HLT/26/88
  // issued", "The insurance details have been updated with the traffic
  // authority" (UAE motor).
  // "Our group medical insurance cover for the coming year has been
  // placed. Your e-card is attached."
  r'\b(cover|policy|insurance|scheme)\b[^.\n]{0,60}\b(has|have|is|was)( now)?( been)? (placed|bound|arranged|put in place)\b|'
  r'\b(e-?cards?|health cards?|insurance cards?|medical cards?) (is |are )?(attached|enclosed)\b|'
  r'\b(insurance |takaful )?(policy|certificate) is (now )?ready\b(?! (for|to) (renew|renewal|pay|payment|review))|'
  // "We are delighted to confirm your Family Takaful (term) with Takaful
  // Emarat" (#749): the cover itself confirmed, never a claim, a payment,
  // a quote or a request.
  // "We are pleased to issue your group mediclaim" (#760).
  r'\b(delighted|pleased|happy|glad) to (issue|enclose|attach|send you|share) (your|the) ((?!(claim|payment|premium|contribution|refund|quote|quotation|request|application|proposal|renewal (notice|reminder)|receipt|invoice|statement)\b)[a-z\-()]+ ){0,4}(takaful|insurance|policy|cover|plan|certificate|mediclaim|schedule)\b|'
  r'\b(delighted|pleased|happy|glad) to confirm (your|the) ((?!(claim|payment|premium|contribution|refund|quote|quotation|request|application|proposal|appointment|booking|order|receipt|cancel\w*|surrender)\b)[a-z\-()]+ ){0,4}(takaful|insurance|policy|cover|plan|certificate)\b|'
  // "Al Sagr National Insurance has issued your car insurance policy"
  // (#749): the insurer as the subject of "issued".
  r'\b(has|have) (now )?issued (your|the) ((?!(refund|invoice|receipt|cheque|ticket|card|statement|quote|quotation|letter|certificate of (tax|premium))\b)[a-z\-]+ ){0,3}(policy|cover|certificate|plan|takaful)\b|'
  // "Your car insurance is ready!" in a WhatsApp message (#749): the
  // cover itself, never a quote, renewal or payment that is ready.
  r'\byour ((?!(quote|quotation|offer|renewal|payment|proposal|application|claim|refund|estimate)\b)[a-z\-]+ ){0,2}(insurance|takaful|cover)( policy)? is (now )?ready\b(?! (for|to) (renew|renewal|pay|payment|review|buy|purchase))|'
  r'\bpolicy [a-z0-9/\-]*\d[a-z0-9/\-]* (has been |is |was )?(issued|generated|renewed)\b(?! (soon|shortly|later|once|after|on payment))|'
  // "Motor Policy No 2856 1001 8086 2484 000 issued successfully" in a
  // short text message (#740).
  r'\b(policy|plan|certificate)( (no\.?|number|#))?\s*[:#]?\s*(?:[a-z0-9/\-]*\d[a-z0-9/\-]*\s){1,6}(has been |is |was )?(successfully )?(issued|generated|renewed)\b(?! (soon|shortly|later|once|after|on payment))|'
  // "Your group medical insurance for the 2027 policy year has been
  // enrolled with <insurer>", "You have been enrolled in the group
  // health cover" (#740): an employer's cover placed for the person.
  r'\b(insurance|cover|policy|plan|scheme|takaful)\b[^.\n]{0,80}\b(has|have) been (successfully )?enrolled\b|'
  r'\byou (have been|are now|are) (successfully )?enrolled (in|into|under|for|with)\b[^.\n]{0,60}\b(insurance|cover|policy|plan|scheme|takaful)\b|'
  // "You and your dependants have been enrolled under the group mediclaim
  // policy of Northwind Ltd", "Group health insurance enrolment confirmed"
  // (#761): a group cover placed for the person and family.
  r'\byou and your (dependants?|dependents?|family|spouse|children|family members)\b[^.\n]{0,30}\b(have been|are now|are) (successfully )?enrolled (in|into|under|for|with)\b[^.\n]{0,60}\b(insurance|cover|policy|plan|scheme|takaful|mediclaim)\b|'
  r'\b(insurance|cover|policy|plan|mediclaim|takaful)\b \b(enrol+ment|enrol+ed|membership) (is |has been )?(confirmed|complete|completed|successful)\b|'
  r'insurance details (have been|has been|are|were) (updated|uploaded|linked) (with|to|on) (the )?(traffic|rta|police|moi)|'
  // "Your home insurance is live!", "Policy PDF attached" (#688).
  r'\b(insurance|policy|cover|plan|takaful|protection)( cover)? (is|are) (now )?live\b|'
  r'\b(policy|e-?policy) (pdf|document|copy|schedule|kit)s? (is |are )?(attached|enclosed)\b|'
  r'\b(the |your )?e-?policy (is |has been )?(attached|enclosed)\b|'
  // "Motor Takaful Certificate issued", "Your certificate ... has been
  // uploaded to the RTA system" (#715).
  r'\b(your |the )?((?!(quote|quotation|offer|booking|order|payment|request|claim|refund|application|proposal)\b)[a-z\-]+ ){0,2}(insurance|takaful|policy|cover)( policy| cover| plan)? (is|has been) (now )?confirmed\b|'
  r'\b(takaful|insurance) certificate\b(?: (no\.?|number)\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*)?\s*(has been |is |was )?(successfully )?(issued|generated)\b|'
  r'\b(certificate|policy|insurance|takaful)\b[^.\n]{0,60}\b(has|have) been (uploaded|updated|linked|registered) (to|with|on|in) (the )?(rta|traffic|police|moi|mulkiya)\b|'
  // "Your two wheeler policy 7313872775 for TN-41-FV-2801 is issued",
  // "Your two-wheeler insurance 1894 for KL50KQ5480 is issued", "Your
  // travel insurance policy for Georgia is confirmed" (#741): the cover's
  // vehicle, trip or person named between the cover and its verb.
  r'\b(policy|insurance|cover|plan|certificate|takaful)\b( (no\.?|number|#))?\s*[:#]?\s*([a-z0-9/\-]*\d[a-z0-9/\-]*\s)?(for|of|on|covering) (?!(renewal|payment|the premium|premium)\b)[^.\n]{1,40}? (has been|is|was) (successfully |now )?(issued|generated|renewed|confirmed)\b(?! (soon|shortly|later|once|after|on payment))|'
  // "Your Health Insurance with Royal Sundaram General Insurance has been
  // issued successfully" (#760): the insurer named between the cover and
  // its verb.
  r'\byour ((?!(quote|quotation|claim|refund|payment|request|application|proposal|card|invoice|receipt)\b)[a-z\-]+ ){0,3}(policy|insurance|cover|plan|takaful)\b (with|from|by|through|via|under) [^.\n]{2,60}? (has been|is|was) (successfully |now )?(issued|generated|renewed|confirmed)\b(?! (soon|shortly|later|once|after|on payment))|'
  r'\b(insurance|cover|policy|takaful)( no\.?| number)?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*\s(has been |is |was )(successfully )?(issued|generated|renewed)\b(?! (soon|shortly|later|once|after|on payment))|'
  // "Your ADNIC Travel Insurance policy **** 7954 is issued" (#758): a
  // masked number between the cover and its verb.
  r'\b(insurance|cover|policy|takaful|certificate)( no\.?| number)?\s*[:#]?\s*(?:[*x•]{2,}[\s\-]?)\d{3,6}\s(has been |is |was )(successfully )?(issued|generated|renewed)\b(?! (soon|shortly|later|once|after|on payment))|'
  r'\bcertificate of (travel )?insurance\b[^.\n]{0,40}\b(for|covering) (your |the )?(trip|travel|journey|visit|holiday|tour)\b|'
  // "Your Home Insurance policy, underwritten by Orient Insurance, has
  // been issued" (#745): a clause between the cover and its verb.
  r'\b(policy|plan|cover|insurance|takaful|certificate)\b, [^,.\n]{2,80}, (has been|is|was) (successfully |now )?(issued|renewed|generated)\b(?! (soon|shortly|later|once|after|on payment))|'
  // "Your Overseas Travel has been issued", "Your Optima Secure has been
  // renewed" (#745): a product known by its own name. Never a ticket, a
  // refund, a card or any other paper a shop, airline or bank issues.
  r"\byour ((?!(order|orders|refund|ticket|tickets|e-?tickets?|boarding|pass|visa|invoice|receipt|voucher|gift|credit|debit|cheque|check|payment|reimbursement|statement|tax|bill|quote|quotation|proposal|mandate|otp|pin|password|card|cards|claim|settlement|letter|loan|deposit|fd|account|membership|subscription|licen[cs]e|permit|noc|cashback|reward|rewards|points|coupon|code|bond|bonds|units?|dividend|salary|payslip|form|booking|reservation|itinerary|e-?visa|insurance|policy|plan|cover|certificate|document|documents|copy|kit|schedule|contract|warranty|protection|assistance|service|request|application|endorsement|cheques|draft|interest|tds|80d|80c)\b)[a-z0-9&+\-]+ ){1,4}(has been|was) (successfully )?(issued|renewed)\b(?! (soon|shortly|later|once|after|on payment))|"
  r'تم إصدار|تم تجديد',
);

/// Policy papers that are still to come ("Your renewed policy document will
/// be sent to your registered e-mail ID within 24 hours"): the policy is
/// not issued by this mail.
final _docToComeRe = RegExp(
  r'(renewed |new |your )?(policy|e-?policy|certificate|e-?card|health card|policy (document|schedule|certificate|copy|kit|bond))s?( documents?| schedule| copy| kit)? '
  // "Your renewed policy schedule and certificate will be emailed
  // separately once processed" (#688).
  r'((and|&) (the |your )?(policy |insurance |motor |e-?)?(certificate|schedule|documents?|e-?cards?|cards?|kit|copy) )?'
  // "The renewed policy document will reach you within 7 working days".
  r'((will be|shall be|is being|are being|would be) (sent|issued|e-?mailed|dispatched|shared|mailed|delivered|generated|couriered)|'
  r'(will|shall|should) (reach|arrive (in|at)|land in|come to) (you|your))[^.\n]*',
);

/// Points at policy papers, which renewal notices and receipts mention
/// too ("refer to your policy document"): only a hint.
final _issuedWeakRe = RegExp(
  r'policy (schedule|kit|bond|certificate)|schedule of (insurance|policy)|'
  r'policy documents?\b|(e-?policy|certificate of insurance|insurance certificate)|'
  r'\bis active\b|your policy (details|is ready)',
);

/// A premium payment that happened. Checked line by line, so "we have not
/// received your premium" never counts.
final _paidCueRe = RegExp(
  r'premium (payment )?receipt|payment receipt|renewal premium receipt|receipt (no|number|#)|'
  // "Contribution receipt." over a takaful text message's fields (#761).
  r'\b(takaful )?contribution (payment )?receipt\b|'
  // "Paid on: 20/11/2026" as its own field (#761): a payment that
  // happened on that day. "Last paid on" is history.
  r'^(premium |contribution |amount )?paid on\s*(:-|[:=\-])\s*(\d|'
  '$_mon'
  r')|'
  r'(we have |we\x27ve |we )?received (your |the )?(premium|contribution|payment|renewal premium|renewal contribution|amount)|'
  // "We have received your quarterly instalment premium of Rs. 4,167.61"
  // (#688).
  r'(we have |we\x27ve |we )?received (your |the )?((annual|yearly|half[- ]yearly|quarterly|monthly|renewal|regular|first|next|due|single|recurring|policy|insurance|instal+ment|emi|modal) ){1,3}(premium|contribution|instal+ment|payment)\b|'
  r'acknowledge?s? (with thanks )?(the )?receipt of|'
  // An underwriter's reply in a thread: "we confirm receipt of your
  // payment of Dhs 1,318.30" (#715).
  // Never the customer's own ask: "please confirm receipt of my payment".
  // "Premium of Rs 7,400.00 for Pol 31A770120934 received on 09-Dec-2026"
  // (#760): the premium's figure and its policy, then the verb.
  r'\b(premium|contribution|instal+ment)\b\s+(of\s+)?(rs\.?|inr|₹|aed|dhs?\.?)\s*\d[\d,]*(\.\d{1,2})?\s*(/-)?\s+(for|towards|against|under)\s+(your\s+)?(pol(icy)?|plan|contract)\b(?:[^.\n]|(?<=\b(no|pol))\.){0,40}?\s(has been |is |was )?(received|recd|rcvd|collected|realised|realized)\b|'
  r'(?<!\b(please|pls|plz|kindly|can you|could you|would you|to|you) )\bconfirm(s|ed)? (with thanks )?(the )?(receipt|realisation|realization) of (your |the )?((?!(of|for|on|under|towards|against|my|our|me|us)\b)[a-z\-]+ ){0,3}?(premium|payment|contribution|amount|cheque|remittance|transfer)\b|'
  r'payment (of [^\n]{1,120}? )?(has been |was |is )?(successfully )?(received|successful|confirmed|realised|realized|acknowledged|processed|completed|collected)|'
  r'successfully (paid|received|debited|deducted|charged|collected)|thank you for (your |the )?(premium |renewal )?payment|'
  // "Thank you for paying your renewal premium" (#688).
  r'thank you for (paying|making|remitting) (your |the )?((renewal|annual|quarterly|half[- ]yearly|monthly|instal+ment|policy) ){0,2}(premium|contribution|payment|instal+ment)\b|'
  r'(premium|contribution|instal+ment|amount|payment)( of [^\n]{1,120}?)? (has been|was|is) (successfully )?(paid|received|collected|credited|debited|deducted|charged|realised|realized)|'
  r'(premium|contribution) paid acknowledg|(paid|collected|received|debited|deducted|charged) successfully|payment confirmation|acknowledg(e)?ment of (premium|payment)|'
  // "We have received INR 14,118.00 on 13-11-2026", "Premium Received:
  // AED 9,555.87", "Auto debit successful", "The standing instruction for
  // your policy was processed successfully".
  r'\breceived (inr|rs\.?|aed|dhs?\.?|₹|usd|us\$)\s*\d|'
  // "Thanks! We got ₹ 12,480.00 towards your policy" (#749).
  r"\bwe(\x27ve| have)? got (inr|rs\.?|aed|dhs?\.?|₹|usd|us\$)\s*\d|"
  r'^(total )?(premium|contribution|instal+ment|amount|renewal premium)( amount)? (received|collected|debited|realised|realized)\b|'
  r'(auto[- ]?debit|debit|deduction|transaction|payment|standing instruction|nach|e-?mandate|si)\b(?:(?!regist|activat|set ?up|cancel|modif|revok|deactiv)[^.\n]){0,40}\b(was |is |has been )?(processed |executed )?successful(ly)?\b|'
  r'we have (debited|charged|collected)|'
  // "Amount paid: AED 541.35 by Apple Pay on 13/12/2026" under a UAE tax
  // invoice's table (#740): a paid figure on its own label, with how or
  // when it was paid. A schedule's "Premium paid: AED 6,200.00" field is
  // no receipt.
  r'^(total )?(amount|sum)( amount)? (paid|received|charged|collected)\s*(:-|[:=\-])?\s*(inr|rs\.?|₹|aed|dhs?\.?|usd|us\$|\$)\s*\d[\d,]*(\.\d{1,2})?\s*(/-)?\s+(by|via|using|through|on|vide|with)\b(?![^.\n]*\b(till|to date|so far|last year|previous|earlier)\b)|'
  // "Premium Rs.24,987.00 received for policy 239584459" (#715): a text
  // message's figure between the premium and its verb.
  r'\b(premium|contribution|instal+ment|renewal premium|prem)\.?\s*(amount\s*)?(of\s*)?(rs\.?|inr\.?|₹|aed|dhs?\.?|usd|us\$)\s*\d[\d,]*(\.\d{1,2})?\s*(/-)?\s*(has been |is |was )?(received|recd|rcvd|collected|realised|realized|credited|debited)\b|'
  // "UPI AutoPay of Rs.11,445.22 to CANARA HSBC LIFE INSURANCE executed on
  // 05-12-2026" (#715): a mandate's debit that went through. Never "will
  // be executed on", "is scheduled to be processed".
  r'\b(upi[- ]?autopay|auto[- ]?pay|auto[- ]?debit|e-?mandate|e-?nach|nach|ecs|standing instruction)\b(?:(?!regist|activat|set ?up|cancel|modif|revok|deactiv|fail|declin|bounc|reject)[^.\n]|(?<=\d)\.(?=\d)|(?<=\b(rs|inr|no))\.){0,80}?(?<!\b(will|shall|would|to|be|being|not|can|may) (have been )?)(?<!\b(will|shall|would|to|be|being|not|can|may) (have been )?(successfully )?)\b(executed|debited|deducted|processed|completed)\b(?! (soon|shortly|later|tomorrow))|'
  // "Rs.2,500.00 debited from a/c XX1234 on 03-12-2026 via UPI AutoPay to
  // <insurer>": the same debit with the mandate named after the verb.
  // "will be auto-debited through e-NACH" (#749) is still to come.
  r'(?<!\b(will|shall|would|to|be|being|not|can|may) (have been )?(auto[- ]?)?)\b(debited|deducted)\b(?:(?!fail|declin|bounc|reject|revers)[^.\n]|(?<=\d)\.(?=\d)|(?<=\b(rs|inr|no|a/c|ac))\.){0,80}?\b(via|through|by|using|under) (upi[- ]?autopay|auto[- ]?pay|e-?nach|nach|ecs|standing instruction|e-?mandate)\b|'
  // "Received from A. Kumar the sum of Rs. 12,345.50", "Rs 2,450 recd
  // against policy 1", "Premium acknowledgement".
  r'received (with thanks )?from\b[^\n]{1,80}?\b(a |the )?sum of|\b(recd|rcvd|rec\x27d)\b|'
  r'(premium|payment|contribution) acknowledge?ment|'
  r'تم استلام',
);

/// The cue sits in a clause that says it did not happen.
final _paidNegRe = RegExp(
  // "continues once the payment is received": a condition, not news.
  r"\b(not|n't|yet to|unable to|failed|unsuccessful|declined|could not|bounced|dishonou?red|reversed|once|upon|as soon as|until|unless)\b",
);

/// Lines that describe past payments or a statement, not a payment now.
final _paidHistoryLineRe = RegExp(
  r'\blast (premium )?(paid|payment)|previous|history|so far|till date|to date|'
  r'paid (up )?to\b|paid-up|premium paying term|premiums? paid (till|to)',
);

/// A statement, status report or certificate: never a premium receipt.
final _statementRe = RegExp(
  r'(annual )?(policy )?status report|statement of (account|policy|premium)|annual statement|'
  r'premium (paid )?certificate|tax (certificate|statement)|benefit illustration|'
  r'(fund|unit) statement',
);

/// A sentence that only points to a document kept elsewhere ("is available
/// on our customer portal", "download it from the app").
final _docPointerRe = RegExp(
  r'\b(is|are) (now )?available\b|\b(can|may) be (downloaded|viewed|accessed|obtained|generated)\b|\bdownload\b|'
  r'\bportal\b|\bwebsite\b|\bmobile app\b|\blog ?in\b|\bvisit\b|'
  // "Your annual statement shows the full history" under a premium
  // receipt (#741): a statement the mail refers to, not the mail itself.
  r'\b(shows|will show|lists|will list|includes|will include|contains|will contain|gives|will give|details|will detail)\b (the |all |your )?(full |complete |entire |whole )?(history|details|breakdown|transactions|movements)\b|'
  r'\b(your|the) (next |coming |upcoming )(annual |yearly |quarterly )?statement\b',
);

/// A quote, not a policy or a payment.
final _quoteMailRe = RegExp(
  r'\bquotation only\b|\bthis is (a|an|only a|just a|merely a) (quote|quotation)\b|'
  r'\bquoted (premium|price|amount)\b|\bquote (ref(erence)?|no\.?|number|id)\b|\bquote (is )?valid\b',
);

/// A quote, an offer or a payment link that expires or is valid till a
/// day: its own deadline, never a policy's (#696).
final _quoteExpiryRe = RegExp(
  r'\b(quote|quotation|offer|payment link)\b(?:[^.\n]|(?<=\brs)\.|(?<=\d)\.(?=\d)){0,40}?\b(expires?|expiring|expiry|lapses?|(is |remains |stays )?valid (till|until|up ?to|through|for|only)|is valid)\b',
);

/// Words that make the rest of their sentence a condition, a possibility,
/// a disclaimer or an illustration.
final _conditionalRe = RegExp(
  r'\b(if|in case( of)?|in the event( of| that)?|(is |are )?subject to|might|should you|unless|provided (that )?|only after|'
  r'quotation only|for illustration|illustrat(ion|ive)\w*)\b|'
  // "may" the verb, not the month ("15 May 2027", "May 26th").
  r"(?<!\d(st|nd|rd|th)?\s?)\bmay\b(?!\s*[\d'’])",
);

/// The end of a sentence: a stop that is no abbreviation's ("Rs.", "No.")
/// and no decimal point.
final _sentenceEndRe = RegExp(
  r'(?<!\b(rs|no|nos|dr|mr|mrs|ms|regn|reg|ltd|pvt|co|inc|st|vs|approx|incl|excl|e\.g|i\.e|etc|a/c|govt))[.!?](?=\s|$)',
);

/// [l] without its sentences that [re] finds.
String _withoutSentences(String l, RegExp re) {
  if (!re.hasMatch(l)) return l;
  final out = StringBuffer();
  var at = 0;
  for (final e in _sentenceEndRe.allMatches(l)) {
    final sentence = l.substring(at, e.end);
    if (!re.hasMatch(sentence)) out.write(sentence);
    at = e.end;
  }
  final rest = l.substring(at);
  if (!re.hasMatch(rest)) out.write(rest);
  return out.toString().trim();
}

/// [l] with each conditional clause cut out, from its marker to the end of
/// its sentence.
String _withoutConditional(String l) {
  if (l.isEmpty) return l;
  var out = l;
  for (var guard = 0; guard < 8; guard++) {
    final m = _conditionalRe.firstMatch(out);
    if (m == null) break;
    final end = _sentenceEndRe.firstMatch(out.substring(m.end));
    final stop = end == null ? out.length : m.end + end.end;
    out = '${out.substring(0, m.start)}${out.substring(stop)}';
  }
  return out.trim();
}

/// A request about how premiums are collected (auto debit, mandate) was
/// set up, changed or stopped: a service notice, not a payment.
final _serviceRe = RegExp(
  r'(deactivat|de-?register|cancel+(ation)?|revok|registration|activation|modification|setup|set up)\w* of (your |the )?'
  r'(auto[- ]?debit|e-?mandate|mandate|standing instruction|nach|ecs|si\b)|'
  // "collected through NACH as per the mandate registered with us" (#715)
  // names the mandate a debit uses: no service news.
  r'(?<!\b(?:as per|per|under|through|via|using|against) (?:the |your |our )?)'
  r'(auto[- ]?debit|e-?mandate|mandate|standing instruction|nach|ecs)( facility| request)? '
  r'(has been |stands |is |was )?(successfully )?(registered|activated|deactivated|cancel+ed|revoked|stopped|modified)(?! with (us|the bank|your bank))|'
  r'(your |the )?(service )?request (has been |was )?(successfully )?(processed|completed|executed|registered)|'
  // "Your request for change of nominee under policy 1880 has been
  // processed", "Your address has been updated in our records" (#761): a
  // change to the policy's records (nominee, address, contact details,
  // bank account) is servicing, never a policy issued or a payment.
  r'\b(change|changes|update|updation|correction|modification|addition|deletion|registration) (of|in|to) (the |your )?(nominee|nomination|appointee|address|communication address|contact (details|number|no\.?)|mobile (number|no\.?)|phone (number|no\.?)|e-?mail( id| address)?|bank (account|details)|kyc|name|assignee|assignment)( details)?\b(?:[^.\n]|(?<=\bno)\.){0,80}?\b(has been|have been|is|was|stands) (successfully )?(processed|completed|updated|effected|registered|done|carried out|recorded|changed)\b|'
  r'\b(your |the )?(nominee|nomination|appointee|address|communication address|contact (details|number)|mobile (number|no\.?)|phone (number|no\.?)|e-?mail( id| address)?|bank (account|details)|kyc)( details)? (has been|have been|is|was|stands) (successfully )?(updated|changed|modified|registered|recorded|corrected)\b|'
  // "Your e-NACH mandate (UMRN ...) for policy 08357227 has been
  // registered successfully" (#688).
  r'\b(auto[- ]?debit|e-?nach|e-?mandate|mandate|standing instruction|nach|ecs|auto[- ]?pay)\b(?:[^.\n]|(?<=\bno)\.){0,80}?\b(has been|is|was|stands) (now )?(successfully )?(registered|activated|deactivated|cancel+ed|revoked|stopped|modified|set up)\b',
);

/// Money the insurer pays the person (survival benefit, money back), not
/// a premium.
final _payoutRe = RegExp(
  r'survival benefit|(payout|pay-?out) (is )?(due|date)|money ?back (instal+ment|payout|benefit)|'
  r'loyalty additions? (payout|paid)|(maturity|survival) (payout|benefit) (is )?(due|payable)',
);

/// A premium is being asked for: outweighs a payout mention.
final _premiumAskRe = RegExp(
  r'(premium|contribution) (amount )?(is |was |will be |falls )?due|renewal (premium|contribution)|(premium|contribution) payable|'
  r'please pay|kindly pay|pay (inr|rs|aed|dhs?|₹)',
);

/// The policy has ended for good.
final _endedRe = RegExp(
  r'(policy|plan|contract|certificate)( (no\.?|number)\s*[:#\-]?\s*\S+| \S*\d\S*)? (has been|is|was|stands|now stands) (now )?'
  r'(surrendered|terminated|cancel+ed|foreclosed|discontinued|closed|foreclosed)|'
  r'(policy|plan|contract|certificate)( (no\.?|number)\s*[:#\-]?\s*\S+| \S*\d\S*)? (has |had )?(now )?lapsed|'
  r'(all )?(cover|coverage|benefits?) (has|have) (now )?ceased|'
  r'surrender (request )?(has been |was |is )?(successfully )?(processed|completed|approved|accepted|executed|paid|settled)|'
  // Never "the surrender value of Rs 41,000.00 will be credited after
  // processing" (#692): a request still to be processed.
  r'surrender value (of (?:(?!\b(will|shall|would|may|might|can|could|to be|once|after|upon|when)\b)[^\n]){1,60}? )?(has been |was |is )?(paid|credited|transferred|processed|remitted|released)|'
  r'(processed|completed|approved) (your |the )?(policy )?surrender|'
  // The surrender's money was paid (#692): "a payout of INR 1,000.00 for
  // Surrender has been credited to your account", "the surrender payout of
  // Rs. 52,340.50 ... has been transferred", "Your surrender amount of
  // ₹ 75,210.00 ... was credited". A decimal point inside an amount is no
  // sentence end. A partial surrender (a withdrawal from a unit linked
  // policy) ends nothing.
  r'(?<!partial )(?<!partial-)\bsurrender (payout|pay-?out|amount|proceeds|value|benefit|claim|payment)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,80}?\b(has been|have been|was|were|is now)\s+(successfully\s+)?(credited|paid|transferred|remitted|disbursed|settled|released|processed)\b|'
  r'\b(payout|pay-?out|amount|proceeds|payment|sum)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,40}?\b(for|towards|against|on account of|under) (the |your |full )?(policy )?surrender\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,80}?\b(has been|have been|was|were)\s+(successfully\s+)?(credited|paid|transferred|remitted|disbursed|settled|released|processed)\b|'
  // "We have credited Rs. 45,000.00 towards the surrender of your policy",
  // "Surrender proceeds credited to your account" (a headline with no
  // verb before it).
  r'\b(we have|we\x27ve|has been|have been|was|were)\s+(successfully\s+)?(credited|paid|transferred|remitted|disbursed)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,60}?\b(towards|for|against|on account of) (the |your )?(full )?(policy )?surrender\b|'
  r'(?<!partial )(?<!partial-)(?<![\w\-])surrender (payout|pay-?out|amount|proceeds|value|payment)\s+(credited|paid|transferred|remitted|disbursed)\s+(in)?to (your|the|a/?c|account|bank)\b|'
  // "Surrender of your policy no. 123456789 has been processed", "Your
  // surrender request for policy 40012233 has been processed". A request
  // only received, registered or under process ends nothing yet: the
  // policy stays in force until the insurer processes it.
  r'(?<!partial )(?<!partial-)\bsurrender (of (your |the |this )?(policy|plan|contract)|request)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,60}?\b(has been|was)\s+(successfully\s+)?(processed|completed|approved|executed|effected|paid|settled)\b|'
  r'\b(processed|completed|effected|executed) (the |your )?(full )?surrender of (your |the |this )?(policy|plan|contract)\b|'
  // "We have processed your request to surrender policy number 92588"
  // (#680), "the policy has therefore terminated".
  r'(processed|completed|approved|executed) (your |the )?request (to|for) surrender\b|'
  r'(policy|plan|contract|certificate)( (no\.?|number)\s*[:#\-]?\s*\S+| \S*\d\S*)? (has |had )?(therefore |thus |now |hence )?(terminated|ceased)\b(?! (on|from|w\.?e\.?f))|'
  // "We confirm the cancellation of your health insurance policy P/01/2026
  // from 21 December" (#680).
  r'\bconfirm (the )?cancel+ation of (your |the )?((?!(for|of|on|under|towards|against) )[a-z\-]+ ){0,4}?(policy|plan|cover|insurance|contract)\b|'
  r'\b(cover|policy|plan|cards? (issued )?under (this|the|your) policy)\b[^.\n]{0,20}\b(is|are) no longer (valid|in force|active)\b|'
  r'no longer in force|cancel+ation of (your |the )?policy (has been |is |was )?(processed|confirmed|completed|effected)|'
  // "the Health policy MED/2026/1247070 issued by Fidelity United is
  // under cancellation and now closed", "your policy ... has been
  // processed for cancellation and is now cancelled with effect from"
  // (#749): the state the policy is now in, after the steps that led there.
  r'\b(policy|plan|contract|certificate|cover)\b(?:(?!\b(mandate|auto[- ]?debit|auto[- ]?pay|standing instruction|nach|ecs|rider|add-?on|claim|request|appointment|booking|order|endorsement|renewal|card|account|loan|ticket)s?\b)(?:[^.\n]|(?<=\d)\.(?=\d))){1,120}?\b(and )?(is |has been |stands )?now (cancel+ed|closed|terminated)\b(?! (for|to) (new|fresh|further) (business|sales?|enrol+ments?))|'
  // "Policy P-1-2 ended on 23/11/2026 (cancelled)".
  r'(policy|plan|contract|certificate)( (no\.?|number)\s*[:#\-]?\s*\S+| \S*\d\S*)? (ended|terminated|cancel+ed|ceased) (on|from|w\.?e\.?f\.?|with effect)\b|'
  r'policy (has |had )?(now )?lapsed|policy stands lapsed|'
  // An app digest's policy line (#758): "SBI General · Family Floater
  // Health Insurance XXXXXX0339 lapsed · cover has ended", the cover and
  // its masked number, then its state as a field of its own.
  r'\b(policy|plan|insurance|cover|takaful)\s+[x*•]*\d{3,}\s+(lapsed|cancel+ed|terminated|surrendered)\s*(?:[·|;]|$)|'
  r'(?<!\b(if|unless|until|once|when|or)\b[^.\n]{0,60})(?<!\b(trial|free|bonus|rider|add-?on|benefit|offer|promo|complimentary|extended|warranty)\s)\b(cover|coverage)\s+(has|had)\s+(now\s+)?ended\b|'
  // "Policy 4410098771 was not renewed after the grace period and has
  // lapsed" (#696).
  r'\b(policy|plan|contract)\b[^.\n]{0,80}?\band (has|had) (now )?lapsed\b|'
  r'(policy|plan|contract)( (no\.?|number)\s*[:#\-]?\s*\S+| \S*\d\S*)? (is |has )?(now )?(in|gone into|moved to) (a )?lapsed? (state|status|condition|mode)|'
  r'(we have |we\x27ve |we )(now )?(cancel+ed|terminated|surrendered|closed) (your |the )(policy|plan|contract|cover)\b|'
  // "We have cancelled your car insurance policy 7432MT64233681" (#688).
  r'(we have |we\x27ve |we )(now )?(cancel+ed|terminated|surrendered) (your |the )((?!(for|of|on|under|towards|against|auto|mandate|standing)\b)[a-z\-]+ ){1,3}(policy|plan|contract|cover)\b(?!\s+(loan|mandate|endorsement|rider|add-?on|top-?up|request|change|renewal reminder))|'
  // "Policy status: Lapsed" on a line of its own (a table row).
  r'(?<![^\n])\s*[•▪►·*\-]*\s*(policy |plan |current |contract )?status\s*(:-|[:=\-])?\s*(lapsed|terminated|surrendered|cancel+ed|foreclosed|discontinued)\b|'
  // "As the renewal premium was not paid, the ULIP has lapsed" (#760):
  // a cover named by its product word.
  r'\b(the|your|this) (ulip|unit[- ]linked (insurance )?plan|insurance|takaful|mediclaim|cover|life cover)( (no\.?|number)\s*[:#\-]?\s*\S+| \S*\d\S*)? (has |had )(now )?lapsed\b|'
  // A life policy that ran its term (#696); see [_maturedRe].
  '${_maturedRe.pattern}',
);

/// A life policy that ran its full term and paid out (#696): "Your policy
/// 952482000 under Smart Wealth Plan matured on 8 Dec 2026", "The maturity
/// benefit of Rs 7,30,084.10 has been credited to your bank account", "the
/// maturity amount under policy 5543 was paid". Only what happened: "will
/// mature on", "maturity benefit is payable" and "will be credited" say
/// nothing has ended yet. A deposit's or a fund's maturity names no policy.
final _maturedRe = RegExp(
  r'\b(policy|contract)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,80}?\b(has |had )?(now )?matured\b(?! (deposit|fd|fund|bond|units?)\b)|'
  r'\bmaturity (benefit|claim( amount)?|sum assured)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,80}?\b(has been|have been|was|were|is now)\s+(successfully\s+)?(credited|paid|transferred|remitted|disbursed|settled|released)\b|'
  // "LIC: Maturity claim of Rs.4,62,144.00 for Policy 822467808 paid by
  // NEFT on 07/12/2026 to your bank a/c" (#715): a text message's
  // participle, with how it was paid. Never "will be paid by NEFT".
  r'\bmaturity (benefit|claim( amount)?|sum assured)\b(?:[^.\n]|\n(?=[a-z0-9])|\.(?=\d)|(?<=\b(no|rs|inr))\.){0,80}?(?<!\b(will|shall|would|to|can|could|may|might|must|be|being|not) (have been )?)\b(paid|credited|transferred|remitted|disbursed|settled) (by|via|through|vide|to|into|in) (neft|imps|rtgs|ecs|nach|upi|cheque|direct credit|bank transfer|your|the)\b|'
  // "Maturity amount of Rs.2,10,500.00 for Policy 912345670 credited by
  // NEFT": a maturity amount counts only under a policy, never an FD's.
  r'\bmaturity (amount|value|proceeds|pay-?out)\b(?:[^.\n]|\.(?=\d)|(?<=\b(no|rs|inr))\.){0,40}?\b(for|of|under|on) (your |the |this )?(pol(icy)?|plan|contract)\b(?:[^.\n]|\n(?=[a-z0-9])|\.(?=\d)|(?<=\b(no|rs|inr))\.){0,80}?(?<!\b(will|shall|would|to|can|could|may|might|must|be|being|not) (have been )?)\b(paid|credited|transferred|remitted|disbursed|settled) (by|via|through|vide|to|into|in) (neft|imps|rtgs|ecs|nach|upi|cheque|direct credit|bank transfer|your|the)\b|'
  r'\bmaturity (amount|value|proceeds|payout|pay-?out)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,40}?\b(of|under|for|on) (your |the |this )?(life )?(insurance )?(policy|contract)\b(?:[^.\n]|\.(?=\d)|(?<=\bno)\.){0,80}?\b(has been|have been|was|were|is now)\s+(successfully\s+)?(credited|paid|transferred|remitted|disbursed|settled|released)\b',
);

/// A policy cancellation that went through ("Your cancellation request has
/// been processed", "Cancellation effective 28/12/2026"). Counted only when
/// the mail is not about a mandate or a payment method.
final _cancelDoneRe = RegExp(
  r'cancel+ation (request )?(has been |is |was )?(now )?(successfully )?(processed|confirmed|completed|effected|approved|accepted|executed)|'
  r'policy cancel+ation (is |has been )?(confirmed|processed|completed|successful|approved)|'
  r'(?<![^\n])\s*(date of |policy )?cancel+ation (effective|date)( date| from| on)?\s*(:-|[:=\-])?\s*\S*\d',
);

/// Words that put a cancellation on a mandate, a card or a request rather
/// than on the policy.
final _cancelNotPolicyRe = RegExp(
  r'auto[- ]?debit|auto[- ]?pay|e-?mandate|\bmandate|standing instruction|\bnach\b|\becs\b|'
  r'recurring payment|\brider\b|add-?on|endorsement|appointment|\btrip cancel|'
  r'\bclaim\b[^.\n]{0,40}cancel|cancel\w*[^.\n]{0,20}\bclaim\b',
);

/// Says the lapse is for good: no revival or reinstatement is possible, so
/// a mention of the revival period does not make it a premium due.
final _noRevivalRe = RegExp(
  r'(cannot|can ?not|could not|can\x27t|no longer|will not) (now )?be (revived|reinstated|restored|renewed)|'
  r'(revival|reinstatement|grace) period (has )?(now )?(ended|expired|elapsed|lapsed|is over|over)\b|'
  r'not eligible for (revival|reinstatement)|(all )?(cover|coverage|benefits?) (has|have) (now )?ceased|'
  // "unpaid beyond the revival period ... terminated without any value"
  // (#680).
  r'beyond the (revival|reinstatement) period|terminated without (any )?value|'
  r'no (further )?benefits? (is |are )?(now )?payable',
);

/// Words before an ended match that make it about a mandate, a payment or
/// a request, not the policy ("the auto debit for policy 123 has been
/// cancelled").
final _endedNotPolicyRe = RegExp(
  r'(mandate|auto[- ]?debit|standing instruction|\bnach\b|\becs\b|\bsi\b|payment|transaction|instal+ment|endorsement|rider|add-?on|claim|trip)[^.\n]{0,40}$',
);

/// "The home insurance policy HB-1044667 assigned to Mashreq has been
/// cancelled" (#688): the policy, a few words about it, then the verb.
/// The words in between must not put the verb on a mandate, a payment, a
/// request or a claim.
final _endedLooseRe = RegExp(
  r'\b(policy|plan|contract|certificate)\b([^.\n]{1,60}?)\b(?:(has been|is|was|stands|now stands) (now )?(cancel+ed|terminated|surrendered|discontinued)|'
  // "your life insurance policy 77881 with ICICI Prudential Life has
  // lapsed" (#752).
  r'(has|had) (now )?lapsed)\b',
);

/// The words before "policy ... has been cancelled" put the verb on
/// something else (#688): "The auto-renewal on your policy ... has been
/// cancelled", "The mandate for your policy ...". The policy only follows
/// a preposition there.
final _endedOnOtherRe = RegExp(
  r'\b(auto[- ]?renew\w*|renewal|request|purchase|proposal|application|change|mandate|auto[- ]?pay)\b[^.\n]{0,30}\b(on|of|for|under|in|to|towards|against|from|with)( (your|the|this|that|my))?\s*$',
);

/// True when the mail says the policy itself has ended.
bool _endedHit(String t) {
  for (final m in _endedLooseRe.allMatches(t)) {
    final mid = m.group(2)!;
    if (_cancelNotPolicyRe.hasMatch(mid) ||
        RegExp(
          r'\b(payment|transaction|instal+ment|request|loan|card|cheque|renewal|reminder|booking|order|appointment|benefit|feature|facility|service|offer|purchase|proposal|application|quote|quotation|checkout|cart|enrol+ment|upgrade|change|surrender value)s?\b|'
          r'\b(will|would|may|shall|can|could|if|unless)\b',
        ).hasMatch(mid)) {
      continue;
    }
    final from = m.start < 60 ? 0 : m.start - 60;
    var before = t.substring(from, m.start);
    final cut = before.lastIndexOf(RegExp(r'[,;:]\s'));
    if (cut >= 0) before = before.substring(cut + 1);
    if (_endedNotPolicyRe.hasMatch(before)) continue;
    if (_endedOnOtherRe.hasMatch(before)) continue;
    return true;
  }
  for (final m in _endedRe.allMatches(t)) {
    final from = m.start < 60 ? 0 : m.start - 60;
    // Only the clause the match is in: "with the payment of the surrender
    // value, the policy stands terminated" is about the policy (#680).
    var before = t.substring(from, m.start);
    final cut = before.lastIndexOf(RegExp(r'[,;:]\s'));
    if (cut >= 0) before = before.substring(cut + 1);
    if (_endedNotPolicyRe.hasMatch(before)) continue;
    if (_endedOnOtherRe.hasMatch(before)) continue;
    // "Your partial surrender request has been processed": a withdrawal
    // from a unit linked policy, which stays in force (#692).
    if (RegExp(r'\bpartial(ly)?[\s\-]*$').hasMatch(before)) continue;
    return true;
  }
  if (_cancelDoneRe.hasMatch(t) && !_cancelNotPolicyRe.hasMatch(t)) {
    return true;
  }
  return false;
}

/// A grace period named only as over, never as a way back.
final _graceGoneRe = RegExp(
  // "was not received within the 30 day grace period" (#696).
  r"\b(not|never)( been)? (received|paid|renewed)\b[^.\n]{0,40}\b(within|in|during|by the end of) the( \d{1,3}[\s\-]?days?\x27?)? grace period\b|"
  r"\b(after|beyond|past) the (end of the )?(\d{1,3}[\s\-]?days?\x27? )?grace period\b|"
  r'\bgrace period (has |had )?(now )?(ended|expired|elapsed|lapsed|run out|is over|got over)\b',
);

/// A policy that ran out with no renewal (#749): "Your Family Floater
/// Health policy T376977943 with ManipalCigna expired on 10 September
/// 2026 and was not renewed. You are currently not covered." Never a
/// policy that will expire, nor a condition ("if you do not renew, you
/// are not covered").
final _expiredGoneRe = RegExp(
  r'\b(policy|plan|cover|insurance|takaful)\b(?:[^.\n]|(?<=\d)\.(?=\d)){0,80}?\b(has |had )?(expired|ended|ran out)\b(?:[^.\n]|(?<=\d)\.(?=\d)){0,40}?\b(and|but) (was|has|had|is) not (been )?renewed\b|'
  r'(?<!\b(if|unless|until|or)\b[^.\n]{0,60})\byou are (currently|now|no longer) (not )?(covered|insured)\b(?! (for|under|by) (this|the|these|that) (treatment|claim|item|expense|procedure|service))',
);

/// Offers a way back for a lapsed policy: it is still a premium due.
final _reviveRe = RegExp(
  // "restore your cover", never a plan named "Optima Restore" (#696).
  r'reviv|reinstat|\brestor(e|ing|ation)\b(?= (of )?(your|the|it|this|cover|policy|benefits?|protection|life))|grace period|pay [^.]{0,40}(to|and) (continue|keep|avoid|restore)|'
  r'before it lapses|to avoid (lapse|a break)|will lapse|may lapse',
);

PolicyEndReason? _endReasonOf(String t) {
  if (RegExp(r'surrender').hasMatch(t)) return PolicyEndReason.surrendered;
  // A policy that matured ran its term: neither lapsed, cancelled nor
  // surrendered, and the reasons know no other word (#696). Empty over
  // wrong.
  // "The policy terminates on payment of the maturity benefit" (#740):
  // the end that maturity brings.
  if (_maturedRe.hasMatch(t) &&
      !RegExp(r'\blaps|cancel+(ed|ation)|terminat').hasMatch(
        t.replaceAll(
          RegExp(
            r'\bterminat\w*\s+(up)?on\s+(the\s+)?(payment|settlement|disbursal|disbursement)\s+of\s+(the\s+)?maturity',
          ),
          '',
        ),
      )) {
    return null;
  }
  // A policy that lapsed and was then terminated ended by lapse: the
  // termination is what the lapse led to. Cancelled stays only when the
  // mail says the policy itself was cancelled.
  final lapsed = RegExp(
    r'(has |had |have |now |stands |status\s*[:\-]*\s*)lapsed|\(lapsed\)|lapsed (and|policy|status)|policy lapsed|due to (non-?payment|lapse)',
  ).hasMatch(t);
  final cancelled = RegExp(r'cancel+(ed|ation)|free[- ]look|at your request')
      .hasMatch(t);
  if (lapsed && !cancelled) return PolicyEndReason.lapsed;
  if (RegExp(r'lapse').hasMatch(t) && !RegExp(r'cancel|terminat').hasMatch(t)) {
    return PolicyEndReason.lapsed;
  }
  // A policy that only expired unrenewed was neither cancelled, lapsed
  // nor surrendered (#749): empty over wrong.
  if (_expiredGoneRe.hasMatch(t) &&
      !RegExp(r'cancel|terminat|surrender').hasMatch(t)) {
    return null;
  }
  return PolicyEndReason.cancelled;
}

/// Renewal cues that say a renewal or premium is being asked for.
final _renewalStrongRe = RegExp(
  r'due for renewal|renewal (notice|reminder|due|invitation|intimation|alert|details)|for renewal\b|'
  r'(is|are) (expiring|about to expire|due to expire|set to expire|due)\b|will expire|expiring on|'
  r'expir(y|ing|es) (soon|reminder|notice|alert)|(premium|contribution) (is |will be |falls )?due|(premium|contribution) due|'
  r'renew (your |the |it )?(policy |cover |plan |insurance )?(before|by|on or before|now|today|online|for)|'
  r'\blapse|grace period|before it expires|not (yet )?received (your |the )?(renewal )?premium|'
  r'time to renew|upcoming renewal|missed (paying|payment|the premium)|was due on|\b(falls|fell|becomes|became) due\b|'
  r'last (date|day) (to|for) (renew|pay)|(still |remains )unpaid|'
  // "Prem Rs.6125.75 of Pol 600123784 due 02-JAN-2027" (#680).
  r'\bprem\b\.?(?:[^.\n]|(?<=\d)\.(?=\d)|(?<=\brs)\.){0,60}?\bdue\b|'
  // "Premium Rs.23,017.00 for Pol No 308851045 due on 07-01-27" (LIC's
  // one-line reminder, #696): the premium's own figure, then its due day.
  r'\bpremium\s*(of\s*)?(rs\.?|inr|₹|aed|dhs?\.?)\s*\d[\d,]*(\.\d+)?(?:[^.\n]|(?<=\bno)\.){0,60}?\bdue\s+(on|by|date)\b|'
  // "Reminder: Premium for Pol 52T740156835 due on 15-Dec-2026" (#760):
  // the premium, its policy, then its due day, with no figure.
  r'\b(premium|prem|contribution|instal+ment)\b\.?\s+(for|of|on|under|towards|against)\s+(your\s+)?(pol(icy)?|plan|contract|certificate)\b(?:[^.\n]|(?<=\b(no|pol))\.|(?<=\d)\.(?=\d)){0,60}?\b(is\s+|falls\s+)?due\s+(on|by|date)\b|'
  // "Your policy 94763907571528 is set to auto-renew on 29 Dec 2026",
  // "Auto-renewal scheduled for your policy": a renewal coming up, paid by
  // a charge the insurer will make (#696).
  r'\b(is|are) (set|scheduled|due) to (be )?(auto[- ]?)?renew(ed)?\b|'
  r'\bauto[- ]?renewal (is |has been )?(scheduled|due|coming up)\b|'
  r'تجديد|ينتهي',
);

/// A cover that renews by itself (#741), read as a renewal coming up only
/// when the mail speaks of insurance: a gym's or a streaming plan's
/// membership renews on a date too.
final _selfRenewRe = RegExp(
  // "Your annual multi-trip travel insurance renews on 9 December 2026",
  // "Luna's cover renews soon", "Auto renewal on 10.11.2026", "Next
  // year's premium: Dhs. 760.81" (#741): a cover that renews by itself
  // is still a renewal coming up.
  r"\brenews? (automatically |itself )?(on|soon|in \d+ days|this (week|month))\b|\bauto[- ]?renew(al|s)? (on|from)\b|"
  r"\bnext (year'?s?|annual|renewal|term'?s?) premium\b",
);
final _coverWordRe = RegExp(
  r'insur|takaful|assuranc|\bpolic(y|ies)\b|\bcover\b|\bpremium\b(?! (plan|membership|subscription|account|tier|member))',
);

/// Renewal words a schedule or receipt prints too ("expiry date").
final _renewalRe = RegExp(
  r'due for renewal|renewal (notice|reminder|due|invitation|intimation|alert)|'
  r'(is|are) (expiring|about to expire|due to expire|set to expire|due)\b|will expire|expires on|expiring on|'
  r'expir(y|ing|es) (soon|reminder|notice|alert)|(premium|contribution) (is |will be |falls )?due|(premium|contribution) due|due date|'
  r'renew (your |the )?(policy |cover |plan |insurance )?(before|by|on or before|now|today|online)|'
  r'\blapse|grace period|before it expires|policy expir(y|es|ing)|renewal (premium|contribution)|'
  r'has expired|expired on|time to renew|upcoming renewal|ends on|cover ends|renewal date|'
  r'renew your [a-z ]{0,30}(policy|cover|plan|insurance)|up for renewal|'
  // "Health renewal | Policy HX-1 | due 14/02/2027": a renewal with its
  // due date printed.
  r'\brenewal\b[^\n]{0,80}\bdue (on |by )?\d{1,2}(st|nd|rd|th)?[\s/.\-]|'
  r'تجديد|ينتهي',
);

final _receiptWordsRe = RegExp(
  r'premium (payment )?receipt|payment receipt|receipt (no|number|#)|acknowledge?s? (with thanks )?(the )?receipt of|'
  r'receipt of (your )?(takaful )?contribution',
);

/// How plainly the mail states a completed premium payment, outside any
/// history table: 2 when a payment line carries its own amount ("we have
/// received your premium of AED 500"), 1 when the amount or date is only
/// in the few lines of its block, 0 when no payment is stated.
int _paidEvidence(List<String> lines, List<_Money> money, List<_Date> dates) {
  var best = 0;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty) continue;
    final m = _paidCueRe.firstMatch(l);
    if (m == null) continue;
    // "could not be processed", "we have not received", "payment received
    // failed": the clause says it did not happen.
    final from = m.start < 40 ? 0 : m.start - 40;
    if (_paidNegRe.hasMatch(l.substring(from, m.end)) ||
        RegExp(
          r'^\W*(but |and )?(has |was |is )?(failed|unsuccessful|declined|bounced|reversed|could not)',
        ).hasMatch(l.substring(m.end))) {
      continue;
    }
    if (_paidHistoryLineRe.hasMatch(l)) continue;
    // The block: this line and the lines around it, up to a blank or a
    // history row.
    var lo = i, hi = i;
    while (lo > 0 && i - lo < 2 && lines[lo - 1].isNotEmpty) {
      lo--;
    }
    while (hi + 1 < lines.length && hi - i < 8 && lines[hi + 1].isNotEmpty) {
      hi++;
    }
    if (money.any((x) => x.line == i)) return 2;
    final inBlock =
        money.any((x) => x.line >= lo && x.line <= hi) ||
        dates.any((d) => d.line >= lo && d.line <= hi);
    if (inBlock) best = 1;
  }
  return best;
}

/// A body line (not the subject) states a payment that happened.
bool _paidLineAt(List<String> lines) {
  for (var i = 1; i < lines.length; i++) {
    final m = _paidCueRe.firstMatch(lines[i]);
    if (m == null) continue;
    final from = m.start < 40 ? 0 : m.start - 40;
    if (_paidNegRe.hasMatch(lines[i].substring(from, m.end))) continue;
    if (_paidHistoryLineRe.hasMatch(lines[i])) continue;
    return true;
  }
  return false;
}

/// A line asks for a premium and that line, or the one after it, carries
/// an amount or a date.
bool _premiumAskWithFacts(
  List<String> lines,
  List<_Money> money,
  List<_Date> dates,
) {
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty || !_premiumAskRe.hasMatch(l)) continue;
    if (RegExp(r'as per (the |your )?schedule|as usual').hasMatch(l)) continue;
    bool near(int line) => line == i || line == i + 1;
    if (money.any((m) => near(m.line)) || dates.any((d) => near(d.line))) {
      return true;
    }
  }
  return false;
}

/// A line says the premium will be taken on a set day ("your premium will
/// be auto debited from your registered card on 11/12/2026"): a premium
/// due, collected by the insurer. An offer to set up auto debit is not.
bool _debitAhead(List<String> lines, List<_Date> dates) {
  final text = lines.join('\n');
  if (_debitOfferRe.hasMatch(text)) return false;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty || !_debitAheadRe.hasMatch(l)) continue;
    if (_paidNegRe.hasMatch(l)) continue;
    if (dates.any((d) => d.line == i || d.line == i + 1)) return true;
    if (dates.any(
      (d) => RegExp(r'debit date|date of debit').hasMatch(d.label),
    )) {
      return true;
    }
  }
  return false;
}

final _debitAheadRe = RegExp(
  // "The contribution of Dhs 9,605.25 for your Family Takaful Term
  // policy XXXXXX3129 will be debited on 01/12/2026" (#696).
  r'(premium|contribution|instal+ment|renewal amount|\b(an|the) amount)(?:[^.\n]|(?<=\bno)\.|(?<=\d)\.(?=\d)|(?<=\bdhs?)\.|(?<=\brs)\.|\.\.+){0,100}?\bwill be (auto[- ]?)?(debited|deducted|collected|charged)|'
  // "This is an advance notice of your premium collection", "Advance
  // intimation of premium debit".
  r'\badvance (notice|intimation|information|reminder) (of|for|about) (the |your )?(upcoming )?(renewal )?(premium|contribution|instal+ment|auto[- ]?debit|debit|deduction|collection)|'
  r'\b(amount|premium|contribution|instal+ment) to be (auto[- ]?)?(debited|deducted|collected|charged)\b|'
  // "Your auto debit of INR 29,442.00 for policy 87 is scheduled on".
  // "Auto debit of Rs 3,074.61 for policy XXXXXX9023 from e-mandate
  // (UMRN ...6923) is scheduled on 22nd Jan 2027" (#696).
  r'\b(auto[- ]?debit|debit|deduction|collection|auto[- ]?pay(ment)?)\b(?:[^.\n]|(?<=\d)\.(?=\d)|(?<=\brs)\.|\.\.+){0,100}?\b(is|has been) scheduled\b|'
  r'\b(auto[- ]?debit|debit|deduction|collection) (is )?scheduled (for|on)\b|'
  r'\b(upcoming|scheduled) (auto[- ]?debit|debit|deduction|collection) (of|for)\b|'
  r'\bwill (auto[- ]?)?(debit|deduct|collect|charge) (your |the )?(renewal )?(premium|contribution|instal+ment)|'
  // "Rs 24,000 will be debited via NACH on 05/01/2027", "UPI AutoPay of
  // Rs.11,445.22 to <insurer> will be executed on 05-01-2027" (#715): a
  // figure or a mandate's debit that is still to come.
  r'(rs\.?|inr|₹|aed|dhs?\.?|usd|us\$)\s*\d[\d,]*(\.\d{1,2})?\s*(/-)?\s*will be (auto[- ]?)?(debited|deducted|collected|charged)\b|'
  r'\b(upi[- ]?autopay|auto[- ]?pay|e-?nach|nach|ecs|e-?mandate)\b(?:[^.\n]|(?<=\d)\.(?=\d)|(?<=\b(rs|inr|no))\.){0,80}?\bwill be (executed|debited|deducted|processed|collected|presented)\b|'
  // "We will charge Rs. 29,076.78 to your card ending 3192 on 26 Dec 2026"
  // (#696).
  r'\bwe will (auto[- ]?)?(debit|deduct|collect|charge) (inr|rs\.?|aed|dhs?\.?|₹|usd|us\$|\$)\s*\d[\d,.]*\s+(to|from) (your|the) (registered )?(credit |debit )?(card|account|a/c|bank account|e-?mandate|mandate|upi|nach|bank)\b',
);

/// An invitation to start paying by auto debit, not a debit coming up.
final _debitOfferRe = RegExp(
  r'(set ?up|activate|enable|opt (in )?for|sign up( for)?|switch to|register for|enrol+ for|start using)( an?| the| your)? '
  r'(auto[- ]?debit|auto[- ]?pay|e-?mandate|standing instruction|nach|recurring payment)|'
  r'(auto[- ]?debit|auto[- ]?pay|e-?mandate|standing instruction)[^.\n]{0,30}\b(never miss|hassle[- ]free|convenien)',
);

final _receiptSubjectRe = RegExp(
  r'receipt|payment (was |is |has been )?(received|confirmation|successful|acknowledg)|(premium|contribution) (paid|received|collected)|paid successfully|thank you for (your )?payment|'
  r'(auto[- ]?debit|debit) (was |is )?successful',
);

/// The mail is first of all a premium receipt: its subject says so and
/// does not speak of a claim, or its first payment line comes before its
/// first claim line and names a premium, not a claim.
bool _receiptLeads(String subject, List<String> lines, List<_Money> money) {
  final claimSubj = RegExp(r'\bclaim|reimburse').hasMatch(subject);
  if (claimSubj) return false;
  if (_receiptSubjectRe.hasMatch(subject)) return true;
  int? firstPaid;
  int? firstClaim;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty) continue;
    final claimLine = RegExp(r'\bclaim|reimburse').hasMatch(l);
    if (firstClaim == null && claimLine && _claimCueRe.hasMatch(l)) {
      firstClaim = i;
    }
    if (firstPaid == null &&
        !claimLine &&
        _paidCueRe.hasMatch(l) &&
        !_paidNegRe.hasMatch(l) &&
        RegExp(r'premium|contribution|instal+ment').hasMatch(l)) {
      firstPaid = i;
    }
  }
  return firstPaid != null && (firstClaim == null || firstPaid < firstClaim);
}

InsuranceMailKind? _kindOf(
  String t,
  bool hasClaimRef, {
  required int paidEvidence,
  required bool premiumAsk,
  bool debitAhead = false,
  bool receiptFirst = false,
  bool? statement,
}) => decideInsuranceKind(
  insuranceKindSignals(
    t,
    hasClaimRef: hasClaimRef,
    paidEvidence: paidEvidence,
    premiumAsk: premiumAsk,
    debitAhead: debitAhead,
    receiptFirst: receiptFirst,
    statement: statement,
  ),
);

/// What a mail's event text says, one signal per fact (#760). The kind is
/// decided from these alone by [decideInsuranceKind], so each signal can
/// be tested on its own and in any combination. Public for tests only.
class InsuranceKindSignals {
  const InsuranceKindSignals({
    this.claimNews = false,
    this.claimMention = false,
    this.receiptLeads = false,
    this.endedPast = false,
    this.lapsedNow = false,
    this.revivalOffered = false,
    this.revivalClosed = false,
    this.revivalDated = false,
    this.expiredUnrenewed = false,
    this.payout = false,
    this.premiumAsk = false,
    this.service = false,
    this.statement = false,
    this.issuedEvent = false,
    this.renewButtonOnly = false,
    this.paidEvidence = 0,
    this.receiptOnly = false,
    this.renewalAsk = false,
    this.expiryAhead = false,
    this.debitAhead = false,
    this.papersMentioned = false,
    this.renewalMention = false,
  });

  /// A claim's own news: claim words with a claim cue, or a cashless
  /// pre-authorisation's news.
  final bool claimNews;

  /// Claim words with a claim number or a claim cue, news or not.
  final bool claimMention;

  /// The subject or the first news is a premium receipt with its figure.
  final bool receiptLeads;

  /// Past tense: the policy has ended (lapsed, cancelled, surrendered,
  /// terminated, matured).
  final bool endedPast;

  /// The policy's state now is lapsed ("has lapsed", "stands lapsed",
  /// "Status: Lapsed"): ended, whatever revival it offers next.
  final bool lapsedNow;

  /// A way back is offered (revival, reinstatement, a grace period).
  final bool revivalOffered;

  /// No way back is left (the revival period is over).
  final bool revivalClosed;

  /// The way back has its own calendar deadline ("revive it by paying
  /// Rs 9,100 before 30/04/2027"): a premium due by that day.
  final bool revivalDated;

  /// The policy expired and was not renewed.
  final bool expiredUnrenewed;

  /// Money paid to the person (a payout, a refund).
  final bool payout;

  /// A premium is asked for with its own figure or date.
  final bool premiumAsk;

  /// A service request's notice ("your request has been processed").
  final bool service;

  /// A statement or a certificate of premiums paid.
  final bool statement;

  /// The policy was issued, renewed or is now active: an event, never
  /// a policy only described as "issued by" its insurer.
  final bool issuedEvent;

  /// A "Renew now" button is the only renewal word, under papers.
  final bool renewButtonOnly;

  /// How plainly a completed payment is stated: 0, 1 or 2.
  final int paidEvidence;

  /// Receipt words, and no word that the policy was issued or renewed.
  final bool receiptOnly;

  /// A renewal or premium asked for (renewal notice, premium due).
  final bool renewalAsk;

  /// Future tense: the policy will expire or lapse ("will expire on",
  /// "is expiring", "expires on", "due to expire").
  final bool expiryAhead;

  /// The premium will be debited on a set day.
  final bool debitAhead;

  /// Policy papers are mentioned (schedule, certificate).
  final bool papersMentioned;

  /// Renewal words that a schedule or receipt prints too.
  final bool renewalMention;
}

/// The insurance kind from [InsuranceKindSignals] (#760): one scored
/// decision. Every signal that is present votes for one kind (or for none
/// at all) with its weight; the strongest vote wins, and a tie goes to
/// the vote listed first. A kind's score is its strongest signal, never a
/// sum, so many weak renewal words never outvote one plain event. Tense
/// decides between renewal and end: an expiry still ahead votes for a
/// renewal due, an expiry, lapse or end in the past for an ended policy.
/// A premium's figure alone casts no vote.
InsuranceMailKind? decideInsuranceKind(InsuranceKindSignals s) {
  final votes = <(InsuranceMailKind?, int)>[];
  void vote(bool when, InsuranceMailKind? k, int w) {
    if (when) votes.add((k, w));
  }

  // A lapse that happened has ended the policy, even with a revival
  // offered in general words ("you may revive it within 2 years"): a
  // revived policy is the person's next step, not this mail's news. A way
  // back with its own deadline ("pay before 30/04/2027") is a premium due
  // by that day, and so is any other end with a way back offered.
  final ended =
      s.expiredUnrenewed ||
      (s.endedPast &&
          (!s.revivalOffered ||
              s.revivalClosed ||
              (s.lapsedNow && !s.revivalDated)));
  final paid =
      !s.statement &&
      (s.paidEvidence == 2 || (s.paidEvidence == 1 && !s.service));
  vote(ended && !s.claimMention, InsuranceMailKind.policyEnded, 100);
  vote(
    s.claimNews && !(s.receiptLeads && s.paidEvidence == 2),
    InsuranceMailKind.claimUpdate,
    90,
  );
  vote(ended, InsuranceMailKind.policyEnded, 80);
  // Money paid to the person is no premium event unless a premium is
  // asked for with its own figure or date.
  vote(s.payout && !s.premiumAsk, null, 70);
  vote(
    s.renewButtonOnly &&
        !s.claimMention &&
        s.paidEvidence == 0 &&
        !s.debitAhead,
    InsuranceMailKind.policyIssued,
    60,
  );
  vote(
    s.issuedEvent && !(paid && s.receiptOnly),
    InsuranceMailKind.policyIssued,
    50,
  );
  vote(paid, InsuranceMailKind.premiumPaid, 40);
  vote(s.service && !s.renewalAsk, null, 35);
  vote(
    s.renewalAsk || s.debitAhead || s.expiryAhead,
    InsuranceMailKind.renewalDue,
    30,
  );
  vote(s.papersMentioned && !s.statement, InsuranceMailKind.policyIssued, 20);
  vote(s.renewalMention, InsuranceMailKind.renewalDue, 10);
  if (votes.isEmpty) return null;
  var best = votes.first;
  for (final v in votes.skip(1)) {
    if (v.$2 > best.$2) best = v;
  }
  return best.$1;
}

/// "The critical illness policy issued by ManipalCigna will expire on":
/// who issued a policy describes it; it is no news that it was issued.
final _issuedByRe = RegExp(
  // "Your policy is issued by ACKO" is the news itself: a verb with its
  // auxiliary is an event, a bare participle describes.
  r'(?<!\b(is|are|was|were|been|be|being|get|gets|got|now|just|successfully|duly) )\b(issued|underwritten|provided|offered|sold|serviced|arranged) (by|through|via|under|in the name of|to you by)\b',
);

/// Future tense of expire or lapse (#760): the end is still ahead.
final _expiryAheadRe = RegExp(
  r'\bwill (expire|lapse|end|run out|cease)\b|\b(is|are) (expiring|about to (expire|lapse)|due to (expire|lapse)|set to expire|going to expire)\b|'
  r'\bexpir(es|ing) (on|in|soon|by|within|this|next)\b|\bdue (for|to) (expire|expiry|renewal)\b',
);

/// The policy is lapsed now, said in the past or as its state.
final _lapsedNowRe = RegExp(
  r'\b(has|had|have|stands|now stands)( now)? lapsed\b|\b(is|has gone|has moved) (now )?(in|into|to) (a )?lapsed? (state|status|condition|mode)\b|'
  r'(?<![^\n])\s*[•▪\-*]*\s*(policy |plan |current |contract )?status\s*(:-|[:=\-])?\s*\**lapsed\b',
);

/// A way back with a calendar deadline of its own (#760): "revive it by
/// paying Rs 9,100.00 before 30/04/2027", "pay Rs. 6,200 to restore your
/// cover before 31/03/2027". "Within 2 years" names no day.
bool _revivalDated(String t) {
  final re = RegExp(
    r'\b(reviv\w*|reinstat\w*|restor\w*|pay\w*)\b(?:[^.\n]|(?<=\d)\.(?=\d)|(?<=\brs)\.){0,100}?\b(before|by|on or before|till|until|latest by|no later than)\s+',
  );
  for (final m in re.allMatches(t)) {
    final tail = t.substring(m.end, (m.end + 24).clamp(0, t.length));
    final d = _dateRe.firstMatch(tail);
    if (d != null && d.start == 0) return true;
  }
  return false;
}

/// The signals [decideInsuranceKind] reads, taken from a mail's event
/// text. Public for tests only.
InsuranceKindSignals insuranceKindSignals(
  String t, {
  bool hasClaimRef = false,
  int paidEvidence = 0,
  bool premiumAsk = false,
  bool debitAhead = false,
  bool receiptFirst = false,
  bool? statement,
}) {
  // A maturity claim paid is the policy's end, not a claim on it (#740):
  // "Maturity claim paid" over "Your policy has matured".
  final tc = _maturedRe.hasMatch(t)
      ? t.replaceAll(RegExp(r'\bmaturity (benefit )?claims?\b'), 'maturity')
      : t;
  final claimish =
      (_claimWordRe.hasMatch(tc) &&
          (hasClaimRef || _claimCueRe.hasMatch(tc))) ||
      _preauthNews(tc);
  // "was not received within the grace period. The policy has lapsed":
  // a grace period that ran out offers no way back (#688).
  final endedPast = _endedHit(t);
  final revivalOffered = _reviveRe.hasMatch(t.replaceAll(_graceGoneRe, ''));
  // "Your renewed policy document will be sent within 24 hours": a
  // payment for a renewal whose papers are still to come is the receipt.
  // With the papers still to come, "Thank you for renewing with us" thanks
  // the person for the payment (#688). Who issued a policy only describes
  // it (#760).
  final papersToCome = _docToComeRe.hasMatch(t);
  final issuedText =
      (papersToCome
              ? t
                    .replaceAll(_docToComeRe, '')
                    .replaceAll(
                      RegExp(
                        r'thank you for (buying|purchasing|renewing|choosing)\b[^.!\n]*',
                      ),
                      '',
                    )
              : t)
          .replaceAll(_issuedByRe, 'by');
  final issuedEvent = _issuedStrongRe.hasMatch(issuedText);
  // A "Renew now" button standing alone on its line, under a policy's
  // papers and nothing else that speaks of renewal, is the insurer's
  // standing link, not a renewal coming up (#752).
  final unbuttoned = t.replaceAll(_renewButtonRe, '');
  final buttonOnly =
      unbuttoned.length != t.length &&
      _issuedWeakRe.hasMatch(t) &&
      !_renewalStrongRe.hasMatch(unbuttoned) &&
      !_renewalRe.hasMatch(unbuttoned) &&
      !_selfRenewRe.hasMatch(unbuttoned);
  return InsuranceKindSignals(
    claimNews: claimish && (_claimCueRe.hasMatch(tc) || _preauthNews(tc)),
    claimMention: claimish,
    receiptLeads: receiptFirst,
    endedPast: endedPast,
    lapsedNow: endedPast && _lapsedNowRe.hasMatch(t),
    revivalOffered: revivalOffered,
    revivalClosed: _noRevivalRe.hasMatch(t),
    revivalDated: _revivalDated(t),
    expiredUnrenewed: _expiredGoneRe.hasMatch(t),
    payout: _payoutRe.hasMatch(t),
    premiumAsk: premiumAsk,
    service: _serviceRe.hasMatch(t),
    statement: statement ?? _statementRe.hasMatch(t),
    issuedEvent: issuedEvent,
    renewButtonOnly: buttonOnly,
    paidEvidence: paidEvidence,
    receiptOnly:
        _receiptWordsRe.hasMatch(t) && !RegExp(r'renewed|issued').hasMatch(t),
    renewalAsk:
        _renewalStrongRe.hasMatch(t) ||
        (_selfRenewRe.hasMatch(t) && _coverWordRe.hasMatch(t)),
    expiryAhead: _expiryAheadRe.hasMatch(t),
    debitAhead: debitAhead,
    papersMentioned: _issuedWeakRe.hasMatch(t),
    renewalMention: _renewalRe.hasMatch(t),
  );
}

/// The money of an ended policy's mail (#760): the premium it owed, under
/// a premium label of its own, and any other sum it names (a refund, a
/// surrender or maturity value), which tells only the currency. Two
/// different premiums leave the premium empty.
({_Money? premium, _Money? other}) _endedMoney(List<_Money> money) {
  final premiumLabel = RegExp(
    r'\b(premium|contribution|instal+ment|arrears?)\b(?![^\n]*\b(refund|surrender|maturity|paid back)\b)',
  );
  final otherLabel = RegExp(
    r'\b(refund|refundable|surrender|maturity|payout|pay-?out|proceeds|credited|amount|value|paid)\b',
  );
  final premiums = [
    for (final m in money)
      if (!m.option &&
          premiumLabel.hasMatch(m.label) &&
          !RegExp(r'\b(sum|cover|total paid|paid (so far|till|to date))\b')
              .hasMatch(m.label))
        m,
  ];
  _Money? only(List<_Money> l) =>
      {for (final m in l) '${m.currency}${m.minor}'}.length == 1
      ? l.first
      : null;
  // A base premium, its tax and the total: the total is what it owed.
  final premium =
      only(premiums) ??
      only([
        for (final m in premiums)
          if (RegExp(r'\b(total|payable|outstanding|due)\b').hasMatch(m.label))
            m,
      ]);
  _Money? other;
  for (final m in money) {
    if (m.option || RegExp(r'\bsum (insured|assured)\b').hasMatch(m.label)) {
      continue;
    }
    if (otherLabel.hasMatch(m.label)) {
      other = m;
      break;
    }
  }
  return (premium: premium, other: other);
}

/// A renewal button alone on its line ("Renew Now", "Renew online").
final _renewButtonRe = RegExp(
  r'^[\W_]*renew( (now|today|online|policy|your policy|here))?[\W_]*$',
  multiLine: true,
);

// ---- promotions ----------------------------------------------------------------

final _promoCues = <RegExp>[
  RegExp(
    r'get (a |an |your )?(free |instant )?quotes?\b|quote now|compare (quotes|plans)|request a quote',
  ),
  RegExp(
    r'buy now|buy (online|today)|explore (our )?plans|view plans|check (out )?plans|know more about our',
  ),
  RegExp(
    r'(starting|starts|plans|premiums?) (at|from) |as low as|only (aed|dhs|rs|₹|inr)',
  ),
  RegExp(
    r'\d+\s?% (off|discount)|discount of|special (offer|price|rate)|exclusive (offer|deal|benefit)|limited[- ]time|offer (ends|valid)',
  ),
  RegExp(
    r'newsletter|webinar|blog|tips (for|to)|did you know|read more|health tips|monthly digest',
  ),
  RegExp(r'refer (a|your) friend|referral'),
  RegExp(r'pre-?approved|introducing|launch(ed|ing)? (our|a|the) new|new plan'),
  RegExp(
    r'complimentary (travel |purchase )?(insurance|cover)|card benefit|cardholders? (enjoy|get)|with your (credit|debit) card',
  ),
  RegExp(
    r'protect (your|what)|secure your (family|future|loved)|why wait|don\x27t miss|hurry',
  ),
  RegExp(
    r'add (a |an )?(home|travel|health|motor|life|term)[a-z ]* (cover|plan|policy|insurance)|also (cover|protect)|top-?up plan|upgrade your (cover|plan)|'
    // A cross sell for another cover's renewal (#752): "Why not renew
    // your health cover with us too?", "Renew your car insurance with us
    // and save 15%".
    r'\bwhy not (renew|buy|insure|switch|move)\b|\b(renew|switch|move) your [a-z ]{0,20}(cover|policy|insurance) (with us|to us)\b',
  ),
];

int _promoScore(String t) => _promoCues.where((r) => r.hasMatch(t)).length;

// ---- money ---------------------------------------------------------------------

const _curMark =
    r'(?:\bAED(?![a-z])|\bUAE\s+Dirhams?\b|\bDirhams?\b|\bDhs?(?![a-z])\.?|د\.إ\.?|درهم|\bINR(?![a-z])|\bRs(?![a-z])\.?|₹|\bRupees\b|'
    // "$1,559.00", "$500,000" (#740): a bare dollar sign is US dollars.
    r'\bUSD(?![a-z])|\bUS\s?\$|\bUS\s+Dollars?\b|'
    // A dollar sign with its country's letters (#752): "S$3,505.67",
    // "A$ 980", "HK$1,200"; Malaysian ringgit as "RM 1,250.00".
    r'\b(?:SG?|AU?|CA?|HK|NZ)\$|\bRM(?![a-z])\.?|(?<![A-Za-z])\$|\bEUR(?![a-z])|€|\bGBP(?![a-z])|£|'
    // Any other ISO code a travel claim or an offshore plan prints
    // ("Paid amount: SGD 2,557.00", "THB 53,145.00", #749), in capitals.
    '\\b(?:$_otherIsoCodes)(?![A-Za-z]))';

/// ISO 4217 codes read beside a figure, besides AED, INR, USD, EUR and GBP.
const _otherIsoCodes =
    'SGD|THB|SAR|QAR|OMR|KWD|BHD|CAD|AUD|CHF|JPY|MYR|LKR|NZD|HKD|CNY|ZAR|NPR|PKR|BDT';
const _num =
    r'(\d{1,3}(?:,\d{2})+,\d{3}(?:\.\d{1,2})?|\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)';
const _scale = r'(?:\s*(lakhs?|lacs?|lac|crores?|cr\b|l(?![a-z0-9])))?';

/// [_num] beside a currency mark, which may also be written the European
/// way (#745): "EUR 652,00", "€ 1.234,56", "USD 12.500".
const _numMoney =
    r'(\d{1,3}(?:,\d{2})+,\d{3}(?:\.\d{1,2})?|\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|'
    r'\d{1,3}(?:\.\d{3})+,\d{2}(?![\d,.])|\d{1,7},\d{2}(?![\d,.])|\d{1,3}(?:\.\d{3})+(?![\d,.])|'
    r'\d+(?:\.\d{1,2})?)';

final _moneyRe = RegExp(
  '(?:($_curMark)\\s*$_numMoney$_scale(?:/-)?|$_numMoney$_scale(?:/-)?\\s*($_curMark))',
  caseSensitive: false,
);

/// "(AED)", "(in ₹)", "in INR": the currency a label names for a bare figure.
final _labelCurRe = RegExp(
  r'\((?:in\s+)?(aed|dhs?|inr|rs\.?|₹|usd|dirhams?)\)|\bin\s+(aed|inr|rs\.?|₹|usd|dirhams?)\b',
  caseSensitive: false,
);

/// A line that only says what currency the figures are in.
final _amountsNoteRe = RegExp(
  r'^\W*(?:(?:all|the)\s+)?(?:amounts?|figures?|values?|premiums?|fig\.?)\s+(?:are\s+|shown\s+|stated\s+)?(?:in\s+)?'
  r'(aed|dhs?\.?|inr|rs\.?|₹|rupees|usd|dirhams?)\W*$',
  caseSensitive: false,
);
final _bareNumRe = RegExp(r'(?:^|[:\s])' + _num + r'(?:/-)?\s*$');

/// "Sum Insured: 25 Lakh": a bare figure in lakh or crore, which is rupees
/// unless the mail names another single currency.
final _bareScaledRe = RegExp(
  r'(?:^|[:\s])' + _num + r'\s*(lakhs?|lacs?|lac|crores?|cr)\b\.?(?:/-)?\s*$',
  caseSensitive: false,
);

String? _isoOf(String mark) {
  final m = mark.trim().toLowerCase().replaceAll('.', '');
  if (m == 'aed' ||
      m.startsWith('dh') ||
      m.startsWith('uae') ||
      m.startsWith('dirham') ||
      m == 'د إ' ||
      m.startsWith('د')) {
    return 'AED';
  }
  if (m == 'inr' || m == 'rs' || m == '₹' || m == 'rupees') return 'INR';
  if (m == 's\$' || m == 'sg\$') return 'SGD';
  if (m == 'a\$' || m == 'au\$') return 'AUD';
  if (m == 'c\$' || m == 'ca\$') return 'CAD';
  if (m == 'hk\$') return 'HKD';
  if (m == 'nz\$') return 'NZD';
  if (m == 'rm') return 'MYR';
  if (m == 'usd' || m.startsWith('us') || m == '\$') return 'USD';
  if (m == 'eur' || m == '€') return 'EUR';
  if (m == 'gbp' || m == '£') return 'GBP';
  final up = m.toUpperCase();
  if (RegExp('^($_otherIsoCodes)\$').hasMatch(up)) return up;
  return null;
}

int? _minorOf(String n, String? scale) {
  // "1.234,56" and "652,00": a European decimal comma; "12.500": a
  // European thousands point.
  if (RegExp(r'^\d{1,3}(\.\d{3})*,\d{2}$|^\d{1,7},\d{2}$').hasMatch(n)) {
    n = n.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(n)) {
    n = n.replaceAll('.', '');
  }
  final v = double.tryParse(n.replaceAll(',', ''));
  if (v == null) return null;
  var mult = 1.0;
  final s = scale?.toLowerCase() ?? '';
  if (s.startsWith('lakh') || s.startsWith('lac') || s == 'l') mult = 100000;
  if (s.startsWith('cr')) mult = 10000000;
  return (v * mult * 100).round();
}

class _Money {
  _Money(
    this.minor,
    this.currency,
    this.label,
    this.line, {
    this.option = false,
    this.indianScale = false,
    this.clause = '',
    this.after = '',
    this.confirmed = false,
  });
  final int minor;

  /// The same sum is also written out in words next to the figure
  /// ("Rs. 44,011.00 (Rupees Forty Four Thousand Eleven only)"), as a
  /// receipt states the amount it acknowledges.
  final bool confirmed;

  /// Lower-case words right after the figure, to the end of its sentence
  /// ("was transferred on 25/11 to your account").
  final String after;

  /// Lower-case words of the sentence the figure sits in, up to the figure.
  final String clause;

  /// A bare figure written in lakh or crore, with no currency of its own.
  final bool indianScale;
  final String currency;

  /// On a line of other options ("SI 15 lakh - Premium Rs 9,000"): a quote
  /// for another cover, not this policy's premium.
  final bool option;

  /// Lower-case words that name the figure (the text before it on its line,
  /// or the line above when it stands alone).
  final String label;
  final int line;
}

bool _hasWords(String s) => RegExp(r'[a-z\u0600-\u06ff]{3,}').hasMatch(s);

final _weekdayTailRe = RegExp(
  r'\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun)\.?,?\s*$',
  caseSensitive: false,
);

String _labelBefore(List<String> lines, int i, String before) {
  // "Premium collected: AED 1,710.00 | Start 28/12/2026": a bar ends the
  // field before it, so a figure's label is its own segment's words.
  final bar = before.lastIndexOf('|');
  if (bar >= 0 &&
      RegExp(r'[A-Za-z\u0600-\u06ff]{2,}')
          .hasMatch(before.substring(bar + 1))) {
    before = before.substring(bar + 1);
  }
  var label = before
      .replaceFirst(_weekdayTailRe, '')
      .replaceAll(_labelCurRe, ' ')
      // "Renewal premium :-", "Amount claimed =", "Debit date -": the
      // separator is not part of the label.
      .replaceAll(RegExp(r'(?:\s*(?::-|:|=|-|–|—))+\s*$'), '')
      .replaceAll(RegExp(r'\s+(?=[:\-]?\s*$)'), '')
      .trim()
      .toLowerCase();
  if (!RegExp(r'[a-z\u0600-\u06ff]{2,}').hasMatch(label) && i > 0) {
    label = lines[i - 1].toLowerCase();
  }
  // "Gross  Premium" over "(incl. tax)  Dhs 2,497.59" (#696): a label
  // wrapped onto the figure's line keeps its first half.
  if (i > 0 &&
      RegExp(
        r'^\(\s*(incl\.?|inclusive( of)?|including|excl\.?|exclusive( of)?|excluding|with|w/)\s*[a-z%0-9 .&/]{0,20}\)$',
      ).hasMatch(label) &&
      !_digitRe.hasMatch(lines[i - 1]) &&
      _hasWords(lines[i - 1])) {
    label = '${lines[i - 1].trim().toLowerCase()} $label';
  }
  // "Total Premium incl." over "VAT: AED 2,478.50" (#715): a label cut
  // after a word that needs more ("incl.", "inclusive of", "plus") goes on
  // on the figure's line.
  // Only the words after the line's last figure are the label's start.
  final prevTail = i > 0
      ? lines[i - 1].substring(
          (RegExp(r'\d(?!.*\d)').firstMatch(lines[i - 1])?.end ?? 0),
        )
      : '';
  if (i > 0 &&
      RegExp(
        r'\b(incl\.?|including|inclusive( of)?|excl\.?|excluding|exclusive of|with|plus|of|and|&)\s*$',
        caseSensitive: false,
      ).hasMatch(prevTail) &&
      RegExp(r'^[a-z%0-9 .&/()]{2,20}$').hasMatch(label) &&
      RegExp(
        r'premium|contribution|amount|total|payable|sum',
        caseSensitive: false,
      ).hasMatch(prevTail)) {
    label = '${prevTail.trim().toLowerCase()} $label';
  }
  if (label.length > 60) label = label.substring(label.length - 60);
  return label;
}

/// Labels a bare figure must carry to take the mail's one currency.
final _bareMoneyLabelRe = RegExp(
  r'premium|contribution|amount|sum (insured|assured)|total|payable|paid|instal+ment|cover(age)?\b|\bidv\b',
);

/// A number labelled as a reference ("Policy No. - 31545884", "Receipt
/// number: 99120034"): five digits or more, no separators.
final _labelledNumberRe = RegExp(
  r'\b(?:no|number|num|id|ref(?:erence)?|#)\.?\s*(?::-|[:#\-=])?\s*(\d{5,})(?![\d,.]?\d)',
  caseSensitive: false,
);

/// A reference that mixes letters and digits printed after a reference
/// word ("Policy number: DH3907909", "for policy DH3907909", "Cert. No.
/// RS4471902"): its letters may spell a currency, but it is never money.
final _alnumRefRe = RegExp(
  // Only words that name a reference: "Claim: AED936" and "Quote: AED1200"
  // are sums.
  r'\b(?:polic(?:y|ies)|certificate|cert|contract|ref(?:erence)?|no|number|num|id|member)\b\.?'
  r'(?:\s*(?:no|number|num|id)\b\.?)?\s*(?::-|[:#\-=])?\s*([a-z]{1,5}[\-/]?\d[a-z0-9]*)\b',
  caseSensitive: false,
);

String _alnumKey(String s) =>
    s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// True when a figure the money pattern matched is part of a longer code
/// of letters and digits (#715): "DH3907909" is a policy number, not
/// AED 3,907,909. The currency's letters are glued to the digits with no
/// space or stop, and the code is a long run of plain digits, runs on into
/// more letters or digits, sits inside a longer code ("P/DH3907909",
/// "XDH39"), or is printed elsewhere in the mail as a reference.
bool _gluedToCode(
  String l,
  RegExpMatch m,
  String mark,
  String n,
  Set<String> refTokens,
) {
  final markFirst = m.group(1) != null;
  final before = m.start > 0 ? l[m.start - 1] : '';
  final after = m.end < l.length ? l[m.end] : '';
  final alnum = RegExp(r'[A-Za-z0-9]');
  final plain = RegExp(r'^\d+$').hasMatch(n);
  if (markFirst) {
    // Only a currency written in letters ("Dh", "Rs", "AED", "INR") that
    // touches the digits can be a code's prefix; "₹2,808", "Rs.36000" and
    // "AED 1,500" are money.
    final glued =
        RegExp(r'[A-Za-z]$').hasMatch(mark) &&
        l.substring(m.start, m.end).startsWith(mark) &&
        !RegExp(r'\s').hasMatch(
          l.substring(m.start + mark.length, m.end).split(RegExp(r'\d')).first,
        );
    if (!glued) return false;
    if (alnum.hasMatch(before) ||
        before == '/' ||
        before == '_' ||
        (before == '-' && m.start > 1 && alnum.hasMatch(l[m.start - 2]))) {
      return true;
    }
    if (plain && (alnum.hasMatch(after) || after == '/' || after == '_')) {
      return true;
    }
    if (plain && n.length >= 6) return true;
    return plain && refTokens.contains(_alnumKey(l.substring(m.start, m.end)));
  }
  // "3907909DH": digits glued to the letters after them.
  final tail = l.substring(m.start, m.end);
  if (!plain || !RegExp(r'\d[A-Za-z]').hasMatch(tail)) return false;
  return alnum.hasMatch(before) ||
      alnum.hasMatch(after) ||
      n.length >= 6 ||
      refTokens.contains(_alnumKey(tail));
}

List<_Money> _money(List<String> lines) {
  final refNumbers = {
    for (final l in lines)
      for (final m in _labelledNumberRe.allMatches(l)) m.group(1)!,
  };
  final refTokens = {
    for (final l in lines)
      for (final m in _alnumRefRe.allMatches(l)) _alnumKey(m.group(1)!),
  };
  final out = <_Money>[];
  final bareNoCur = <_Money>[];
  final curs = <String>{};
  // A column heading that names the currency ("Member  Category  Premium
  // (AED)") holds for the rows of figures right under it (#688).
  String? runCur;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    // A box table's rule ("+------+------+") between the heading that
    // names the currency and its rows keeps the column's currency (#715).
    if (runCur != null && _ruleLineRe.hasMatch(l)) continue;
    final heading = _labelCurRe.firstMatch(l);
    final colCur = runCur;
    runCur = null;
    if (heading != null && !RegExp(r'\d').hasMatch(l.substring(heading.end))) {
      runCur = (heading.group(1) ?? heading.group(2))!;
    }
    var prevEnd = 0;
    var found = false;
    final inWords = _wordAmounts(l);
    final lineStart = out.length;
    var lastAfterEquals = false;
    for (final m in _moneyRe.allMatches(l)) {
      final mark = m.group(1) ?? m.group(6);
      final n = m.group(1) != null ? m.group(2) : m.group(4);
      final sc = m.group(1) != null ? m.group(3) : m.group(5);
      if (mark == null || n == null) continue;
      final cur = _isoOf(mark);
      // Another ISO code counts only in capitals (#749): "sar" or "cad"
      // in a sentence is a word.
      if (RegExp(
            '^($_otherIsoCodes)\$',
            caseSensitive: false,
          ).hasMatch(mark.trim()) &&
          mark.trim() != mark.trim().toUpperCase()) {
        continue;
      }
      final minor = _minorOf(n, sc);
      if (cur == null || minor == null || minor == 0) continue;
      if (_gluedToCode(l, m, mark, n, refTokens)) continue;
      final between = l.substring(prevEnd, m.start);
      lastAfterEquals = found && RegExp(r'^\s*=\s*$').hasMatch(between);
      var label = _labelBefore(lines, i, between);
      // A payment page's big figure alone on its line, over "Paid to
      // Bajaj Allianz General Insurance" (#715): the line under it says
      // what the figure is when the line above names no sum.
      if (!found &&
          !_hasWords(between) &&
          !_hasWords(l.substring(m.end)) &&
          i + 1 < lines.length &&
          !_bareMoneyLabelRe.hasMatch(label) &&
          RegExp(
            r'^\W*(paid|sent|debited|charged|transferred|remitted)\s+(to|towards)\b',
            caseSensitive: false,
          ).hasMatch(lines[i + 1])) {
        label = 'amount paid';
      }
      // "Rs 24,000 will be debited via NACH on 05/01/2027" (#715): a figure
      // that opens its clause is what the verb after it debits.
      if (!_hasWords(between) &&
          !_bareMoneyLabelRe.hasMatch(label) &&
          RegExp(
            r'^\s*(/-)?\s*(will be|is to be|shall be|is scheduled to be) (auto[- ]?)?(debited|deducted|collected|charged)\b',
            caseSensitive: false,
          ).hasMatch(l.substring(m.end))) {
        label = '$label to be debited'.trim();
      }
      final option =
          found &&
          RegExp(r'^\s*(si|sum (insured|assured)|cover(age)?)\b')
              .hasMatch(l.toLowerCase());
      found = true;
      curs.add(cur);
      prevEnd = m.end;
      out.add(
        _Money(
          minor,
          cur,
          label,
          i,
          option: option,
          clause: _clauseBefore(l, m.start),
          after: _clauseAfter(l, m.end),
          confirmed: inWords.any(
            (w) =>
                w.minor == minor &&
                w.currency == cur &&
                ((w.start >= m.end && w.start - m.end <= 16) ||
                    (w.end <= m.start && m.start - w.end <= 10)),
          ),
        ),
      );
    }
    // "Premium: Rs. 14,046.35 + GST Rs. 2,528.34 = Rs. 16,574.69" (#688):
    // the figure after "=" that adds up the ones before it is their total,
    // named after the first.
    if (found && lastAfterEquals && out.length - lineStart >= 3) {
      final parts = out.sublist(lineStart, out.length - 1);
      final total = out.last;
      final sum = parts.fold<int>(0, (a, m) => a + m.minor);
      if ((sum - total.minor).abs() <= parts.length &&
          parts.every((m) => m.currency == total.currency)) {
        out[out.length - 1] = _Money(
          total.minor,
          total.currency,
          '${parts.first.label.trim()} total',
          total.line,
          clause: total.clause,
          after: total.after,
          confirmed: total.confirmed,
        );
      }
    }
    if (found) continue;
    // "a sum of Rupees Forty Four Thousand Eleven only" with no figure.
    if (inWords.isNotEmpty) {
      var at = 0;
      for (final w in inWords) {
        curs.add(w.currency);
        out.add(
          _Money(
            w.minor,
            w.currency,
            _labelBefore(
              lines,
              i,
              l
                  .substring(at, w.start)
                  .replaceFirst(
                    RegExp(
                      r'(rupees|\brs\.?|\binr|uae dirhams?|dirhams?|\baed|\bdhs?\.?)\s*$',
                      caseSensitive: false,
                    ),
                    '',
                  ),
            ),
            i,
            clause: _clauseBefore(l, w.start),
            after: _clauseAfter(l, w.end),
            confirmed: true,
          ),
        );
        at = w.end;
      }
      continue;
    }
    // "Sum Insured: 25 Lakh".
    final scaled = _bareScaledRe.firstMatch(l);
    if (scaled != null) {
      final before = l.substring(0, scaled.start);
      final label = _labelBefore(lines, i, before);
      final minor = _minorOf(scaled.group(1)!, scaled.group(2));
      if (minor != null &&
          minor > 0 &&
          (_bareMoneyLabelRe.hasMatch(label) ||
              _sumInsuredRe.hasMatch(label))) {
        bareNoCur.add(_Money(minor, '', label, i, indianScale: true));
      }
      continue;
    }
    // A bare figure under or beside a label that names the currency.
    final bare = _bareNumRe.firstMatch(l);
    if (bare == null) continue;
    // "Premium Paid Acknowledgement - 31545884" over "Policy No. -
    // 31545884" (#696): a number the mail prints as a reference is that
    // reference wherever it stands.
    if (refNumbers.contains(bare.group(1)!)) continue;
    // The year of a date is not a figure.
    if (_dateRe.allMatches(l).any((d) => d.end >= bare.end - 1)) continue;
    final before = l.substring(0, bare.start);
    final ownCur = _labelCurRe.firstMatch(before);
    final prevCur = i > 0 && !_hasWords(before)
        ? _labelCurRe.firstMatch(lines[i - 1])
        : null;
    final c = ownCur ?? prevCur;
    // Keep the column's currency for the next row of figures.
    if (colCur != null && runCur == null) runCur = colCur;
    final minor = _minorOf(bare.group(1)!, null);
    if (minor == null || minor == 0) continue;
    final label = _labelBefore(lines, i, before);
    if (c == null &&
        colCur != null &&
        !RegExp(
          r'\b(no|number|id|code|year|age|term|days?|months?|%)\s*[:#\-]?\s*$',
        ).hasMatch(label)) {
      final cur = _isoOf(colCur);
      if (cur != null) {
        curs.add(cur);
        out.add(_Money(minor, cur, label, i));
        continue;
      }
    }
    if (c == null) {
      // "Premium amount: 25000" in a mail that names one currency only.
      final digits = bare.group(1)!.replaceAll(RegExp(r'[^0-9]'), '');
      if ((_bareMoneyLabelRe.hasMatch(label) ||
              _sumInsuredRe.hasMatch(label)) &&
          !RegExp(r'[•*]|\bx{2,}\s*$').hasMatch(before.toLowerCase()) &&
          (bare.group(1)!.contains(',') || digits.length <= 8) &&
          !RegExp(r'\b(no|number|id|code|year|age|term|days?|months?)\b')
              .hasMatch(label) &&
          !RegExp(
            // "Premium for policy D8863759729 / 51000169" (#740): digits
            // after a slash or a reference are the reference's own.
            r'(/|\b(?=[a-z0-9]*\d)(?=[a-z0-9]*[a-z])[a-z0-9]{5,}|\b\d{6,})\s*[/\-]?\s*$|'
            r'(policy|receipt|ref\w*|account|a/c|card|mobile|phone|certificate|member|iban)\s*[:#\-]?\s*$|'
            // "Paid to : account ending 1662", "IBAN ending 5412" (#680).
            r'(account|a/c|card|mobile|phone|iban)\b[^:]{0,12}\b(ending|ends)( in| with)?\s*[:#\-]?\s*$',
          ).hasMatch(label)) {
        bareNoCur.add(_Money(minor, '', label, i));
      }
      continue;
    }
    final cur = _isoOf((c.group(1) ?? c.group(2))!);
    if (cur == null) continue;
    curs.add(cur);
    out.add(_Money(minor, cur, label, i));
  }
  // "(Amounts in Rs.)", "All amounts are in AED" on a line of its own
  // (#688): the figures under it are in that currency. Printed under the
  // figures as a footer ("(All amounts in Rs.)" after a receipt's rows,
  // #715), it speaks for the figures above it too, when the mail names no
  // other currency.
  int? noteLine;
  String? noteCur;
  for (var i = 0; i < lines.length && noteLine == null; i++) {
    final m = _amountsNoteRe.firstMatch(lines[i]);
    if (m == null) continue;
    final c = _isoOf(m.group(1)!);
    if (c == null) continue;
    noteLine = i;
    noteCur = c;
  }
  // "Amount in words: Rupees as above only", "(Rupees Twenty Six Thousand
  // ... only)" under a receipt's bare figures (#741): the sum written out
  // names their currency when no figure carries one.
  if (noteLine == null && curs.isEmpty && bareNoCur.isNotEmpty) {
    for (var i = 0; i < lines.length && noteLine == null; i++) {
      final m = RegExp(
        r'\b(?:amount|sum|total|premium)s? in words\b[^a-z]*(?:[a-z]+ ){0,2}?(rupees|dirhams?|us dollars|dollars|euros?)\b|'
        r'^\W*(rupees|dirhams?)\b[a-z ,\-]{0,120}\bonly\b',
        caseSensitive: false,
      ).firstMatch(lines[i]);
      if (m == null) continue;
      final w = (m.group(1) ?? m.group(2))!.toLowerCase();
      noteCur = w.startsWith('rupee')
          ? 'INR'
          : w.startsWith('dirham')
          ? 'AED'
          : w.contains('dollar')
          ? 'USD'
          : 'EUR';
      // Read as a footer: it speaks for the figures above it.
      noteLine = lines.length;
    }
  }
  // A note with no figures of its own under it is a footer.
  final noteHasFiguresUnder =
      noteLine != null && bareNoCur.any((b) => b.line > noteLine!);
  // A bare figure takes the mail's one currency; one in lakh or crore is
  // rupees when the mail names no single currency.
  var added = false;
  for (final b in bareNoCur) {
    final cur =
        noteLine != null &&
            (b.line > noteLine || !noteHasFiguresUnder) &&
            (curs.isEmpty || curs.length == 1 && curs.single == noteCur)
        ? noteCur
        : curs.length == 1
        ? curs.single
        : (b.indianScale ? 'INR' : null);
    if (cur == null) continue;
    out.add(_Money(b.minor, cur, b.label, b.line));
    added = true;
  }
  if (added) out.sort((a, b) => a.line.compareTo(b.line));
  return out;
}

final _sumInsuredRe = RegExp(
  r'sum (insured|assured)|insured (value|amount|declared value)|\bidv\b|'
  // "To continue your cover of ₹50,00,000", "insured for AED 500,000".
  r'\bcover(age)? (of|worth)\s*$|\binsured for\s*$|'
  r'cover(age)? (amount|limit)|basic sum|sum covered|vehicle value|value of (the )?vehicle|'
  // "Limit of Cover : INR 720,841.00", "Limit of Indemnity" (#758); never
  // a motor policy's third party limit.
  r'(?<!third[ \-]party )(?<!\btp )\blimit of (cover|indemnity)\b|'
  r'annual (limit|benefit)|aggregate limit|death benefit|life cover\b|'
  // "Annual vet limit: AED 25,000.00" on a pet cover (#741).
  r'\bannual (vet|veterinary|treatment|medical|benefit|overall|policy|cover) (limit|benefit|cover)\b|'
  // "Plan: Health Plus Floater | Cover: Rs. 15 Lakhs": a field named only
  // "Cover" is the amount the plan covers.
  r'^[\-•*►▪·\s]*cover(age)?\s*$|'
  // "SI Dh 510,000.00", "SI: Rs 5 lakh" (#760): sum insured cut short,
  // as the label right before its figure.
  r'(?:^|[\s,.;·|(])si\s*[:\-]?\s*$',
);

final _notPremiumRe = RegExp(
  // "Limited" in an insurer's name ("... Insurance Company Limited
  // executed successfully. Rs 3,094.00 paid", #740) is no limit.
  r'sum (insured|assured)|insured (value|amount|declared)|\bidv\b|cover(age)?\b|limit(?!ed)|'
  r'deductible|excess|co-?pay|bonus|\bncb\b|fund value|maturity|surrender|claim|'
  r'discount|save|saving|off\b|starting|\bfrom\b|as low as|cashback|refund|'
  // "Avl Bal Rs.3,84,621.00" after a debit (#740).
  r'balance|\b(avl|avbl|avail|available|a/c|acct|clr|closing|ledger)\.? ?bal\b|benefit|value of|outstanding loan|loan|vehicle value|death|'
  // "Last Year's Premium", "Previous premium", "Expiring policy premium".
  r"\blast year\x27?s?\b|\bprevious\b|\bprior\b|\bexpiring\b",
);

final _taxOnlyRe = RegExp(
  r'\b(gst|vat|tax|cgst|sgst|igst|stamp duty|levy|fee)\b',
);
final _totalishRe = RegExp(
  r'total|incl|inclusive|with (gst|vat)|payable|net payable',
);

int _premiumScore(String label, InsuranceMailKind kind) {
  // Only the clause the figure ends: in "to avoid a break in cover, please
  // pay" the cover is not what the figure is.
  final cut = label.lastIndexOf(RegExp(r'[.;,!?]\s'));
  final clause = cut < 0 ? label : label.substring(cut + 1);
  // Last year's premium is not this one, however it is labelled.
  if (RegExp(r"\blast year\x27?s?\b|\bprevious\b|\bprior\b|\bexpiring\b")
      .hasMatch(clause)) {
    return -1;
  }
  if (_notPremiumRe.hasMatch(clause)) {
    // "Premium for sum insured of" still names the premium first.
    if (!RegExp(
      r'(premium|contribution)\s*(amount|payable|due|paid)?\s*[:\-]?\s*$|'
      // "Received with thanks from A. Kumar a sum of": the receipt's sum.
      r'(?<!insured |assured )\b(a |the )?sum of\s*$',
    ).hasMatch(label)) {
      return -1;
    }
  }
  if (_taxOnlyRe.hasMatch(label) && !_totalishRe.hasMatch(label)) return -1;
  var s = 0;
  // A takaful plan calls its premium a contribution; a text message cuts
  // it short ("Prem Rs.28256.20 for Pol 430848380", #680).
  if (RegExp(r'premium|contribution|\bprem\b\.?').hasMatch(label)) s += 3;
  // "Thank you for your payment of AED 450", "a payment of".
  if (RegExp(
    r'payment of\s*$|instal+ment of\s*$|\b(transaction|txn|transfer|remittance) of\s*$|(auto[- ]?)?(debit|deduction|collection) of\s*$|'
    // "UPI AutoPay of Rs.11,445.22 to <insurer> executed" (#715).
    r'\b(upi[- ]?)?auto[- ]?pay(ment)? of\s*$|\b(e-?mandate|mandate|e-?nach|nach|ecs|si|standing instruction) (debit|payment|transaction) of\s*$|'
    r'(received|recd|collected)\b[^.]{0,60}(?<!insured |assured )\b(a |the )?sum of\s*$',
  ).hasMatch(label)) {
    s += 3;
  }
  // In prose: "Pay AED 465 before then", "Renew it for Dhs 272".
  if (RegExp(
    // "renew for another year at INR 9,067.00" (#696).
    // "Renew now @ Rs 2406" in a text message (#745): "@" is "at".
    r'\b(please |kindly )?pay( (now|today|online))?( @)?\s*$|\brenew\w*( (it|this|your|the) ?(policy|cover|plan|insurance)?)?( (now|today|online|instantly))?( in (\d+|a few|few|two|three|a couple of) (mins?|minutes|secs?|seconds|clicks|steps|taps))?( for (another|one more|a further|the next|one|a) (year|term|period|12 months))? ?(for|at|@)( just| only)?\s*$|'
    // "A/c XX4410 debited with INR 6,120.00" (#740).
    r'(debited|deducted|charged|collected)( for| with| by)?\s*$|'
    // "We will charge Rs. 29,076.78 to your card ending 3192" (#696).
    r'\b(we |it )?will (auto[- ]?)?(charge|debit|deduct|collect)\s*$',
  ).hasMatch(label)) {
    s += 2;
  }
  if (RegExp(
    r'amount (to be )?(due|payable|paid|received|debited|deducted|collected|charged)|total (amount|payable|due|paid)|'
    r'amount\s*[:\-]?\s*$|\b(an|the) amount of\s*$|you paid|paid\s*[:\-]?\s*$|payable\s*[:\-]?\s*$|'
    // "Recd Rs.45356.00 towards Pol 9171" in a text message (#741).
    // "Thanks! We got ₹ 20,192.00 for your policy" in a WhatsApp receipt
    // (#749).
    r"\b(received|recd|rcvd|rec'd|reced|(?<=\bwe (have |'ve )?)got)( with thanks)?( (a |the )?(sum|amount) of)?\s*[:\-]?\s*$|"
    r'renewal (amount|price)|total\s*[:\-]?\s*$|قسط|المبلغ',
  ).hasMatch(label)) {
    s += 2;
  }
  if (_totalishRe.hasMatch(label)) s += 1;
  if (RegExp(r'\b(net|base|basic)\b').hasMatch(label) &&
      !RegExp(r'net payable|total').hasMatch(label)) {
    s -= 1;
  }
  if (kind == InsuranceMailKind.premiumPaid &&
      RegExp(r'paid|received|receipt').hasMatch(label)) {
    s += 1;
  }
  return s;
}

({int minor, String currency})? _pickPremium(
  List<_Money> money,
  InsuranceMailKind kind, {
  String? insurer,
}) {
  _Money? best;
  var bestScore = 0;
  // A broker's renewal that lists other insurers' prices ("Renew with
  // Emirates Insurance: AED 1,747.04" over "- Union Insurance: AED
  // 1,529.04", #680): a figure labelled with another insurer's name is
  // that insurer's price, and one labelled with this mail's insurer is its
  // premium, when only one such figure is printed.
  final named = <_Money, String>{};
  if (insurer != null && _knownInsurer(insurer)) {
    for (final m in money) {
      final n = _insurerInText(m.label)?.name;
      if (n != null) named[m] = n;
    }
  }
  final ownNamed = {
    for (final e in named.entries)
      if (e.value == insurer) e.key.minor,
  };
  final othersNamed = named.values.any((n) => n != insurer);
  final scores = <_Money, int>{};
  for (final m in money) {
    final n = named[m];
    if (n != null && n != insurer) continue;
    var s = m.option ? 0 : _premiumScore(m.label, kind);
    if (n != null && s == 0 && othersNamed && ownNamed.length == 1) s = 2;
    // "Rs 2,450 recd against policy 1", "AED 610 is due on 5 Jan": the
    // words after a figure that opens its sentence say what it is.
    if (s == 0 && !m.option) {
      final after = m.after;
      if ((kind == InsuranceMailKind.premiumPaid ||
              kind == InsuranceMailKind.policyIssued) &&
          RegExp(
            r"^(has been |was |is )?(successfully )?(recd|rcvd|rec'd|received|paid|debited|deducted|collected|charged|credited)\b(?! by you)",
          ).hasMatch(after)) {
        s = 2;
      } else if (kind == InsuranceMailKind.renewalDue &&
          RegExp(r'^(is |will be |falls |becomes )?(due|payable)\b')
              .hasMatch(after)) {
        s = 2;
      } else if (RegExp(
        // "Reminder: ₹3,783.00 premium for your policy falls due" (#741):
        // the word after the figure names it.
        r'^((annual|yearly|renewal|monthly|quarterly|half[- ]yearly|next|due|regular|policy|modal|instal+ment|total) ){0,2}(premium|contribution)\b(?! (holiday|waiver|refund|discount|saving))',
      ).hasMatch(after)) {
        s = 2;
      }
    }
    // A figure also written out in words is the sum a receipt or notice
    // states formally: worth a point more, and enough alone in a receipt.
    if (m.confirmed && s > 0) s += 1;
    if (m.confirmed && s == 0 && kind == InsuranceMailKind.premiumPaid) {
      s = 1;
    }
    if (s <= 0) continue;
    // "Premium: Rs. 39,809.00 / Amount charged: AED 1,701.24 on your card
    // (conversion by your card issuer)" (#688): the card's charge in
    // another currency is a conversion of the premium, never the premium,
    // when the premium is printed in its own currency.
    if (_convertedRe.hasMatch('${m.label} ${m.after}') &&
        money.any(
          (o) =>
              o.currency != m.currency &&
              !o.option &&
              _premiumScore(o.label, kind) >= 3 &&
              !_convertedRe.hasMatch('${o.label} ${o.after}'),
        )) {
      continue;
    }
    scores[m] = s;
    if (best == null ||
        s > bestScore ||
        (s == bestScore && m.minor > best.minor)) {
      best = m;
      bestScore = s;
    }
  }
  if (best == null) return null;
  // Two different figures under the very same label on separate lines, and
  // nothing to tell them apart (#680): no guess. An empty premium is asked
  // for; a wrong one is believed.
  final b = best;
  if (scores.entries.any(
    (e) =>
        e.value == bestScore &&
        e.key.minor != b.minor &&
        e.key.line != b.line &&
        e.key.label.trim() == b.label.trim(),
  )) {
    return null;
  }
  return (minor: b.minor, currency: b.currency);
}

/// Words that make a figure a currency conversion of another one.
final _convertedRe = RegExp(
  r'\bconver(sion|ted)\b|\bexchange rate\b|\bequivalent\b|\bapprox(\.|imately)?\b|\bindicative\b|\bfx (rate|charge)\b',
);

/// [current] without a "Total" that adds up the rows of a table of
/// several policies (the rows after the first are kept out as history):
/// it is no one policy's premium.
List<_Money> _withoutGroupTotal(List<_Money> current, List<_Money> all) {
  final rest = [
    for (final m in all)
      if (!current.contains(m)) m,
  ];
  if (rest.isEmpty) return current;
  final restSum = rest.fold<int>(0, (a, m) => a + m.minor);
  return [
    for (final m in current)
      if (!(RegExp(r'^\s*(grand )?total\b').hasMatch(m.label) &&
          current.any((o) => !identical(o, m) && o.minor + restSum == m.minor)))
        m,
  ];
}

/// A travel certificate's medical cover, the one sum it insures (#745):
/// "Medical cover ..... USD 100,000.00", "Overseas medical cover: EUR
/// 30,000". Read only where no sum insured is labelled as such.
final _medicalCoverRe = RegExp(
  // "Medical expenses limit: USD 50,000" on a travel certificate (#761).
  r'^[\-•*►▪·\s]*((overseas|emergency|travel|trip) )?medical (cover(age)?|expenses (cover(age)?|limit)|sum insured|limit)( amount)?\s*[:\-]?\s*$',
);

({int minor, String currency})? _pickSumInsured(List<_Money> money) {
  for (final m in money) {
    if (_sumInsuredRe.hasMatch(m.label)) {
      return (minor: m.minor, currency: m.currency);
    }
  }
  for (final m in money) {
    if (_medicalCoverRe.hasMatch(m.label.trim())) {
      return (minor: m.minor, currency: m.currency);
    }
  }
  return null;
}

({int minor, String currency})? _pickClaimAmount(List<_Money> money) {
  _Money? best;
  var bestScore = 0;
  for (final m in money) {
    var s = 0;
    // "Amount Requested : 3,75,556 INR" on a TPA's cashless letter (#740).
    if (RegExp(
          r'claim(ed)? amount|amount claimed|claim of|claim for|amount (requested|sought)|requested amount',
        ).hasMatch(m.label) ||
        RegExp(
          r'\bclaim\b(?:[^.]|(?<=\bno)\.|(?<=\d)\.(?=\d)){0,100}?\b(for|of)\s*$',
        ).hasMatch(m.clause))
      s = 1;
    // "Billed Amount", "Estimate": what the claim asks for.
    if (RegExp(
      // "Estimated Loss : INR 24,785.00" on a claim's registration (#715).
      r'billed|bill amount|claimed|estimated? (amount|cost|loss)|amount of (the )?claim|total claim|claim value|'
      r'\b(estimated|claimed|reported|intimated) (loss|damage)( amount| value)?\b|\bloss (amount|estimate|claimed)\b|\bamount of (the )?loss\b',
    ).hasMatch(m.label)) {
      s = 1;
    }
    if (RegExp(
          r'approved|sanctioned|settled|paid|credited|transferred|payable|reimbursed|authori[sz]ed|admissible|released|remitted|'
          // "We are pleased to authorise cashless treatment for an amount
          // of Rs. 82,000.00" (#688).
          r'\bauthori[sz]e\b[^.\n]{0,60}\b(for|of)\s*$|'
          // A UAE motor claim's repair order (#696): "LPO amount: AED
          // 13,433.00", "Local purchase order value", what the insurer
          // approved the garage to bill.
          r'\blpo\b|\blocal purchase order\b',
        ).hasMatch(m.label) ||
        RegExp(
          r'^(has been |was |is |will be |have been )?(approved|sanctioned|settled|paid|credited|transferred|reimbursed|released|remitted)\b',
        ).hasMatch(m.after))
      s = 2;
    // "Amount Reimbursed" after "Approved Amount" and a co-pay: the money
    // that moved is what a paid claim is about.
    if (RegExp(
          r'(amount|sum) (paid|credited|transferred|reimbursed|settled|released|remitted|disbursed)|'
          r'(paid|credited|transferred|reimbursed|settled|released|remitted|disbursed) amount|net amount|'
          // "Settlement amount: USD 2,274.50", "Claim payout: EUR 652,00"
          // (#745): what a settled claim paid.
          r'\b(settlement|payout|disbursement|disbursal|reimbursement) (amount|value|sum)\b|\bamount (of )?(settlement|payout|disbursement|reimbursement)\b|'
          r'^\W*(claim )?(settlement|payout|disbursement|reimbursement)\s*[:\-]?\s*$|'
          r'payment amount|amount of (the )?payment',
        ).hasMatch(m.label) &&
        !RegExp(r'to be|will be|payable').hasMatch(m.label)) {
      s = 3;
    }
    // "Claim CLM1 (Policy P-1): AED 1,250.00 claimed." (#752): the word
    // after the figure names it.
    if (s == 0 &&
        RegExp(r'^(was |has been |is )?(claimed|billed|requested)\b')
            .hasMatch(m.after)) {
      s = 1;
    }
    // An app digest's claim line (#758): "Orient Insurance · claim RR-1
    // rejected · AED26317.50", the figure in the field after the claim's
    // number and news.
    if (s == 0 &&
        RegExp(
          r'\bclaim\s*(no\.?|number|id|ref\.?)?\s*[:#]?\s*[a-z0-9/\-]*\d[a-z0-9/\-]*\b[^·|;\n]{0,40}[·|;]\s*$',
        ).hasMatch(m.label)) {
      s = 1;
    }
    // "Status: settled" over "Amount: ₹ 40,075.00" in a claim update
    // (#749): a bare "Amount" is the claim's, when nothing else names one.
    if (s == 0 &&
        RegExp(r'^\W*(the |total )?amount\s*[:\-=]?\s*$').hasMatch(m.label)) {
      s = 1;
    }
    // "Total = 500/-AED" under the figures it adds up.
    if (RegExp(r'^\s*(grand )?total( amount)?\s*[=:\-]?\s*$')
        .hasMatch(m.label)) {
      s = 4;
    }
    if (_sumInsuredRe.hasMatch(m.label) || _taxOnlyRe.hasMatch(m.label)) s = 0;
    if (RegExp(r'deduct|disallow|non-?payable|co-?pay').hasMatch(m.label))
      s = 0;
    // "Excess payable by you: AED 250" (#680): what the person pays, not
    // "Approved amount after excess".
    if (RegExp(r'\b(excess|co-?insurance)\b|\bby you\b').hasMatch(m.label) &&
        !RegExp(
          r'\b(after|net of|less|minus|excluding|less of)\s+(the\s+|your\s+)?(excess|co-?insurance)',
        ).hasMatch(m.label)) {
      s = 0;
    }
    if (s > bestScore) {
      best = m;
      bestScore = s;
    }
  }
  if (best == null) return null;
  return (minor: best.minor, currency: best.currency);
}

// ---- dates ---------------------------------------------------------------------

const _mon =
    r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';

final _dateRe = RegExp(
  r'(?<![\d/])(?<iy>(?:19|20)\d{2})(?<is>[\-/.])(?<im>\d{1,2})\k<is>(?<id>\d{1,2})(?![\d/])|'
  r'(?<!\d)(?<nd>\d{1,2})[/.\-](?<nm>\d{1,2})[/.\-](?<ny>\d{4}|\d{2})(?![\d/])|'
  // "03FEB2027", "25nov2026": day, month and year run together.
  '(?<![A-Za-z0-9])(?<cd>\\d{1,2})(?<cm>$_mon)(?<cy>\\d{4})(?![A-Za-z0-9])|'
  '(?<!\\d)(?<ad>\\d{1,2})(?:st|nd|rd|th)?[\\s\\-/.]+(?:of\\s+)?(?<am>$_mon)\\.?[\\s\\-,/.]+(?:\x27)?(?<ay>\\d{4})|'
  // "07-JAN-28", "06/Feb/27": a two digit year only with a month name
  // and joined by - / or .
  '(?<!\\d)(?<sd>\\d{1,2})[\\-/.](?<sm>$_mon)\\.?[\\-/.](?<sy>\\d{2})(?![\\d:])|'
  '\\b(?<bm>$_mon)\\.?\\s+(?<bd>\\d{1,2})(?:st|nd|rd|th)?,?\\s+(?<by>\\d{4})',
  caseSensitive: false,
);

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

CalDate? _mk(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 1990 || y > 2100 || m < 1 || m > 12 || d < 1) return null;
  if (d > DateTime.utc(y, m + 1, 0).day) return null;
  return CalDate(y, m, d);
}

CalDate? _dateOf(RegExpMatch m) {
  int n(String g) => int.parse(m.namedGroup(g)!);
  int? mon(String g) => _months[m.namedGroup(g)!.substring(0, 3).toLowerCase()];
  if (m.namedGroup('iy') != null) return _mk(n('iy'), n('im'), n('id'));
  if (m.namedGroup('nd') != null) return _mk(n('ny'), n('nm'), n('nd'));
  if (m.namedGroup('cd') != null) {
    final mo = mon('cm');
    return mo == null ? null : _mk(n('cy'), mo, n('cd'));
  }
  if (m.namedGroup('ad') != null) {
    final mo = mon('am');
    return mo == null ? null : _mk(n('ay'), mo, n('ad'));
  }
  if (m.namedGroup('sd') != null) {
    final mo = mon('sm');
    return mo == null ? null : _mk(n('sy'), mo, n('sd'));
  }
  final mo = mon('bm');
  return mo == null ? null : _mk(n('by'), mo, n('bd'));
}

class _Date {
  _Date(
    this.date,
    this.label,
    this.line, {
    this.rangeStart = false,
    this.rangeEnd = false,
    this.clause = '',
  });
  final CalDate date;
  final String label;
  final int line;
  final bool rangeStart, rangeEnd;

  /// Lower-case words of the sentence the date sits in, up to the date,
  /// however long ([label] keeps only its last words).
  final String clause;
}

/// The sentence of [line] that ends at [end]: from the last full stop,
/// semicolon or other break before it (a decimal point is no break).
/// A dot that ends a short form ("Policy no.", "Rs.", "Ref."), not a
/// sentence.
final _abbrevDotRe = RegExp(
  r'(?<![a-z])(no|nos|num|ref|pol|cert|rs|dhs?|aed|inr|incl|excl|a/c|acct|approx|mr|mrs|ms|dr|st|co|ltd|pvt|inc)\.$',
  caseSensitive: false,
);

String _clauseAfter(String line, int start) {
  final rest = line.substring(start);
  var endAt = rest.length;
  for (final m in RegExp(r'[.;!?](?=\s|$)').allMatches(rest)) {
    if (_abbrevDotRe.hasMatch(rest.substring(0, m.start + 1))) continue;
    endAt = m.start;
    break;
  }
  return rest.substring(0, endAt).trim().toLowerCase();
}

String _clauseBefore(String line, int end) {
  final before = line.substring(0, end);
  var cut = -1;
  for (final m in RegExp(r'[.;!?](?=\s|$)').allMatches(before)) {
    if (_abbrevDotRe.hasMatch(before.substring(0, m.start + 1))) continue;
    cut = m.end;
  }
  return before.substring(cut < 0 ? 0 : cut).trim().toLowerCase();
}

final _rangeJoinRe = RegExp(
  r'^\s*(\d{1,2}[:.]\d{2}(\s*(hrs?|hours|am|pm))?)?\s*(midnight|noon|hrs)?\s*'
  r'(to|till|until|upto|up to|-|–|—|through)\s*'
  // "From 00:00 hrs of 24th Nov'26 to midnight of 23rd Nov'27".
  r'((\d{1,2}[:.]\d{2}(\s*(hrs?|hours|am|pm))?|midnight|noon)\s*(of|on)?\s*)?'
  r'((monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun)\.?,?\s*)?$',
  caseSensitive: false,
);

/// "Due on 18 January", "by 5th Jan", "January 18": a day and month with
/// no year. Only read where the mail's own date is known.
final _yearlessDayMonRe = RegExp(
  // "due on 16-Jan." too (#696).
  '(?<![\\d/.\\-])(?<d>\\d{1,2})(?:st|nd|rd|th)?(?:\\s+(?:of\\s+)?|-)(?<m>$_mon)\\.?(?![a-z])(?![\\s\\-,/.\x27]*\\d)',
  caseSensitive: false,
);
final _yearlessMonDayRe = RegExp(
  '\\b(?<m>(?!may\\b)$_mon)\\.?\\s+(?<d>\\d{1,2})(?:st|nd|rd|th)?(?![\\d:.,/\\-]*\\d)(?![a-z])',
  caseSensitive: false,
);

/// Every date on [line] with where it sits: dates that print a year, and
/// when [ref] (the mail's own date) is known, day and month alone. A due
/// date with no year is the next such day on or after [ref] (a "due on 5th
/// Jan" in a December mail is the coming January); a day the sentence says
/// is past ("paid on 28 Nov") is the last such day on or before [ref].
List<({int start, int end, CalDate? date})> _dateHits(
  String line,
  CalDate? ref,
) {
  final out = <({int start, int end, CalDate? date})>[
    for (final m in _dateRe.allMatches(line))
      (start: m.start, end: m.end, date: _dateOf(m)),
  ];
  if (ref != null) {
    for (final re in [_yearlessDayMonRe, _yearlessMonDayRe]) {
      for (final m in re.allMatches(line)) {
        if (out.any((h) => m.start < h.end && h.start < m.end)) continue;
        final mo = _months[m.namedGroup('m')!.substring(0, 3).toLowerCase()];
        final day = int.parse(m.namedGroup('d')!);
        if (mo == null) continue;
        final past = _pastClauseRe.hasMatch(
          _clauseBefore(line, m.start).toLowerCase(),
        );
        var d = _mk(ref.year, mo, day);
        if (past) {
          if (d != null && d > ref) d = _mk(ref.year - 1, mo, day);
        } else if (d != null && d < ref) {
          d = _mk(ref.year + 1, mo, day);
        }
        if (d == null) continue;
        out.add((start: m.start, end: m.end, date: d));
      }
    }
    out.sort((a, b) => a.start.compareTo(b.start));
  }
  return out;
}

/// A sentence that tells of something done: its date is behind the mail.
final _pastClauseRe = RegExp(
  r'\b(paid|received|debited|deducted|charged|collected|credited|realised|realized|issued|generated|dated|'
  r'was|were|had|since|last|admitted|discharged|lodged|registered|submitted|intimated|settled|approved|rejected|lapsed|expired|ended)\b',
);

List<_Date> _dates(List<String> lines, [CalDate? ref]) {
  final out = <_Date>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final ms = _dateHits(l, ref);
    var prevEnd = 0;
    String? rangeLabel;
    for (var k = 0; k < ms.length; k++) {
      final m = ms[k];
      final d = m.date;
      final between = l.substring(prevEnd, m.start);
      prevEnd = m.end;
      if (d == null) continue;
      final isEnd =
          k > 0 && _rangeJoinRe.hasMatch(between) && rangeLabel != null;
      final isStart =
          k + 1 < ms.length &&
          _rangeJoinRe.hasMatch(l.substring(m.end, ms[k + 1].start));
      final label = isEnd ? '$rangeLabel to' : _labelBefore(lines, i, between);
      if (isStart) rangeLabel = label;
      out.add(
        _Date(
          d,
          label,
          i,
          rangeStart: isStart,
          rangeEnd: isEnd,
          clause: _clauseBefore(l, m.start),
        ),
      );
    }
  }
  return out;
}

final _notRenewalRe = RegExp(
  r'issue|issued|start|commence|inception|risk (start|from)|from date|effective|'
  r'payment date|paid on|receipt|transaction|date of (payment|receipt|birth)|\bdob\b|birth|'
  // "Date of accident", never "your Personal Accident Cover ... is due
  // on" (#752).
  r'(?<!medi)claim|admission|admitted|discharge|loss|(?<!personal )accident(?! (cover|policy|plan|insurance|takaful|care|guard|shield))|statement|grace|generated|printed|'
  r'sent on|dated|request date|proposal|enrol|joining|registration date|letter date|'
  r'last (paid|payment)|previous|bill date|invoice date|from\s*[:\-]?\s*$|'
  r'(card|account|a/c|number|mobile)\s+ending|ending (with|in)\b|ending \d',
);

int _renewalScore(_Date d, InsuranceMailKind kind) {
  // Only the date's own sentence: "via credit card ending 5412. Your next
  // premium is due on" is labelled by its second sentence (#696).
  final ends = _sentenceEndRe.allMatches(d.label).toList();
  final l = ends.isEmpty
      ? d.label
      : d.label.substring(ends.last.end).trimLeft();
  if (d.rangeStart) return -1;
  // "the quote expires on", "offer valid till" (#696).
  if (RegExp(
    r'\b(quote|quotation|offer|payment link)\b(?:[^.\n]|(?<=\brs)\.){0,40}$',
  ).hasMatch(l)) {
    return -1;
  }
  // The last day to pay before a policy lapses.
  if (RegExp(
    r'grace( period)?[^.]{0,20}?\b(ends?|end date|expires?|expiry|till|until|upto)\b[^.]{0,12}$',
  ).hasMatch(l)) {
    return 2;
  }
  if (d.rangeEnd) {
    return RegExp(r'period|cover|valid|from|insurance|policy|term|duration')
            .hasMatch(l)
        ? 3
        : 2;
  }
  // "We will collect INR 46,220.00 from your card ending 8266 on" (#696):
  // the day a renewal premium will be taken, below a renewal date the mail
  // labels as one.
  if (kind == InsuranceMailKind.renewalDue &&
      RegExp(
        r'\bwill (auto[- ]?)?(collect|debit|deduct|charge)\b(?:[^.\n]|(?<=\d)\.(?=\d)|(?<=\brs)\.|\.\.+){0,80}\bon\s*$',
      ).hasMatch(l)) {
    return 2;
  }
  if (_notRenewalRe.hasMatch(l) &&
      !RegExp(r'next (premium )?due|renewal|expir').hasMatch(l)) {
    return -1;
  }
  if (RegExp(
    r'renewal date|due for renewal|renew(al)? (by|before|on or before|on)|renewal due|'
    r'expiry|expires|expiring|expire|expired|end date|ends|ending|\bend\s*[:\-]?\s*$|valid (till|until|upto|up to|to)|'
    r'validity|cover(age)? (ends|till|until)|due date|due on|\bdue\b|next (premium )?due|'
    r'next renewal|renews|lapse|maturity|period of (insurance|cover)|to\s*[:\-]?\s*$|till|until|upto|'
    // "Next contribution date: Mon, 30 Nov 2026" (#749).
    r'\bnext (premium|contribution|instal+ment|payment) (date|on)\b|'
    r'last (date|day) (to|for) (renew|pay)|pay (by|before)|'
    r'debit date|date of debit|(debited|deducted|collected|charged)\b[^.]{0,60}\bon\s*$|'
    r'تاريخ الانتهاء|تاريخ التجديد',
  ).hasMatch(l)) {
    // A maturity date is not a renewal, but it is what a life policy ends on.
    if (RegExp(r'maturity').hasMatch(l)) return 1;
    return 3;
  }
  if (kind == InsuranceMailKind.renewalDue &&
      RegExp(r'\bon\s*$|\bby\s*$|before\s*$').hasMatch(l)) {
    return 2;
  }
  return 0;
}

/// The label of the last day of a grace period ("grace period ends on",
/// "Grace End Date", "Last date to pay (grace period)").
final _graceEndRe = RegExp(
  r'grace( period)?[^.]{0,20}?\b(ends?|end date|expires?|expiry|till|until|upto|up to|over|closes)\b[^.]{0,12}$|'
  r'grace (period )?(end|expiry|last) (date|day)|last (date|day) (to|for) (pay|renew)[^.]{0,10}\(?grace|'
  r'grace period\)?\s*[:\-]?\s*$',
);

({CalDate date, bool labelled, CalDate? graceEnd})? _pickRenewal(
  List<_Date> dates,
  InsuranceMailKind kind,
  CalDate? received,
) {
  _Date? best;
  var bestScore = 0;
  // The grace end is kept apart: the renewal date is the printed due date,
  // and only a mail that prints no due date gives the grace end instead.
  _Date? grace;
  for (final d in dates) {
    if (!d.rangeStart && _graceEndRe.hasMatch(d.label)) {
      grace ??= d;
      continue;
    }
    final s = _renewalScore(d, kind);
    if (s <= 0) continue;
    // In a receipt only the NEXT due date is a renewal.
    var sc = s;
    if (kind == InsuranceMailKind.premiumPaid) {
      if (!RegExp(r'next|renewal|expir|valid|\bend|to\s*$|till|until')
              .hasMatch(d.label) &&
          !d.rangeEnd) {
        continue;
      }
      if (RegExp(r'next').hasMatch(d.label)) sc += 1;
    }
    if (best == null || sc > bestScore) {
      best = d;
      bestScore = sc;
    }
  }
  final graceEnd = kind == InsuranceMailKind.premiumPaid ? null : grace?.date;
  if (best == null && graceEnd != null) {
    return (date: graceEnd, labelled: true, graceEnd: graceEnd);
  }
  if (best != null) {
    return (
      date: best.date,
      labelled: true,
      graceEnd: graceEnd != null && graceEnd > best.date ? graceEnd : null,
    );
  }
  if (kind != InsuranceMailKind.renewalDue || received == null) return null;
  // No label: the only date ahead of the mail, within a year and a bit.
  final ahead = <CalDate>{
    for (final d in dates)
      if (!d.rangeStart &&
          !_notRenewalRe.hasMatch(d.label) &&
          d.date.daysSince(received) >= -45 &&
          d.date.daysSince(received) <= 400)
        d.date,
  };
  if (ahead.length == 1) {
    return (date: ahead.first, labelled: false, graceEnd: null);
  }
  return null;
}

CalDate? _pickStart(List<_Date> dates, InsuranceMailKind kind) {
  for (final d in dates) {
    if (d.rangeStart) return d.date;
    if (RegExp(
      r'start date|commencement|inception|risk start|effective (from|date)|valid from|cover starts|'
      r'(cover|coverage|insurance|policy) (starts|begins|commences)( on| from)?\s*[:\-]?\s*$|starts on\s*$|'
      // "Policy L1 covers you starting 09 Dec 2026", "with effect from".
      r'\b(starting|beginning|commencing)( on| from)?\s*$|with effect from\s*$|\bw\.?e\.?f\.?\s*$|'
      r'(covers?|covered|insured|protected)( you)? (from|effective)\s*$|\beffective( on)?\s*[:\-]?\s*$|'
      // "Premium collected: AED 1,710.00 | Start 28/12/2026".
      r'^\s*(start|starts|from)\s*[:\-]?\s*$|'
      // "Policy no. DXB/MOT/2026/250553 generated, start 07-Dec-2026"
      // (#760): a digest line's own field after a comma.
      r'[,;·|]\s*(start|starts|start date|starting)\s*[:\-]?\s*$|'
      // "Period from: 09/12/2026", "Cover start: 20th December 2026",
      // "Trip start date", "Risk commencing on" (#740): a period's or a
      // cover's own start, however it is labelled.
      r'\b(period|cover|coverage|insurance|policy|risk|travel|trip|journey)( of (insurance|cover))?\s+(start|from|begin|commenc)\w*( date| on)?\s*[:\-]?\s*$',
    ).hasMatch(d.label)) {
      return d.date;
    }
  }
  // A policy issued with no period printed starts the day it was issued.
  if (kind == InsuranceMailKind.policyIssued) {
    for (final d in dates) {
      if (RegExp(
        r'(issued|generated|renewed) on\s*$|issue date|date of issue|issuance date|issued date',
      ).hasMatch(d.label)) {
        return d.date;
      }
    }
  }
  return null;
}

CalDate? _pickPaidOn(List<_Date> dates) {
  for (final d in dates) {
    if (RegExp(
      r'payment date|paid on|date of (payment|receipt|debit|credit|realisation|realization)|receipt date|transaction date|received on|debit date|'
      r'realisation date|realization date|value date|credit date|\btxn\.? date|'
      r"(received|recd|rcvd|rec'd|paid|collected|debited|deducted|charged|credited|realised|realized|receipt of|towards)\b.*\bon\s*$|"
      r'\b(payment|receipt|remittance)\b.*\bdated\s*$',
    ).hasMatch(d.label)) {
      return d.date;
    }
  }
  // "Payment successful! Amount: Rs.1,222.08. Date: 03-Dec-2026": in a
  // receipt a date labelled only "Date" is the day it was paid.
  for (final d in dates) {
    if (RegExp(r'(^|[.;!|]\s*)date( (&|and) time)?\s*$').hasMatch(d.label) &&
        !d.rangeStart &&
        !d.rangeEnd) {
      return d.date;
    }
  }
  // "We acknowledge receipt of AED 500 towards premium for your policy L1
  // on 9 November 2026": the sentence says what was paid, however long.
  for (final d in dates) {
    if (RegExp(r'\bon\s*$').hasMatch(d.label) &&
        RegExp(
          r"\b(receipt of|received|recd|rcvd|rec'd|paid|collected|debited|deducted|charged|credited|realised|realized)\b",
        ).hasMatch(d.clause) &&
        !RegExp(
          r'\b(next|due|will|expir\w*|valid (till|until|up ?to))\b|\brenews? on',
        ).hasMatch(d.clause)) {
      return d.date;
    }
  }
  return null;
}

// ---- policy kind ---------------------------------------------------------------

final _kindWords = <PolicyKind, RegExp>{
  PolicyKind.motor: RegExp(
    r'\bmotor\b|vehicle|car insurance|private car|\bcar\b|comprehensive (motor|cover|car)\b|third[- ]party|two[- ]wheeler|\bbike\b|'
    r'(vehicle|car|motor) (registration|reg\.?)|reg(istration)?\.? (no|number)\.?\s*[:\-]?\s*[a-z]{1,3}[ \-]?\d|'
    r'plate (no|number)|chassis|\bidv\b|no claim (bonus|discount)|\bncb\b|own damage|سيارة|مركبة|'
    // "the driver did not hold a valid licence at the time of the
    // accident" (#740): a claim refused over a driving licence.
    r'\bdriv(er|ing)\b[^.\n]{0,50}\blicen[cs]e|\blicen[cs]ed driver|'
    // "Your scooter insurance ... for GJ-31-ZM-2186" (#741): a scooter,
    // moped or motorcycle is a two wheeler's motor cover, and an Indian
    // number plate names the vehicle.
    r'\b(scooter|scooty|moped|motorcycle|motor ?bike|motor ?cycle|two ?wheeler|2[- ]?wheeler)\b|'
    // "four wheeler insurance", "4-wheeler policy" (#749): a car.
    r'\b(four|4)[- ]?wheelers?\b|'
    r'\bfor [a-z]{2}[- ]?\d{1,2}[- ]?[a-z]{1,3}[- ]?\d{4}\b',
  ),
  PolicyKind.health: RegExp(
    // "a declaration of good health" in a life policy's revival letter is
    // no health cover.
    r'(?<!good )(?<!sound )(?<!of )health(?! declaration)|medical|mediclaim|hospital|cashless|\bnetwork\b|\btpa\b|family floater|'
    r'in-?patient|out-?patient|e-?card|member id|thiqa|enhanced plan|\barogya|'
    r'essential benefits? plan|\bebp\b|basic (health|medical) plan|'
    r'\bpatient\b|\bclinic\b|discharge summary|pharmacy|\bdoctor\b|hospitali[sz]ation|\btreatment\b|صحي|'
    // A health policy's schedule words (#696): "Cumulative Bonus: Nil",
    // "Pre-existing diseases are covered after a waiting period".
    r'cumulative bonus|pre-?existing (disease|illness|condition|ailment)s?|\bped\b|\binsured persons\b',
  ),
  PolicyKind.lifeTerm: RegExp(
    // "Family Takaful (term)" (#749): the kind in brackets.
    r'\(\s*term( life)?\s*\)|'
    // "your family takaful protection plan has been issued" (#761): a
    // family takaful that protects (life cover), not one that saves.
    r'\bfamily takaful\b(?:[ \-]\w+){0,2}?[ \-](protection|protect|term|life cover|cover)\b|\btakaful protection plan\b|'
    r'term (plan|insurance|life|cover|policy|assurance|protect\w*|shield)|\be-?term\b|life cover|pure (risk|protection)|'
    r'iprotect|e-?shield|smart shield|click ?2 ?protect|sampoorna raksha|life shield|death benefit|saral jeevan bima|'
    // Term plans known by their product names alone (#745): "Plan/Term:
    // Tech Term (954) / 25", "LIC's Jeevan Amar", "Max Life Smart Secure
    // Plus", "Aditya Birla DigiShield", "Aegon iTerm", "PNB MetLife Mera
    // Term Plan", "Canara HSBC iSelect", "Edelweiss Zindagi Plus".
    r'\btech term\b|\bjeevan (amar|kiran)\b|\bsmart secure plus\b|\bdigi ?shield\b|\bi-?term\b|\bmera term\b|\bi-?select (star|smart|term)\b|'
    r'\bzindagi plus\b|\bpoorna suraksha\b|\bsaral suraksha\b|\bflexi term\b|\bonline term\b|\bsmart term\b|\bterm with (return of premium|rop)\b|\biprotect\b|\bsmart protect goal\b',
  ),
  PolicyKind.lifeSavings: RegExp(
    r'endowment|\bulip\b|unit[- ]linked|money ?back|savings plan|fund value|maturity|(?<!claim )(?<!cumulative )(?<!announcing )bonus|'
    r'(?<!saral )\bjeevan(?! (amar|kiran)\b)|guaranteed (income|savings|returns|benefit)|pension|annuity|investment plan|surrender value|'
    r'whole life|child plan|wealth plan|'
    // Offshore savings plans (#740): "Plan: Wealth Builder Plus", "99% to
    // your chosen funds".
    r'\bwealth (builder|accumulat\w*|creat\w*|maximi[sz]\w*|insight|advantage|gain|invest\w*|preserv\w*)|'
    r'\b(regular|lifetime|flexible) savings\b|\ballocat\w* to (your )?(chosen |selected )?funds\b|\b(chosen|selected|underlying) funds\b',
  ),
  PolicyKind.home: RegExp(
    r'home (insurance|contents|cover|shield|policy|protect|renewal|plan|premium|takaful)|household|contents|\bbuilding\b|'
    // "Plan: Home Takaful", "Property Takaful" (#741).
    r'\b(house|property|building|contents|householder)s? (takaful|insurance)\b|'
    r'householder|property insurance|home & contents|منزل|'
    // "Bharat Griha Raksha", India's standard home cover (#761).
    r'\bgriha raksha\b',
  ),
  PolicyKind.travel: RegExp(
    r'\btravel\b|\btrip\b|journey|schengen|overseas travel|single trip|multi[- ]trip|سفر',
  ),
};

/// "Product Name: Home Insurance", "Plan: Travel Plus": the mail's own
/// word for the product, worth more than words elsewhere.
final _productLabelRe = RegExp(
  // "* Product: Home Insurance", "• Plan: iSecure Term Plus": a bullet
  // before the label (#696).
  // "Plan/Term: Tech Term (954) / 25" on a life insurer's due notice (#745).
  r'^[\-•*►▪·\s]*(?:product(?: name)?|plan(?: name|\s*/\s*term)?|policy (?:type|name|product|plan)|cover(?:age)? type|'
  r'type of (?:policy|cover|insurance)|scheme(?: name)?|line of business|insurance type|product type)'
  r'\s*(?::-|[:\-=])\s*(.+)$',
  caseSensitive: false,
);

/// The printed type of cover (#758): "Cover: Two Wheeler Package
/// Policy", "Policy Type: Individual Health Policy". It says what the
/// policy is, over words inside a plan's name ("Long Term Comprehensive",
/// "Comprehensive Care").
final _coverTypeLabelRe = RegExp(
  r'^[\-•*►▪·\s]*(?:cover(?:age)?(?: type)?|policy type|type of (?:policy|cover|insurance)|'
  r'insurance type|product type|line of business|class of (?:insurance|business|policy))'
  r'\s*(?::-|[:\-=])\s*(.+)$',
  caseSensitive: false,
);

final _productInProseRe = RegExp(
  r'\byour ([a-z][a-z0-9 &+\-]{2,40}?) (policy|plan|cover|insurance)\b|'
  // "Your monthly premium of 1,069 INR for Saral Term Plan (policy 1)":
  // the plan a payment is for, up to four words before its "plan".
  // "for Smart Term Shield (policy 249730904)" (#696).
  r'\b(?:for|under) (?:your |the |a )?((?:[a-z][a-z0-9&+\-]* ){0,3}[a-z][a-z0-9&+\-]*) \(?(?:policy|plan)\b',
);

PolicyKind _policyKindOf(
  String subject,
  String text,
  String insurer,
  List<String> lines, {
  List<String> refLines = const [],
}) {
  final products = [
    for (final l in lines)
      if (_productLabelRe.firstMatch(l) case final m?)
        m.group(1)!.toLowerCase(),
    // "Bajaj Allianz Life Assured Wealth Goal (savings plan)": the kind in
    // brackets after the product's name is the mail's own word for it
    // (#688).
    for (final l in lines)
      for (final m in RegExp(
        r'\(\s*((?:[a-z\-]+ ){0,3}(?:plan|insurance|cover|policy|assurance|takaful))\s*\)',
      ).allMatches(l.toLowerCase()))
        m.group(1)!,
  ];
  // "Your Travel Plus Worldwide policy is now active": the product named
  // in a sentence, worth less than a label.
  // A cross sell's sentence names another cover, not this one (#752).
  final named = [
    for (final l in lines)
      if (!_promoCues.any((r) => r.hasMatch(l.toLowerCase())))
        for (final m in _productInProseRe.allMatches(l.toLowerCase()))
          // With its noun: "your home insurance claim" names home cover
          // (#741), which "home" alone does not say.
          m.group(1) != null ? '${m.group(1)} ${m.group(2)}' : m.group(3)!,
  ];
  // The insurer's own name ("Star Health Insurance" signing a home
  // claim, #741) says no more than its default kind, which is counted
  // below.
  final own = _byName(insurer);
  if (own != null) {
    for (final a in own.aliases) {
      final re = RegExp('(?<![a-z0-9])${RegExp.escape(a)}(?![a-z0-9])');
      subject = subject.replaceAll(re, ' ');
      text = text.replaceAll(re, ' ');
      refLines = [for (final l in refLines) l.replaceAll(re, ' ')];
    }
  }
  final refProducts = [
    for (final l in refLines)
      for (final m in RegExp(
        r'\b((?:[a-z][a-z0-9\-]* )?[a-z][a-z0-9\-]*) (?:policy|insurance|cover|plan|takaful)\b',
      ).allMatches(l))
        m.group(1)!,
  ];
  final types = [
    for (final l in lines)
      if (_coverTypeLabelRe.firstMatch(l) case final m?)
        m.group(1)!.toLowerCase(),
  ];
  // The printed cover type names one kind: it wins over a plan's name.
  final typed = {
    for (final t in types)
      for (final e in _kindWords.entries)
        if (e.value.hasMatch(t)) e.key,
  };
  final score = <PolicyKind, int>{};
  for (final e in _kindWords.entries) {
    var s =
        3 * e.value.allMatches(subject).length +
        e.value.allMatches(text).length;
    for (final p in products) {
      s += 6 * e.value.allMatches(p).length;
      // A product called "... Term ..." is term life, one called
      // "... Savings ..." or "... Pension ..." a savings plan. A "Long
      // Term" motor or home plan is no term life (#758).
      if (e.key == PolicyKind.lifeTerm &&
          RegExp(r'(?<!\b(long|short|multi|3[- ]year|three[- ]year) )\bterm\b')
              .hasMatch(p)) {
        s += 6;
      }
      if (e.key == PolicyKind.lifeSavings &&
          RegExp(r'\b(savings?|pension|retirement|endowment)\b').hasMatch(p)) {
        s += 6;
      }
    }
    for (final l in refLines) {
      s += 3 * e.value.allMatches(l).length;
    }
    // "Renewal due: Scooter policy ••••7712": the cover named right
    // before "policy" on that line is the product (#745).
    for (final p in refProducts) {
      s += 6 * e.value.allMatches(p).length;
    }
    for (final p in named) {
      s += 2 * e.value.allMatches(p).length;
      // "Your Global Term Protection policy": a product named "Term" is
      // term life, one named "Savings" or "Pension" a savings plan.
      if (e.key == PolicyKind.lifeTerm && RegExp(r'\bterm\b').hasMatch(p)) {
        s += 4;
      }
      if (e.key == PolicyKind.lifeSavings &&
          RegExp(r'\b(savings?|pension|retirement|endowment)\b').hasMatch(p)) {
        s += 4;
      }
    }
    if (typed.length == 1 && typed.contains(e.key)) s += 24;
    if (s > 0) score[e.key] = s;
  }
  // A pet's cover (#741): its vet and treatment words are the animal's,
  // not a health policy's, and no other kind fits it.
  if (RegExp(
        r'\bpet (insurance|cover|policy|plan|care)\b|\bveterinar\w*|\bvet (limit|bills?|fees?|cover|visits?|treatment)\b|\b(cat|dog|puppy|kitten)s? (insurance|cover|policy)\b',
      ).hasMatch('$subject\n$text') &&
      !products.any(
        (p) => RegExp(r'motor|travel|home|health|life').hasMatch(p),
      )) {
    return PolicyKind.other;
  }
  // Personal accident or critical illness cover (#752) keeps its own
  // kind over a mainly-life insurer's default ("Plan: Smart Personal
  // Accident Plan" from MetLife): named as the product, or named in a
  // mail whose words name no other kind of cover. A travel, motor or
  // health policy that lists accident cover among its benefits keeps its
  // own kind.
  final paRe = RegExp(
    r'\b(personal accident|critical illness|accidental death)( and disability)?\s+(insurance|cover|policy|plan|takaful)\b',
  );
  final paNamed =
      paRe.hasMatch(subject) ||
      products.any(paRe.hasMatch) ||
      named.any(paRe.hasMatch) ||
      lines.any(
        (l) => RegExp(
          r'^[\-•*►▪·\s]*(plan|product|policy (type|name)|cover type)\s+[a-z ]{0,30}?(personal accident|critical illness)',
        ).hasMatch(l.toLowerCase()),
      );
  final otherProduct = products.any(
    (p) =>
        !paRe.hasMatch(p) &&
        RegExp(
          r'motor|car|travel|home|health|medical|term|savings|pension|endowment',
        ).hasMatch(p),
  );
  // A health insurer's own accident or illness plan stays under its
  // health default, which reads it as well.
  final def = _byName(insurer)?.defaultKind;
  if (def != PolicyKind.health &&
      ((paNamed && !otherProduct) || (paRe.hasMatch(text) && score.isEmpty))) {
    return PolicyKind.other;
  }
  // "Life" alone does not say term or savings, so it stays unsure.
  if (def != null) score[def] = (score[def] ?? 0) + 2;
  if (score.isEmpty) return PolicyKind.other;
  final best = score.entries.reduce((a, b) => b.value > a.value ? b : a);
  return best.key;
}

/// A claim letter's own status field ("Status : Rejected", "Claim status:
/// Documents pending"), read before the words around it (#740): a TPA's
/// subject "Cashless authorisation" over "Status: Documents pending" asks
/// for papers, it approves nothing.
final _statusFieldRe = RegExp(
  r'(?<![^\n])\s*[\-•*►▪·]*\s*(?:claim |request |cashless |current |al )?status\s*(?::-|[:=\-])\s*([^\n]{2,60})$',
  multiLine: true,
);

/// An app digest's field run with no colon (#752): "...; Amount Claimed
/// Dhs 35,029.00; Status Documents awaited".
final _statusInlineRe = RegExp(
  r'(?:^|[;|•]\s*)(?:claim |request |current )?status\s+(?![:=\-])([a-z][^;|\n]{2,50}?)\s*(?=[;|.]|$)',
  multiLine: true,
);

ClaimStatus? _claimStatusField(String t) {
  for (final m in [
    ..._statusFieldRe.allMatches(t),
    ..._statusInlineRe.allMatches(t),
  ]) {
    final v = m.group(1)!.trim();
    if (RegExp(
      r'^(documents?|papers?|information|info|details|query|queries|deficiency|on hold|pending (documents?|information|info|details|query|requirements?)|awaiting (documents?|information|details))\b|'
      r'^(documents?|information|details|papers?|reports?|bills?|records?|clarification) (pending|required|awaited|requested|needed|outstanding)\b|\bquery raised\b|'
      // "Awaited: documents", "Pending: info", "Additional info requested".
      r'^(additional |further |more )(documents?|information|info|details) (awaited|pending|requested|required|needed)\b',
    ).hasMatch(v)) {
      return ClaimStatus.infoRequested;
    }
    if (RegExp(
      r'^(rejected|repudiated|declined|denied|not admissible|inadmissible|closed)\b',
    ).hasMatch(v)) {
      return ClaimStatus.rejected;
    }
    // "Approved and settled" (#749): the furthest step the value names.
    if (RegExp(
      r'^(paid|settled|credited|transferred|remitted|reimbursed)\b|'
      r'^(approved|authori[sz]ed|sanctioned)( and| &|,) (paid|settled|credited|transferred|remitted|reimbursed)\b',
    ).hasMatch(v)) {
      return ClaimStatus.paid;
    }
    if (RegExp(r'^(approved|authori[sz]ed|sanctioned)\b').hasMatch(v)) {
      return ClaimStatus.approved;
    }
  }
  return null;
}

ClaimStatus _claimStatusOf(String text) {
  final field = _claimStatusField(text);
  if (field != null) return field;
  // Money promised for later is approved, not paid yet.
  final t = text.replaceAll(
    RegExp(
      r'will (be )?(credited|transferred|paid|reimbursed|released|disbursed|settled|remitted)',
    ),
    'will be paid out',
  );
  if (RegExp(
    r'rejected|repudiat(ed|ion)|declined|not admissible|inadmissible|denied|regret to inform|'
    // "We regret that we are unable to accept your claim" (#715).
    r'\b(unable|not able|not in a position) to (accept|admit|entertain|honou?r|approve|settle|pay|consider) (your |the |this )?claim\b(?![^.\n]{0,60}\b(until|unless|till|pending|without|before)\b)|'
    r'\b(cannot|can ?not|could not|will not|shall not) (accept|admit|entertain|honou?r|approve|settle|pay) (your |the |this )?claim\b(?![^.\n]{0,60}\b(until|unless|till|pending|without|before)\b)|'
    r'claim[^.\n]{0,40}(cannot|can ?not|could not|is unable to|will not) be (admitted|accepted|considered|entertained|honou?red|approved|settled|paid)|'
    r'claim[^.\n]{0,40}(is |was |has been |stands )?(not payable|not tenable|closed as (not payable|rejected|repudiated))|'
    // "the above claim for Rs. 23,383.00 is not payable" (#688): a sum's
    // stops inside the clause.
    r'claim(?:[^.\n]|(?<=\b(rs|no|dhs?))\.|(?<=\d)\.(?=\d)){0,60}?\b(is |was |has been |stands )(not payable|not tenable|not admissible|inadmissible)\b',
  ).hasMatch(t)) {
    return ClaimStatus.rejected;
  }
  if (RegExp(
    r'settled|(has been|was) paid|credited|transferred to your|disbursed|reimbursed|released|payment (of|has been) made|'
    // "Claim 2403190668 under policy ******6552 is paid for ₹33,000.00"
    // (#749).
    r'\bclaim\b[^.\n]{0,80}?\bis (now )?paid\b|'
    // "Claim settlement letter ... Amount paid Rs.47,143": the letter that
    // states what was paid after deductions.
    r'(claim )?(settlement|payment) (letter|advice)\b[^\n]*(\n[^\n]*){0,8}\n\s*(net )?(amount|sum) (paid|settled)\b(?! by you)|'
    r'\b(amount|sum) paid to you\b|'
    // "Payment status: Paid by bank transfer to IBAN ending 5412" (#680):
    // the money has gone out, however long it takes to arrive.
    r'\b(payment|claim|settlement) status\s*(:-|[:=\-])?\s*(paid|settled|credited|transferred|remitted)\b|'
    r'\bpaid (by|via|through) (bank |wire |electronic |online )?(transfer|neft|imps|rtgs|cheque|check|eft)\b|'
    // "Paid on : 15/12/2026 by bank transfer" (#688).
    r'\bpaid on\b[^.\n]{0,30}\b(by|via|through) (bank |wire |electronic |online )?(transfer|neft|imps|rtgs|cheque|check|eft)\b',
  ).hasMatch(t)) {
    return ClaimStatus.paid;
  }
  // "Amount paid : AED 3,246.27" over "Paid on : 15/12/2026" (#688): the
  // letter states the money that went out and the day it did.
  if (RegExp(
        r'(?<![^\n])\s*(net |final )?(amount|sum) (paid|reimbursed|settled|transferred|credited)( to you)?\s*(\([^)\n]*\)\s*)?(:-|[:=\-])[^\n]*\d',
      ).hasMatch(t) &&
      RegExp(
        r'(?<![^\n])\s*(paid|payment|settlement|transfer|credited|reimbursed) (on|date)\s*(:-|[:=\-])[^\n]*\d',
      ).hasMatch(t)) {
    return ClaimStatus.paid;
  }
  // The money is promised: "the transfer will reflect within 7 days".
  if (RegExp(
    r'approved|sanctioned|authori[sz]ed(?! (workshop|garage|dealer|service|cent|repair|signator|person|representative|network|hospital))|'
    // "We are pleased to authorise cashless treatment", "has issued the
    // final authorisation", "Cashless authorisation letter" (#688).
    r'\bauthori[sz]e (the )?(cashless|planned )?(treatment|hospitali[sz]ation|admission|procedure|surgery)\b|\bauthori[sz]e (the )?cashless\b|'
    r'\b(final|initial|interim|enhanced?|additional) (cashless )?(approval|authori[sz]ation)\b(?! (form|process|procedure|request))|'
    r'\bcashless (approval|authori[sz]ation)( letter)?\b(?! (form|process|procedure|request|facility))|'
    r'will be paid out|'
    r'(transfer|payment|amount|settlement|compensation)[a-z ]{0,20} will (be )?(reflect|credit|transfer|process|release|paid|made|remitted)\w*[^.]{0,40}within|'
    r'will be (credited|transferred|paid|remitted|released|reflect\w*) [^.]{0,40}within',
  ).hasMatch(t)) {
    return ClaimStatus.approved;
  }
  // "We will contact you if we need anything else" asks for nothing
  // (#688): what the mail asks only on a condition is no request.
  final asked = t.split('\n').map(_withoutConditional).join('\n');
  if (RegExp(
    r'(additional|pending|missing|following|below|further) (documents|information|info|details)|documents? (required|pending|needed|awaited|requested)|'
    r'query (has been )?raised|deficiency',
  ).hasMatch(asked)) {
    return ClaimStatus.infoRequested;
  }
  // A claim's acknowledgement that only reminds the person of the usual
  // paperwork ("Claim intimation acknowledged. Please submit all original
  // documents within 30 days of discharge") is still a claim received
  // (#688); a letter that asks for something specific is not.
  final acknowledged = RegExp(
    r'\b(claim|intimation|request)\b[^.\n]{0,30}\b(acknowledged|received|registered|lodged|logged)\b|'
    r'\bwe have (received|registered|logged|noted) your\b[^.\n]{0,40}\b(claim|intimation|request)\b|'
    r'\backnowledge?(ment|s)? (of |for )?(your |the )?(claim|intimation)\b',
  ).hasMatch(asked);
  final routine = RegExp(
    r'\b(please|kindly|request you to) (submit|send|forward|courier)\b[^.\n]{0,40}\b(original|all|the) (documents|bills|papers)\b[^.\n]{0,40}\bwithin\b[^.\n]{0,30}\b(days?|discharge)\b',
  );
  final askedNow = acknowledged ? asked.replaceAll(routine, '') : asked;
  if (RegExp(
    r'(please|kindly|request you to) (submit|upload|share|send|provide|furnish|forward|arrange|attach|email)|'
    r'we (need|require|request)( you)?( to)? (provide|submit|send|share)?',
  ).hasMatch(askedNow)) {
    return ClaimStatus.infoRequested;
  }
  return ClaimStatus.submitted;
}

// ---- extra field sources (#647) -----------------------------------------------

/// A plain text mail wrapped at a fixed width cuts a sentence, a date
/// ("on 9 November" / "2026") or a sum ("for AED" / "1,052") over two
/// lines (#647): a long prose line that does not end its sentence is
/// joined to the next line when that line goes on with the sentence (no
/// list item, field, quote or table row).
List<String> _reflow(List<String> raw) {
  bool tabular(String l) =>
      l.contains('\t') ||
      l.contains('|') ||
      RegExp(r'[^.!?\s] {2,}\S').hasMatch(l.trim()) ||
      RegExp(r'[\-=_]{5,}').hasMatch(l);
  final field = RegExp(
    r'^([\-•*►▪·]\s*)?[A-Za-z][A-Za-z /()&.\x27\-]{1,40}?\s*(:-|:|=|\s-\s)\s*\S',
  );
  final out = <String>[];
  for (final l in raw) {
    if (out.isNotEmpty) {
      final prev = out.last;
      final p = prev.trimRight();
      final n = l.trim();
      // A line that ends on "of", "the", a currency or a month name goes
      // on in the next line, whatever that line looks like.
      final dangling = RegExp(
        '\\b(of|to|for|and|or|the|a|an|on|in|at|by|with|from|is|are|was|be|aed|inr|rs\\.?|dhs?|dirhams?|$_mon)\$',
        caseSensitive: false,
      ).hasMatch(p);
      // "... Premium charged: AED 8,019.25. Sum" / "Assured on Death: AED
      // 1,000,000.00.": a label cut after its first word.
      final lastClause = p.split(RegExp(r'[.;!?]\s+')).last.trim();
      final labelCut =
          field.hasMatch(n) &&
          lastClause.isNotEmpty &&
          lastClause.split(RegExp(r'\s+')).length <= 2 &&
          !_digitRe.hasMatch(lastClause) &&
          lastClause != p.trim();
      // A field line is prose too when a sentence ends inside it
      // ("Premium received. Amount: Rs.71,615.00. Date: Sunday, 15").
      final prose =
          RegExp(r'[a-z0-9)][.!?]\s+[A-Z]')
              .allMatches(p)
              .any(
                (m) => !_abbrevDotRe.hasMatch(p.substring(0, m.start + 2)),
              ) ||
          !field.hasMatch(p.trimLeft());
      // "... for an amount of Rs." / "82,000.00 (initial approval)" (#688):
      // the stop is the currency's, not the sentence's.
      final curCut =
          RegExp(
            r'\b(rs|dhs?|inr|aed)\.?$',
            caseSensitive: false,
          ).hasMatch(p) &&
          RegExp(r'^\d').hasMatch(n);
      if (p.length >= 40 &&
          p.trim().split(RegExp(r'\s+')).length >= 6 &&
          (!RegExp(r'[.:;!?|]$').hasMatch(p) || curCut) &&
          (prose || dangling) &&
          !tabular(prev) &&
          !p.trimLeft().startsWith('>') &&
          n.isNotEmpty &&
          !tabular(l) &&
          !n.startsWith('>') &&
          (!field.hasMatch(n) || labelCut || dangling) &&
          !RegExp(r'^(\(?\d{1,2}[.)]|[\-•*►▪·]|\[)').hasMatch(n) &&
          !RegExp(r'<[^>@\s]+@[^>\s]+>').hasMatch(n) &&
          !_quoteHeaderRe.hasMatch(n)) {
        out[out.length - 1] = '$p $n';
        continue;
      }
    }
    out.add(l);
  }
  return out;
}

/// A text message, or a mail whose line breaks were lost, runs its fields
/// together on one line ("Policy No: 1. Premium: AED 500. Due Date: 12
/// Jan 2027. Plan: X"): such a line is read as one line per sentence, the
/// way the mail would print them (#647). Only a line with three sentences
/// or more, two of them "label: value" fields, is cut.
List<String> _unrunLines(List<String> raw) {
  final field = RegExp(
    r'^[(\-•*]?\s*[A-Za-z][A-Za-z /()&.\x27\-]{1,40}?\s*(:-|:|=)\s*\S',
  );
  final out = <String>[];
  for (final l in raw) {
    final hist = l.contains(_histMark);
    final t = l.replaceAll(_histMark, '');
    if (t.length < 80) {
      out.add(l);
      continue;
    }
    final parts = _sentences(t);
    if (parts.length < 3 || parts.where(field.hasMatch).length < 2) {
      out.add(l);
      continue;
    }
    for (final p in parts) {
      out.add(hist ? '$_histMark$p' : p);
    }
  }
  return out;
}

/// [line] cut into its sentences: at a full stop, "!", "?" or ";" followed
/// by a space, never inside a figure ("1,600.25") or after a short form
/// ("Policy No.", "Rs.", "Ltd.").
List<String> _sentences(String line) {
  final out = <String>[];
  var start = 0;
  for (final m in RegExp(r'[.;!?](?=\s)').allMatches(line)) {
    if (_abbrevDotRe.hasMatch(line.substring(start, m.start + 1))) continue;
    final part = line.substring(start, m.end).trim();
    if (part.isNotEmpty) out.add(part);
    start = m.end;
  }
  final tail = line.substring(start).trim();
  if (tail.isNotEmpty) out.add(tail);
  return out;
}

/// Lines read only for a field the mail's own lines do not give: the
/// subject's bare figure, footer lines split at their separators,
/// attachment file names and image alt text. They rank below every line
/// of the mail: a field is taken from them only when no line gives it.
List<String> _auxLines(String subject, String body, List<String> footer) {
  final out = <String>[];
  void add(String s) {
    final t = _clean(_normaliseText(_decodeEntities(s, html: false)));
    if (t.isNotEmpty && !out.contains(t)) out.add(t);
  }

  // "Home renewal due 12-Jan-2027 | Policy GIG-1 | AED 4,266.00": a figure
  // alone in a subject that announces a renewal or a receipt is its
  // amount.
  final subj = _normaliseText(_decodeEntities(subject, html: false));
  if (RegExp(
    r'renew|premium|contribution|\bdue\b|receipt|\bpaid\b|payment|instal+ment',
    caseSensitive: false,
  ).hasMatch(subj)) {
    for (final seg in subj.split(RegExp(r'\s[|•·]\s|\s[\-–—]\s'))) {
      final m = _moneyRe.firstMatch(seg);
      if (m != null && seg.trim().length - (m.end - m.start) <= 1) {
        add('Amount: ${seg.trim()}');
      }
    }
  }
  // Footer lines carry a fact between disclaimers ("Policy no. P-1 | Toll
  // free 800 123"): each segment is read on its own.
  // Banners that sell something ("cover of Rs. 1 Crore starting at Rs.
  // 17/day", "Valid till Feb 23rd") are no facts of this policy.
  for (final l in footer) {
    for (final seg in l.split(RegExp(r'\s*[|•·]\s*'))) {
      final low = seg.toLowerCase();
      if (_digitRe.hasMatch(seg) &&
          !_footerLineRe.hasMatch(seg) &&
          _promoScore(low) == 0 &&
          !RegExp(
            // "Period of insurance: From Dec 7, 2026" is a fact; "plans
            // from Rs 499" is a banner (#680).
            r'offer|starting|\bfrom\s*(rs\.?|inr|aed|dhs?\.?|₹|usd|\$|just|only)|refer|earn|voucher|reward|discount|cashback|\bt ?& ?c|per (day|month)|/day|/month|valid (till|until|up ?to)|\*',
          ).hasMatch(low)) {
        add(seg);
      }
    }
  }
  final raw = _decodeEntities(body, html: true);
  for (final l in _attachmentFacts(raw)) {
    add(l);
  }
  return out;
}

/// An HTML mail's image that carries words in its alt text ("<img
/// alt="Renewal premium AED 11,801.00">") is read as a line of text, the
/// way a plain text copy of the mail prints it ("[image: ...]") (#647).
/// A logo, a name or a one word banner says nothing and is dropped.
String _imageAltText(String html) => html.replaceAllMapped(
  RegExp(
    r'''<img\b[^>]*?\balt\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>''',
    caseSensitive: false,
  ),
  (m) {
    final alt = (m.group(1) ?? m.group(2) ?? '').trim();
    final words = alt.split(RegExp(r'\s+'));
    // A name in title case ("Salama Islamic Arab Insurance Company") is
    // the sender's logo; facts carry a figure or a sentence.
    final sentence =
        words.length >= 4 && words.any((w) => RegExp(r'^[a-z]').hasMatch(w));
    if (words.length < 2 ||
        (!_digitRe.hasMatch(alt) && !sentence) ||
        RegExp(
          r'^[\w&.\- ]{0,40}\b(logo|banner|icon|header|footer)$',
          caseSensitive: false,
        ).hasMatch(alt)) {
      return ' ';
    }
    return '<p>[image: ${_escape(alt)}]</p>';
  },
);

/// A line that only lists attachments: "Attachments:", "Attached:
/// Policy_Schedule_1.pdf", "Premium_Receipt_2.pdf (64 KB)".
final _attachmentLineRe = RegExp(
  r'^(\[?(attachments?|attached|enclosures?)\s*:?\]?\s*)?'
  r'(\[?[A-Za-z0-9][A-Za-z0-9_\-. ]{0,90}\.(pdf|jpe?g|png|tiff?|docx?|xlsx?|html?|zip)\]?(\s*\(\s*\d+(\.\d+)?\s*[kKmM]i?[bB]\s*\))?[,;\s]*)*$',
  caseSensitive: false,
);

/// The reference an attachment's file name carries, as a labelled line:
/// "Policy_Schedule_EIC229252232.pdf" reads as "Policy number:
/// EIC229252232", "Claim_Settlement_CLM12345.pdf" as "Claim number:
/// CLM12345". A name with no policy or claim word, or with more than one
/// code and none named, says nothing.
List<String> _attachmentFacts(String raw) {
  final out = <String>[];
  for (final m in RegExp(
    r'(?<![A-Za-z0-9_\-])([A-Za-z0-9][A-Za-z0-9_\- ]{2,90}?)\.(pdf|jpe?g|png|tiff?|docx?|xlsx?|html?|zip)(?![A-Za-z0-9])',
    caseSensitive: false,
  ).allMatches(raw)) {
    final tokens = <String>[
      for (final t
          in m
              .group(1)!
              // "PolicySchedule": a capital after a small letter starts a word.
              .replaceAllMapped(
                RegExp(r'([a-z])(?=[A-Z][a-z])'),
                (x) => '${x[1]} ',
              )
              .split(RegExp(r'[\s_]+')))
        // "P-900251-01-2027-039433" stays one reference; "Policy-Schedule"
        // is two words.
        if (RegExp(r'\d').allMatches(t).length >= 5 &&
            RegExp(r'^[A-Za-z0-9]{1,6}(-[A-Za-z0-9]+)+$').hasMatch(t) &&
            !RegExp(r'(^|-)[A-Za-z]{4,}(-|$)').hasMatch(t))
          t
        else
          ...t.split('-'),
    ].where((t) => t.isNotEmpty).toList();
    final words = [
      for (final t in tokens)
        if (!_digitRe.hasMatch(t)) t.toLowerCase(),
    ];
    bool isCode(String t) =>
        // "XXXXXX1940": a masked reference keeps its last four.
        RegExp(r'^[A-Za-z]{0,4}[xX*]{2,}\d{4}$').hasMatch(t) ||
        t.length >= 6 &&
            RegExp(r'\d').allMatches(t).length >= 5 &&
            // A date ("20261212", "12122026") is no reference.
            !RegExp(r'^(19|20)\d{6}$|^\d{2}(0[1-9]|1[0-2])(19|20)\d{2}$')
                .hasMatch(t) &&
            !RegExp(
              r'^(txn|trn|inv|ord|rcpt|rct|utr|ref)',
              caseSensitive: false,
            ).hasMatch(t);
    final codes = <int>[
      for (var k = 0; k < tokens.length; k++)
        if (isCode(tokens[k])) k,
    ];
    if (codes.isEmpty) continue;
    final claimish = words.any(
      (w) =>
          RegExp(r'^(claims?|settlement|preauth|reimbursement)$').hasMatch(w),
    );
    final policyish = words.any(
      (w) => RegExp(
        r'^(policy|policies|schedule|certificate|cert|coi|renewal|endorsement|covernote|premium|contribution|takaful|insurance|ecard|e-card)$',
      ).hasMatch(w),
    );
    if (!claimish && !policyish) continue;
    // The code right after its own word, else the only code.
    int? pick;
    for (final k in codes) {
      final prev = k > 0 ? tokens[k - 1].toLowerCase() : '';
      if (RegExp(r'^(policy|certificate|cert|claim)$').hasMatch(prev)) {
        pick = k;
        break;
      }
      // "Receipt_No_R123456": a receipt's own number.
      if (RegExp(r'^(no|number)$').hasMatch(prev) &&
          k > 1 &&
          RegExp(r'^(receipt|invoice|transaction|payment)$')
              .hasMatch(tokens[k - 2].toLowerCase())) {
        continue;
      }
    }
    if (pick == null && codes.length == 1) pick = codes.single;
    if (pick == null) continue;
    out.add(
      claimish && !policyish
          ? 'Claim number: ${tokens[pick]}'
          : 'Policy number: ${tokens[pick]}',
    );
  }
  return out;
}

/// "Your Annual Multi Trip travel insurance EIC276165315 is coming up for
/// renewal": a reference written straight after the cover's name with no
/// label. Read only when no labelled reference is printed, and only with
/// six digits or more.
final _proseRefRe = RegExp(
  r'(?<![a-z])(?:insurance|policy|cover|plan|takaful)\s+(?!no\b|number\b)([A-Z]{0,5}[\-/]?\d[A-Z0-9/\-]{6,30})(?![A-Za-z0-9])',
  caseSensitive: false,
);

/// "Your policy Sampoorna Raksha Supreme, number U998877665, has been
/// issued" (#752): the product's name between the policy and its number.
final _proseNamedRefRe = RegExp(
  r'(?<![a-z])(?:your|the) (?:policy|plan|cover|takaful)\b[^,.\n]{1,50},\s*(?:policy\s+)?(?:no\.?|number|#)\s*[:\-]?\s*([A-Z]{0,5}[\-/]?\d[A-Z0-9/\-]{5,30})(?![A-Za-z0-9])',
  caseSensitive: false,
);

String? _proseRef(List<String> lines) {
  final r = _findRef(lines, _proseRefRe) ?? _findRef(lines, _proseNamedRefRe);
  if (r == null || RegExp(r'\d').allMatches(r).length < 6) return null;
  // "plan 2026-2027": years, not a reference.
  if (RegExp(r'^(19|20)\d{2}[\-/](19|20)?\d{2}$').hasMatch(r)) return null;
  return r;
}

/// Where the first policy's block ends in a mail that lists several
/// policies, each under its own number ("1. Health ... Policy No: A ...
/// Premium: X / 2. Two Wheeler ... Policy No: B ..."): the line that starts
/// the second policy's block. Null when the mail names one policy.
int? _firstPolicyBlockEnd(List<String> lines) {
  final refs = <(int, String)>[];
  for (var i = 0; i < lines.length; i++) {
    final r =
        _findRef([lines[i]], _ownPolicyRefRe) ??
        _findRef([
          lines[i],
        ], RegExp(_policyRefRe.pattern, caseSensitive: false));
    if (r == null) continue;
    if (refs.any((e) => _last4(e.$2) == _last4(r))) continue;
    refs.add((i, r));
  }
  if (refs.length < 2) return null;
  var end = refs[1].$1;
  // Back over the second policy's heading ("2. Two Wheeler Package").
  for (var k = 0; k < 2 && end - 1 > refs[0].$1; k++) {
    final l = lines[end - 1];
    if (RegExp(r'^\s*(\(?\d{1,2}[.)]|[a-z][.)]|[•*\-►▪·])\s+\D').hasMatch(l) ||
        !_digitRe.hasMatch(l)) {
      end--;
    } else {
      break;
    }
  }
  return end;
}

/// The paid date of a receipt that labels none: the one date printed in
/// the weeks before the mail that no label gives another meaning (a
/// start, an issue, a due date). Null when there is none or more than one.
CalDate? _solePastDate(List<_Date> dates, CalDate? received) {
  if (received == null) return null;
  final found = <CalDate>{};
  for (final d in dates) {
    if (d.rangeStart || d.rangeEnd) continue;
    final age = received.daysSince(d.date);
    if (age < 0 || age > 60) continue;
    if (RegExp(
      r'start|commenc|inception|risk|effective|issue|generat|print|birth|\bdob\b|\bdue\b|expir|renew|valid|'
      r'till|until|upto|maturity|period|from|\bto\s*$|admission|admitted|discharge|claim|loss|accident|'
      r'statement|letter|sent|joining|enrol|registration|proposal|request|next',
    ).hasMatch('${d.label} ${d.clause}')) {
      continue;
    }
    found.add(d.date);
  }
  return found.length == 1 ? found.single : null;
}

// ---- amounts in words (#647) ----------------------------------------------------

const _wordValues = {
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, //
  'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11,
  'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15,
  'sixteen': 16, 'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fourty': 40, 'fifty': 50,
  'sixty': 60, 'seventy': 70, 'eighty': 80, 'ninety': 90,
};
const _wordScales = {
  'hundred': 100,
  'thousand': 1000,
  'lakh': 100000,
  'lakhs': 100000,
  'lac': 100000,
  'lacs': 100000,
  'million': 1000000,
  'crore': 10000000,
  'crores': 10000000,
};

final _numberWordRe = () {
  final w = [..._wordValues.keys, ..._wordScales.keys].join('|');
  return RegExp(
    '\\b(?:$w)(?:(?:[\\s\\-,]+|\\s+and\\s+)(?:$w))*\\b',
    caseSensitive: false,
  );
}();

/// The whole number a run of number words spells ("Forty Four Thousand
/// Eleven", "One Lakh Thirteen Thousand Seven Hundred Eighty Nine").
int? _wordsValue(String run) {
  var total = 0;
  var current = 0;
  var any = false;
  for (final w in run.toLowerCase().split(RegExp(r'[\s\-,]+'))) {
    if (w.isEmpty || w == 'and') continue;
    final v = _wordValues[w];
    if (v != null) {
      current += v;
      any = true;
      continue;
    }
    final sc = _wordScales[w];
    if (sc == null) return null;
    any = true;
    if (sc == 100) {
      current = (current == 0 ? 1 : current) * 100;
    } else {
      total += (current == 0 ? 1 : current) * sc;
      current = 0;
    }
  }
  return any ? total + current : null;
}

/// Amounts written in words on [line]: "(Rupees Forty Four Thousand Eleven
/// only)", "UAE Dirhams Five Thousand Twelve and Fils Seventy Three Only",
/// "Nine Hundred Eighty Eight Dirhams and 81/100". Each needs a currency
/// word next to it; paise and fils are read too. Minor units.
List<({int start, int end, int minor, String currency})> _wordAmounts(
  String line,
) {
  final out = <({int start, int end, int minor, String currency})>[];
  final runs = _numberWordRe.allMatches(line).toList();
  for (var k = 0; k < runs.length; k++) {
    final m = runs[k];
    final run = m.group(0)!;
    final words = run.split(RegExp(r'[\s\-,]+')).where((w) => w.isNotEmpty);
    // "one" alone ("one policy") is no amount.
    if (words.length < 2 &&
        !_wordScales.containsKey(run.toLowerCase().trim())) {
      continue;
    }
    final before = line.substring(0, m.start).toLowerCase();
    final cb = RegExp(
      r'(rupees|\brs\.?|\binr|uae dirhams?|dirhams?|\baed|\bdhs?\.?)\s*(only\s*)?$',
    ).firstMatch(before);
    var end = m.end;
    var rest = line.substring(end).toLowerCase();
    final ca = cb == null
        ? RegExp(r'^\s*(rupees|uae dirhams?|dirhams?)\b').firstMatch(rest)
        : null;
    if (cb == null && ca == null) continue;
    final cur = _isoOf(
      (cb?.group(1) ?? ca!.group(1))!.replaceFirst(RegExp(r'^uae\s+'), ''),
    );
    if (cur != 'INR' && cur != 'AED') continue;
    if (ca != null) {
      end += ca.end;
      rest = line.substring(end).toLowerCase();
    }
    // "Rupees Sixteen Thousand Two Hundred Four and Twenty Nine Paise
    // Only" (#696): the words after the last "and" are the paise.
    final paiseAfter = RegExp(r'^\s*(paise|fils)\b').firstMatch(rest);
    final lastAnd = RegExp(
      r'\s+and\s+',
      caseSensitive: false,
    ).allMatches(run).lastOrNull;
    if (paiseAfter != null && lastAnd != null) {
      final whole = _wordsValue(run.substring(0, lastAnd.start));
      final fraction = _wordsValue(run.substring(lastAnd.end));
      if (whole == null || whole == 0 || fraction == null || fraction > 99) {
        continue;
      }
      out.add((
        start: m.start,
        end: end + paiseAfter.end,
        minor: whole * 100 + fraction,
        currency: cur!,
      ));
      continue;
    }
    final whole = _wordsValue(run);
    if (whole == null || whole == 0) continue;
    var fraction = 0;
    // "and Paise Fifty", "and fils seventy three", "and 81/100".
    final fr = RegExp(r'^\s*(and\s+)?(paise|fils)\s+').firstMatch(rest);
    if (fr != null &&
        k + 1 < runs.length &&
        runs[k + 1].start == end + fr.end) {
      fraction = _wordsValue(runs[k + 1].group(0)!) ?? 0;
      end = runs[k + 1].end;
      k++;
    } else {
      final fx = RegExp(r'^\s*and\s+(\d{1,2})\s*/\s*100\b').firstMatch(rest);
      if (fx != null) {
        fraction = int.parse(fx.group(1)!);
        end += fx.end;
      }
    }
    if (fraction > 99) continue;
    out.add((
      start: m.start,
      end: end,
      minor: whole * 100 + fraction,
      currency: cur!,
    ));
  }
  return out;
}
