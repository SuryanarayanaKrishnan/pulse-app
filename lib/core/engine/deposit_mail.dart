/// Fixed deposit advice mail (#555): reads the bank's own booking, renewal,
/// maturity and closure advice for a fixed (term) deposit, from UAE and
/// Indian banks, into the deposit's details.
///
/// Pure, deterministic Dart: rules only, no network, no model. It sees the
/// sender, the subject and the mail's text (HTML is stripped first; a
/// forwarded advice is read from the forwarded part, with its own sender). Rate
/// promotions, maturity reminders, loan offers, statements, interest
/// certificates and interest credits are NOT advices and return null, so a
/// promotion can never become a holding.
///
/// A field the mail does not show is null; nothing is guessed from an
/// unrelated figure (a promotional rate in the footer is never the deposit's
/// rate).
library;

import 'dates.dart';
import 'deposit_banks.dart';
import 'holdings/holding_meta.dart';
import 'mail_noise.dart'
    show
        cleanHtmlShell,
        isAutoReplyMail,
        isOneTimeCodeMail,
        plainChannelText,
        splitBarFields;

/// What happened to the deposit.
enum DepositAdviceKind {
  /// A new deposit was booked.
  opened,

  /// A deposit rolled over into a new term (the figures are the new term's).
  renewed,

  /// A deposit reached maturity and was paid out.
  matured,

  /// A deposit was closed before maturity.
  closed,
}

class DepositAdvice {
  const DepositAdvice({
    required this.kind,
    required this.bank,
    required this.country,
    required this.currency,
    required this.principalMinor,
    this.rateBps,
    this.startOn,
    this.maturesOn,
    this.tenureMonths,
    this.tenureDays,
    this.maturityAmountMinor,
    this.last4,
    this.compounding,
    this.payout,
    this.autoRenew,
    this.openedOrRenewed = false,
    this.renewalNotice = false,
  });

  final DepositAdviceKind kind;

  /// The bank's everyday name ("Emirates NBD", "HDFC Bank").
  final String bank;

  /// 'AE', 'IN' or '' when neither the bank nor its domain says.
  final String country;

  /// ISO code of the deposit ("AED", "INR", "USD").
  final String currency;

  /// The amount placed, in minor units; 0 when the mail shows none (a
  /// maturity notice with only the payout, or a one-line advice with no
  /// money in it). Use [principal] or [hasPrincipal] to tell.
  final int principalMinor;

  /// The amount placed, or null when the mail shows none.
  int? get principal => principalMinor > 0 ? principalMinor : null;

  /// Whether the mail shows the amount placed. Without it the advice can
  /// update or close a deposit already saved, never add one by itself.
  bool get hasPrincipal => principalMinor > 0;

  /// Yearly rate in basis points (7.25% is 725); for an Islamic deposit, the
  /// expected profit rate.
  final int? rateBps;
  final CalDate? startOn, maturesOn;

  /// Tenure as printed: whole months (years count as 12) and extra days.
  final int? tenureMonths, tenureDays;

  /// Opened or renewed: the amount due at maturity. Matured or closed: the
  /// amount paid out.
  final int? maturityAmountMinor;

  /// Last four digits of the deposit number (never the full number, and
  /// never the account it was funded from or paid out to).
  final String? last4;

  final Compounding? compounding;
  final DepositPayout? payout;
  final bool? autoRenew;

  /// The bank's one-line advice says only "opened / rolled over" (SBI and
  /// others): [kind] is [DepositAdviceKind.opened], but it may be a renewal of
  /// a deposit the user already has, so the suggestion should ask which.
  /// Such mails often carry no rate or dates; what is known is prefilled.
  final bool openedOrRenewed;

  /// An advance notice that the deposit is about to mature and will renew
  /// by itself ("maturing soon and will be renewed automatically", "will roll
  /// over on maturity", "advance intimation"). [kind] is
  /// [DepositAdviceKind.renewed], but the figures are the current term's
  /// (its principal, rate, start and maturity date) and nothing has renewed
  /// yet: such a notice may only update a deposit already saved that it
  /// matches, never add one ([canAddHolding] is false).
  final bool renewalNotice;

  /// Whether this advice may add a new deposit by itself: it shows the
  /// amount placed and is not an advance renewal notice.
  bool get canAddHolding => hasPrincipal && !renewalNotice;

  /// The maturity date, from the mail or worked out from start plus tenure.
  CalDate? get maturityDate {
    if (maturesOn != null) return maturesOn;
    final s = startOn;
    if (s == null || (tenureMonths == null && tenureDays == null)) return null;
    return addTenure(s, tenureMonths ?? 0, tenureDays ?? 0);
  }

  /// Key to find the same deposit again (a renewal or maturity of a deposit
  /// booked earlier): bank plus the last four digits. Null without digits.
  String? get matchKey => last4 == null ? null : '${bank.toLowerCase()}|$last4';
}

/// [start] plus [months] calendar months (clamped to the month's last day)
/// plus [days].
CalDate addTenure(CalDate start, int months, int days) {
  final total = start.month - 1 + months;
  final y = start.year + total ~/ 12;
  final m = total % 12 + 1;
  final last = DateTime.utc(y, m + 1, 0).day;
  return CalDate(y, m, start.day > last ? last : start.day).addDays(days);
}

/// The deposit's details for a holding, or null when the advice lacks the
/// principal, the rate or the dates a holding needs (a matured notice that
/// shows only the payout never makes a holding). [fallbackStart] (usually the day the
/// mail arrived) stands in for a missing start date.
DepositMeta? depositMetaFromAdvice(DepositAdvice a, {CalDate? fallbackStart}) {
  final rate = a.rateBps;
  final start = a.startOn ?? fallbackStart;
  if (!a.hasPrincipal || rate == null || start == null) return null;
  final mat =
      a.maturesOn ??
      ((a.tenureMonths == null && a.tenureDays == null)
          ? null
          : addTenure(start, a.tenureMonths ?? 0, a.tenureDays ?? 0));
  if (mat == null || !(mat > start)) return null;
  // UAE term deposits pay interest at maturity; Indian banks compound
  // quarterly. What the mail states wins.
  final comp =
      a.compounding ??
      (a.country == 'IN' ? Compounding.quarterly : Compounding.atMaturity);
  return DepositMeta(
    bank: a.bank,
    principalMinor: a.principalMinor,
    rateBps: rate,
    startOn: start,
    maturesOn: mat,
    compounding: comp,
    payout: a.payout ?? DepositPayout.cumulative,
    autoRenew: a.autoRenew ?? false,
  );
}

// ---- the mail: forwarded part, sender, lines ---------------------------------

RegExp _ci(String p) => RegExp(p, caseSensitive: false);

class _Mail {
  _Mail(this.from, this.subject, this.body);
  final String from, subject, body;
}

final _fwdMarkRe = _ci(
  r'^\s*(-{2,}\s*(forwarded message|original message)\s*-{2,}|'
  r'begin forwarded message:?)\s*$',
);
final _hdrRe = _ci(r'^\s*(from|date|sent|subject|to|cc)\s*:\s*(.*)$');

/// `On Mon, 8 Feb 2027 at 17:26, Bank <alerts@bank.ae> wrote:`: the line
/// that opens a quoted reply.
final _wroteRe = _ci(r'^\s*On\b(.{4,200}?)\bwrote\s*:\s*$');
final _quoteMarkRe = RegExp(r'^\s*(?:>\s?)+');

/// A reply that quotes the bank's advice ("> Deposit number: ..."): the
/// quoted part, with the quoted sender. Null when the mail quotes nothing.
_Mail? _quoted(String subject, List<String> raw) {
  for (var i = 0; i < raw.length && i < 60; i++) {
    final m = _wroteRe.firstMatch(raw[i]);
    if (m == null) continue;
    final rest = raw.sublist(i + 1);
    final quoted = rest.where((l) => _quoteMarkRe.hasMatch(l)).length;
    if (quoted * 2 < rest.where((l) => l.trim().isNotEmpty).length) continue;
    final who = m[1]!;
    final mail = RegExp(r'[^,]*<[^>]*@[^>]*>|[\w.+\-]+@[\w.\-]+')
        .allMatches(who)
        .map((x) => x[0]!.trim())
        .toList();
    if (mail.isEmpty) continue;
    return _Mail(
      mail.last,
      subject,
      [
        for (final l in rest)
          if (_quoteMarkRe.hasMatch(l)) l.replaceFirst(_quoteMarkRe, ''),
      ].join('\n'),
    );
  }
  return null;
}

/// A forwarded advice: the forwarded part with its own sender and subject;
/// a reply that quotes the advice: the quoted part. Without either the mail
/// itself.
_Mail _unwrap(String from, String subject, String body) {
  final raw = body.split(RegExp(r'\r?\n'));
  final q = _quoted(subject, raw);
  if (q != null) {
    // The bank's reply on top of the customer's quoted question: the reply
    // is the advice ("Your fixed deposit has been renewed ... Deposit no.
    // XX1928, amount US\$ 215,000.00" over "> Please check and revert").
    final cut = raw.indexWhere((l) => _wroteRe.hasMatch(l));
    final top = raw.take(cut < 0 ? 0 : cut).join('\n');
    final quotedHasAdvice =
        _depositWordRe.hasMatch(q.body) && _moneyRe.hasMatch(q.body);
    if (!quotedHasAdvice &&
        _depositWordRe.hasMatch(top) &&
        _moneyRe.hasMatch(top)) {
      return _Mail(from, subject, top);
    }
    return q;
  }
  for (var i = 0; i < raw.length && i < 40; i++) {
    final marked = _fwdMarkRe.hasMatch(raw[i]);
    // A pasted header block with no marker: "From:" then "Subject:" soon.
    final bare =
        !marked &&
        RegExp(r'^\s*From\s*:', caseSensitive: false).hasMatch(raw[i]) &&
        raw
            .skip(i + 1)
            .take(4)
            .any(
              (l) =>
                  RegExp(r'^\s*Subject\s*:', caseSensitive: false).hasMatch(l),
            );
    if (!marked && !bare) continue;
    var j = marked ? i + 1 : i;
    String? f, s;
    while (j < raw.length) {
      final m = _hdrRe.firstMatch(raw[j]);
      if (m == null) {
        if (raw[j].trim().isEmpty && f == null) {
          j++;
          continue;
        }
        break;
      }
      final k = m[1]!.toLowerCase();
      if (k == 'from') f = m[2]!.trim();
      if (k == 'subject') s = m[2]!.trim();
      j++;
    }
    if (f == null) continue;
    return _Mail(f, s ?? subject, raw.sublist(j).join('\n'));
  }
  return _Mail(from, subject, body);
}

String _domainOf(String from) =>
    RegExp(r'[\w.+\-]+@([\w.\-]+)').firstMatch(from)?.group(1)?.toLowerCase() ??
    '';

/// Bank name and country: the listed bank for the sender's domain, else
/// the sender's name with the country its domain points to, else a listed
/// bank named in the signature.
(String, String) _sender(String from, List<String> lines) {
  final domain = _domainOf(from);
  final listed = depositBankForDomain(domain);
  if (listed != null) {
    // A global bank's domain names no country: its mail's own words may.
    return (
      listed.name,
      listed.country.isEmpty
          ? countryForText(lines.join('\n'))
          : listed.country,
    );
  }
  // A mailbox domain (a forwarded advice) and a generic one ("ubi@
  // unionbankofindia.bank") say nothing of the bank or its country.
  final mailbox = isMailboxDomain(domain);
  // An SMS header ("JD-ABCDEF") is India's DLT format: an Indian sender.
  final country = mailbox
      ? ''
      : isSmsHeader(from)
      ? 'IN'
      : countryForDomain(domain);
  // A global bank's country: its mail's words, else the country of the
  // chat number it wrote from (#752).
  String globalCountry() {
    final c = countryForText(lines.join('\n'));
    return c.isNotEmpty ? c : countryForPhoneSender(from);
  }

  (String, String) of(DepositBank b) =>
      (b.name, b.country.isEmpty ? globalCountry() : b.country);
  // An Indian bank's registered SMS header ("JD-PNBSMS", #715).
  final header = depositBankForSmsHeader(from);
  if (header != null) return of(header);
  // A UAE bank's alphanumeric SMS sender ID ("ADCBAlert", "EmiratesNBD",
  // #745): the bank it names, never the raw ID.
  final senderId = depositBankForSenderId(from);
  if (senderId != null) return of(senderId);
  // The signature ("Regards,\nADCB", "... 09/12/2029. -PNB", "- Team HDFC
  // Bank") names the bank when the sender doesn't.
  for (final l in lines.reversed.take(6)) {
    // A three letter alias alone on a line is a bank only in capitals
    // ("Regards,\nBOB"): "Regards,\nBob" is a person (#715).
    final short =
        RegExp(r'^[A-Za-z]{1,3}$').hasMatch(l.trim()) &&
        RegExp('[a-z]').hasMatch(l);
    final b =
        (short ? null : depositBankForName(l)) ?? depositBankForSignature(l);
    if (b != null) return of(b);
  }
  // An SMS header names no bank by itself: never its raw code (#715).
  final display = isSmsHeader(from) || isSenderId(from)
      ? ''
      : from.split('<').first.replaceAll('"', '').trim();
  final byName = depositBankForName(
    display.replaceAll(
      RegExp(
        r'\b(alerts?|customer care|insta ?alerts?|notifications?)\b',
        caseSensitive: false,
      ),
      '',
    ),
  );
  if (byName != null) return of(byName);
  // A listed bank the mail's own words name ("South Indian Bank. Regd.
  // Office", "From: LIC Housing Finance Ltd.") before any sender domain.
  final named = depositBankInText('$display\n${lines.join('\n')}');
  if (named != null) return of(named);
  final spelt = depositBankForDomainLabel(domain);
  if (spelt != null) return of(spelt);
  if (mailbox) return ('', '');
  var name = display.contains('@') ? '' : display;
  if (name.isEmpty) {
    final label = domain.replaceAll(
      RegExp(r'\.(bank\.in|co\.in|com|in|ae)$'),
      '',
    );
    name = label.split('.').last;
  }
  name = name
      .replaceAll(
        RegExp(
          r'\b(alerts?|insta ?alerts?|no-?reply|notifications?|customer care)\b',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (country.isNotEmpty) return (name, country);
  // An unlisted bank: its own name ("XYZ Co-operative Bank Ltd." in the
  // signature or the sender) or the mail's words name the country.
  for (final l in [display, ...lines.reversed.take(6)]) {
    final c = countryForBankName(l);
    if (c.isNotEmpty) return (name, c);
  }
  return (name, countryForText(lines.join('\n')));
}

String _htmlToText(String html) => _decodeEntities(
  html
      .replaceAll(
        RegExp(
          r'<(script|style)[^>]*>.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
      // A source line break right after a "<br>" or a closing block is
      // markup layout, no second line break: "Principal<br>\nRs. 50,000"
      // keeps its label next to its value, as a mail app shows it.
      .replaceAllMapped(
        _ci(r'(<\s*(br|/p|/pre|/div|/tr|/li|/h\d|/table)\b[^>]*>)[ \t]*\r?\n'),
        (m) => m[1]!,
      )
      // An empty cell keeps its column.
      .replaceAll(_ci(r'<(td|th)\b[^>]*>(\s|&nbsp;)*</\1\s*>'), '<td>-</td>')
      // A table row's cells stay on one line, split by tabs.
      .replaceAll(_ci(r'<\s*/(td|th)\s*>'), '\t')
      // A paragraph ends a run of hard-wrapped lines, as a blank line does
      // in plain text (#752): the next paragraph's line starts with a
      // paragraph mark, so it never joins it (see [_reflow]).
      .replaceAll(_ci(r'<\s*/(p|h\d)\s*>'), '\n$_paraMark')
      .replaceAll(
        _ci(r'<\s*(br|/p|/pre|/div|/tr|/li|/h\d|/table)\b[^>]*>'),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]+>'), ' '),
);

/// Opens a line that starts a new HTML paragraph (whitespace to every other
/// rule).
const _paraMark = '\u2029';

const _namedEntities = {
  'nbsp': ' ',
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'ndash': '–',
  'mdash': '—',
  'rsquo': '’',
  'lsquo': '‘',
  'rdquo': '”',
  'ldquo': '“',
  'bull': '•',
  'middot': '·',
  'hellip': '…',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'euro': '€',
  'pound': '£',
  'dollar': r'$',
  'percnt': '%',
  'colon': ':',
  'sol': '/',
  'rupee': '₹',
};

/// HTML character references (`&#8377;`, `&#x20B9;`, `&nbsp;`, `&amp;`) as
/// the characters they stand for, in HTML and in plain text bodies alike
/// (a plain text part often keeps them). An unknown name stays as written.
String _decodeEntities(String s) {
  if (!s.contains('&')) return s;
  return s.replaceAllMapped(
    RegExp(r'&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});'),
    (m) {
      final e = m[1]!;
      if (e.startsWith('#')) {
        final hex = e.length > 1 && (e[1] == 'x' || e[1] == 'X');
        final code = int.tryParse(
          hex ? e.substring(2) : e.substring(1),
          radix: hex ? 16 : 10,
        );
        if (code == null || code <= 0 || code > 0x10FFFF) return m[0]!;
        // A no-break or other unusual space is a plain space.
        if (code == 0xA0 || (code >= 0x2000 && code <= 0x200B)) return ' ';
        return String.fromCharCode(code);
      }
      return _namedEntities[e.toLowerCase()] ?? m[0]!;
    },
  );
}

/// A rule under a heading row: dashes, equals signs, pipes and pluses only.
final _ruleLineRe = RegExp(r'^[\s\-=_|+:~]{3,}$');

/// The cells of a plain-text column row: text split by tabs or by runs of
/// two or more spaces.
List<String> _gapCells(String l) => [
  for (final c in l.trim().split(RegExp(r'\s*\t\s*| {2,}')))
    if (c.trim().isNotEmpty) c.trim(),
];

/// Start offsets of the cells of [l] (as split by [_gapCells]).
List<int> _gapStarts(String l) {
  final out = <int>[];
  for (final m in RegExp(r'(?:^|\t| {2,})(?=\S)').allMatches(l)) {
    out.add(m.end);
  }
  return out;
}

/// [row] cut at the columns that start at [starts] (the heading row's
/// cells): for a fixed-width row whose cells don't split cleanly on wide
/// gaps. A cut inside a word moves right to the next space.
List<String> _sliceRow(String row, List<int> starts) {
  final cuts = <int>[0];
  for (final s in starts.skip(1)) {
    var b = s < row.length ? s : row.length;
    while (b > 0 && b < row.length && row[b - 1] != ' ' && row[b] != ' ') {
      b++;
    }
    cuts.add(b < cuts.last ? cuts.last : b);
  }
  cuts.add(row.length);
  return [
    for (var k = 0; k + 1 < cuts.length; k++)
      row.substring(cuts[k], cuts[k + 1]).trim(),
  ];
}

/// Heading cells joined where two neighbours make one heading the reader
/// knows and one of them alone is not ("Deposit" "No", "Value" "Date").
List<String> _mergeHeads(List<String> heads) {
  final out = <String>[];
  for (var k = 0; k < heads.length; k++) {
    if (k + 1 < heads.length) {
      final both = '${heads[k]} ${heads[k + 1]}';
      if (_knownLabel(both) &&
          (!_knownLabel(heads[k]) || !_knownLabel(heads[k + 1]))) {
        out.add(both);
        k++;
        continue;
      }
    }
    out.add(heads[k]);
  }
  return out;
}

/// Plain-text column tables ("Deposit number   Principal   Maturity date"
/// over a row of values, maybe with a rule line between) become tab rows,
/// so they are read by column like an HTML table.
List<String> _columnTables(List<String> raw, {bool plainOnly = false}) {
  final out = [...raw];
  for (var i = 0; i + 1 < out.length; i++) {
    // In an HTML table mail only a plain-text table inside a cell (a PDF
    // advice pasted as paragraphs, #745): never the HTML table's own rows.
    if (plainOnly && out[i].contains('\t')) continue;
    var heads = _gapCells(out[i]);
    // Two headings make a table row only when the reader knows both
    // ("Maturity amount    Maturity instruction").
    if (heads.length < 2 ||
        (heads.length == 2 && !heads.every(_knownLabel)) ||
        !_isHeaderRow(heads)) {
      continue;
    }
    var j = i + 1;
    while (j < out.length &&
        j <= i + 3 &&
        (out[j].trim().isEmpty || _ruleLineRe.hasMatch(out[j]))) {
      j++;
    }
    if (j >= out.length) continue;
    if (plainOnly && out[j].contains('\t')) continue;
    var vals = _gapCells(out[j]);
    // A PDF that widened the space inside a heading ("Deposit  No",
    // "Value  Date"): its halves join into the heading.
    if (vals.length < heads.length) {
      final merged = _mergeHeads(heads);
      if (merged.length == vals.length) heads = merged;
    }
    if (vals.length != heads.length) {
      final starts = _gapStarts(out[i]);
      if (starts.length != heads.length) continue;
      vals = _sliceRow(out[j], starts);
    }
    if (vals.length != heads.length || vals.any((v) => v.isEmpty)) continue;
    if (!_isValueRow(heads, vals)) continue;
    out[i] = heads.join('\t');
    for (var k = i + 1; k < j; k++) {
      out[k] = '';
    }
    out[j] = vals.join('\t');
    i = j;
  }
  return out;
}

/// A list bullet or a quote mark at the start of a line ("• Amount: ...",
/// "* TDR No.: ...", "> Principal Amount: ..."): no part of the label.
final _leadMarkRe = RegExp(
  r'^\s*(?:[•·▪◦‣●■□➢►]\s*|\*\s+|\*(?=[A-Za-z][^*]*$)|'
  // "*Credited to: Current A/c ******9860": a star glued to a label.
  r"\*(?=[A-Za-z][A-Za-z ./()&'\-]{1,44}:)|>\s?|[-–]\s+|"
  // "-Deposit No.: xxxx6987": a dash glued to a label and its colon.
  r"[-–](?=[A-Z][A-Za-z ./()&']{1,44}:)"
  r')+',
);

/// Lines a PDF-to-text attachment adds: page counters and the attachment
/// banner.
final _pdfNoiseRe = _ci(
  r'^\s*(page \d+( of \d+)?|attachment text follows\.?|'
  r'\[?attachment[^\]]{0,40}\]?)\s*$',
);

/// "Label : value", a label and value split by two or more spaces, or by a
/// tab, with a label of words only: (label, value). Null for anything else.
(String, String)? _labelValue(String line) {
  final m = RegExp(
    r"^\s*([A-Za-z][A-Za-z./()&'%]*(?: [A-Za-z./()&'%]+){0,5}?)"
    r'(?:\s*:-?\s*|\s*\t\s*:?-?\s*| {2,}:?-?\s*)(\S.*)$',
  ).firstMatch(line);
  if (m == null) return null;
  final label = m[1]!.trim();
  final value = m[2]!.trim();
  if (label.length > 45 || value.isEmpty) return null;
  return (label, value);
}

/// A short line of label words only ("Type", "No.", "earned in previous
/// term"): the tail or the head of a label a PDF broke over two lines.
final _labelWordsRe = RegExp(
  r"^[A-Za-z][A-Za-z./()&']*(?: [A-Za-z./()&']+){0,4}$",
);

/// Labels a PDF-to-text conversion broke over two lines, joined again:
///
///     Deposit      : Term Deposit        Next         : 05 Dec 2029
///     Type                                Maturity
///
///     Principal                           Matures
///     Amount     INR 1,59,000.00          on     Nov 10th, 2026
///
/// become "Deposit Type: Term Deposit", "Next Maturity: 05 Dec 2029",
/// "Principal Amount: INR 1,59,000.00", "Matures on: Nov 10th, 2026". A
/// label and its value split by a wide gap with no colon ("Due Date
/// February 17, 2028") get a colon. Only a joined label the reader knows,
/// with a value that fits it, is joined, so prose is never glued together.
List<String> _rejoinBroken(List<String> raw) {
  final out = [...raw];
  bool joinable(String label, String value) {
    final f = _fieldOf(label);
    if (f == null) return _isInterestLabel(label) && _rate(value) != null;
    // "Rate of Interest (% p.a.)        7.25" (#749): a bare figure under
    // a rate label that names its unit is that rate.
    if (f == _F.rate &&
        label.contains('%') &&
        RegExp(r'^\d{1,2}(?:\.\d{1,3})?$').hasMatch(value.trim())) {
      return true;
    }
    return _fits(f, value);
  }

  for (var i = 0; i + 1 < out.length; i++) {
    final a = out[i].trim();
    final b = out[i + 1].trim();
    if (a.isEmpty || b.isEmpty) continue;
    final av = _labelValue(out[i]);
    // "Deposit : Term Deposit" over "Type".
    if (av != null && b.length <= 34 && _labelWordsRe.hasMatch(b)) {
      final joined = '${av.$1} $b';
      if (_knownLabel(joined) && joinable(joined, av.$2)) {
        out[i] = '$joined: ${av.$2}';
        out[i + 1] = '';
        i++;
        continue;
      }
    }
    // "Principal" over "Amount     INR 1,59,000.00".
    if (av == null && a.length <= 30 && _labelWordsRe.hasMatch(a)) {
      final bv = _labelValue(out[i + 1]);
      if (bv != null) {
        final joined = '$a ${bv.$1}';
        if (_knownLabel(joined) && joinable(joined, bv.$2)) {
          out[i] = '';
          out[i + 1] = '$joined: ${bv.$2}';
          i++;
          continue;
        }
      }
    }
  }
  // "Due Date   February 17, 2028": a known label and its value split by a
  // wide gap only (a row of more cells is a column table, read elsewhere).
  for (var i = 0; i < out.length; i++) {
    final l = out[i];
    if (l.contains(':') && !RegExp(r'\d:\d').hasMatch(l)) continue;
    var cells = _gapCells(l);
    // "Deposit  Date      10/12/26": a PDF widened the space in the label.
    if (cells.length == 3) {
      final head = _mergeHeads(cells.sublist(0, 2));
      if (head.length == 1) cells = [head.first, cells[2]];
    }
    if (cells.length != 2) continue;
    if (!_knownLabel(cells[0]) || _knownLabel(cells[1])) continue;
    if (!joinable(cells[0], cells[1])) continue;
    out[i] = '${cells[0]}: ${cells[1]}';
  }
  return out;
}

/// Image alt text ("[image: Deposit amount AED 150,000.00]", `<img
/// alt="...">`) and attachment file names ("Attachment:
/// Deposit_Confirmation_430422869355.pdf"): facts a mail may print only
/// there. They are taken out of the body and read after it, as extra lines
/// of lower priority than the mail's own text.
(String, List<String>) _extraSources(String body) {
  final extras = <String>[];
  var b = body.replaceAllMapped(
    _ci(r'''<img\b[^>]*?\balt\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>'''),
    (m) {
      final t = (m[1] ?? m[2] ?? '').trim();
      if (t.isNotEmpty) extras.add(_decodeEntities(t));
      return ' ';
    },
  );
  b = b.replaceAllMapped(
    _ci(
      r'\[\s*(?:image|img|picture|photo|banner|logo)\s*:\s*([^\]\n]{1,160})\]',
    ),
    (m) {
      extras.add(m[1]!.trim());
      return '';
    },
  );
  final fileRe = _ci(
    r'([\w\-.()]{3,120}?)\.(pdf|png|jpe?g|gif|html?|zip|docx?|xlsx?|txt)\b',
  );
  final kept = <String>[];
  for (final l in b.split(RegExp(r'\r?\n'))) {
    final m = RegExp(
      r'^\s*(?:(?:attachments?|attached( file)?|file( name)?|enclosures?|📎)'
      r'\s*(?:\(\d+\))?\s*[:\-–]?\s*)?(.{3,200})$',
      caseSensitive: false,
    ).firstMatch(l);
    final names = m == null ? const <RegExpMatch>[] : fileRe.allMatches(m[3]!);
    // A line that is only file names (with an "Attachment:" lead, a size
    // in brackets or commas between them).
    final rest = m == null
        ? l
        : m[3]!
              .replaceAll(fileRe, '')
              .replaceAll(_ci(r'\(\s*[\d.,]+\s*(kb|mb|bytes?)\s*\)'), '')
              .replaceAll(RegExp(r'[\s,;|]+'), '');
    if (names.isEmpty || rest.isNotEmpty) {
      kept.add(l);
      // "Please find attached Deposit_Confirmation_430422869355.pdf": the
      // number in a file name inside a sentence counts too.
      for (final n in fileRe.allMatches(l)) {
        final num = _fileNameNumber(n[1]!);
        if (num != null) extras.add('Deposit number: $num');
      }
      continue;
    }
    for (final n in names) {
      // "FD_Advice_3920369082.pdf", "Deposit_Confirmation_XXXX9355.pdf": the
      // deposit's number, read as a labelled number.
      final num = _fileNameNumber(n[1]!);
      if (num != null) {
        extras.add('Deposit number: $num');
        continue;
      }
      extras.add(
        n[1]!
            .replaceAllMapped(
              RegExp(r'([a-z])([A-Z])|([A-Za-z])(\d)|(\d)([A-Za-z])'),
              (x) => x[1] != null
                  ? '${x[1]} ${x[2]}'
                  : x[3] != null
                  ? '${x[3]} ${x[4]}'
                  : '${x[5]} ${x[6]}',
            )
            .replaceAll(RegExp(r'[_\-.()]+'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim(),
      );
    }
  }
  return (kept.join('\n'), extras);
}

/// A run-on line that strings labelled facts together as sentences, as a
/// text message or a mail flattened to one line does ("FD Number - XXXX8647.
/// Principal - US\$ 44,000.00. Rate (p.a.) - 3.75%. Start Date - 09 Dec
/// 2026."): one line per sentence, so each fact reads like a line of its
/// own. Any other line stays whole.
List<String> _smsSentences(String line) {
  if (line.length < 60 || line.contains('\t')) return [line];
  final labelled = RegExp(
    r"(?:^|[.;:)]\s+)(?:[*•·▪◦‣●■□➢►>\-–]\s?)?([A-Z][A-Za-z /.()&'%]{1,40}?)\s*"
    r'(?::-?|\s[-–]\s|\s?=\s)\s*\S',
  ).allMatches(line).where((m) => _knownLabel(m[1]!)).length;
  if (labelled < 2) return [line];
  final out = <String>[];
  var from = 0;
  for (final m in RegExp(
    // A sentence end, or a bullet glyph that opens the next fact.
    r'[.;]\s+(?=[*•·▪◦‣●■□➢►>\-–]\s?[A-Z]|[A-Z0-9\u0900-\u097F\u0600-\u06FF])|'
    r'\s+(?=[•·▪◦‣●■□➢►]\s?[A-Z])',
  ).allMatches(line)) {
    final head = line.substring(from, m.start);
    final nextDigit = RegExp(r'\d').hasMatch(line[m.end]);
    // "No. 5320", "A/c. 1234", "Mr. Rao": an abbreviation, not the end;
    // "Rs. 6,00,000" too, but "536,234.71 AED. Renewed on" ends there.
    if (RegExp(r'\b(No|Nos|A/c|a/c|Ac|Dr|Mr|Mrs|Ms|Smt|Shri|Sr|St)$')
            .hasMatch(head) ||
        (nextDigit &&
            RegExp(
              r'\b(Rs|Dhs?|INR|AED|USD)$',
              caseSensitive: false,
            ).hasMatch(head))) {
      continue;
    }
    out.add(line.substring(from, m.start + 1).trim());
    from = m.end;
  }
  out.add(line.substring(from).trim());
  return [
    for (final s in out)
      if (s.isNotEmpty) s.replaceFirst(_leadMarkRe, ''),
  ];
}

/// "AED 50,000", "Rs 750000": an amount with its currency (and no masked
/// digits), so never a deposit number even when long enough to look like
/// one.
bool _isAmountNotNumber(String v) {
  if (_maskRe.hasMatch(v)) return false;
  final m = _monies(v);
  if (m.isEmpty) return false;
  return m.first.currency != null || _last4(v) == null;
}

/// "Label: value" or "Label - value" with a label the reader knows.
bool _knownLabelLine(String l) {
  final p = _split(l);
  return p != null && _knownLabel(p.$1);
}

/// Sentences a plain-text mail hard-wrapped at a fixed width, joined again:
///
///     Your Time Deposit no. XXXX0230 of AED 117,000.00 matured on
///     20/11/2026. AED119,250.25 has been credited to your account
///
/// reads as one line. Only a long line of prose that stops mid-sentence
/// joins the next one; label lines, table rows and short lines stay as
/// they are.
List<String> _reflow(List<String> raw) {
  bool plain(String l) =>
      l.trim().isNotEmpty &&
      !l.contains('\t') &&
      !RegExp(r'\S {3,}\S').hasMatch(l.trim()) &&
      '|'.allMatches(l).length < 2 &&
      !_ruleLineRe.hasMatch(l);
  final out = <String>[];
  for (final l in raw) {
    if (out.isNotEmpty) {
      final prev = out.last;
      final p = prev.trimRight();
      final n = l.trim();
      final ends =
          RegExp(r'[.!?:;]$').hasMatch(p) &&
          !RegExp(r'\b(Rs|INR|AED|Dhs?|No|nos?|a/c|A/C)\.?$').hasMatch(p);
      // "... Maturity amount:" over "INR 127,194.11.": a label that ends a
      // line and its value alone on the next.
      // A hard wrap right after a known label's colon ("... Maturity
      // date:" over "02-12-2029, maturity value Rs.4,40,988.84."): the
      // value opens the next line, however long it is.
      final labelEnd = RegExp(r'([A-Za-z][A-Za-z ./()]{1,40}):$').firstMatch(p);
      final wrappedValue =
          labelEnd != null &&
          _knownLabel(labelEnd[1]!.split(RegExp(r'[.,;]\s+')).last.trim()) &&
          (_dateAt(n)?.$2 == 0 ||
              _monies(n).any((m) => m.start == 0) ||
              RegExp(r'^\d{1,2}(\.\d{1,3})?\s*%').hasMatch(n));
      final valueOnly =
          p.endsWith(':') &&
          ((_monies(n).isNotEmpty || _date(n) != null || _rate(n) != null) &&
                  n.length <= 40 ||
              wrappedValue);
      // A line that stops on "for", "at", "on" or a figure is mid-sentence.
      final midSentence = RegExp(
        r'\b(for|at|on|of|and|to|the|a|an|with|from|by|is|was|been|in|\d+)$',
        caseSensitive: false,
      ).hasMatch(p);
      if (p.length >= 40 &&
          plain(prev) &&
          plain(l) &&
          (!ends || valueOnly) &&
          (RegExp(r'^[a-z]').hasMatch(n) ||
              midSentence ||
              valueOnly ||
              !_labelLike(n.split(RegExp(r'\s*:')).first)) &&
          !_knownLabelLine(n) &&
          !_knownLabelLine(p) &&
          !l.startsWith(_paraMark) &&
          !_hdrRe.hasMatch(n) &&
          !RegExp(r'^[•·▪*\-–>]').hasMatch(n) &&
          // An app digest's next event starts with its day ("3 Nov Your FD
          // ••8738 matured", #745): a line of its own, unless the line
          // before stops mid-sentence ("will mature on" over "3 Nov 2026").
          !(!RegExp(
                r'\b(for|at|on|of|and|to|the|a|an|with|from|by|is|was|been|'
                r'in)$',
                caseSensitive: false,
              ).hasMatch(p) &&
              RegExp(
                r'^\d{1,2}\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|'
                r'nov|dec)[a-z]*\.?\s+\S',
                caseSensitive: false,
              ).hasMatch(n)) &&
          !RegExp(
            r'^(regards|thanks|thank you|sincerely|warm regards|yours)\b',
            caseSensitive: false,
          ).hasMatch(n)) {
        out[out.length - 1] = '$p ${l.trimLeft()}';
        continue;
      }
    }
    out.add(l);
  }
  return out;
}

/// The deposit's number in an attachment's file name that names a deposit
/// ("FD_Advice_3920369082", "Deposit_Confirmation_XXXX9355"); null when the
/// name names no deposit or holds no such number.
String? _fileNameNumber(String name) {
  if (!_ci(
    r'(^|[_\-. ])(fd|td|fdr|tdr|deposit|receipt|advice|confirmation|'
    r'certificate|e-?receipt)',
  ).hasMatch(name)) {
    return null;
  }
  final num = RegExp(r'(?:^|[_\-. ])((?:[Xx*]{2,})?\d{4,20})(?=$|[_\-. ()])')
      .allMatches(name)
      .toList();
  if (num.isEmpty) return null;
  final d = num.last[1]!;
  if (d.replaceAll(RegExp(r'\D'), '').length < 6 &&
      !RegExp(r'^[Xx*]').hasMatch(d)) {
    return null;
  }
  return d.replaceAll('*', 'X');
}

/// An HTML mail as a mail app shows it (#752): without its shell (comments,
/// head, styles, a hidden preheader such as "Your policy update inside",
/// which is no fact of the advice), with its source line breaks as plain
/// spaces (a browser lays a mail out by its tags alone, so a header row
/// written one cell per source line is still one row), and with a
/// definition list's terms beside their values ("<dt>Deposit No.</dt>
/// <dd>5301...</dd>" reads "Deposit No.: 5301...").
String _normaliseHtml(String html) {
  var s = cleanHtmlShell(html);
  if (!_ci(r'<pre\b').hasMatch(s)) {
    s = s.replaceAll(RegExp(r'[ \t]*\r?\n[ \t\r\n]*'), ' ');
  }
  s = s.replaceAllMapped(
    _ci(r'<dt\b[^>]*>(.*?)</dt\s*>\s*<dd\b[^>]*>(.*?)</dd\s*>'),
    (m) {
      final label = m[1]!.replaceAll(RegExp(r'<[^>]+>'), ' ').trim();
      final colon = RegExp(r'[:\-–]\s*$').hasMatch(label) ? '' : ':';
      return '<p>$label$colon ${m[2]}</p>';
    },
  );
  return s;
}

/// A footer phrase glued to the end of a text message's last field
/// ("Maturity On 15-DEC-2026 T&C apply", "Matures On 09-SEP-2029 Call
/// 18008786805"): put on a line of its own, so it never takes the field
/// with it.
final _smsTailRe = _ci(
  r'[ \t]+(?=(?:T\s?&\s?Cs?|terms)\s+apply\b|call\s+(?:us\s+)?(?:on\s+|at\s+)?'
  r'\+?\d[\d \-]{6,}|for (?:help|queries|assistance),?\s+call\b)',
);

/// "Principal Amount Dh 345,000", "Expected Profit Rate 3.50 %", "Matures
/// On 09-SEP-2029": a known label and a value that fits it, split by a
/// space only, as "Label: value". Null for anything else.
String? _labelSpaceValue(String piece) {
  final p = piece.trim();
  if (_split(p) case (final l, final v) when _knownLabel(l) && v.isNotEmpty) {
    return p;
  }
  final words = p.split(RegExp(r'\s+'));
  for (var k = words.length - 1 < 6 ? words.length - 1 : 6; k >= 1; k--) {
    final label = words.take(k).join(' ');
    final value = words.skip(k).join(' ');
    final f = _fieldOf(label);
    if (f == null) continue;
    final ok = switch (f) {
      _F.ignored || _F.payout => true,
      _F.rate =>
        _rate(value) != null ||
            RegExp(r'^\d{1,2}(\.\d{1,3})?$').hasMatch(value),
      _ => _fits(f, value),
    };
    if (ok) return '$label: $value';
  }
  return null;
}

/// A text message's fields joined by spaced bars on one line (#752):
/// "We are pleased to confirm the booking of your Wakala Deposit. FD A/c
/// No. ****9699 | Principal Amount Dh 345,000 | Expected Profit Rate 3.50
/// % | Matures On 09-SEP-2029" reads one "Label: value" per line, after
/// the message's own sentences. Only when every part is a field the reader
/// knows: a row of bare cells ("Deposit XX4371 | Dhs. 100,000.00 | ...")
/// stays one line, for the readers' table and prose rules.
List<String> _barFields(String line) {
  final parts = [
    for (final p in splitBarFields(line).split('\n'))
      if (p.trim().isNotEmpty) p.trim().replaceFirst(_leadMarkRe, ''),
  ];
  if (parts.length < 3) return [line];
  final out = <String>[];
  var fields = 0;
  for (var i = 0; i < parts.length; i++) {
    final part = parts[i];
    final lv = _labelSpaceValue(part);
    if (lv != null) {
      fields++;
      out.add(lv);
      continue;
    }
    // A bare figure between the bars ("Dhs. 100,000.00") is a table cell
    // that only its row explains: the line stays whole.
    if (!RegExp(r'[A-Za-z]{3}').hasMatch(
      part.replaceAll(_ci(r'\b(AED|INR|USD|EUR|GBP|Rs|Dhs?|p\.?a)\b'), ''),
    )) {
      return [line];
    }
    // The message's own sentences, then a field ("... booking of your
    // Wakala Deposit. FD A/c No. ****9699").
    final ends = RegExp(r'[.!?:]\s+(?=[A-Z])').allMatches(part).toList();
    if (ends.isNotEmpty) {
      final tail = _labelSpaceValue(part.substring(ends.last.end));
      if (tail != null) {
        fields++;
        out
          ..add(part.substring(0, ends.last.start + 1))
          ..add(tail);
        continue;
      }
    }
    out.add(part);
  }
  // Mostly fields: a text message's field run, not a table row of cells.
  if (fields < 3 && fields < parts.length) return [line];
  return out;
}

/// A PDF's two-column field rows (#752): "Deal Reference: 1844...5820
/// Amount Deposited: Rs 1,79,000", "TD Account No : TD/6284/4940 Amount :
/// INR 787,794.00" read one field to a line. Only a line that opens with a
/// known label and its colon, and only at a later known label with its
/// own colon right after a value, so a sentence is never cut.
List<String> _fieldRuns(String line) {
  if (line.contains('\t') || ':'.allMatches(line).length < 2) return [line];
  final first = RegExp(r'^\s*([A-Za-z][^:\n]{0,44}?)\s*:\s*\S')
      .firstMatch(line);
  if (first == null || !_knownLabel(first[1]!)) return [line];
  final cuts = <int>[];
  for (final c in RegExp(r'\s*:\s+').allMatches(line)) {
    if (c.start <= first.end) continue;
    final before = line.substring(0, c.start);
    final words = before.split(' ');
    for (var k = words.length - 1 < 6 ? words.length - 1 : 6; k >= 1; k--) {
      final label = words.sublist(words.length - k).join(' ');
      if (!RegExp(r'^[A-Za-z]').hasMatch(label) || !_knownLabel(label)) {
        continue;
      }
      final head = words.sublist(0, words.length - k).join(' ').trimRight();
      // The label follows a value: a figure, a mask, a date or a word that
      // ends a value ("Quarterly", "Monthly").
      if (head.isEmpty || head.endsWith(':')) break;
      final last = head.split(' ').last;
      if (!RegExp(r'[\dXx*%)]$|^[A-Z][a-z]+$').hasMatch(last)) break;
      cuts.add(head.length);
      break;
    }
  }
  if (cuts.isEmpty) return [line];
  final out = <String>[];
  var from = 0;
  for (final c in cuts) {
    out.add(line.substring(from, c).trim());
    from = c;
  }
  out.add(line.substring(from).trim());
  return out;
}

/// A message's text in one way of writing (#752): a chat message's bold
/// and italic marks and emoji go (see [plainChannelText]), a text message's
/// bar-joined fields go one to a line (see [splitBarFields]) and a footer
/// glued to the last field goes to a line of its own.
/// Letters of the Indian scripts and Arabic a bilingual advice prints its
/// labels in beside the English ones.
const _nativeLetters =
    '\u0900-\u097F\u0980-\u09FF\u0A00-\u0A7F\u0A80-\u0AFF\u0B00-\u0B7F'
    '\u0B80-\u0BFF\u0C00-\u0C7F\u0C80-\u0CFF\u0D00-\u0D7F\u0600-\u06FF';

/// A bilingual label (#761): "जमा खाता / Deposit A/c : 8037...",
/// "Amount / राशि : ₹1,20,000.00", "ব্যাজ হার (ROI): 7.00%". The English
/// part of the label is read, whichever side of the slash or bracket it
/// stands; the native words are the same label again. A line whose label
/// has no English part is left as it is.
String _englishLabel(String line) {
  final m = RegExp('^(\\s*)([^:：\\n]{1,80}?)\\s*([:：])\\s*(.*)\$')
      .firstMatch(line);
  if (m == null) return line;
  final label = m[2]!;
  final native = RegExp('[$_nativeLetters]');
  if (!native.hasMatch(label) || !RegExp('[A-Za-z]').hasMatch(label)) {
    return line;
  }
  // Split on a slash between words (never the one in "A/c"), a bar or
  // brackets.
  final parts = [
    for (final p in label.split(RegExp(r'\s+/\s*|\s*/\s+|[|()\[\]]')))
      if (p.trim().isNotEmpty) p.trim(),
  ];
  final english = [
    for (final p in parts)
      if (!native.hasMatch(p) && RegExp('[A-Za-z]').hasMatch(p)) p,
  ];
  if (english.length != 1) return line;
  return '${m[1]}${english.first} : ${m[4]}';
}

String _channelText(String text) {
  var t = plainChannelText(text);
  if (RegExp('[$_nativeLetters]').hasMatch(t)) {
    t = [for (final l in t.split('\n')) _englishLabel(l)].join('\n');
  }
  if (t.contains('|') || t.contains('¦')) {
    final ls = t.split('\n');
    bool barred(int i) =>
        i >= 0 && i < ls.length && RegExp(r'[|¦]').hasMatch(ls[i]);
    t = [
      for (var i = 0; i < ls.length; i++)
        if (barred(i) && !barred(i - 1) && !barred(i + 1))
          ..._barFields(ls[i])
        else
          ls[i],
    ].join('\n');
  }
  if (':'.allMatches(t).length >= 2) {
    t = [for (final l in t.split('\n')) ..._fieldRuns(l)].join('\n');
  }
  if (_smsTailRe.hasMatch(t)) {
    t = [
      for (final l in t.split('\n'))
        l.length > 300 || !_monies(l).isNotEmpty && _date(l) == null
            ? l
            : l.replaceAllMapped(_smsTailRe, (_) => '\n'),
    ].join('\n');
  }
  return t;
}

List<String> _lines(String body0) {
  final isHtml = _ci(r'<(html|body|div|table|p|br|td)\b').hasMatch(body0);
  // One way of writing a mail, whatever channel brought it (#752): an HTML
  // mail's shell, hidden preheader and source line breaks go and its
  // definition lists read "Label: value"; a chat message's marks and an
  // SMS's bar-joined fields read as a mail's lines.
  final body = isHtml ? _normaliseHtml(body0) : body0;
  // A no-break space (a mail written with "&nbsp;" between words, a
  // narrow or figure space) is a space: column gaps and label breaks are
  // read from plain spaces.
  final text = _channelText(
    (isHtml ? _htmlToText(body) : _decodeEntities(body)).replaceAll(
      RegExp('[\u00a0\u2007\u202f]'),
      ' ',
    ),
  );
  final out = <String>[];
  var raw = [
    for (final l in text.split(RegExp(r'\r?\n')))
      if (!_pdfNoiseRe.hasMatch(l)) l,
  ];
  // A bullet or quote mark goes, keeping the line's own indent for column
  // tables.
  raw = [
    for (final l in raw)
      _leadMarkRe.hasMatch(l) && !_ruleLineRe.hasMatch(l)
          ? l.replaceFirst(_leadMarkRe, '')
          : l,
  ];
  // "FD No. |Principal |Rate" (pipes with no space after them): cells.
  raw = [
    for (final l in raw)
      '|'.allMatches(l).length >= 2 && !_ruleLineRe.hasMatch(l)
          ? [
              for (final c in l.split('|'))
                if (c.trim().isNotEmpty) c.trim(),
            ].join('\t')
          : l,
  ];
  if (!isHtml || !_ci(r'<(t[dhr]|table|pre)\b').hasMatch(body)) {
    // Plain text, or plain text wrapped in HTML line by line ("<p>",
    // "<br>"): the lines are the mail's own, so its column tables and
    // broken labels read as in a plain-text mail.
    raw = _reflow(_columnTables(_rejoinBroken(raw)));
  } else if (_ci(r'<pre\b').hasMatch(body)) {
    // A <pre> block keeps a plain-text advice's spacing: its column tables
    // and broken labels read as they would in a plain-text mail.
    raw = _columnTables(_rejoinBroken([for (final l in raw) l.trimRight()]));
  } else {
    // An HTML table mail: a label broken over two paragraphs ("<p>Amount
    // </p><p>credited INR59,724.22</p>") still reads as one, a known label
    // whose value fits only. A plain-text column table pasted into a cell
    // (a PDF advice's heading row over its value row, #745) is read by
    // column too.
    raw = _columnTables(_rejoinBroken(raw), plainOnly: true);
  }
  raw = [for (final l in raw) ..._smsSentences(l)];
  for (final l in raw) {
    if (_ruleLineRe.hasMatch(l)) continue;
    final t = l
        .replaceAll(RegExp(r'[ \u00a0\f\v]+'), ' ')
        .replaceAll(RegExp(r' *\t[\t ]*'), '\t')
        .replaceAll(RegExp(r'^\t+|\t+$'), '')
        .trim();
    if (t.isNotEmpty) out.add(t);
  }
  return out;
}

/// Pictographs a chat or app message prints as bullets and decoration
/// ("🏦 Bank:", "💰 Amount:", "✅", "⏳ Maturity:"), with their joiners and
/// variation selectors. Currency signs, bullets and mask dots are no
/// pictographs and stay.
final _pictographRe = RegExp(
  '[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}'
  '\u{2300}-\u{23FF}\u{2190}-\u{21FF}'
  '\u{1F1E6}-\u{1F1FF}\u{FE0E}\u{FE0F}\u{200D}\u{20E3}]',
  unicode: true,
);

/// A WhatsApp business message or an app notification read as plain text
/// (#749): its pictographs go, and its bold, italic or strike marks around
/// words ("*Your FD is live!*", "_Rate_") are dropped, so its labels and
/// sentences read as in a mail. A mask ("******0917", "XX__12") or a lone
/// footnote star is no such mark and stays.
String plainChatText(String s) {
  if (s.isEmpty) return s;
  final bold = RegExp(
    r'(?<![\w*~])([*_~])(?=[^\s*_~])([^*_~\n]{1,200}?)(?<=\S)\1(?![\w*~])',
  );
  return [
    for (final l in s.split('\n'))
      // A line that started with a pictograph keeps no leading gap, so its
      // label is still the line's start; any other spacing (a column
      // table's indent and gaps) stays as it was.
      (_pictographRe.hasMatch(l)
              ? l
                    .replaceAll(_pictographRe, ' ')
                    .replaceAll(RegExp(r'(?<=\S) {2,}(?=\S)'), ' ')
                    .trim()
              : l)
          .replaceAllMapped(bold, (m) => m[2]!),
  ].join('\n');
}

/// Marketing, legal and safety lines that ride along in a real advice.
final _footerRe = _ci(
  // "Rates up to 7.40%", never "renewed ... up to 02-01-2029" (a date).
  r'T&C|terms and conditions|'
  r'\bup to (?!\d{1,2}[\-/.]\d{1,2}[\-/.]\d{2,4}\b)'
  r'(?!\d{1,2}[ \-][A-Za-z]{3,9}[ \-,]+\d{2,4}\b)\d|'
  r'\bup to (rs|inr|aed|₹)|rates? up to|'
  r'never share|system generated|auto-?generated|do not (reply|respond)|'
  r'helpline|call us|\bcall \d|book now|invest now|apply now|click here|'
  // "TDS Deducted INR 27,210.75 Net Proceeds ..." is a field of the
  // advice, not a tax footer (#752).
  r'form 15[gh]|\bTDS\b(?!\s*(deducted|amount|deduction)?\s*(\([^)]*\))?'
  r'\s*[:\-–]?\s*(INR|Rs\.?|₹|AED|USD|\d))|for senior citizens|pre-?approved|credit card|'
  r'instalments|\bearn up to|insured by DICGC|password protected|'
  // Company and legal lines: registration numbers, capital, regulator.
  r'\bCIN\b|©|\(c\) ?\d{4}|paid[- ]up capital|toll[- ]free|licensed by|'
  r'regulated by|registered office|computer generated|beware of|\bOTP\b',
);

/// [line] without its marketing, legal or safety sentences; null when
/// nothing about the deposit is left. A footer phrase drops only its own
/// sentence, so
/// "Term Deposit of AED 25,000 opened/renewed. The advice is attached
/// (password protected)." keeps the advice.
String? _dropFooter(String line) {
  if (!_footerRe.hasMatch(line)) return line;
  // A table row: only the cell that is a footer phrase goes ("TDS" heading,
  // "additional 0.50% for senior citizens"); the columns stay in place.
  if (line.contains('\t')) {
    final cells = line.split('\t');
    if (cells.every(_footerRe.hasMatch)) return null;
    // "Interest rate \t 8.50 % p.a. (includes 0.50% additional rate for
    // senior citizens)": only the bracket goes, the value stays.
    String cell(String c) {
      if (!_footerRe.hasMatch(c)) return c;
      // A cell of whole sentences ("IOB" \t "Your Deposit a/c XXXX9876
      // opened ... Call 1800 425 4445 for help."): read like a line of
      // prose, sentence by sentence.
      if (RegExp(r'[.!?;]\s+[A-Za-z(]').hasMatch(c.trim())) {
        final kept = _depositSentences(c);
        if (kept != null) return kept;
      }
      final bare = c
          .replaceAll(RegExp(r'\([^()]*\)'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      return bare.isNotEmpty && !_footerRe.hasMatch(bare) ? bare : 'Note';
    }

    return [for (final c in cells) cell(c)].join('\t');
  }
  return _depositSentences(line);
}

/// The sentences of [line] about the deposit itself, without the footer
/// ones; null when none is left.
String? _depositSentences(String line) {
  final kept = [
    // "renewed for AED 51,613.00 at 4.60% p.a. until 14-Nov-2026" (#741):
    // "p.a." before a lower case word ends no sentence.
    for (final s in line.split(
      RegExp(
        r'(?<=[.!?;])(?<!\b[pP]\.\s?[aA]\.)\s+(?=[A-Za-z(])|'
        r'(?<=\b[pP]\.\s?[aA]\.)\s+(?=[A-Z(])|\s+(?=\()',
      ),
    ))
      // Only a sentence about the deposit itself survives: the rest of a
      // marketing line ("offer valid till 31 Dec") could pass for a date.
      if (!_footerRe.hasMatch(s) && _aboutTheDeposit(s)) s,
  ];
  if (kept.isEmpty) return null;
  final out = kept.join(' ').trim();
  return out.isEmpty ? null : out;
}

/// A labelled field of the deposit ("Interest rate: 8.50 % p.a.") with a
/// value that fits it: kept when a footer phrase rides along in a bracket
/// ("(includes 0.50% additional rate for senior citizens)").
bool _isFieldLine(String s) {
  final p = _split(s.trim());
  if (p == null) return false;
  final f = _fieldOf(p.$1);
  if (f == null || f == _F.ignored || f == _F.payout) return false;
  return _fits(f, p.$2);
}

/// A sentence of a line that also carries a footer phrase, kept when it is
/// about the deposit itself: it names the deposit, is a labelled field, or
/// states an amount, rate or date of the deposit ("AED119,250.25 has been
/// credited to your account XXXX7730", "Interest at the rate of 7.40% per
/// annum ... that is on 15/03/2028"), and is no promotion ("offer valid
/// till 31 Dec", "earn up to 8%").
bool _aboutTheDeposit(String s) {
  if (_depositWordRe.hasMatch(s) || _isFieldLine(s)) return true;
  if (_ci(r'\b(offer|valid|earn|book now|apply|enjoy|up to|special|limited)\b')
      .hasMatch(s)) {
    return false;
  }
  if (_moneyRe.hasMatch(s)) return true;
  final figure = _rate(s) != null || _date(s) != null;
  return figure &&
      _ci(
        r'\b(interest|profit|maturity|matur\w*|tenure|period|accepted|booked|'
        r'opened|renew\w*|principal|credited|paid|'
        // "Int rate 7.75% p.a." in a line that ends on a helpline (#696).
        r'int|rate|roi)\b',
      ).hasMatch(s);
}

final _depositWordRe = _ci(
  // An Islamic bank's term deposit by its contract (#752): "Murabaha
  // Deposit", "Wakalah Deposit", "Tawarruq Deposit".
  r'\b(fixed|term|time|investment|wakalah?|mudarabah?|murabahah?|tawarruq|'
  r'cumulative)\s+(term\s+)?deposits?\b|'
  r'\bFDs?\b|\bFDR\b|\bdeposit\s+(number|no\b|account|reference|amount|value)|'
  // A public sector bank's "Deposit A/c ..7247 opened with Rs.6,75,000"
  // (#696): a deposit account by its own name.
  r'\bdeposit\s+(a/?c|acct)\.?(?=[\s:#.]|$)|'
  // An Islamic bank's term investment (#696): "Your term investment
  // 879006989605 has been renewed", "Mudaraba Term Investment booked",
  // never a "long term investment" plan.
  r'\b(mudarabah?|wakalah?|murabahah?|islamic)\s+(term\s+)?investments?\b|'
  r'(?<!\b(long|short|medium|mid)[ \-])\bterm\s+investments?\b|'
  // "e-TDR", "eTDR" and a plain "TDR A/c" (SBI's term deposit receipt);
  // "STDR" is a special (cumulative) term deposit receipt (#692).
  r'\b(e-?)?S?TDRs?\b|\bTD\s+(account|no)|\bTD\b|'
  // "your deposit has been rolled over", "premature withdrawal of deposit",
  // "details of your new deposit".
  r'\bdeposit\b[^\n]{0,60}\b(matur|rolled over|roll-?over|renew|prematur|'
  r'booked|closure)|'
  r'\b(premature|pre-mature|rollover|renewal|closure|new)\b[^\n]{0,30}\bdeposit\b|'
  // "Maturity of deposit XXXXXX2946: ₹2,17,084.34 paid to your account".
  r'\bmaturity (of|for) (your )?deposit\b|'
  // "maturity proceeds of 38,319.48 USD of your deposit credited" (#760).
  r'\bmaturity (proceeds|amount|value)\b[^\n]{0,60}\b(of|from|on) '
  r'(your|the) deposit\b|'
  // "Deposit ******2425 of Rs. 150000.00 opened", "your deposit advice".
  r'\bdeposit\s+[Xx*•]{2,}\d{2,4}\b|\bdeposit\s+(advice|receipt|confirmation)\b|'
  // An FCNR(B) deposit is a term deposit by law: "FCNR(B) deposit opened".
  r'\bFCNR\s*(\(\s*B\s*\)|-?B\b)?\s*(fixed |term )?deposits?\b|'
  // A digital bank's locked saving pot: "Fixed Saving Space" (amount
  // locked, interest at maturity, start and maturity dates).
  '$_fixedSpaceRe|'
  // A bilingual alert's own words for a fixed deposit (#741): Hindi,
  // Malayalam, Arabic.
  '$_nativeFixedRe',
);

/// A fixed or term deposit named in Hindi ("सावधि जमा", "फिक्स्ड
/// डिपॉजिट"), Malayalam ("സ്ഥിരനിക്ഷേപം") or Arabic ("وديعة ثابتة",
/// "وديعة لأجل"), as a bilingual SMS prints it (#741).
const _nativeFixedRe =
    r'सावधि जमा|फिक्स्ड डिपॉजिट|स्थायी जमा|സ്ഥിരനിക്ഷേപ|ഫിക്സഡ് ഡെപ്പോസിറ്റ്|'
    r'(?:ال)?وديع(?:ة|تك|تكم)\s+(?:ال)?(?:ثابتة|لأجل)';

/// A bilingual alert's verb for a deposit opened (#741): Hindi "खोली
/// गई", "बुक की गई", Malayalam "ആരംഭിച്ചു", "തുറന്നു", Arabic "تم فتح",
/// "تم حجز". Read only with a deposit named in the same line.
const _nativeOpenedRe =
    r'(?:खोली|खोला|खोले|खुल|बुक की|बुक किया|बुक हो|शुरू की|शुरू हो)\s*'
    r'(?:गई|गयी|गया|गए|है)|ആരംഭിച്ചു|തുറന്നു|ബുക്ക് ചെയ്തു|'
    r'تم\s+(?:فتح|حجز|إنشاء|ربط)';

/// A digital bank's fixed saving pot ("Fixed Saving Space", "Fixed Savings
/// Pot"): a fixed deposit by another name. A flexible "Saving Space" is not.
const _fixedSpaceRe =
    r'\bfixed sav(ing|ings|er) (space|pot|vault|jar|box)s?\b|'
    // A bank's fixed term savings product by its own name (#752): "Your
    // Fixed Saver is booked".
    r'\bfixed savers?\b';

// Mail that talks about a deposit but is not an advice.
/// Small savings schemes and other accounts that take a "deposit" but are
/// no fixed deposit.
final _notFixedDepositRe = _ci(
  r'\b(PPF|public provident fund|NSC|national savings? certificates?|'
  r'kisan vikas patra|KVP|sukanya samriddhi|SSY|SCSS|senior citizens?.? savings '
  r'scheme|recurring deposit|\bRD (account|a/?c|no)|savings (bank )?'
  r'(account|a/?c) deposit|cash deposit|cheque deposit|security deposit|'
  r'post office (time|monthly income|savings))\b',
);

/// Words that name a fixed or term deposit itself.
final _fixedWordRe = _ci(
  r'\b(fixed|term|time|wakalah?|mudarabah?|murabahah?|tawarruq|'
  r'tax[ \-]sav(er|ing)) '
  r'(investment |term )?deposits?\b|\bFDR?s?\b|\b(S?TDR|TD)\b|\be-?TDR\b|'
  r'\b(mudarabah?|wakalah?|murabahah?)\s+(term\s+)?investments?\b|'
  r'(?<!\b(long|short|medium|mid)[ \-])\bterm\s+investments?\b|'
  r'\bFCNR\b|'
  '$_fixedSpaceRe|$_nativeFixedRe',
);

final _rejectSubjectRe = _ci(
  r'statement|certificate|form 16a|\bTDS\b|\bloan\b|overdraft|borrow|'
  r'revis|interest credited|interest payout|'
  r'offer|\bearn\b|rates? (are )?here|deserves|'
  r'recurring|\bRD\b|\bSIP\b|insurance|policy',
);

/// A maturity reminder subject: not an advice, unless the mail states the
/// deposit renews by itself (an auto renewal notice).
final _reminderSubjectRe = _ci(r'reminder|maturing soon|due for renewal');

/// "Maturity instruction: Auto renewal for the same tenure" with "No action
/// is needed": the deposit rolls over by itself, so the notice is read as a
/// renewal of the stated deposit.
final _autoRenewRe = _ci(r'\bauto(matic(ally)?)?[ \-]?renew');
final _autoRenewNoticeRe = _ci(
  r'no action (is )?(needed|required)|approaching (its |the )?maturity|'
  r'(due|about|going) to mature|will mature|matures soon|'
  r'maturity (intimation|reminder|notice)',
);

/// The deposit renews by itself: "will be renewed automatically", "will
/// roll over on maturity", "auto-renewed as per your standing instruction".
final _selfRenewRe = _ci(
  r'\bauto(matic(ally)?)?[ \-]?(renew|roll)|'
  r'\b(renewed|rolled over) automatically|automatic rollover|'
  r'\b(will|shall) (be )?(auto(matically)?[ \-]?)?'
  r'(renewed|rolled over|roll ?over|renew)\b|'
  r'\broll(ed)? ?over (on|at|upon) maturity|standing instruction|'
  // "It is set to roll over automatically", "scheduled to renew", "renews
  // automatically on maturity".
  r'\b(is |are )?(set|scheduled|marked|instructed) (up )?to (be )?'
  r'(auto(matically)?[ \-]?)?(renew|roll ?over|rolled over|renewed)\b|'
  r'\b(renews|rolls ?over|renew|roll ?over) automatically\b',
);

/// Said before the deposit matures: "maturing soon", "will mature shortly",
/// "upcoming", "advance intimation".
final _upcomingRe = _ci(
  r'maturing soon|matures soon|\bis maturing\b|will mature|mature shortly|'
  r'(about|due|going) to mature|approaching (its |the )?maturity|'
  r'\bupcoming\b|\breminder\b|\bintimation\b|'
  r'maturity (intimation|reminder|notice)|'
  r'\b(will|shall) (be )?(auto(matically)?[ \-]?)?'
  r'(renewed|rolled over|roll ?over)\b|no action (is )?(needed|required)|'
  // A fintech app's activity card (#758): "Set to auto renew · Suryoday
  // Small Finance Bank Term Deposit ...", the status at the head of the
  // line: nothing has renewed yet.
  r'(?:^|\n)\s*(is )?(set|scheduled) to (be )?(auto(matically)?[ \-]?)?'
  r'(renew|roll ?over)\s*[·•|]',
);

/// "Advance maturity intimation": the bank's notice that a deposit is about
/// to mature, renewing by standing instruction.
final _advanceIntimationRe = _ci(r'\badvance (maturity )?intimation\b');

/// The renewal has happened: a renewal advice, not a notice.
final _renewedPastRe = _ci(
  r'\b(has|have) been (auto(matically)? )?(renewed|rolled over)|'
  r'\b(was|got) (auto(matically)? )?(renewed|rolled over)|'
  r'renewal (advice|confirmation)|confirm(ing)? the renewal|'
  // "Rolled over on 03-12-2026", never "will be rolled over on maturity".
  r'\b(renewed|rolled over) (on(?! (the )?(maturity|due date))|w\.?e\.?f|'
  r'with effect)\b|'
  r'\bmatured and (has been |was |is )?(renewed|rolled over)',
);

/// A reminder that asks for an instruction and renews only failing one ("If
/// no instruction is given it will be auto renewed"): a maturity reminder,
/// not a notice of a standing instruction.
final _conditionalRenewRe = _ci(
  r'\bif no (maturity )?instructions? (is |are )?(given|received)|'
  // "Unless you change the instruction" says an instruction stands.
  r'\bunless (you|we|an?) (?!((want|wish|would like|need|choose|decide)'
  r' to )?(change|modify|amend|cancel|revise|update|alter|stop)\b)|\bif (you do not|you don.t|we do not|we don.t)\b|'
  r'\bin (the )?absence of (any |your )?instructions?|'
  r'\bfailing (any |your )?instructions?',
);

/// The deposit renews by itself, said in so many words: "auto renewed",
/// "will be renewed automatically", "automatic rollover".
final _automaticRenewRe = _ci(
  r'\bauto(matic(ally)?)?[ \-]?(renew|roll)|'
  r'\b(renewed|rolled over|renew|roll ?over)\s+automatically\b|'
  r'\bautomatic (renewal|rollover|roll-over)\b',
);

/// A reminder asks for the customer's instruction: "please give your
/// maturity instruction", "kindly submit your renewal instructions".
final _askInstructionRe = _ci(
  r'\b(please|kindly|request you to)\s+(give|submit|provide|send|share|'
  r'update|place|register|let us know)\b[^.\n]{0,40}\binstructions?\b',
);

/// A booking confirmation, even if it says the deposit will renew itself.
final _bookedRe = _ci(
  r'\b(has been|have been|was|is) (successfully )?(booked|opened|created|placed)|'
  r'\b(booked|opened|created|placed) successfully|'
  // Never "thank you for placing a fixed deposit request".
  r'thank you for (opening|booking|placing)(?![^.\n]{0,40}\brequest\b)|'
  r'\bconfirm(ing)? (the )?(placement|opening|booking)\b|'
  r'booking (confirmation|advice)',
);

/// Reminder words a renewal notice may carry: they don't make it a
/// promotion.
final _never = RegExp(r'(?!)');
final _maturingWordsRe = _ci(
  r'is maturing|is due for (renewal|maturity)|about to mature',
);

/// A product name in the subject ("Fixed Deposit (Quarterly Interest
/// Payout)"): not an interest payout mail.
final _payoutProductRe = _ci(
  r'\((monthly|quarterly|half[- ]yearly|yearly|annual)\s+interest payout\)',
);
final _rejectBodyRe = _ci(
  r'is maturing|is due for (renewal|maturity)|about to mature|renew now|'
  r'could not be processed|no deposit was|unsuccessful|was not (booked|created)|'
  r'request (has )?failed|lying idle|recurring deposit|monthly instalment|'
  r'\bpolicy (no|number)\b|\bpremium\b|'
  // A lien marked on (or removed from) a deposit: a security for a loan or
  // guarantee, never an advice of the deposit itself.
  r'(?<!\bno )\blien\b[^.\n]{0,80}\b(has been|have been|was|is|is now|got)\s+'
  r'(successfully\s+)?(marked|created|noted|placed|recorded|registered|'
  r'exercised|invoked|removed|released|revoked|lifted|vacated|cancelled|'
  r'withdrawn|updated|modified)\b|'
  r'(?<!\bno )\blien\s+(marked|created|placed|noted|removed|released|lifted)\b|'
  r'\b(marked|created|placed|noted|removed|released|lifted) (a |the )?lien\b',
);

/// Closed before its maturity, said in so many words: always a closure.
final _closedEarlyRe = _ci(
  // "Closed before maturity", never "contact us before maturity" (a
  // renewal notice).
  r'prematur|pre-mature|liquidat|'
  // "Deposit a/c ..9532 of Rs 32,000 pre-closed on 04/12/26" (#696).
  r'\bpre-?closed\b|'
  r'\bpre-?closure (confirmation|advice|completed|processed|successful|'
  r'done)\b|'
  r'\b(closed|closure|withdrawn|withdrawal|broken|terminated|encashed)\b'
  r'[^.\n]{0,40}\b(before|prior to|ahead of) (its |the )?(maturity|due date)|'
  r'withdrawn before|(deposit|has been|was) broken|'
  r'before (it|the deposit) (had |could )?(reached|reach|matured|mature)\b|'
  r'closed (on|at|as per) your request|closed as requested|'
  // "Your request to break your fixed deposit XXXX6569 has been completed".
  // A redemption, or a closure "on maturity", is the full term: never this.
  r'\b(break|breaking|close|closing|closure of|withdraw|withdrawal of|'
  r'encash|encashment of|liquidate)\b(?:(?!matur)[^.\n]){0,40}'
  r'\b(deposit|FD|TD|S?TDR|FDR)\b(?:(?!matur)[^.\n]){0,60}'
  r'\b(has been|have been|was|is now) '
  r'(successfully )?(completed|processed|executed|done|actioned)\b|'
  // "Early withdrawal confirmation", "Premature closure processed".
  r'\b(early|premature|pre-mature) (withdrawal|closure|encashment|'
  r'redemption) (confirmation|advice|completed|processed|successful|done)\b|'
  // "Your Wakala deposit has been redeemed early on 28/11/2026", "was
  // withdrawn ahead of maturity", "broken early at your request".
  r'\b(redeemed|withdrawn|closed|broken|encashed|terminated|liquidated|'
  r'cancelled|paid out)\s+(early|ahead of (its |the )?(maturity|due date)|'
  r'prior to (its |the )?(maturity|due date))\b|'
  // "Early redemption of Wakala deposit" (a subject), "early encashment of
  // your FD XXXX1234": a done thing, never "early redemption is allowed"
  // (a conditional, dropped before this is read).
  r'^(?:(?:fwd?|fw|re)\s*:\s*)*(early|premature|pre-mature) (withdrawal|'
  r'closure|encashment|redemption) of (your |the )?'
  r'(?:(?!\b(deposits|FDs|rules?|policy|charges?|penalty)\b)[^\n.:]){0,30}'
  r'\b(deposit|FD|TD|S?TDR|FDR)\b(?!s)(?![^\n]{0,40}\b(rules?|policy|'
  r'charges?|penalty|now|allowed|revised|changes?)\b)',
);

/// A conditional, illustrative or disclaimer sentence ("Early withdrawal
/// before maturity may result in a lower rate", "Premature payment is
/// subject to the rules of the bank", "In case of premature closure ...",
/// "Illustration: ..."): it says what could happen, so it never decides
/// what kind of advice a mail is.
final _conditionalSentenceRe = _ci(
  r'\b(may|might|could|would|can)\s+(result|lead|attract|apply|incur|be '
  r'(levied|charged|applied|deducted|paid|reduced|closed|withdrawn|broken))\b|'
  r'\b(is|are|will be|shall be|would be|being)\s+subject to\b|'
  r'\bsubject to\b[^.\n]{0,40}\b(penalty|penal|charges?|rules?|terms|'
  r'conditions|policy|approval|applicable)\b|'
  r'\bin (the )?(case|event) (of|that|you|the)\b|'
  r'\b(if|should|whenever|wherever) (you|the (deposit|customer|depositor|'
  r'account holder)|a deposit|deposits?|it is|any|premature|early)\b|'
  r'\billustrat(ion|ive)\b|\bfor example\b|\be\.g\.|\bhypothetical\b|'
  r'\b(will|shall) attract\b|\bpenalty (of|at|@)\b|\bapplicable penalty\b|'
  r'\b(premature|early|pre-mature) (withdrawal|closure|payment|encashment)s? '
  r'(is|are|will be|shall be) (allowed|permitted|available|charged|subject)\b',
);

/// [text] without its conditional and disclaimer sentences (see
/// [_conditionalSentenceRe]), line by line.
String _withoutConditionals(String text) => [
  for (final line in text.split('\n'))
    line
        .split(RegExp(r'(?<=[.!?])\s+(?=[A-Z(])'))
        .where((s) => !_conditionalSentenceRe.hasMatch(s))
        .join(' '),
].join('\n');

/// A lock-in rule ("Lock-in period: 5 years (premature withdrawal not
/// allowed)", "cannot be closed before maturity"): says what may not
/// happen, so it is no closure.
final _lockInRe = _ci(
  r'\b(premature|pre-mature|early)\s+(withdrawal|closure|encashment|'
  r'liquidation)s?\s+(is\s+|are\s+)?(not\s+)?(allowed|permitted|possible|'
  r'available|disallowed|prohibited)\b[^.\n]{0,60}|'
  r'\bno\s+(premature|pre-mature|early)\s+(withdrawal|closure)s?\b|'
  r'\b(can ?not|cannot|can.t|may not|must not)\s+be\s+(closed|withdrawn|'
  r'broken|encashed|liquidated)\b[^.\n]{0,40}|'
  r'\block[ \-]?in\b[^.\n]{0,60}',
);

/// "Has been closed", "closure advice": a closure, unless the mail says the
/// deposit reached maturity ("reached maturity on 07/11/2026 and has been
/// closed" is a matured deposit).
final _closedRe = _ci(
  r'(deposit|has been|was) closed(?! (on|upon) maturity)|'
  r'deposit closure|closure (confirmation|advice)|'
  // A public sector bank's one-line alert (#692): "TD A/C XXXX0000
  // closed. Proceeds paid by banker's cheque", "STDR XX7788 closed on
  // 03/12/2026", "TDR A/c no 1234567892345 is closed".
  r'\b(e-?TDR|S?TDR|TD|FDR?|(fixed|term|time) deposit|deposit)\s*'
  r'(a/?c\.?|account|acct\.?)?\s*(no\.?|number)?\s*[:#.\-]?\s*'
  r'[Xx*•]*\d{2,}\s+(is\s+|has\s+been\s+|was\s+|stands\s+|got\s+)?(now\s+)?'
  r'closed\b(?!\s+(on|upon|at) (its |the )?maturity)',
);

/// "NRI account/deposit", "account or deposit": words a bank uses for a
/// savings account and a deposit alike, so they name no deposit.
final _ambiguousDepositRe = _ci(
  r'\b(account|a/?c)\s*(/|\bor\b)\s*deposit\b|'
  r'\bdeposit\s*(/|\bor\b)\s*(account|a/?c)\b',
);

/// The deposit ran its full term. "Would have matured" and "was due to
/// mature" are about a deposit closed early, so they don't count.
final _reachedMaturityRe = _ci(
  // "Your deposit has completed its tenure", "the term is completed".
  r'\b(has|have) completed (its|the|their) (full |entire )?'
  r'(tenure|term|period)\b|'
  r'\b(tenure|term)\b(?: of (?:your|the|this) [^.\n]{0,40}?)? '
  r'(has been|have been|is|was) completed\b|'
  r'(?<!would )(?<!would have )\b(has|have) matured|'
  r'(?<!would have )(?<!before )\breached (its |the )?maturity|'
  r'(?<!would have )(?<!would )\bmatured (on|and)\b|'
  r'\b(paid|closed|credited|paid out)( out)? (on|upon) maturity|'
  r'\bmaturity (proceeds|amount) (has|have) been|'
  // "The closure of your fixed deposit XXXX2290 on maturity has been
  // completed", "The maturity amount of Rs 1,12,400.00 has been credited".
  r'\b(closure|closing|redemption|payout)\b[^.\n]{0,40}\b(on|upon|at) '
  r'maturity\b|'
  '$_maturityAmountPaidRe',
);

/// "The maturity amount of Rs 1,12,400.00 has been credited": the amount
/// named before the verb (a decimal point inside it is no sentence end).
const _maturityAmountPaidRe =
    r'\bmaturity (proceeds|amount|value)\b(?:[^.\n]|\.(?=\d)){0,40}?'
    r'\b(has|have) been (credited|paid|transferred|remitted)\b';
final _renewedRe = _ci(
  r'\brenewed\b|rolled over|roll-?over|renewal (advice|confirmation)|'
  r'renewal of (your|fixed|term|time)|auto renewal of',
);
final _maturedRe = _ci(
  // "Your deposit has completed its tenure", "the term is completed".
  r'\b(has|have) completed (its|the|their) (full |entire )?'
  r'(tenure|term|period)\b|'
  r'\b(tenure|term)\b(?: of (?:your|the|this) [^.\n]{0,40}?)? '
  r'(has been|have been|is|was) completed\b|'
  r'has matured|matured (on|and)|reached (its |the )?maturity|'
  r'paid on maturity|'
  r'paid out on maturity|closed on maturity|closed upon maturity|'
  r'maturity proceeds|maturity advice|proceeds have been credited|'
  r'(have|has) matured|\bmatured\b|\bhas been paid out\b|'
  '$_creditedTowardsMaturityRe|'
  // "The maturity amount has been paid by NEFT".
  r'\bmaturity (amount|proceeds|value) (has|have) been (paid|credited|'
  r'transferred|remitted)|'
  '$_maturityAmountPaidRe|'
  '$_maturityPaidRe',
);

/// Words that say the maturity has already happened.
final _maturedPastRe = _ci(
  // "Your deposit has completed its tenure", "the term is completed".
  r'\b(has|have) completed (its|the|their) (full |entire )?'
  r'(tenure|term|period)\b|'
  r'\b(tenure|term)\b(?: of (?:your|the|this) [^.\n]{0,40}?)? '
  r'(has been|have been|is|was) completed\b|'
  r'has matured|have matured|matured (on|and|today)|'
  r'reached (its |the )?maturity|'
  r'(has|have) been (credited|paid|transferred|closed|settled)|'
  r'\bwas (paid|credited|closed)|paid (out )?on maturity|'
  r'closed (on|upon) maturity|maturity advice|\b(was|is|got) matured|'
  r'\bmatured\b(?! (on|in) (the )?(future|due course))|'
  '$_creditedTowardsMaturityRe|'
  '$_maturityPaidRe',
);

/// "INR 49,418.00 credited to a/c XX6297 towards maturity of deposit
/// ****9000" (#761): a payout already made, never "will be credited".
const _creditedTowardsMaturityRe =
    r'(?<!\b(will|shall|to|would|can) be )(?<!\b(will|shall|to|would|can) )'
    r'\bcredited\b(?:[^.\n]|\.(?=\d)){0,60}?\btowards (the )?maturity '
    r'(proceeds |amount |value )?of\b';

/// "Maturity of deposit XXXX2946: ₹2,17,084.34 paid to your account".
/// A notice that a deposit will mature and then be closed and paid out
/// (#745): "will mature on 01-Dec-2026 ... the principal and interest will
/// be credited to your linked account and the deposit will be closed". A
/// maturity notice, never an opening: read as matured, though the day may
/// be still to come. Only the bank's own word that the deposit will be
/// closed or paid out (or not renewed) counts; a reminder that proceeds
/// "will be credited" alone stays out (#696).
final _willMatureRe = _ci(
  r'\b(will|shall|is due to|is set to|is scheduled to) (mature|be maturing)\b|'
  r'\bwill reach (its )?maturity\b',
);
final _closeOnMaturityRe = _ci(
  r'\b(deposit|FD|TD|S?TDR|account|it)\s+(will|shall)\s+(then\s+)?be\s+'
  r'(closed|paid out|liquidated|redeemed)\b|'
  r'\b(will|shall) not be (renewed|rolled over)\b',
);

/// "Your deposit with ... is due for maturity", "is maturing on", "will
/// mature on": said before the day (#749).
final _dueForMaturityRe = _ci(
  r'\b(is|are) (now )?due for maturity\b|\b(is|are) maturing\b|'
  r'\b(will|shall|is due to|is set to|is scheduled to) (mature|be maturing)\b|'
  r'\b(is|are) (about|going) to mature\b',
);

/// "The proceeds will be credited to your linked account", "the maturity
/// amount shall be paid into your savings account": paid out, not renewed.
final _proceedsToAccountRe = _ci(
  r'\b(proceeds|maturity (amount|value)|principal (and|&|with|along with) '
  r'(the )?(interest|profit))\b(?:[^.\n]|\.(?=\d)){0,50}?\b(will|shall) be '
  r'(credited|paid|transferred|remitted)\s+(in)?to\s+(your|the)\b[^.\n]{0,40}'
  r'\b(account|a/?c)\b',
);

/// The bank behind a fintech platform's deposit (#749): "our partner bank
/// Unity Small Finance Bank", "the deposit sits in your name at Shivalik
/// Small Finance Bank". A capitalised name that ends in "Bank".
final _partnerBankRe = RegExp(
  r"\b[Pp]artner bank,?\s+((?:the\s+)?(?:[A-Z][\w.&'\-]*\s+){0,5}?Bank)\b|"
  r'\b(?:deposit|FD)\b[^.\n]{0,40}\b(?:sits|is held|is kept|is placed|'
  r"is booked|lives)\b[^.\n]{0,25}\b(?:at|with)\s+((?:[A-Z][\w.&'\-]*\s+){0,5}?"
  r'Bank)\b',
);
final _doneOpenRe = _ci(
  r'\b(has|have) been (successfully )?(opened|booked|placed|created|renewed|'
  r'rolled over)\b|\b(booked|opened|placed) successfully\b|'
  r'\bis now (open|active|live)\b',
);

const _maturityPaidRe =
    r'\bmaturity (of|for) (your )?(fixed |term |time )?deposit\b[^\n]{0,60}'
    r'\b(paid|credited|transferred)\b(?! (on|in) (the )?(future|due course))';
final _openedRe = _ci(
  r'(has been|have been|is|was|been)\s+(successfully\s+)?'
  r'(booked|opened|created|placed|issued)|booked successfully|'
  r'opened successfully|successfully (booked|opened|created|placed)|'
  r"\b(we have|we've)\s+(successfully\s+)?(booked|opened|created|placed)|"
  r'booking (confirmation|advice)|confirm the booking|'
  r'(deposit|FD|TD) (advice|confirmation)|confirmation: new|'
  r'(is|now) active\b|deposit opening|new (fixed |term |time )?deposit|'
  r'processed successfully|receipt \(?fdr\)? issued|\bFDR issued|'
  r'deposit receipt|investing in our|'
  // A company deposit's acknowledgement: "Thank you for investing in the
  // Bajaj Finance Fixed Deposit. Your deposit has been accepted and the
  // e-receipt is attached."
  r'\b(deposit|investment|FD)\s+(has been|is)\s+(accepted|received|'
  r'confirmed|registered)\b|'
  r'\bthank you for (investing|placing|choosing|booking|opening)\b'
  r'[^\n.]{0,60}\b((fixed|term|time|company|corporate)\s+deposit|FD|TD)\b|'
  // "FD of Rs.10,00,000.00 created successfully", "Auto sweep FD XX0600 of
  // Rs.2,50,000.00 created from your Savings A/c": a decimal point inside
  // an amount is no end of the sentence.
  r'\b(FD|TD|deposit)\b(?:[^\n.]|\.(?=\d)){0,60}?'
  r'\b(created|opened|booked|placed) successfully\b|'
  r'\b(auto[ \-]?sweep|sweep[ \-]?in|swept)\b(?:[^\n.]|\.(?=\d)){0,40}?'
  r'\b(FD|TD|deposit)\b(?:[^\n.]|\.(?=\d)){0,60}?'
  r'(?<!\bbe )(?<!\bto )(?<!\bcan )\b(created|opened|booked)\b|'
  // "Your FD with YES BANK is open", never "our FD window is open".
  r'\byour (fixed |term |time )?(FD|TD|deposit)\b[^\n.]{0,40}'
  r'\bis (now )?(open|active)\b|'
  r'\bFD receipt (no|number)\b|'
  r'\bdeposit\s+[Xx*•]{2,}\d{2,4}\b[^\n]{0,60}(?<!\bbe )(?<!\bto )(?<!\bget )'
  r'\b(opened|booked|placed)\b|'
  // "Deposit of Rs 3,00,000.00 in FD ****9491 created on 20/04/2027"
  // (#761): a deposit number, then the day it was made.
  r'\b(FD|TD|deposit)\s+(no\.?\s*|number\s*)?[Xx*•]{2,}\d{2,4}\b'
  r'(?:[^\n.]|\.(?=\d)){0,30}?(?<!\bbe )(?<!\bto )(?<!\bget )'
  r'\b(created|opened|booked|placed) on\b|'
  r'\b(is )?now earning (interest|profit)\b|'
  r'^(?:(?:fwd?|fw|re)\s*:\s*)*(FD|TD|fixed deposit|term deposit|deposit)\s+'
  r'(booked|opened|placed)\b|'
  // An app notification's headline (#749): "Fixed Saving Space created" on
  // a line of its own.
  r'(?:^|\n)\s*(your |new )?'
  '$_fixedSpaceRe'
  r'\s+(created|opened|booked|set up|started)\s*[.!]?\s*(?:\n|$)|'
  // "We are pleased to confirm the placement of your term deposit",
  // "We confirm the opening of your Fixed Deposit".
  // "We confirm placement of Term Deposit No. ..." (#741): "the" left out.
  r'\bconfirm(ing)? (the )?(placement|opening|booking) of\b|'
  // "Sub: Confirmation of Fixed Deposit booked through Internet Banking"
  // (#745).
  r'\bconfirmation of (your |the )?(new )?((fixed|term|time) deposit|FD|TD)'
  r'\s+(booked|opened|placed)\b|'
  r'\b(placement|opening) (confirmation|advice)\b|'
  // A company deposit's acceptance letter (#741): "We have accepted your
  // deposit", a "Deposit acceptance letter" subject. Never a request or an
  // application that was accepted for processing.
  r"\b(we have|we've|we)\s+(duly\s+)?accepted\s+your\s+(fixed |term |"
  r"company |corporate |public )?deposit\b(?!\s+(request|application|form|"
  r"slip|instruction))|"
  r'^(?:(?:fwd?|fw|re)\s*:\s*)*(fixed |term |company |corporate |public )?'
  r'deposit acceptance (letter|advice)\b|'
  // A bilingual alert in its own language only (#741): "आपकी FD XX1234
  // Rs. 50,000.00 @ 7.10% पर खोली गई", "تم فتح وديعة ثابتة رقم XXXX1234".
  '(?:\\b(?:FD|TD)\\b|$_nativeFixedRe)[^\\n]{0,80}?(?:$_nativeOpenedRe)|'
  '(?:$_nativeOpenedRe)[^\\n]{0,30}?(?:\\b(?:FD|TD)\\b|$_nativeFixedRe)|'
  // A one-line alert that ends the fact with the verb (#741): "Your FD
  // XX6912 for Rs. 3,41,000.00 at 7.05% opened, maturity 18/04/2027", "FD
  // of ₹2,20,000 booked. Rate 7.80%". Never "can be opened.", "will be
  // booked.", "not opened".
  r'\b(FD|TD|e-?TDR|S?TDR|FDR|fixed deposit|term deposit)\b'
  r'(?:[^\n.]|\.(?=\d)|(?<=\b(?:no|a/c|rs|inr))\.){0,60}?'
  r'(?<!\bbe )(?<!\bto )(?<!\bget )(?<!\bcan )(?<!\bnot )(?<!\bbeen )'
  r'(?<!\bif )(?<!\bonce )(?<!\bwhen )'
  r'\b(opened|booked|placed)(?=\s*[,.;!]|\s*$)|'
  // "the advice for deposit XXXX6397 opened today".
  r'\bdeposit\b[^\n.]{0,40}(?<!\bbe )\bopened (today|on\b)|'
  // "Your fixed deposit is open", "Tax Saver Fixed Deposit opened", "FD A/C
  // NO 6704... OPENED FOR RS 25,000.00", never "can be opened".
  r'\b(FD|TD|deposit)\s+(is\s+)?(now\s+)?(open|opened|booked|placed)\b'
  r'(?!\s+(online|through|via|at|with us|in minutes|instantly))|'
  // A masked "..7247" is no sentence end.
  r'\b(FD|TD|e-?TDR|S?TDR|FDR|deposit)\b(?:[^\n.]|\.(?=[.\d])){0,40}'
  r'(?<!\bbe )(?<!\bto )'
  r'(?<!\bget )(?<!\bcan )(?<!\bbeen )\b(opened|booked) (for|with|on|at|from)\b|'
  // "Fixed Deposit A/c 102482586111 opened @4.25% p.a. on 2027-05-18"
  // (#758): the rate right after the verb.
  r'\b(FD|TD|e-?TDR|S?TDR|FDR|deposit)\b(?:[^\n.]|\.(?=[.\d])){0,40}'
  r'(?<!\bbe )(?<!\bto )(?<!\bget )(?<!\bcan )(?<!\bbeen )'
  r'\b(opened|booked) ?@ ?\d|'
  // A fintech app's activity card (#758): "Booked · Federal Bank Term
  // Deposit 67952401034341: Amount INR 150,000.00, ...", a status word
  // and its mark at the head of the line, then the deposit it is about.
  r'(?:^|\n)\s*(booked|opened|created|placed)\s*[·•|]\s*'
  r'[^\n]{0,60}?\b((fixed|term|time) deposit|FD|TD)\b|'
  // A public sector bank's one-line alert (#696): "FD of Rs.1,30,000.00
  // booked in A/c No. XXXX2483 on 02-12-26", "TDR A/c XXXX2657 credited
  // with INR 5,40,000.00 on 13-12-2026" (the deposit itself credited,
  // never with its interest).
  r'\b(FD|TD|e-?TDR|S?TDR|FDR)\b(?:[^\n.]|\.(?=\d)){0,40}?(?<!\bbe )'
  // "FD of Rs 3,00,000.00 created in a/c ...4538 on 21-Dec-2026".
  r'(?<!\bto )(?<!\bget )(?<!\bcan )(?<!\bbeen )\b(booked|opened|placed|'
  r'created) (in|into|under|vide)\b|'
  r'\b(e-?TDR|S?TDR|FDR?|TD)\s*(a/?c\.?|account)?\s*(no\.?)?\s*[:#.\-]?\s*'
  r'[Xx*•.]*\d{2,}\s+(has been |is |was )?credited with\b'
  r'(?!\s+(the\s+)?(interest|int\b|profit|tds))|'
  // A digital bank's own words: "Your Mashreq Neo Fixed Deposit is live",
  // "your FD is now live", "Your Fixed Saving Space is set up / is ready".
  // Never "our FD rates are live" (no "your") or "can be set up".
  r'\byour\b[^\n.]{0,30}\b((fixed|term|time) deposit|FD|TD|'
  r'fixed sav(ing|ings|er) (space|pot|vault|jar|box))\b[^\n.]{0,30}'
  r'\b(is|has been) (now )?(live|set up|ready|up and running)\b',
);

/// A company deposit's acknowledgement of a new deposit: "We acknowledge
/// your deposit", "We acknowledge receipt of your fixed deposit", a
/// "Deposit acknowledgement" subject. Read as an opening only with a
/// maturity date or a term (see [detectDepositAdvice]), so a cash deposit
/// slip is never one.
final _acknowledgedRe = _ci(
  r'\b(we|hereby) acknowledge (the )?(receipt of )?your (fixed |term |'
  r'company |corporate |public )?deposit\b(?! (slip|request))|'
  r'^(?:(?:fwd?|fw|re)\s*:\s*)*(fixed |term |company |corporate |public )?'
  r'deposit acknowledge?ment\b',
);

/// What did not happen: "has not been renewed or paid", "not rolled over"
/// (#696). Dropped before the kind is read, so a matured deposit left
/// unclaimed is never a renewal.
final _notDoneRe = _ci(
  r'\b(has|have|was|were|is|are|had)?\s*(not|never)\s+(yet\s+)?(been\s+)?'
  r'(renewed|rolled over|paid( out)?|closed|credited|redeemed|claimed|'
  r'withdrawn|encashed|collected|actioned)'
  r'(\s*(,|or|and|nor|/)\s*(renewed|rolled over|paid( out)?|closed|credited|'
  r'redeemed|claimed|withdrawn|encashed|collected|actioned))*\b|'
  // "has neither been renewed nor withdrawn".
  r'\b(has|have|was|were|is|are|had)?\s*neither\s+(been\s+)?'
  r'(renewed|rolled over|paid( out)?|closed|credited|redeemed|claimed|'
  r'withdrawn|encashed|collected)\s+nor\s+(been\s+)?(renewed|rolled over|'
  r'paid( out)?|closed|credited|redeemed|claimed|withdrawn|encashed|'
  r'collected)\b',
);

/// A request still waiting on funds: "will be booked once the funds from
/// your linked account are realised", "request is received" (#696).
final _pendingBookingRe = _ci(
  r'\b(will|shall) be (booked|opened|created|placed|issued)\b[^.\n]{0,80}'
  r'\b(once|after|when|upon|on (receipt|realisation|realization|clearance))\b|'
  r'\b(pending|awaiting|subject to) (the )?(realisation|realization|'
  r'clearance|receipt) of\b|'
  r'\b(FD|TD|deposit)\s+(booking\s+)?request\b[^.\n]{0,30}\b(is|has been|was) '
  r'(received|registered|logged|submitted|accepted)\b',
);

final _openedOrRenewedRe = _ci(
  r'opened\s*/\s*(rolled over|renewed)|opened or (rolled over|renewed)|'
  r'opened\s*/\s*rolled|opened/renewed|'
  r'(renewed|rolled over)\s*/\s*opened|(renewed|rolled over) or opened',
);

// ---- the kind as one scored decision (#760) ------------------------------------

/// What a deposit mail says happened, as [depositKindVote] calls it.
enum DepositKindCall { opened, renewed, renewalNotice, matured, closed }

/// One fact a mail's words can state about its deposit, and how much it
/// counts towards each kind. Each signal is about what happened (a verb in
/// the past or a bank's standing notice), never about one bank's phrasing.
class DepositKindSignal {
  const DepositKindSignal(this.name, this.re, this.weights);
  final String name;
  final RegExp re;
  final Map<DepositKindCall, int> weights;
}

/// The signals (#760), table driven: each is checked on the mail's words
/// without its conditional and disclaimer sentences.
final depositKindSignals = <DepositKindSignal>[
  // "has matured on 27-DEC-2026", "matured on 8 Dec 2026", "was matured",
  // "reached maturity": the full term ran out.
  DepositKindSignal(
    'matured_past',
    _ci(
      r'(?<!\b(would|could|should|might|may|must) )\b(has|have|had) (now )?'
      r'matured\b|'
      r'(?<!would )(?<!would have )(?<!will have )\bmatured (on|today|and|'
      r'yesterday)\b|'
      r'\b(was|got|is) matured\b|'
      r'(?<!would have )(?<!before )(?<!to )\breached (its |the )?maturity\b',
    ),
    {DepositKindCall.matured: 3},
  ),
  // "maturity proceeds of INR 18,34,650.40 ... credited to your savings
  // a/c", "the proceeds have been credited": the payout happened. Never
  // "will be credited" (a notice) or an interest payout.
  DepositKindSignal(
    'proceeds_credited',
    _ci(
      // Never an interest or profit payout's "interest proceeds".
      r'(?<!\b(?:interest|profit|coupon|dividend|sale|redemption of units) )'
      r'\b(maturity )?proceeds\b(?:[^.\n]|\.(?=[\d*xX•])|'
      r'(?<=\b(?:no|rs|inr|aed|usd|a/c|dhs?))\.){0,100}?'
      r'(?<!\bwill be )(?<!\bshall be )(?<!\bto be )(?<!\bwould be )'
      r'(?<!\bwill )(?<!\bshall )(?<!\bcan be )(?<!\bmay be )'
      r'\b(credited|paid|transferred|remitted|moved)\b',
    ),
    {DepositKindCall.matured: 3},
  ),
  // "has been renewed", "is auto renewed", "was rolled over", "renewed on
  // 11-Dec-26": the new term started. Never "will be renewed".
  DepositKindSignal(
    'renewed_past',
    _ci(
      r'\b(has|have) been (auto(matically)?[ \-]?)?(renewed|rolled over)\b|'
      r'\b(is|was|got|stands) (now )?(auto(matically)?[ \-]?)?'
      r'(renewed|rolled over)\b(?! (on|upon|at) (its |the )?maturity)|'
      r'(?<!\bbe )(?<!\bto )(?<!\bget )\bauto[ \-]?renewed\b(?! (on|upon|at) '
      r'(its |the )?maturity)|'
      r'(?<!\bbe )(?<!\bto )\b(renewed|rolled over) (on|w\.?e\.?f\.?|with effect)'
      r'\b(?! (the )?(maturity|due date))|'
      r'\brenewal (advice|confirmation)\b|\brenewed deposit details\b',
    ),
    {DepositKindCall.renewed: 4},
  ),
  // "due for maturity on 3 Jan 2027", "will mature on", "is maturing":
  // said before the day.
  DepositKindSignal(
    'due_future',
    _ci(
      r'\bdue for (maturity|renewal)\b|'
      r'\b(will|shall) (mature|reach (its )?maturity)\b|'
      r'\b(is|are) maturing\b|\b(about|going|due|set|scheduled) to mature\b',
    ),
    {DepositKindCall.renewalNotice: 2},
  ),
  // "To change renewal instruction visit net banking": the bank will act
  // on the standing instruction unless told otherwise.
  DepositKindSignal(
    'instruction',
    _ci(
      // "Kindly submit your maturity instructions" asks for one: a
      // reminder, no standing instruction (see [_askInstructionRe]).
      r'\b(change|modify|update|revise|amend|cancel|alter|stop)\b'
      r'[^.\n]{0,30}\b(renewal|maturity|roll ?over)\s+instructions?\b|'
      r'\b(renewal|roll ?over) instructions? (is|are) (set|registered|on '
      r'record)\b',
    ),
    {DepositKindCall.renewalNotice: 2},
  ),
  // "has been opened", "FD opened for Rs.17,85,000.00": a new deposit.
  DepositKindSignal(
    'opened_past',
    _ci(
      r'\b(has been|have been|was|is) (successfully )?(opened|booked|placed|'
      r'created)\b|'
      r'\b(FD|TD|deposit)\s+(opened|booked|placed)\s+(for|with|on|at|from|@)',
    ),
    {DepositKindCall.opened: 3},
  ),
  DepositKindSignal('closed_early', _closedEarlyRe, {
    DepositKindCall.closed: 5,
  }),
];

/// The scores [depositKindVote] gave, and the signals that fired.
class DepositKindVote {
  const DepositKindVote(this.scores, this.fired);
  final Map<DepositKindCall, int> scores;
  final Set<String> fired;

  int scoreOf(DepositKindCall k) => scores[k] ?? 0;

  /// The kind the words call, or null when they call none. A past event
  /// (closed, renewed, matured, opened: highest score wins) beats a
  /// notice; a notice needs both its signals ("due for maturity" and the
  /// renewal instruction) and no past event.
  DepositKindCall? get call {
    const past = [
      DepositKindCall.closed,
      DepositKindCall.renewed,
      DepositKindCall.matured,
      DepositKindCall.opened,
    ];
    DepositKindCall? best;
    for (final k in past) {
      if (scoreOf(k) >= 3 && (best == null || scoreOf(k) > scoreOf(best))) {
        best = k;
      }
    }
    if (best != null) return best;
    if (fired.contains('due_future') && fired.contains('instruction')) {
      return DepositKindCall.renewalNotice;
    }
    return null;
  }
}

/// The kind a deposit mail's [text] states, scored over
/// [depositKindSignals] (#760).
DepositKindVote depositKindVote(String text) {
  final scores = <DepositKindCall, int>{};
  final fired = <String>{};
  final t = _withoutConditionals(text);
  for (final s in depositKindSignals) {
    if (!s.re.hasMatch(t)) continue;
    fired.add(s.name);
    s.weights.forEach((k, w) => scores[k] = (scores[k] ?? 0) + w);
  }
  return DepositKindVote(scores, fired);
}

// ---- app notification digests (#760) -----------------------------------------

/// One item of an app's notification digest: "[17:05] IDFC FIRST Bank:
/// Your deposit ...", "• Shriram Finance: Dear Customer, ... (14:56)",
/// "4. RBL Bank: FD opened ...". The time stamp, bullet or number comes
/// first, then the app or sender and a colon.
final _digestItemRe = RegExp(
  r'^\s*(?:\[\d{1,2}:\d{2}(?:\s?[AaPp][Mm])?\]\s*|[•·▪◦‣\-*]\s+|'
  r'\d{1,2}[.)]\s+)'
  r"([A-Za-z0-9][A-Za-z0-9&.'’\- ]{0,48}?):\s+(\S.*?)"
  r'(?:\s*\(\d{1,2}:\d{2}(?:\s?[AaPp][Mm])?\))?\s*$|'
  // "Groww · FD with Bajaj Finance Limited (••0690) closed early." (#761):
  // the app's name and its text parted by a middle dot.
  r"^\s*([A-Za-z0-9][A-Za-z0-9&.'’\- ]{0,30}?)\s+[·•]\s+(\S.*?)\s*$",
);

final _digestTimeRe = RegExp(
  r'^\s*\[\d{1,2}:\d{2}(?:\s?[AaPp][Mm])?\]|'
  r'\(\d{1,2}:\d{2}(?:\s?[AaPp][Mm])?\)\s*$',
);

/// A digest's own head or foot: "You have 3 new notifications",
/// "notification summary for 02 Dec 2026", "Manage notification settings".
final _digestHeadRe = _ci(
  r'\b(\d+\s+new\s+notifications?|notification (summary|digest)|'
  r'manage notification settings|your (daily )?(notification )?digest|'
  r'other notifications)\b',
);

/// An app's notification digest split into its items (#760): read only
/// when two or more lines are such items and the digest shows itself as
/// one, by two time stamped items or its own head line. A field list of
/// bullets ("• Deposit Account: 74115447756", "• Product: FD") is none.
/// Null for anything else.
List<(String, String)>? _digestItems(String body) {
  if (_ci(r'<(html|body|div|table|p|br|td|span)\b').hasMatch(body)) {
    return null;
  }
  final items = <(String, String)>[];
  var timed = 0;
  for (final l in body.split('\n')) {
    final m = _digestItemRe.firstMatch(l);
    if (m == null) continue;
    items.add(((m[1] ?? m[3])!.trim(), (m[2] ?? m[4])!.trim()));
    if (_digestTimeRe.hasMatch(l)) timed++;
  }
  if (items.length < 2) return null;
  return timed >= 2 || _digestHeadRe.hasMatch(body) ? items : null;
}

/// The one digest item about a fixed deposit (its sender and its text):
/// the first item whose own words name a deposit. Null when the body is no
/// digest or no item names one.
(String, String)? _digestNotification(String body) {
  final items = _digestItems(body);
  if (items == null) return null;
  for (final it in items) {
    if (_depositWordRe.hasMatch(it.$2) || _fixedWordRe.hasMatch(it.$2)) {
      return it;
    }
  }
  return null;
}

/// The bank a digest item names (#760): its own sign-off at the end
/// ("... Maturity dt 30-Nov-2031. IDFC FIRST Bank", "-RBL Bank"), else
/// the item's sender when that is a listed bank.
DepositBank? _digestItemBank(String sender, String text) {
  final t = text.trim();
  final tail = RegExp(
    r'(?:[.!]\s+|\s[-–—]\s*|^)([A-Za-z][A-Za-z&.()\- ]{1,48}?)\s*\.?$',
  ).firstMatch(t);
  if (tail != null) {
    final b = depositBankForName(tail[1]!) ?? depositBankForSignature(t);
    if (b != null) return b;
  }
  return depositBankForSignature(t) ?? depositBankForName(sender);
}

// ---- money ----------------------------------------------------------------------

// "INR. 43,061.00", "AED. 5,000", "Rs. 12,345/-": a dot after the code is
// part of the mark, never a decimal point.
// A bare "$" is a US dollar ("Principal $100,000.00" on an FCNR deposit);
// FCNR deposits are also held in pounds and euros.
const _curRe =
    r'(UAE\s+Dirhams?|Dirhams?|AED\.?|INR\.?|USD\.?|US\$|\$|GBP\.?|EUR\.?|£|€|'
    r'Rs\.?|₹|Dhs?\.?|د\.إ)';
const _curAfterRe = r'(AED|INR|USD|GBP|EUR|(?:UAE\s+)?Dirhams?|Rupees)';
// Never the tail of a longer number: "7676985168902415 INR 3,37,099.00" is
// a deposit number and then the amount.
// Never the digits of a masked number ("XXXXXXXXX8430 AED 300,000.00").
const _numRe =
    r'(?<![\d,Xx*•])(?<!\d\.)(\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d{1,9}(?:\.\d{1,2})?)(?![\d,]*\d)';
final _moneyRe = RegExp(
  // A code after the number shares its cell: "8430\tAED 300,000" is a number
  // and the next cell, never an amount.
  // Digits inside an alphanumeric reference are never money (#715): "RS"
  // in "TRS450" or "8430INR2" is no amount (see also [_isReference]).
  '(?<![A-Za-z0-9])$_curRe\\s*$_numRe(?![A-Za-z])(?:/-)?|'
  '(?<![A-Za-z])$_numRe(?:/-)?[ \\u00a0]*$_curAfterRe\\b',
  caseSensitive: false,
);

String? _iso(String? mark) {
  if (mark == null) return null;
  final m = mark.toUpperCase().replaceAll('.', '');
  if (m == 'AED' || m.startsWith('DH') || mark.contains('د')) return 'AED';
  if (m.startsWith('DIRHAM') || m.startsWith('UAE')) return 'AED';
  if (m == 'INR' || m == 'RS' || mark == '₹' || m == 'RUPEES') return 'INR';
  if (m == 'USD' || m == r'US$' || m == r'$') return 'USD';
  if (m == 'GBP' || mark == '£') return 'GBP';
  if (m == 'EUR' || mark == '€') return 'EUR';
  return null;
}

int _minor(String n) {
  final t = n.replaceAll(',', '');
  final parts = t.split('.');
  final whole = int.parse(parts[0]);
  final frac = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  return whole * 100 + int.parse(frac.substring(0, 2));
}

class _Money {
  const _Money(this.minor, this.currency, this.start, this.end);
  final int minor;
  final String? currency;
  final int start, end;
}

/// A reference number that starts like a currency mark: "DH3907909",
/// "RS4471230", upper case letters glued to six or more plain digits
/// (#715). "Dh 500", "Rs.5000000", "Rs50000" and "AED1000000" are money.
bool _isReference(RegExpMatch m) {
  final mark = m.group(1);
  final n = m.group(2);
  if (mark == null || n == null) return false;
  if (!RegExp(r'^(DH|DHS|RS)$').hasMatch(mark)) return false;
  return m[0]!.startsWith('$mark$n') && RegExp(r'^\d{6,}$').hasMatch(n);
}

List<_Money> _monies(String s) => [
  for (final m in _moneyRe.allMatches(s))
    if (_minor(m.group(2) ?? m.group(3)!) > 0 && !_isReference(m))
      _Money(
        _minor(m.group(2) ?? m.group(3)!),
        _iso(m.group(1) ?? m.group(4)),
        m.start,
        m.end,
      ),
];

const _numberWords = {
  'zero': 0,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fourty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
};
const _scaleWords = {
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

/// An amount written in words ("Rupees Seven Lakh Fifty Thousand only",
/// "UAE Dirhams One Hundred Fifty Thousand and fils fifty only", "INR Two
/// Crore Five Lakh"): Indian (lakh, crore) and international (thousand,
/// million) scales, with paise or fils. Each needs its currency word.
List<_Money> _wordMonies(String s) {
  final out = <_Money>[];
  final re = _ci(
    r'\b(Rupees|Rs\.?|INR|₹|(?:UAE\s+)?Dirhams?|AED|Dhs?\.?)\s+'
    r"((?:(?:and|&|-)\s+|[A-Za-z]+[\s,\-]+){1,16}?)"
    r'(?:only\b|(?=[).;\n]|$))',
  );
  for (final m in re.allMatches(s)) {
    final words = m[2]!.toLowerCase().split(RegExp(r'[\s,\-]+'));
    var total = 0, group = 0, fraction = 0;
    var seen = false, inFraction = false, bad = false;
    for (final w in words) {
      if (w.isEmpty || w == 'and' || w == '&') continue;
      if (w == 'paise' || w == 'paisa' || w == 'fils') {
        inFraction = true;
        continue;
      }
      final n = _numberWords[w];
      final sc = _scaleWords[w];
      if (n != null) {
        if (inFraction) {
          fraction += n;
        } else {
          group += n;
        }
        seen = true;
      } else if (sc != null && !inFraction) {
        if (sc == 100) {
          group = (group == 0 ? 1 : group) * 100;
        } else {
          total += (group == 0 ? 1 : group) * sc;
          group = 0;
        }
        seen = true;
      } else {
        bad = true;
        break;
      }
    }
    if (bad || !seen) continue;
    final whole = total + group;
    if (whole <= 0 || fraction > 99) continue;
    out.add(
      _Money(
        whole * 100 + fraction,
        _iso(
          m[1]!.startsWith(RegExp('rupees', caseSensitive: false))
              ? 'INR'
              : m[1],
        ),
        m.start,
        m.end,
      ),
    );
  }
  return out;
}

_Money? _moneyIn(String s) {
  final all = _monies(s);
  if (all.isNotEmpty) return all.first;
  final words = _wordMonies(s);
  if (words.isNotEmpty) return words.first;
  final bare = RegExp('^$_numRe(?:/-)?\$').firstMatch(s.trim());
  return bare == null
      ? null
      : _Money(_minor(bare.group(1)!), null, 0, s.length);
}

// ---- dates, rate, tenure, number ---------------------------------------------

const _monthNames = {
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
  // A two-digit year is this century ("10/12/26"); a year no deposit
  // advice can carry (a birth year, "1926" misread) is no date.
  if (y < 100) y += 2000;
  if (y < 1990 || y > 2100) return null;
  if (m < 1 || m > 12 || d < 1 || d > DateTime.utc(y, m + 1, 0).day) {
    return null;
  }
  return CalDate(y, m, d);
}

const _monthAlt =
    r'(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|'
    r'aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';

final _dateFinders = <(RegExp, CalDate? Function(Match))>[
  (
    RegExp(r'\b(\d{4})[\-/.](\d{1,2})[\-/.](\d{1,2})\b'),
    (m) => _mk(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)),
  ),
  // "08MAY2027", "17Nov26": day, month and year run together.
  (
    RegExp('\\b(\\d{1,2})($_monthAlt)(\\d{4}|\\d{2})\\b', caseSensitive: false),
    (m) {
      final mo = _monthNames[m[2]!.substring(0, 3).toLowerCase()];
      return mo == null ? null : _mk(int.parse(m[3]!), mo, int.parse(m[1]!));
    },
  ),
  (
    RegExp(
      r"\b(\d{1,2})(?:st|nd|rd|th)?[\-/ .]([A-Za-z]{3,9})\.?[\-/ ,.'’]*"
      r'(\d{4}|\d{2})\b',
      caseSensitive: false,
    ),
    (m) {
      final mo = _monthNames[m[2]!.substring(0, 3).toLowerCase()];
      return mo == null ? null : _mk(int.parse(m[3]!), mo, int.parse(m[1]!));
    },
  ),
  (
    RegExp(
      r'\b([A-Za-z]{3,9})\.? (\d{1,2})(?:st|nd|rd|th)?,? (\d{4})\b',
      caseSensitive: false,
    ),
    (m) {
      final mo = _monthNames[m[1]!.substring(0, 3).toLowerCase()];
      return mo == null ? null : _mk(int.parse(m[3]!), mo, int.parse(m[2]!));
    },
  ),
  (
    RegExp(r'\b(\d{1,2})[\-/.](\d{1,2})[\-/.](\d{4}|\d{2})\b'),
    (m) => _mk(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!)),
  ),
];

(CalDate, int)? _dateAt(String s) {
  (CalDate, int)? best;
  for (final (re, f) in _dateFinders) {
    for (final m in re.allMatches(s)) {
      final d = f(m);
      if (d == null) continue;
      if (best == null || m.start < best.$2) best = (d, m.start);
      break;
    }
  }
  return best;
}

CalDate? _date(String s) => _dateAt(s)?.$1;

/// The date right after [cue] in [line] ("placed on 22 July 2026"); a
/// weekday name before it is fine ("on Sat, 9 Jan 2027").
CalDate? _dateAfter(String line, RegExp cue) {
  for (final m in cue.allMatches(line)) {
    final rest = line.substring(m.end);
    final hit = _dateAt(rest);
    if (hit == null) continue;
    final gap = rest.substring(0, hit.$2);
    if (hit.$2 <= 3 || RegExp(r'^\s*[A-Za-z]{3,9},?\s*$').hasMatch(gap)) {
      return hit.$1;
    }
  }
  return null;
}

int? _rate(String s) {
  final m = RegExp(r'(\d{1,2}(?:\.\d{1,3})?)\s*%').firstMatch(s);
  if (m == null) return null;
  final v = (double.parse(m[1]!) * 100).round();
  return v > 0 && v < 3000 ? v : null;
}

(int?, int?)? _tenure(String s) {
  int n(String re) {
    final m = _ci(re).firstMatch(s);
    return m == null ? 0 : int.parse(m[1]!);
  }

  final y = n(r'(\d{1,2})\s*(?:years?|yrs?|y)\b');
  final mo = n(r'(\d{1,3})\s*(?:months?|mths?|mos?|m)\b');
  final d = n(r'(\d{1,4})\s*(?:days?|d)\b');
  if (y == 0 && mo == 0 && d == 0) return null;
  final months = y * 12 + mo;
  return (months == 0 ? null : months, d == 0 ? null : d);
}

final _maskRe = RegExp(
  // "XXXX2483", "...4521", a public sector bank's "..7247" (#696).
  r'(?:[Xx*]{2,}|(?<![\d.])\.{2,}|•{2,})[\s\-]?(\d{4})\b|'
  // "ENDING 4307" in an upper case alert too.
  r'\bending (?:with |in )?(\d{4})\b',
  caseSensitive: false,
);

/// A full deposit number written out ("0467-906023-698", "40000001234"):
/// six or more digits, maybe in groups.
final _fullNumberRe = RegExp(r'(?<![\d.,])\d[\d\- ]{4,24}\d(?![\d.,]*\d)');

String? _lastFourOfFull(String s) {
  for (final m in _fullNumberRe.allMatches(s)) {
    final digits = m[0]!.replaceAll(RegExp(r'\D'), '');
    // Groups of 1 to 3 digits only are an amount or a phone number.
    if (digits.length < 6 || digits.length > 20) continue;
    if (m[0]!.contains(' ') && !m[0]!.contains('-')) {
      // "600 54 0000" style: a phone number, not a deposit number.
      if (m[0]!.split(' ').any((g) => g.length < 4)) continue;
    }
    return digits.substring(digits.length - 4);
  }
  return null;
}

/// A deposit number written with a branch code and a product code between
/// slashes or dashes ("089/TDR/90699", "0123-FD-004417"): its last group.
final _slashedNumberRe = RegExp(
  // "TD/1234/5678" (#752): a product code, a branch, then the number.
  r'(?<![\w/\-])(?:\d{1,6}[/\-])?[A-Za-z]{2,6}[/\-](?:\d{1,8}[/\-])?'
  r'(\d{4,14})(?![\w/\-])',
);

String? _last4(String s) {
  final m = _maskRe.firstMatch(s);
  if (m != null) return m[1] ?? m[2];
  final slashed = _slashedNumberRe.firstMatch(s);
  if (slashed != null) {
    final g = slashed[1]!;
    return g.substring(g.length - 4);
  }
  return _lastFourOfFull(s);
}

// ---- labels ---------------------------------------------------------------------

enum _F {
  /// A label about the term that ended ("Previous rate", "Old maturity
  /// date"): read as a label so its value is never taken for the new term's.
  ignored,
  number,
  principal,
  rate,
  start,
  maturity,
  closedOn,
  tenure,
  matAmount,
  payout,
}

final _labels = <_F, RegExp>{
  _F.number: _ci(
    r'^(new |renewed |rolled over )?'
    // A treasury deal's own number (#752): "Deal Reference", "Contract
    // No.", "Contract Reference", "Deal No.".
    r'(deal |contract )?'
    r'(fixed |term |time |investment |e-?)?(deposit |fd |td )?'
    r'(deposit|fd|td|tdr|fdr|account|a/?c|reference|ref|receipt|certificate)'
    r'( account| receipt)?( number| no| num| #| id)?$|'
    r'^(deal|contract)( number| no| num| #| id)$|'
    // A digital bank's fixed saving pot: "Space ID", "Pot number".
    r'^(fixed )?(saving |savings )?(space|pot|vault)( id| number| no)$',
  ),
  _F.principal: _ci(
    r'^(new |renewed |renewal |revised |original )?'
    r'(deposit |fd |td |principal |investment |booking |placement )?'
    r'(amount|principal|value|sum)( deposited| invested| placed)?$|'
    r'^(amount|sum) (deposited|invested|placed|renewed|booked|reinvested|'
    r'rolled over)$|'
    // "Original Deposit: AED 531,851.00", "Renewed Deposit".
    r'^(original|renewed|new|initial) deposit( amount)?$|'
    // "Amount of deposit: Rs.50000", "Deposited amount", "Principal sum".
    r'^(amount|sum|value) of (the )?(fixed |term |time )?(deposit|investment)$|'
    r'^(deposited|invested|placed) (amount|sum)$|'
    // A fixed saving pot: "Amount locked", "Locked amount".
    r'^(amount locked|locked amount)$|'
    // An app's booking card (#741): "Invested" over "₹9,00,000.00".
    r'^(invested|you invested|amount you invested|total invested|'
    r'your investment)$|'
    // A fintech platform's booking (#749): "Investment: 25,000.00 INR".
    r'^investment$',
  ),
  // Any rate but a penalty, tax or exchange rate: "Anticipated Profit Rate",
  // "Rate of Interest", "Renewal Rate", "ROI".
  _F.rate: _ci(
    r'^(?!.*(penalty|exchange|conversion|\btax|\bfx\b|\btds\b|prematur|'
    r'withdraw|\bbreak))'
    // "Current rate of interest on the deposit".
    r'([a-z ]{0,30}\brate\b[a-z ]{0,32}|roi|r\.o\.i)$',
  ),
  _F.start: _ci(
    r'^(new )?(value date|start date|date of deposit|booking date|deposit date|'
    r'effective date|opening date|date of opening|date of booking|'
    r'renewal date|date of renewal|investment date|date of investment|'
    r'w\.?e\.?f\.?|with effect from|'
    r'issue date|date of issue|(deposit )?opened on|booked on|renewed on|'
    r'placed on|deposit opened|date opened|placement date|'
    r'date of placement|commencement date|start|'
    // A rollover's own day: "Rollover date", "Rolled over on", "Effective
    // from" (#715).
    r'roll ?over date|rolled over date|date of roll ?over|rolled over on|'
    r'roll ?over on|effective from|effective on|'
    // "Open Date", "Opened", "Booked", "Started" over a date (a date only,
    // see [_fits]).
    r'open date|date open|opened|booked|placed|started|'
    // A table's "From | To" columns: a date only (see [_fits]).
    r'from|period from|valid from|start of term)$',
  ),
  _F.maturity: _ci(
    r'^(new |revised |original |expected |updated |next )?'
    r'(maturity date|date of maturity|due date|matures on|maturing on|'
    r'matured on|maturity on|maturity due date|due on)$|'
    // "Next Maturity: 05 Dec 2029", "Maturity: 12-Dec-2027".
    r'^(next |new )?maturity$|'
    // "Matures: Mar 20, 2027".
    r'^(matures|maturing)$|'
    r'^(to|till|until|period to|valid till|valid until|end of term|end date)$',
  ),
  _F.closedOn: _ci(
    r'^((premature )?closure date|date of (premature )?closure|closed on|'
    r'(premature )?withdrawal date|'
    r'date of withdrawal|closing date)$',
  ),
  _F.tenure: _ci(
    r'^(original |new )?(deposit )?(tenure|tenor|period|term|duration)$',
  ),
  _F.matAmount: _ci(
    r'^(expected |net |total |estimated |gross )?'
    r'(maturity (amount|value|proceeds)|amount (at|on|payable on|payable at|'
    r'due on|due at|receivable on|receivable at) maturity|amount payable|'
    r'closure proceeds|closure amount|amount paid|amount credited|'
    r'payout amount|proceeds|amount paid out|redemption amount)'
    // "Maturity Amount Credited", "Maturity Value Paid".
    r'( credited| paid| paid out| payable| transferred)?$|'
    // Islamic "Total credited", "Total amount paid", "At maturity" over an
    // amount (a money value only, see [_fits]).
    r'^total( amount)? (credited|paid|paid out|payable|received|transferred)'
    // "Total credited to your account ending 6094", "Total paid to your
    // account" (#696).
    r'( (to|into) (your|the) (savings |current |linked )?(account|a/?c)'
    r'( (ending|ending with|ending in|no\.?|number) [Xx*]*\d{3,4})?)?$|'
    r'^(amount )?(at|on|upon) maturity$|^(final|net) (amount|payout)$|'
    // Canara's "Due Amount" under a "Due Date": what is paid at maturity.
    r'^(due amount|amount due( on maturity| at maturity)?)$|'
    // A marketplace booking's "You will get: INR 27,267.13", "You'll
    // receive at maturity".
    r"^(amount )?you('ll| will)? (get|receive)( back)?"
    r'( (at|on|upon) maturity)?$|'
    // A fintech chat's payout card (#761): "Invested: ₹1,00,000" over "You
    // got: ₹1,13,904.57".
    r'^(amount )?you (got|received)( back)?( (at|on|upon) maturity)?$',
  ),
  _F.payout: _ci(
    r'^(interest payout|interest frequency|maturity instruction|'
    r'payout option|interest payment|scheme|renewal instruction|'
    r'auto renewal|profit distribution|interest payout frequency)$',
  ),
};

/// Labels the reader knows but never stores: what kind of deposit it is, the
/// account it was funded from or paid into, the interest already earned,
/// penalties, the nominee. Read as labels so their figures are never taken
/// for the deposit's own ("Interest earned in previous term: Rs. 766.50" is
/// not the principal, "Credited to: XXXX2174" is not the deposit number).
final _otherLabelRe = RegExp(
  r'^((fixed |term )?(deposit|fd|td|product|account|scheme) )?'
  r'(type|scheme|product|category|variant|name)$|'
  r'^(gross |net |total |accrued |cumulative )?(interest|profit)'
  r'( amount| earned| paid| credited| accrued| payable)?'
  r'( (in|for) (the )?(previous|last|expired|old) (term|tenure|period))?$|'
  r'^interest earned in previous term$|'
  // "Interest at maturity: USD 95.78", "Expected profit at maturity": the
  // interest alone, never the maturity amount.
  r'^(expected |anticipated |estimated |indicative |projected |total |gross |'
  r'net )?(interest|profit)( amount| earned| payable| receivable| due)?'
  r' (at|on|upon) maturity$|'
  r'^tds( deducted| amount)?$|^(tax )?deducted$|^nominee( name)?$|'
  r'^(customer|holder|depositor|account holder)( name| id)?$|'
  r'^(linked|operative|debit|credit|funding|payout|settlement|repayment|'
  r'savings|source|beneficiary) (account|a/?c)( number| no)?$|'
  r'^((maturity )?proceeds |amount |interest )?'
  r'(credited|debited|transferred|paid) (to|from|into)( your)?( a/?c| account)?$|'
  r'^on maturity$|^penalty( rate| amount| charges?)?$|'
  r'^branch( name| code)?$|^mode of (payment|operation|holding)$|'
  r'^(rate|roi) applied after [a-z ]+$',
);

final _previousLabelRe = RegExp(
  r'^(previous|old|earlier|prior|existing|expired|last)\b[a-z /]{0,35}$',
);

String _normLabel(String label) => label
    // "Total amount (investment + actual profit)", "Total (principal +
    // interest)": what is paid at maturity (#715). Never a bare "Total
    // amount", which can be the principal.
    .replaceAll(
      RegExp(
        r'^\s*total( amount| value)?\s*\(\s*(principal|investment|deposit|'
        r'invested amount|deposit amount)\s*(\+|&|and|plus)\s*'
        r'(actual |expected |anticipated |accrued )?(interest|profit)\s*\)',
        caseSensitive: false,
      ),
      'total amount at maturity',
    )
    .replaceAll(
      RegExp(r'\((AED|INR|USD|Rs\.?|₹|p\.?a\.?|%)\)', caseSensitive: false),
      '',
    )
    .replaceAll(RegExp(r'\([^)]*\)'), '')
    .replaceAll(RegExp(r'\s%(\s*p\.?\s*a\.?)?\s*$', caseSensitive: false), '')
    // "Interest rate p.a.", "Profit rate per annum" (#752): the unit is no
    // part of the label.
    .replaceAll(
      RegExp(
        r'(?<=\brate)\s+(p\.?\s?a\.?|per annum|annual(ly)?|yearly)\s*$',
        caseSensitive: false,
      ),
      '',
    )
    .replaceAll(RegExp(r'\bamt\b', caseSensitive: false), 'amount')
    .replaceAll(RegExp(r'[*_]'), '')
    .replaceAll(RegExp(r'[.:\-–#]+$'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\bno\.$'), 'no')
    .replaceAll(RegExp(r'\s*\.$'), '')
    // Short forms banks print in capitals ("MAT DT", "MAT AMT", "INT RATE",
    // "DEP AMT", "VAL DT", "PRIN AMT", "TD A/C"): spelled out.
    .replaceAllMapped(
      RegExp(
        r'(?<![a-z/])(mat|matu|mty|dt|dte|int|prin|prncpl|dep|val|acct|tenr)\.?(?![a-z/])',
      ),
      (m) => switch (m[1]) {
        'mat' || 'matu' || 'mty' => 'maturity',
        'dt' || 'dte' => 'date',
        'int' => 'interest',
        'prin' || 'prncpl' => 'principal',
        'dep' => 'deposit',
        'val' => 'value',
        'acct' => 'account',
        _ => 'tenure',
      },
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

_F? _fieldOf(String label, {bool notice = false}) {
  var l = _normLabel(label).replaceAll(RegExp(r'\bno\.'), 'no');
  if (l.isEmpty || l.length > 45) return null;
  // An advance renewal notice prints the term that is running now:
  // "Existing ROI", "Current rate" are its own figures.
  if (notice) {
    l = l.replaceFirst(RegExp(r'^(existing|current|present|running) '), '');
    // A notice's "Rollover date" is the day the next term would start (its
    // maturity), never the day the running term started (#715).
    if (RegExp(r'roll ?over|rolled over|^effective (from|on)$').hasMatch(l)) {
      return _F.ignored;
    }
  }
  // "Previous rate", "Old maturity date", "Earlier tenure": the term that
  // ended. Known as a label, never stored.
  if (_previousLabelRe.hasMatch(l)) return _F.ignored;
  // "against a previous rate of", "the old maturity date": the same, later
  // in the label.
  if (RegExp(
    r'\b(previous|earlier|prior|expired)\b|\bold (rate|maturity|'
    r'deposit|amount|principal|tenure|term|number|no)\b',
  ).hasMatch(l)) {
    return _F.ignored;
  }
  for (final e in _labels.entries) {
    if (e.value.hasMatch(l)) return e.key;
  }
  if (!_isInterestLabel(l) && _otherLabelRe.hasMatch(l)) return _F.ignored;
  return null;
}

/// A label the reader knows (stored or not).
bool _knownLabel(String label) =>
    _fieldOf(label) != null || _isInterestLabel(label);

/// Whether [v] can be the value of field [f]: a date for a date, money for
/// an amount, a percentage for a rate, digits for the number. A value that
/// can't be is not taken, so it never blocks the right one read later
/// ("Value : 30-11-2026" broken from "Value Date" is no amount).
bool _fits(_F f, String v) => switch (f) {
  _F.number => _last4(v) != null,
  _F.principal || _F.matAmount => _moneyIn(v) != null,
  _F.rate => _rate(v) != null,
  _F.start || _F.maturity || _F.closedOn => _date(v) != null,
  _F.tenure => _tenure(v) != null,
  _F.payout || _F.ignored => true,
};

/// One line split into label and value: "Label: value", "Label - value"
/// (a dashed list), "| Label | value |" or a label and value split by a
/// tab.
(String, String)? _split(String line) {
  final sp = _splitRaw(line);
  if (sp == null) return null;
  // "Rate of Interest (% p.a.) ..... 7.15": the label carries the per cent
  // sign of its bare figure.
  if (RegExp(r'%').hasMatch(sp.$1) &&
      RegExp(r'^\d{1,2}(?:\.\d{1,3})?$').hasMatch(sp.$2.trim())) {
    return (sp.$1, '${sp.$2.trim()}%');
  }
  return sp;
}

(String, String)? _splitRaw(String line) {
  if (line.contains('\t')) {
    final parts = [
      for (final p in line.split('\t'))
        if (p.trim().isNotEmpty) p.trim(),
    ];
    // "Deposit Number \t: XX3531": the colon after the tab is no part of
    // the value.
    if (parts.length >= 2) {
      final label = parts.first.replaceFirst(RegExp(r'\s*[:=]-?$'), '');
      final value = parts
          .skip(1)
          .join(' ')
          .replaceFirst(RegExp(r'^[:=]-?\s*'), '');
      return (label, value);
    }
  }
  if (line.startsWith('|') || line.contains(' | ')) {
    final cells = [
      for (final p in line.split('|'))
        if (p.trim().isNotEmpty) p.trim(),
    ];
    if (cells.length >= 2) return (cells.first, cells.skip(1).join(' '));
  }
  final dash = RegExp(r'^[-•*–]\s*(.{2,45}?)\s+[-–:]\s+(.+)$').firstMatch(line);
  if (dash != null) return (dash[1]!, dash[2]!);
  // "Deposit Amount - 25,000.00 AED": a label and its value split by a
  // spaced dash, with no bullet. Only a known label counts, so a sentence
  // with a dash in it is never read as a field.
  final spaced = RegExp(
    r"^([A-Za-z][A-Za-z0-9 ./()&'%]{1,44}?)\s+[-–]\s+(\S.*)$",
  ).firstMatch(line);
  if (spaced != null &&
      (_fieldOf(spaced[1]!) != null || _isInterestLabel(spaced[1]!))) {
    return (spaced[1]!, spaced[2]!);
  }
  // "Rate of Interest (% p.a.) ..... 9.00%": a label, a dotted leader and
  // its value.
  final dotted = RegExp(
    // A space after the dots: "Term deposit ...7781" is a masked number.
    r"^([A-Za-z][A-Za-z0-9 ./()&'%+\-]{1,44}?)\s*(?:\.{3,}|…+)[.…]*\s+(\S.*)$",
  ).firstMatch(line);
  // Only a known label counts, so a sentence with an ellipsis ("Thank you
  // for banking with us... Your FD ...") is never read as a field.
  if (dotted != null &&
      (_fieldOf(dotted[1]!) != null || _isInterestLabel(dotted[1]!))) {
    return (dotted[1]!, dotted[2]!);
  }
  final colon = RegExp(
    // "Total amount (investment + actual profit): AED 208,538.36" (#715).
    r"^([A-Za-z][A-Za-z0-9 ./()&'%+\-]{1,44}?)\s*(?::-?|=)\s*(.*)$",
  ).firstMatch(line);
  if (colon != null) return (colon[1]!, colon[2]!);
  return null;
}

/// A cell that reads as a column heading: words, no amount, date, rate or
/// long number.
bool _labelLike(String cell) {
  // "Interest Rate (% p.a.)": the bracket is a unit, not a value.
  var c = cell.replaceAll(RegExp(r'\([^)]*\)'), ' ').trim();
  // "ROI %", "Rate % p.a.": a unit after heading words.
  if (!RegExp(r'\d').hasMatch(c)) {
    c = c.replaceAll(
      RegExp(r'\s*%\s*(p\.?\s*a\.?)?$', caseSensitive: false),
      '',
    );
  }
  return c.length <= 45 &&
      RegExp(r'[A-Za-z]{2}').hasMatch(c) &&
      !_moneyRe.hasMatch(c) &&
      !c.contains('%') &&
      !RegExp(r'\d{3,}|[Xx*]{3,}').hasMatch(c) &&
      _date(c) == null;
}

/// A table's header row: every cell a heading, and at least three of them
/// (or two, and at least half) headings the reader knows.
bool _isHeaderRow(List<String> heads) {
  if (!heads.every(_labelLike)) return false;
  // Two cells that read as a label and its value ("Deposit Type | Term
  // Deposit", "Interest payout | On maturity"): one field of a key/value
  // table, not a heading row.
  if (heads.length == 2) {
    final f = _fieldOf(heads[0]);
    if (f == _F.ignored || f == _F.payout) return false;
    if (f != null && _fits(f, heads[1]) && _fieldOf(heads[1]) == null) {
      return false;
    }
  }
  final known = heads
      .where((h) => _fieldOf(h) != null || _isInterestLabel(h))
      .length;
  return known >= 3 || (known >= 2 && known * 2 >= heads.length);
}

/// The row under a header row holds its values: at least half its cells
/// are figures, dates or numbers, or every cell under a heading for an
/// amount, rate, date or number fits that heading ("Maturity Value |
/// Interest Payout | Maturity instruction" over "₹ 50,000.00 | Quarterly
/// payout | Auto renew principal and interest").
bool _isValueRow(List<String> heads, List<String> vals) {
  // Under a two-cell "heading", a first cell that is itself a label
  // ("Customer ID", "Operative account", "Rate of Interest") is the next
  // field of a key/value table, never a value.
  if (heads.length == 2 && vals.isNotEmpty) {
    final f = _fieldOf(vals[0]);
    final label =
        f == _F.ignored &&
            !_ci(r'^(on|at|upon) maturity$').hasMatch(_normLabel(vals[0])) ||
        f != null && f != _F.ignored && !_fits(f, vals[0]);
    if (label) return false;
  }
  if (vals.where((v) => !_labelLike(v)).length * 2 >= vals.length) return true;
  var checked = 0;
  for (var k = 0; k < heads.length && k < vals.length; k++) {
    final f = _fieldOf(heads[k]);
    if (f == null || f == _F.ignored || f == _F.payout) continue;
    if (!_fits(f, vals[k])) return false;
    checked++;
  }
  return checked > 0;
}

/// "Interest" or "Profit" alone: a rate when its value is a percentage.
bool _isInterestLabel(String l) => RegExp(
  r'^(expected |anticipated |indicative |current )?(interest|profit)'
  r'( p\.?a)?$',
).hasMatch(_normLabel(l));

/// The cells of a table row (tab or pipe separated); empty for other lines.
List<String> _cells(String line) {
  if (line.contains('\t')) {
    return [
      for (final p in line.split('\t'))
        if (p.trim().isNotEmpty) p.trim(),
    ];
  }
  if (line.startsWith('|') || line.contains(' | ')) {
    return [
      for (final p in line.split('|'))
        if (p.trim().isNotEmpty) p.trim(),
    ];
  }
  return const [];
}

class _Pairs {
  final map = <_F, String>{};

  /// The rate came from a label that names the rate earned ("Effective
  /// rate"), so a card rate read before or after it does not count.
  bool strongRate = false;

  /// The number came from a "New Deposit No." label.
  bool newNumber = false;

  /// An inline rate came from a label that names the rate earned
  /// ("Effective rate of interest 7.50%").
  bool strongInlineRate = false;

  /// Lines that were a label or a label's value: not prose.
  final used = <int>{};

  /// Fields read from a label glued to its value inside a line ("MAT DT
  /// 27/04/2028 MAT AMT RS 27,493.00", "Deposit amount AED 150,000.00"):
  /// below a label line, above prose.
  final inline = <_F, String>{};

  /// Per line, the spans of values an inline label claimed (for any field,
  /// or a label known but never stored), so prose never reads them again.
  final claimed = <int, List<(int, int)>>{};
}

/// Values in [line] that sit right after a label with no separator, or
/// with a colon, dash or "@": (field, value, start, end). A label known
/// but never stored ("Profit paid", "Penalty") claims its value with
/// [_F.ignored].
List<(_F, String, int, int)> _inlineLabels(String line, {bool notice = false}) {
  final tokens = <(int, int)>[];
  void add(int s, int e) {
    for (final t in tokens) {
      if (s < t.$2 && e > t.$1) return;
    }
    tokens.add((s, e));
  }

  for (final m in _monies(line)) {
    add(m.start, m.end);
  }
  for (final (re, f) in _dateFinders) {
    for (final m in re.allMatches(line)) {
      if (f(m) != null) add(m.start, m.end);
    }
  }
  for (final m in RegExp(r'\d{1,2}(?:\.\d{1,3})?\s*%').allMatches(line)) {
    add(m.start, m.end);
  }
  for (final m in _maskRe.allMatches(line)) {
    add(m.start, m.end);
  }
  for (final m in _fullNumberRe.allMatches(line)) {
    if (m[0]!.replaceAll(RegExp(r'\D'), '').length >= 6) add(m.start, m.end);
  }
  tokens.sort((a, b) => a.$1.compareTo(b.$1));
  final out = <(_F, String, int, int)>[];
  var prevEnd = 0;
  for (final (s, e) in tokens) {
    final from = s - 48 > prevEnd ? s - 48 : prevEnd;
    prevEnd = e;
    var prefix = line
        .substring(from, s)
        .replaceFirst(RegExp(r'[\s:=\-–@|]+$'), '')
        .trimRight();
    // "Rate of", "Amount is": a joining word is no part of the label.
    final bare = prefix.replaceFirst(_ci(r'\s+(is|of|was|will be)$'), '');
    final value = line.substring(s, e);
    for (final pre in {prefix, bare}) {
      final words = pre.split(RegExp(r'\s+'));
      _F? got;
      for (var k = words.length < 5 ? words.length : 5; k >= 1; k--) {
        var phrase = words.sublist(words.length - k).join(' ');
        // A label never runs across the end of a sentence or a clause.
        if (RegExp(r'[;,!?]|\.\s').hasMatch(phrase)) continue;
        phrase = phrase.replaceFirst(RegExp(r'^[(\["“]+'), '');
        if (phrase.isEmpty || !RegExp(r'^[A-Za-z]').hasMatch(phrase)) continue;
        var f = _fieldOf(phrase, notice: notice);
        if (f == null) continue;
        // The label starts its clause: the line or the run after the last
        // value, a punctuation mark, or a word like "your" or "the". So
        // "closed before maturity on 1 November" and "savings account Rs. 15,053"
        // never read "maturity on" or "account" as labels.
        final prev = k < words.length ? words[words.length - k - 1] : '';
        final starts =
            prev.isEmpty ||
            RegExp(r'[.:;,)|\]]$').hasMatch(prev) ||
            RegExp(
              r'^(the|your|its|and|with|a|an|our|this)$',
              caseSensitive: false,
            ).hasMatch(prev);
        if (f == _F.ignored) {
          if (starts || k >= 2) {
            got = f;
            break;
          }
          continue;
        }
        if (!starts) continue;
        // "Account Rs 5,000" is no deposit amount; "Deposit Rs 5,000" is.
        if (f == _F.number && _isAmountNotNumber(value)) {
          if (!_ci(r'\b(deposit|fd|td)\b').hasMatch(phrase)) continue;
          f = _F.principal;
        }
        if (f == _F.payout || !_fits(f, value)) continue;
        // "credited to your account XXXX7730" is the payout account: a
        // number needs a label that names the deposit or its number.
        if (f == _F.number) {
          if (!_ci(
            r'\b(deposit|fd|td|tdr|fdr|receipt|certificate|no|number|num)\b|#',
          ).hasMatch(phrase)) {
            continue;
          }
          final before = line.substring(0, s);
          if (_ci(
            r'\b(credited|debited|transferred|paid|funded|linked|savings|current|'
            r'operative|settlement|repayment)\b[^.]{0,30}$',
          ).hasMatch(before)) {
            got = _F.ignored;
            break;
          }
        }
        got = f;
        break;
      }
      if (got != null) {
        out.add((got, value, s, e));
        break;
      }
    }
  }
  return out;
}

/// Labelled fields, in any layout: one line each (colon, dash, pipe, tab), a
/// short label line with its value on the next line, or labels inside a
/// sentence ("Deposit Number: XXXX1234. Deposit Amount: INR 1,00,000.").
_Pairs _pairs(List<String> lines, {bool notice = false, bool paidOut = true}) {
  final out = _Pairs();
  bool put(String label, String value) {
    var f = _fieldOf(label, notice: notice);
    if (f == null || value.trim().isEmpty) return false;
    // "Amount paid to your account: AED 50,859.00" on a closure or maturity
    // advice (#761): the money paid out, never an account. Over an account
    // number ("Amount credited to: XXXX2174") the label stays the account
    // the proceeds went to.
    if (f == _F.ignored &&
        paidOut &&
        RegExp(
          r'^(the )?(amount|sum|money|payout)( (that )?(was|has been|is))? '
          r'(paid|credited|transferred|sent|moved) (to|into) (your|the) '
          r'(registered |linked |savings |current |operative |bank )*'
          r'(bank )?(account|a/?c)$',
        ).hasMatch(_normLabel(label)) &&
        _moneyIn(value) != null &&
        _monies(value).first.currency != null) {
      f = _F.matAmount;
    }
    if (f == _F.ignored) return true;
    // A booking or renewal pays nothing out yet: "Amount credited (INR)"
    // over an NRE remittance, "Amount paid" for the booking are money that
    // came in, never the amount due at maturity.
    if (f == _F.matAmount &&
        !paidOut &&
        _ci(r'\b(credited|paid|proceeds|transferred|received|payout)\b')
            .hasMatch(_normLabel(label)) &&
        !_ci(r'matur').hasMatch(_normLabel(label))) {
      // It is the amount placed when no label names the principal.
      if (_fits(_F.principal, value)) {
        out.inline.putIfAbsent(_F.principal, () => value.trim());
      }
      return true;
    }
    // An empty cell ("-", "N/A", "Nil") says nothing.
    if (_ci(r'^([-–—]|n/?a|nil|none|note)$').hasMatch(value.trim()))
      return true;
    // "Deposit: AED 50,000" is the amount, not the deposit's number.
    if (f == _F.number && _isAmountNotNumber(value)) {
      f = _F.principal;
    }
    // "FD A/c No." over "3368" (#752): a deposit number label over four bare
    // digits is the deposit's last four.
    if (f == _F.number &&
        RegExp(r'^\d{4}$').hasMatch(value.trim()) &&
        RegExp(r'\b(no|number|num|#)$|#').hasMatch(_normLabel(label))) {
      return put(label, 'XXXX${value.trim()}');
    }
    // A closure or maturity alert's bare "Amount Rs 1,05,000.00 paid
    // through pay order" (#692): the amount paid out, not the amount
    // placed.
    if (f == _F.principal &&
        paidOut &&
        RegExp(r'^(amount|sum)$').hasMatch(_normLabel(label))) {
      final m = _moneyRe.firstMatch(value);
      if (m != null && _creditedAfterRe.hasMatch(value.substring(m.end))) {
        f = _F.matAmount;
      }
    }
    // "Deposit Amount (AED)": the bracket names the currency, not the field.
    final cur = RegExp(
      r'\((AED|INR|USD|Rs\.?|₹)\)',
      caseSensitive: false,
    ).firstMatch(label);
    var v = value.trim();
    if (cur != null && !_moneyRe.hasMatch(v)) v = '${cur[1]} $v';
    // "ROI %" over "6.45", "ROI: 6.85": a rate label over a bare number
    // that can only be a yearly rate.
    if (f == _F.rate) {
      final bare = _ci(r'^(\d{1,2}(?:\.\d{1,3})?)\s*(p\.?\s*a\.?|per annum)?$')
          .firstMatch(v);
      if (bare != null) v = '${bare[1]}%';
    }
    if (!_fits(f, v)) {
      // "On maturity: credit to savings account" is known, never stored.
      return _otherLabelRe.hasMatch(_normLabel(label));
    }
    // "New Deposit No." on a renewal advice beside the old "Deposit No.":
    // the renewed deposit's number.
    if (f == _F.number &&
        RegExp(r'^(new|renewed|rolled over) ').hasMatch(_normLabel(label))) {
      if (!out.newNumber) out.map[f] = v;
      out.newNumber = true;
      return true;
    }
    if (f == _F.rate) {
      final l = _normLabel(label);
      // "Additional rate for senior citizen 0.50%": an increment, not the
      // deposit's rate.
      if (RegExp(r'\b(additional|extra|bonus|incremental)\b').hasMatch(l)) {
        return true;
      }
      // "Effective rate of interest 7.50%" over "Card rate 7.00%": the rate
      // the deposit earns, whichever came first.
      if (RegExp(
        r'\b(effective|applicable|final|net|senior citizen|offered|'
        r'contracted)\b',
      ).hasMatch(l)) {
        if (!out.strongRate) out.map[f] = v;
        out.strongRate = true;
        return true;
      }
    }
    // "Interest" with a percentage is the rate.
    out.map.putIfAbsent(f, () => v);
    return true;
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    // A header row of labels with the values in the next row, read by
    // column. Columns the reader does not know ("Credited to account",
    // "Customer ID", "Penalty rate") are skipped, so the account the
    // proceeds went to is never the deposit's number.
    final heads = _cells(line);
    if (heads.length >= 2 && i + 1 < lines.length && _isHeaderRow(heads)) {
      final vals = _cells(lines[i + 1]);
      if (vals.length == heads.length && _isValueRow(heads, vals)) {
        for (var k = 0; k < heads.length; k++) {
          if (!put(heads[k], vals[k]) &&
              _isInterestLabel(heads[k]) &&
              _rate(vals[k]) != null) {
            out.map.putIfAbsent(_F.rate, () => vals[k]);
          }
        }
        out.used
          ..add(i)
          ..add(i + 1);
        i++;
        continue;
      }
    }
    final pair = _split(line);
    if (pair != null && put(pair.$1, pair.$2)) {
      out.used.add(i);
      // "Renewal Principal: 536,234.71 AED. Renewed on: Sunday, 13 December
      // 2026": a second label later in the line still counts, below the
      // label lines.
      final rest = line.indexOf(pair.$2);
      if (rest >= 0) {
        for (final (f, v, s, _) in _inlineLabels(line, notice: notice)) {
          if (s <= rest + 1 || f == _F.ignored || f == _F.payout) continue;
          out.inline.putIfAbsent(f, () => v);
        }
      }
      continue;
    }
    if (pair != null && _isInterestLabel(pair.$1) && _rate(pair.$2) != null) {
      out.map.putIfAbsent(_F.rate, () => pair.$2);
      out.used.add(i);
      continue;
    }
    // A label alone on its line, the value on the next.
    if (line.length <= 45 &&
        i + 1 < lines.length &&
        _fieldOf(line, notice: notice) != null) {
      final next = lines[i + 1];
      // The label goes on before the value on the next line ("Applicable
      // rate" over "after penalty 6.25%", "Amount" over "credited
      // INR59,724.22"): the whole label decides the field.
      final cont = _ci(
        r'^([a-z][a-z ./()&\-]{1,30}?)\s+(?=\d|₹|rs\b|inr\b|aed\b|usd\b)',
      ).firstMatch(next);
      if (cont != null) {
        final joined = '$line ${cont[1]}';
        final words = cont[1]!.toLowerCase();
        if (_fieldOf(joined, notice: notice) != null &&
            put(joined, next.substring(cont.end))) {
          out.used
            ..add(i)
            ..add(i + 1);
          i++;
          continue;
        }
        // "... after penalty 6.25%": a rate after a penalty, a tax or an
        // exchange is no figure of the deposit.
        if (RegExp(r'\b(after|penalty|penal|tds|tax|exchange|conversion)\b')
            .hasMatch(words)) {
          out.used
            ..add(i)
            ..add(i + 1);
          i++;
          continue;
        }
      }
      if (_fieldOf(next, notice: notice) == null &&
          !_knownLabelLine(next) &&
          put(line, next)) {
        out.used
          ..add(i)
          ..add(i + 1);
        // An app's booking card (#741): "You will get" over "₹10,69,306.21"
        // over "on 21 Oct 2028": the day the amount is due is the maturity.
        if (i + 2 < lines.length &&
            _fieldOf(line, notice: notice) == _F.matAmount &&
            !paidOut) {
          final on = _ci(
            r'^(?:on|by|at maturity on|on maturity,? on|due on|payable on)'
            r'\s+(.{6,40})$',
          ).firstMatch(lines[i + 2]);
          if (on != null && _date(on[1]!) != null) {
            out.map.putIfAbsent(_F.maturity, () => on[1]!);
            out.used.add(i + 2);
            i++;
          }
        }
        i++;
        continue;
      }
    }
    if (line.length <= 45 &&
        i + 1 < lines.length &&
        _isInterestLabel(line) &&
        _rate(lines[i + 1]) != null) {
      out.map.putIfAbsent(_F.rate, () => lines[i + 1]);
      out.used
        ..add(i)
        ..add(i + 1);
      i++;
      continue;
    }
    // Labels glued to their values ("MAT DT 27/04/2028", "Deposit amount
    // AED 150,000.00"): kept apart, below the label lines.
    for (final (f0, v, s, e) in _inlineLabels(line, notice: notice)) {
      out.claimed.putIfAbsent(i, () => []).add((s, e));
      if (f0 == _F.ignored) continue;
      // A closure or maturity alert's bare "Amount Rs 1,05,000.00 paid
      // through pay order" (#692): the amount paid out, not the amount
      // placed.
      final f =
          f0 == _F.principal &&
              paidOut &&
              _bareAmountLabelEndRe.hasMatch(line.substring(0, s)) &&
              _creditedAfterRe.hasMatch(line.substring(e))
          ? _F.matAmount
          : f0;
      if (f == _F.rate) {
        final l = line.substring(0, s).toLowerCase();
        if (RegExp(r'\b(additional|extra|bonus|incremental)\b[^%]{0,20}$')
            .hasMatch(l)) {
          continue;
        }
        // "Effective rate of interest 7.500%" after "Card rate 7.00%" on
        // lines of their own: the rate the deposit earns wins, as it does
        // for a label with a colon (see put).
        if (RegExp(r'\b(effective|final|net|offered|contracted)\b[^%\n]{0,30}$')
                .hasMatch(l) &&
            !RegExp(r'penal|after|tds|tax')
                .hasMatch(l.substring(l.length > 40 ? l.length - 40 : 0))) {
          if (!out.strongInlineRate) out.inline[f] = v;
          out.strongInlineRate = true;
          continue;
        }
      }
      out.inline.putIfAbsent(f, () => v);
    }
    // Labels inside a sentence.
    for (final m in RegExp(
      r"(?:^|[.;,]\s+|\s{2,})([A-Z][A-Za-z ./()&'\-]{2,40}?)\s*:\s*([^:]+?)(?=\.\s+[A-Z][A-Za-z ./()&'\-]{2,40}?\s*:|\.?\s*$)",
    ).allMatches(line)) {
      put(m[1]!, m[2]!);
    }
  }
  for (final e in out.inline.entries) {
    out.map.putIfAbsent(e.key, () => e.value);
  }
  return out;
}

// ---- prose ----------------------------------------------------------------------

final _matAmountCtxRe = _ci(
  r'(maturity (amount|value|proceeds)( of| will be| is)?|'
  r'\b(net |closure |maturity )?proceeds( of| amount)?|'
  r'net amount of|total amount of|payable on maturity|on maturity( of)?|'
  // "Amount at maturity: Rs 2,70,134.99", "you will receive at maturity".
  r'\b(at|upon) maturity( of| is| will be)?|'
  r'redemption (amount|proceeds)( of)?|'
  // "will mature on 18 December 2026 for Rs. 100575.34/-", "matures on
  // 05.03.2028 with a maturity value of", never "with interest of".
  r'\bmatur(e|es|ing)\b(?:[^.\n]|\.(?=\d)){0,40}?\b(for|with( a)?'
  r'( maturity)?( value| amount)( of)?)|'
  // "You will get INR 27,267.13 on maturity".
  r"\byou('ll| will) (get|receive)( back)?( (at|on|upon) maturity)?( of)?)"
  r'\s*:?\s*$',
);

/// A bare "Amount" or "Sum" label right before a value, never "Deposit
/// amount" or "Principal amount".
final _bareAmountLabelEndRe = _ci(
  r'(?<!\b(deposit|principal|fd|td|investment|booking|placement|original|'
  r'new|renewed|renewal|revised|initial)\s)\b(amount|sum)\s*[:\-]?\s*'
  r'(of\s+)?(rs\.?|inr|₹|aed|usd)?\s*$',
);

/// "... has been credited", "... credited to a/c XXXX4371", "... paid out".
final _creditedAfterRe = _ci(
  r'^\s*((has|have) been |is |are |was |were )?'
  r'(credited|paid|transferred)\b|'
  // An app's words for a payout (#745): "AED 513,382.25 moved to your
  // savings account", "₹ 21,022.52 will reach your bank account".
  r'^\s*((has|have) been |was |were )?(moved|sent|returned) (to|into) your\b|'
  r'^\s*(will|shall) (reach|be (credited|paid|transferred|moved|sent) to) '
  r'your\b|'
  // "₹5,02,034.17 is on its way to your bank account" (#761).
  r'^\s*(is|are) (now )?on (its|their) way (to|into) your\b',
);
final _notPrincipalRe = _ci(
  r'(previous|old|earlier)\s+(deposit\s+)?(amount|principal)\s*:?\s*$|'
  r'interest( paid| earned| amount)?( of)?\s*:?\s*$|penalty( of)?\s*:?\s*$|'
  r'balance( of)?\s*:?\s*$|charges?( of)?\s*:?\s*$',
);

/// Money paid to or taken from another account: not the deposit's number.
final _otherAccountRe = _ci(
  r'(credited to|debited from|transferred to|paid to|paid into|'
  r'from your|to your|funded from|linked|debit account|credit account|'
  r'into your|from (a/?c|account)|to (a/?c|account))\b'
  // "credited to a/c XX6297 towards maturity of deposit ****9000" (#761):
  // the deposit named after "towards" is the deposit's own.
  r'(?:(?!\b(towards|against) (the )?(maturity|closure|deposit|FD|TD)\b)[^.])*',
);

/// The rate in the advice's own sentences: "at 7.10%", "rate of 3.08%",
/// "roi of 4.49% p.a.", "4.37% p.a.". Never a penalty or a promotion.
int? _proseRate(String l) {
  final re = _ci(
    r'(?:\bat|\brate(?: of (?:interest|profit))?(?: of)?|\broi(?: of)?|@|'
    r'interest of|profit of|بنسبة|بفائدة|ब्याज दर)\s*:?\s*'
    r'(\d{1,2}(?:\.\d{1,3})?)\s*%|'
    // "7.00% पर", "7.25% പലിശയിൽ", "4.00% سنوياً" (#741).
    r'(\d{1,2}(?:\.\d{1,3})?)\s*%\s*(?:p\.?\s*a\b|per annum|पर|ब्याज|'
    r'വാർഷിക|പലിശ|سنوي)',
  );
  for (final m in re.allMatches(l)) {
    final before = l.substring(0, m.start).toLowerCase();
    final near = before.length > 30
        ? before.substring(before.length - 30)
        : before;
    // Never a penalty, a promotion or the rate of the term that ended
    // ("previous rate of 6.75%", "earlier at 7%").
    if (RegExp(
      r'penalty|up to|earn|tds|cashback|instal|reduced by|lower|'
      r'\b(previous|old|earlier|prior|existing|expired)\b',
    ).hasMatch(near)) {
      continue;
    }
    final v = _rate('${m[1] ?? m[2]}%');
    if (v != null) return v;
  }
  return null;
}

// ---- text messages read by label position (#758) -------------------------

/// A text message's short words, written out once, so every rule after
/// reads one spelling: "Amt" is "Amount", "Dt" "Date", "Mat dt" "Maturity
/// Date", "Prin" "Principal", "ROI" "Rate", "Int rate" "Interest rate",
/// "A/c" "Account", "w.e.f." "with effect from", "MD" "Maturity Date",
/// "TD" and "FD" the deposit's own words.
final _smsShortWords = <(RegExp, String)>[
  // "Start 30-Nov-2026", "Start dt 05-Dec-2024" (#760): a short label
  // right before its date.
  (_ci(r'\bstart\b(?:\s+(?:dt|date)\b\.?)?(?=\s*[:\-]?\s*\d)'), 'Start Date'),
  (_ci(r'\bw\.\s?e\.\s?f\b\.?'), 'with effect from'),
  (_ci(r'\bmat(?:urity)?\.?\s+val(?:ue)?\b\.?'), 'Maturity Value'),
  (_ci(r'\bmat\b\.?(?=\s*(?:dt|date|amt|amount|val|value|on)\b)'), 'Maturity'),
  (_ci(r'\bamt\b\.?'), 'Amount'),
  (_ci(r'\bdt\b\.?'), 'Date'),
  (_ci(r'\bprin\b\.?'), 'Principal'),
  (_ci(r'\broi\b\.?'), 'Rate'),
  (_ci(r'\bint\b\.?(?=\s*(?:rate|amount|@|payout)\b|\s*@)'), 'Interest'),
  (_ci(r'\ba/c\b\.?|\bacct?\b\.?(?=\s*(?:no\b|[Xx*•.]|\d))'), 'Account'),
  (RegExp(r'\bMD\b\.?'), 'Maturity Date'),
  (RegExp(r'\b(?:TD|TDR)\b'), 'term deposit'),
  (RegExp(r'\b(?:FD|FDR)\b'), 'fixed deposit'),
];

String _smsWords(String s) {
  var t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final (re, w) in _smsShortWords) {
    t = t.replaceAll(re, w);
  }
  return t;
}

/// The field labels' short words only ("Amt", "Mat dt", "Prin", "ROI",
/// "w.e.f.", "MD"), written out in a text message's own lines before the
/// reader reads it, so the label rules see one spelling. The deposit's
/// own words ("FD", "TD", "A/c") stay: every rule knows them.
String _smsLabelWords(String s) {
  var t = s;
  for (final (re, w) in _smsShortWords.take(11)) {
    if (w == 'Account') continue;
    t = t.replaceAll(re, w);
  }
  return t;
}

/// The labels a terse text message runs together, after its short words
/// are written out ([_smsLabelWords]): "Principal", "Amount", "Rate",
/// "with effect from", "Maturity Date", "Maturity Amount", "Tenure".
final _smsLabelRe = _ci(
  r'\b(?:Principal(?: Amount)?|Deposit Amount|Amount (?:Deposited|Invested)|'
  r'Maturity (?:Date|Amount|Value|Proceeds)|Due Date|Rate of Interest|'
  r'Interest Rate|(?:Expected |Indicative )?Profit Rate|Rate|'
  r'with effect from|Start Date|Value Date|Date of Deposit|Deposit Date|'
  r'Tenure|Period|Amount)\b',
);

/// A text message's fields read by where their labels stand (#758): "TD
/// A/c XXXX4213 Principal Rs.8,00,000 Rate 6.85% with effect from
/// 22/11/2026 Maturity Date 22/11/2031 Maturity Amount Rs.11,20,000" reads
/// one "Label: value" per line, after the message's own words. A bare
/// "Amount" right after the maturity date is the maturity amount ("Mat dt
/// 13.06.2028. Amt Rs. 2,69,151.83"). Only when three or more labels each
/// hold a value that fits them; otherwise the text stays as it is.
String _smsLabelLines(String t) {
  // Bars and colons part the fields already (see [_barFields] and
  // [_fieldRuns]).
  if (RegExp(r'[|¦]').hasMatch(t) || ':'.allMatches(t).length >= 2) return t;
  final ms = _smsLabelRe.allMatches(t).toList();
  if (ms.length < 3) return t;
  // Dots that end no sentence: "p.a.", "Rs.", "No.", a decimal point.
  String endless(String v) => v.replaceAllMapped(
    _ci(
      r'(?<=\bp)\.(?=\s?a\b)|(?<=\bp\.\s?a)\.|'
      r'(?<=\b(?:rs|dhs?|inr|aed|usd|no|mr|ms))\.|\.(?=\d)',
    ),
    (_) => '\u0000',
  );
  final pieces = <String>[];
  final tails = <String>[];
  _F? previous;
  var fields = 0;
  for (var i = 0; i < ms.length; i++) {
    final m = ms[i];
    final to = i + 1 < ms.length ? ms[i + 1].start : t.length;
    var label = m[0]!;
    var value = t.substring(m.end, to);
    // The value ends at its sentence's end: "Amount Rs. 2,69,151.83.
    // -South Indian Bank" leaves the sign-off out.
    final cut = RegExp(r'[.;!]\s+(?=\S)|[.;!]$').firstMatch(endless(value));
    var tail = '';
    if (cut != null) {
      tail = value.substring(cut.end).trim();
      value = value.substring(0, cut.start);
    }
    value = value.replaceFirst(RegExp(r'^\s*(?:is|of|on)?\s*[:\-]?\s*'), '');
    value = value.replaceFirst(RegExp(r'[\s,]+$'), '');
    if (RegExp(r'^amount$', caseSensitive: false).hasMatch(label) &&
        previous == _F.maturity) {
      label = 'Maturity Amount';
    }
    final lv = value.isEmpty ? null : _labelSpaceValue('$label $value');
    if (lv == null) {
      pieces.add('$label $value'.trim());
      previous = null;
    } else {
      pieces.add(lv);
      fields++;
      previous = _fieldOf(label);
    }
    if (tail.isNotEmpty) tails.add(tail);
  }
  if (fields < 3) return t;
  final head = t.substring(0, ms.first.start).trim();
  return [if (head.isNotEmpty) head, ...pieces, ...tails].join('\n');
}

/// Whether [body] is a text message's shape: one or two short lines.
bool _smsShaped(String body) {
  final t = body.trim();
  if (t.isEmpty || t.length > 640) return false;
  // An HTML mail on one line, or a column table (runs of spaces, tabs),
  // is no text message: its layout is read as it stands.
  if (_ci(r'<(html|body|div|table|p|br|td|span)\b').hasMatch(t) ||
      RegExp(r'\S {3,}\S|\t').hasMatch(t)) {
    return false;
  }
  return t.split('\n').where((l) => l.trim().isNotEmpty).length <= 2;
}

class _SmsFields {
  _Money? principal, matAmount;
  CalDate? start, maturity;
}

/// The money right after [at] in [t], with nothing but a colon, dash or
/// "of"/"is" between: "Amount AED 10,375", "for Rs 2,50,000".
_Money? _moneyAt(String t, int at, List<_Money> monies) {
  for (final m in monies) {
    if (m.start < at) continue;
    final gap = t.substring(at, m.start);
    return RegExp(
          r'^\s*(?:(?:of|is)\s+)?[:\-]?\s*$',
          caseSensitive: false,
        ).hasMatch(gap)
        ? m
        : null;
  }
  return null;
}

/// A text message's fields by where their labels stand (#758). The short
/// words are written out first ([_smsWords]), then:
///
/// * "Maturity Date X. Amount Y": a bare amount right after the maturity
///   date is the amount due (or paid) at maturity, never the principal;
/// * "renewed for US$25,000.00", "matured for Rs 25,000", "opened for
///   AED 100,000.00": the amount after the event's own verb is the amount
///   placed;
/// * "opened @4.25% p.a. on 2027-05-18", "renewed for AED 10,000.00 @3.75%
///   p.a. on 23/05/2027": the day after the opening or renewal verb, in
///   the same sentence, is the new term's start;
/// * "Maturity Date Sun, 2 May 2027": a weekday before the date is fine.
///
/// A field whose label stands nowhere it can be bound stays empty.
_SmsFields _smsFields(String body, DepositAdviceKind kind) {
  final t = _smsWords(body);
  final f = _SmsFields();
  final monies = _monies(t);
  // The maturity date, and where it ends.
  var matEnd = -1;
  for (final m in _ci(
    // Never "closed before maturity on 01-12-2026" (the day it closed).
    r'(?<!\b(?:before|prior to|ahead of|premature|early|original) )'
    r'(?:\bmaturity date\b\s*(?:is|of|on)?\s*[:\-]?\s*|'
    r'\bmatur(?:es|ing|ity) on\s+|\bdue date\b\s*[:\-]?\s*)',
  ).allMatches(t)) {
    final rest = t.substring(m.end);
    final hit = _dateAt(rest);
    if (hit == null) continue;
    final gap = rest.substring(0, hit.$2);
    if (hit.$2 > 3 && !RegExp(r'^\s*[A-Za-z]{3,9},?\s*$').hasMatch(gap)) {
      continue;
    }
    f.maturity ??= hit.$1;
    // The date's own end.
    var end = hit.$2;
    for (final (re, read) in _dateFinders) {
      final dm = re.matchAsPrefix(rest, hit.$2);
      if (dm != null && read(dm) != null && dm.end > end) end = dm.end;
    }
    matEnd = m.end + end;
    break;
  }
  // "Maturity Date X. Amount Y" / "Maturity Date X, Amount Y". Only
  // after the maturity date's own label: in "deposit due for maturity on
  // 3 Jan 2027. Amount ₹ 9,27,000.00" (a bank's advance notice, #760) the
  // amount is the deposit's, and so it is where the message prints the
  // maturity amount under its own label ("Maturity value Rs. ...").
  final matLabelled =
      matEnd >= 0 &&
      !_ci(r'\bdue for maturity on\s+\S[^\n]{0,28}$')
          .hasMatch(t.substring(0, matEnd)) &&
      !_ci(r'\bmaturity (amount|value|proceeds)\b').hasMatch(t);
  if (matLabelled) {
    final a = _ci(r'^[\s.,;]*\bamount\b\s*').firstMatch(t.substring(matEnd));
    if (a != null) f.matAmount = _moneyAt(t, matEnd + a.end, monies);
  }
  // "renewed for US$25,000.00": the amount placed.
  for (final m in _ci(
    r'\b(?:opened|renewed|rolled over|matured|booked|placed|created)\s+'
    r'(?:for|of|with)\s+',
  ).allMatches(t)) {
    final got = _moneyAt(t, m.end, monies);
    if (got != null && got != f.matAmount) {
      f.principal = got;
      break;
    }
  }
  // The new term's first day: "opened ... on <date>", in one sentence.
  if (kind == DepositAdviceKind.opened || kind == DepositAdviceKind.renewed) {
    for (final m in _ci(
      r'\b(?:opened|renewed|rolled over|booked|placed|created)\b',
    ).allMatches(t)) {
      var w = t.substring(m.end, (m.end + 90).clamp(0, t.length));
      // Dots that end no sentence: "p.a.", "Rs.", "No.", a decimal point
      // or a date's dots. Only the sentence's end is found on the masked
      // copy; the date is read from the text itself.
      final masked = w.replaceAllMapped(
        _ci(
          r'(?<=\bp)\.(?=\s?a\b)|(?<=\bp\.\s?a)\.|'
          r'(?<=\b(?:rs|dhs?|inr|aed|usd|no|account|mr|ms))\.|\.(?=\d)',
        ),
        (_) => '\u00b7',
      );
      final end = RegExp(r'[.;!](?:\s|$)').firstMatch(masked);
      if (end != null) w = w.substring(0, end.start);
      final stop = _ci(r'\b(matur|due|till|until|up ?to)').firstMatch(w);
      if (stop != null) w = w.substring(0, stop.start);
      final d = _dateAfter(w, _ci(r'(?:^|\s)(?:on|from|with effect from)\s+'));
      if (d != null) {
        f.start = d;
        break;
      }
    }
  }
  return f;
}

/// The detector. Null for anything that is not a fixed deposit advice.
DepositAdvice? detectDepositAdvice({
  required String from,
  required String subject,
  required String body,
}) {
  // A no-break space is a space, in the forwarded headers too.
  final nb = RegExp('[\u00a0\u2007\u202f]');
  // A text message's short label words are written out once, and its
  // run-together fields read by where their labels stand (#758).
  final body0 = plainChatText(body.replaceAll(nb, ' '));
  // An app's notification digest (#760): its items are split first, and
  // only the one that names the deposit is read, as the one-line alert it
  // is. A figure or number in another item ("You received ₹250", "card
  // ending 4417") is never the deposit's.
  final digestItem = _digestNotification(body0);
  final body1 = digestItem?.$2 ?? body0;
  final smsBody = _smsShaped(body1) ? body1 : null;
  final mail = _unwrap(
    from.replaceAll(nb, ' '),
    plainChatText(subject.replaceAll(nb, ' ')),
    smsBody == null
        ? body1
        : _smsLabelLines(_smsLabelWords(body1.replaceAll(RegExp(r'\s+'), ' '))),
  );
  final subj = mail.subject.replaceAll(_ci(r'^\s*(fwd?|fw|re)\s*:\s*'), '');
  final (ownBody, extraLines) = _extraSources(mail.body);
  final all = _lines(ownBody);
  // Alt text and attachment names come after the mail's own lines, so a
  // fact the text prints wins over the same fact in a picture or file name.
  var lines = [
    for (final l in all) ?_dropFooter(l),
    for (final l in extraLines) ?_dropFooter(l),
  ];
  // A subject-only advice ("Deposit closed prematurely. 27805999045110
  // Rs.554,000.00 maturing 29-May-2027") with a body of greetings: the
  // subject is read as the advice's one line.
  final subjectOnly =
      _monies(lines.join('\n')).isEmpty && _monies(subj).isNotEmpty;
  if (subjectOnly) lines = [subj, ...lines];
  // An out-of-office auto reply that quotes a deposit's number, and a
  // one-time code mail ("OTP for booking your fixed deposit is 445566"),
  // are no advice (#692).
  if (isAutoReplyMail(subj, all) ||
      isAutoReplyMail(subject, const []) ||
      isOneTimeCodeMail(subj, all)) {
    return null;
  }
  final text = lines.join('\n');
  final both = '$subj\n$text';
  // What decides the kind: the mail without its conditional and disclaimer
  // sentences ("Premature payment is subject to the rules of the bank").
  final decide = _withoutConditionals(both);

  // "Advance maturity intimation. 7676985168902415 INR 3,37,099.00 @ 7.2%":
  // a listed bank's own notice names no deposit word.
  // A bank's own chat or text sender counts as its domain does (#752): a
  // WhatsApp business name or an SMS sender ID the bank list knows.
  final senderDomain = _domainOf(mail.from);
  final listedSender =
      depositBankForDomain(senderDomain) != null ||
      (senderDomain.isEmpty &&
          (depositBankForSmsHeader(mail.from) != null ||
              depositBankForSenderId(mail.from) != null ||
              depositBankForName(
                    mail.from
                        .split('<')
                        .first
                        .replaceAll(RegExp('[✓✔"]'), '')
                        .trim(),
                  ) !=
                  null));
  // A deposit named only in a disclaimer ("Premature withdrawal of the
  // deposit is subject to penalty" under a savings account welcome) makes
  // no deposit advice.
  // "We have opened your NRI account/deposit XXXX0000": the bank says the
  // same of a savings account, so "account/deposit" names no deposit by
  // itself (#692). The mail is read only when other words name a deposit
  // kind (TD, TDR, FD, term deposit, an NRE, NRO or FCNR deposit) or say
  // what only a term deposit does (rolls over, matures).
  final depositWordText = _ambiguousDepositRe.hasMatch(decide)
      ? decide.replaceAll(_ambiguousDepositRe, ' account ')
      : decide;
  final termOnly =
      depositWordText != decide &&
      _ci(r'\broll(ed|s)?[ \-]?over\b|\bmatur').hasMatch(depositWordText);
  if (!_depositWordRe.hasMatch(depositWordText) &&
      !termOnly &&
      !(listedSender && _advanceIntimationRe.hasMatch(both))) {
    return null;
  }
  // A company deposit's "Your FD matures soon - renew & earn more" (#761):
  // a renewal pitch in the subject over the user's own deposit (its
  // number, amount and maturity date in a field block) and the bank's word
  // that the deposit is about to mature is its maturity notice, never an
  // offer. Without that field block the subject still reads as an offer.
  final ownDepositReminder =
      _ci(
        r'\bmatur(es|ing) (soon|shortly)\b|\bdue for (maturity|renewal)\b|'
        r'\b(is|are) about to mature\b',
      ).hasMatch(subj) &&
      _dueForMaturityRe.hasMatch(decide) &&
      _proceedsToAccountRe.hasMatch(decide) &&
      _pairs(lines).map.keys
          .toSet()
          .containsAll(const {_F.number, _F.principal, _F.maturity});
  if (!ownDepositReminder &&
      _rejectSubjectRe.hasMatch(subj.replaceAll(_payoutProductRe, ''))) {
    return null;
  }
  // PPF, NSC, KVP, Sukanya, senior citizens' savings, a recurring deposit
  // or a savings account: never a fixed deposit, even with "deposit" in it.
  if (_notFixedDepositRe.hasMatch(both) && !_fixedWordRe.hasMatch(both)) {
    return null;
  }
  // An advance notice that the deposit will renew by itself: it is about
  // to mature, nothing has renewed yet, and it is no booking, closure or
  // payout.
  // A notice that the deposit will mature and be closed (#745): a maturity
  // notice, read as matured.
  // A bank's pre-maturity payout notice (#749): "your deposit with ... is
  // due for maturity", its field block (number, principal, rate, maturity
  // date and value) and "The proceeds will be credited to your linked
  // account on the maturity date". Read as matured, like a notice that the
  // deposit will be closed. Only a notice that prints the deposit's
  // labelled principal counts: a one-line reminder that the maturity value
  // "will be credited" stays out (#696).
  final creditNotice =
      _dueForMaturityRe.hasMatch(decide) &&
      _proceedsToAccountRe.hasMatch(decide) &&
      !_doneOpenRe.hasMatch(decide) &&
      !_selfRenewRe.hasMatch(decide) &&
      !_renewedPastRe.hasMatch(decide) &&
      !_closedEarlyRe.hasMatch(decide) &&
      _pairs(lines).map[_F.principal] != null;
  // A one-line pre-maturity notice (#761): "FD XX3085 for Rs.200000.00
  // matures on 03-Apr-2027. Proceeds will be credited to your SB a/c. To
  // renew, use the app." The deposit, its amount and its day, and the
  // bank's word that it will be paid out: read as matured, like the
  // longer payout notice.
  final shortCreditNotice =
      _ci(r'\b(FD|TD|S?TDR|deposit)\b(?:[^.\n]|\.(?=\d)){0,60}?\bmatures on\b')
          .hasMatch(decide) &&
      _proceedsToAccountRe.hasMatch(decide) &&
      _monies(text).isNotEmpty &&
      !_openedRe.hasMatch(both) &&
      !_doneOpenRe.hasMatch(decide) &&
      !_selfRenewRe.hasMatch(decide) &&
      !_renewedPastRe.hasMatch(decide) &&
      !_closedEarlyRe.hasMatch(decide) &&
      !_maturedPastRe.hasMatch(decide);
  final payoutNotice =
      creditNotice ||
      shortCreditNotice ||
      (_willMatureRe.hasMatch(decide) &&
          _closeOnMaturityRe.hasMatch(decide) &&
          !_doneOpenRe.hasMatch(decide) &&
          !_selfRenewRe.hasMatch(decide) &&
          !_closedEarlyRe.hasMatch(decide));
  // The kind as one scored decision over what the words state (#760):
  // "due for maturity" with a renewal instruction to change is the bank's
  // advance notice; "maturity proceeds ... credited" is a payout; a past
  // "renewed" is a renewal even with no start date.
  final vote = depositKindVote(both);
  final voteNotice =
      vote.call == DepositKindCall.renewalNotice &&
      !_bookedRe.hasMatch(both) &&
      !_closedRe.hasMatch(decide) &&
      !_openedOrRenewedRe.hasMatch(both);
  final notice =
      voteNotice ||
      ((_selfRenewRe.hasMatch(both) &&
                  (_upcomingRe.hasMatch(both) ||
                      _autoRenewNoticeRe.hasMatch(both))) ||
              _advanceIntimationRe.hasMatch(both)) &&
          !_renewedPastRe.hasMatch(both) &&
          // "If we don't hear from you, it will be rolled over": a renewal by
          // default is still the bank's notice, unless the subject itself calls
          // the mail a reminder ("maturing soon"). A reminder subject over the
          // deposit's labelled field block (number, amount, rate, dates) that
          // asks for nothing is the bank's advance notice all the same (#752):
          // "maturing soon and will be renewed automatically ... unless you
          // instruct us otherwise" over "TD Account No / Investment Amount /
          // Interest Rate / Due Date".
          !(_conditionalRenewRe.hasMatch(both) &&
              _reminderSubjectRe.hasMatch(subj) &&
              (_askInstructionRe.hasMatch(both) ||
                  !_automaticRenewRe.hasMatch(both) ||
                  _pairs(lines).map.length < 3)) &&
          !_bookedRe.hasMatch(both) &&
          !_closedEarlyRe.hasMatch(decide) &&
          !_closedRe.hasMatch(decide) &&
          !_maturedPastRe.hasMatch(both) &&
          !_openedOrRenewedRe.hasMatch(both);
  // A payout notice's own invitation to renew instead (#761): "Renew now
  // and get an additional 0.25%" beside "If no renewal instruction is
  // received, the maturity amount will be paid to your registered bank
  // account". Only a notice that prints the deposit's own field block
  // with its maturity date (its number, amount and day) counts; a
  // reminder that only asks to renew, or a payout line beside a pitch with
  // no maturity date, stays out.
  final renewPitchOk =
      payoutNotice &&
      _pairs(lines).map.keys
          .toSet()
          .containsAll(const {_F.number, _F.principal, _F.maturity});
  if (_rejectBodyRe.hasMatch(
    notice || payoutNotice
        ? both
              .replaceAll(_maturingWordsRe, ' ')
              .replaceAll(renewPitchOk ? _ci(r'\brenew now\b') : _never, ' ')
        : both,
  )) {
    return null;
  }
  final autoRenewNotice =
      _autoRenewRe.hasMatch(text) && _autoRenewNoticeRe.hasMatch(both);
  if (_reminderSubjectRe.hasMatch(subj) &&
      !autoRenewNotice &&
      !notice &&
      !payoutNotice) {
    return null;
  }

  final uncertain = !notice && _openedOrRenewedRe.hasMatch(both);
  // A tax saver deposit's lock-in ("premature withdrawal not allowed") is a
  // rule of the deposit, never a closure.
  // A standing instruction line ("Maturity instruction: Auto renewal of
  // principal only") says what will happen later, not what happened.
  final kindText = _withoutConditionals(
    [
      subj,
      for (final l in lines)
        if (_split(l) case final p? when _fieldOf(p.$1) == _F.payout) '' else l,
    ].join('\n').replaceAll(_lockInRe, ' ').replaceAll(_notDoneRe, ' '),
  );
  final kind = notice
      ? DepositAdviceKind.renewed
      : payoutNotice
      ? DepositAdviceKind.matured
      : uncertain
      ? DepositAdviceKind.opened
      : _closedEarlyRe.hasMatch(kindText) ||
            (_closedRe.hasMatch(kindText) &&
                !_reachedMaturityRe.hasMatch(kindText))
      ? DepositAdviceKind.closed
      : _renewedRe.hasMatch(
          kindText.replaceAll(_ci(r'will be (auto(matically)? )?renewed'), ''),
        )
      ? DepositAdviceKind.renewed
      // "Maturity Proceeds" as a label of a booking advice is the amount due
      // later: a confirmed booking with nothing paid out is an opening.
      : _maturedRe.hasMatch(decide) &&
            (_maturedPastRe.hasMatch(decide) || !_bookedRe.hasMatch(both))
      ? DepositAdviceKind.matured
      : _openedRe.hasMatch(both)
      ? DepositAdviceKind.opened
      : autoRenewNotice
      ? DepositAdviceKind.renewed
      : _acknowledgedRe.hasMatch(both)
      ? DepositAdviceKind.opened
      : switch (vote.call) {
          DepositKindCall.renewed => DepositAdviceKind.renewed,
          DepositKindCall.matured => DepositAdviceKind.matured,
          _ => null,
        };
  if (kind == null) return null;
  // "Your Fixed Deposit request is received ... will be booked once the
  // funds are realised" (#696): a request, no deposit yet.
  if (kind == DepositAdviceKind.opened &&
      _pendingBookingRe.hasMatch(decide) &&
      !_bookedRe.hasMatch(decide.replaceAll(_pendingBookingRe, ' '))) {
    return null;
  }
  final acknowledgedOnly =
      kind == DepositAdviceKind.opened &&
      !_openedRe.hasMatch(both) &&
      !uncertain;
  // "Maturity proceeds will be credited on ..." is a reminder: a matured
  // advice says it has happened.
  final votedMatured =
      vote.fired.contains('matured_past') ||
      vote.fired.contains('proceeds_credited');
  if (kind == DepositAdviceKind.matured &&
      !payoutNotice &&
      !votedMatured &&
      !_maturedPastRe.hasMatch(both)) {
    return null;
  }
  final paidOut =
      kind == DepositAdviceKind.matured || kind == DepositAdviceKind.closed;

  var (bank, country) = _sender(mail.from, all);
  // A digest item's own sign-off or sender names the bank (#760), over the
  // app that sent the digest.
  if (digestItem != null) {
    final b = _digestItemBank(digestItem.$1, digestItem.$2);
    if (b != null) {
      bank = b.name;
      if (b.country.isNotEmpty) country = b.country;
    }
  }
  // A deposit booked through a fintech platform (#749): "booked with our
  // partner bank Unity Small Finance Bank", "The deposit sits in your name
  // at AU Small Finance Bank; Groww is only the platform". The bank that
  // holds the deposit is the partner, never the app that sent the mail.
  if (!listedSender) {
    final partner = _partnerBankRe.firstMatch(text);
    final name = partner == null ? null : (partner[1] ?? partner[2])!.trim();
    if (name != null) {
      final named = depositBankForName(name) ?? depositBankInText(name);
      if (named != null) {
        bank = named.name;
        if (named.country.isNotEmpty) country = named.country;
      } else if (bank.isEmpty || depositBankForName(bank) == null) {
        // A partner the bank list doesn't know: its own name, over the
        // app's or a guess from the sender.
        bank = name;
      }
    }
  }
  final pr = _pairs(lines, notice: notice, paidOut: paidOut);
  final p = pr.map;

  // Principal and the maturity / payout figure: labels first, then prose.
  _Money? principal = p[_F.principal] == null
      ? null
      : _moneyIn(p[_F.principal]!);
  _Money? matAmount = p[_F.matAmount] == null
      ? null
      : _moneyIn(p[_F.matAmount]!);
  // An app's booking card prints the amount on a short line of its own,
  // with its rate or term right after it ("₹50,000 at 7.4% p.a.", "AED
  // 25,000 for 6 months", #745): the amount placed.
  if (principal == null && !paidOut) {
    final cardRe = _ci(
      r'^\s*(at|@)\s*\d{1,2}(\.\d{1,3})?\s*%|'
      r'^\s*for\s+\d{1,3}\s*(years?|yrs?|months?|days?)\b',
    );
    for (var i = 0; i < lines.length && principal == null; i++) {
      if (pr.used.contains(i) || lines[i].length > 40) continue;
      final ms = _monies(lines[i]);
      if (ms.length != 1 || lines[i].substring(0, ms[0].start).trim() != '') {
        continue;
      }
      if (ms[0].currency == null) continue;
      if (cardRe.hasMatch(lines[i].substring(ms[0].end))) principal = ms[0];
    }
  }
  // An app's activity digest (#745): one dated line per event ("3 Nov
  // Your FD ••8738 matured on 3 Nov 2026: AED 513,382.25 moved to your
  // savings account" among "4 Nov UPI payment of AED 580.00"): only the
  // lines about the deposit are read for its money.
  final digestLineRe = _ci(
    r'^\d{1,2}\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)'
    r'[a-z]*\.?\s+\S',
  );
  final digest = lines.where(digestLineRe.hasMatch).length >= 3;
  bool offDigest(String l) =>
      digest && digestLineRe.hasMatch(l) && !_fixedWordRe.hasMatch(l);
  final proseAt = [
    for (var i = 0; i < lines.length; i++)
      if (!pr.used.contains(i) && lines[i].length > 30 && !offDigest(lines[i]))
        i,
  ];
  final prose = [for (final i in proseAt) lines[i]];
  for (final i in proseAt) {
    final l = lines[i];
    final claims = pr.claimed[i] ?? const <(int, int)>[];
    final numeric = _monies(l);
    // "a sum of Rupees Seven Lakh Fifty Thousand only": in words only.
    for (final m in numeric.isEmpty ? _wordMonies(l) : numeric) {
      if (claims.any((c) => m.start < c.$2 && m.end > c.$1)) continue;
      final before = l.substring(0, m.start);
      // "AED 227,319.29 (principal AED 224,000.00 plus interest) has been
      // credited": an aside in brackets doesn't part the amount from its
      // verb.
      final after = l
          .substring(m.end)
          .replaceFirst(RegExp(r'^\s*\([^()\n]{0,80}\)'), '');
      if (_notPrincipalRe.hasMatch(before)) continue;
      final isMat =
          _matAmountCtxRe.hasMatch(before) ||
          (paidOut && _creditedAfterRe.hasMatch(after));
      if (isMat) {
        matAmount ??= m;
      } else {
        principal ??= m;
      }
    }
  }
  // A text message read by where its labels stand (#758): "Maturity dt
  // 13.06.2028. Amt Rs. 2,69,151.83" is the maturity amount, never the
  // principal; "renewed for Rs 2,50,000" is the amount placed.
  final sms = smsBody == null ? null : _smsFields(smsBody, kind);
  var smsMatBound = false;
  if (sms != null) {
    final sm = sms.matAmount;
    if (sm != null) {
      if (principal != null && principal.minor == sm.minor) principal = null;
      if (matAmount == null || matAmount.minor != sm.minor) matAmount = sm;
      smsMatBound = true;
    }
    final sp = sms.principal;
    if (sp != null && principal == null) principal = sp;
  }
  // No principal: a maturity or closure notice that shows only the payout
  // ("the maturity proceeds of AED 535,000.00 have been credited"), or a
  // one-line advice that shows no money at all ("the advice for deposit
  // XXXX6397 opened today"). Both still need the deposit's number (checked
  // below), and neither can become a holding by itself
  // (depositMetaFromAdvice needs a principal).
  // A new term's amount due at maturity is never below the amount placed:
  // the two figures were read the wrong way round.
  if (!paidOut &&
      principal != null &&
      matAmount != null &&
      principal.minor > matAmount.minor &&
      (principal.currency == null ||
          matAmount.currency == null ||
          principal.currency == matAmount.currency)) {
    // Only a pair a term's interest can explain is swapped. A figure under
    // half the other is the interest or profit alone, not an amount placed
    // or due: when unsure, the maturity amount stays empty.
    if (matAmount.minor * 2 >= principal.minor) {
      final t = principal;
      principal = matAmount;
      matAmount = t;
    } else {
      matAmount = null;
    }
  }
  if (principal == null) {
    final payoutOnly = paidOut && matAmount != null;
    // A one-line closure alert names the deposit and nothing paid ("TD A/C
    // XXXX0000 closed. Proceeds paid by banker's cheque", #692): it can
    // only close a deposit already saved under that number.
    // A loan, overdraft or lien against the deposit closed is not the
    // deposit closed.
    final noMoney =
        (!paidOut ||
            (kind == DepositAdviceKind.closed &&
                !_ci(
                  r'\b(loans?|overdraft|OD|lien|credit (facility|limit)|'
                  r'demand loan)\b',
                ).hasMatch(both))) &&
        matAmount == null &&
        _monies(text).isEmpty;
    // An advance renewal notice that prints only what will be paid at
    // maturity ("will mature on 04-12-2026 with maturity value
    // Rs.4,85,633.00 and will be auto renewed"): read for its dates and
    // number; it changes no holding (see mail_wealth.dart).
    final noticeOnly = notice && matAmount != null;
    // An opening advice whose field block prints the amount due at
    // maturity but not the amount placed (#758): "Account Number /
    // Rate of Interest / Tenure / Maturity Amount" under "Your Fixed
    // Deposit has been created". Still an opening, its amount left empty
    // (it can't add a holding by itself). A text message whose maturity
    // amount was bound by its label (see [_smsFields]) counts too.
    final openingNoAmount =
        !paidOut &&
        matAmount != null &&
        !uncertain &&
        (kind == DepositAdviceKind.opened ||
            kind == DepositAdviceKind.renewed) &&
        (smsMatBound ||
            // A renewal advice's field block with the new term's maturity
            // amount but not the amount placed (#760): "Contract Number /
            // New rate of interest / Period / Maturity Date / Maturity
            // amount" under "your Fixed Deposit Receipt has been renewed".
            ((kind == DepositAdviceKind.opened ||
                    (kind == DepositAdviceKind.renewed &&
                        vote.fired.contains('renewed_past'))) &&
                p[_F.matAmount] != null &&
                p.length >= 4));
    // A maturity advice that prints no money at all (#760): "Your Wakala
    // Deposit has matured on 22 Nov, 2026 and the proceeds have been
    // credited" over the deposit's number and dates. It can only close a
    // deposit already saved under that number (checked below).
    final maturedNoMoney =
        kind == DepositAdviceKind.matured &&
        votedMatured &&
        matAmount == null &&
        _monies(text).isEmpty;
    if (!payoutOnly &&
        !noMoney &&
        !noticeOnly &&
        !openingNoAmount &&
        !maturedNoMoney) {
      return null;
    }
  }

  // Rate: the labelled one, else in the advice's own sentences. A deposit
  // rate is between 0.1% and 20% a year; anything else is no such rate.
  var rate = p[_F.rate] == null ? null : _rate(p[_F.rate]!);
  if (rate != null && (rate < 10 || rate > 2000)) rate = null;
  if (rate == null) {
    for (final l in prose) {
      rate = _proseRate(l);
      if (rate != null && (rate < 10 || rate > 2000)) rate = null;
      if (rate != null) break;
    }
  }
  // An app's booking card prints the rate on a short line of its own
  // ("Growing at 8.10% p.a.", #741): a line no label claimed.
  if (rate == null) {
    for (var i = 0; i < lines.length && rate == null; i++) {
      if (pr.used.contains(i) || lines[i].length > 30) continue;
      final r = _proseRate(lines[i]);
      if (r != null && r >= 10 && r <= 2000) rate = r;
    }
  }

  CalDate? start = p[_F.start] == null ? null : _date(p[_F.start]!);
  CalDate? maturity = p[_F.maturity] == null ? null : _date(p[_F.maturity]!);
  final labelledStart = start != null, labelledMaturity = maturity != null;
  // A matured advice: the day it matured is its maturity date.
  final matCue = _ci(
    r'(mature|matured|maturing|matures)\s+on\s+|\bmatures\s+|'
    // "has matured today, 10 December 2026", "matures today (07-12-2026)".
    r'\b(matured|matures|maturing|mature)\s+(today|yesterday|this morning)'
    r'\s*[,(\-–:]?\s*(i\.e\.?,?\s*|that is,?\s*|on\s+)?|'
    r'reached maturity on\s+|'
    r'maturity date\s*(?:is|of|:)?\s*|\btill\s+|\buntil\s+|\bdue on\s+|'
    // A one-line alert (#696): "maturity on 17-01-28", "Maturity
    // 19-12-29", "MD 01-DEC-29" (a date must follow right away).
    // Never "closed before maturity on 01-12-2026" (the day it closed).
    r'(?<!\b(before|prior to|ahead of|premature|early) )'
    r'(\bmaturity\s+on\s+|\bmaturity\s*[:\-]?\s*(?=\d))|'
    r'\bMD\s*[:\-]?\s*(?=\d)|'
    r'\bmaturing\s+|\bdue for (maturity|renewal) on\s+|'
    // SBI: "renewed on 21/12/2026 for Rs.1,01,938.65 @ 7.15% upto
    // 09/03/2028" (a date must follow right away, see [_dateAfter]).
    r'\bup ?to\s+|'
    // "paid along with the principal on maturity, that is on 15/03/2028".
    r'\bon maturity,?\s+(that is|i\.e\.?|viz\.?)?,?\s*(on\s+)?|'
    // A bilingual alert's own word for maturity (#741): Hindi
    // "परिपक्वता तिथि", Malayalam "കാലാവധി", Arabic "تاريخ الاستحقاق".
    r'परिपक्वता(\s*(तिथि|तारीख|दिनांक))?\s*[:\-]?\s*|'
    r'കാലാവധി\s*[:\-]?\s*|(تاريخ\s+)?الاستحقاق\s*[:\-]?\s*',
  );
  final startCue = _ci(
    // "Auto sweep FD XX0600 ... created from your Savings A/c on
    // 20/12/2026", never "opened ... maturing on" (tried first, so "created
    // from" doesn't hide the date further on).
    // "FD A/c XX9398 opened for Rs.45,000.00 on 26-11-2026": a decimal
    // point inside an amount is no end of the sentence.
    // "FD of Rs.1,30,000.00 booked in A/c No. XXXX2483 on 02-12-26": an
    // abbreviation's dot is no end either (#696).
    r'\b(created|opened|booked|placed)\b(?:(?!matur|due|till|until|upto)'
    // "opened for Rs. 3,20,000.00 on 08/12/2026": nor is the dot of a
    // currency's short form (#715).
    // "created in a/c ...4538 on 21-Dec-2026": nor are a mask's dots.
    // "opened for Rs.1,50,000.00 @8.75% p.a. on 12-Nov-2026" (#749): nor
    // are the dots of "p.a.".
    r'(?:[^\n.]|\.(?=[.\d])|(?<=\b(?:no|a/c|acc?t?|rs|inr|aed|dhs?))\.|'
    r'(?<=\bp)\.(?=\s?a\b)|(?<=\bp\.\s?a)\.)){0,40}?'
    r'\bon\s+|'
    // "We thank you for placing a term deposit of INR 100000.00/- with our
    // Thane branch on 18 November 2026".
    r'\b(placing|booking|opening)\s+(a|an|the|your)\s+(new\s+)?'
    r'((fixed|term|time)\s+)?(deposit|FD|TD)\b(?!\s+request)'
    r'(?:(?!matur|due|till|until|upto)(?:[^\n.]|\.(?=\d)|'
    r'(?<=\b(?:no|a/c|acc?t?|rs|inr|aed|dhs?))\.)){0,60}?\bon\s+|'
    r'(booked|opened|created|placed|renewed|starting|effective|invested|'
    r'rolled over|accepted|received|issued)\s+(successfully\s+)?'
    r'(with effect\s+)?(on|from)\s+|'
    r'\bwith effect from\s+|\bw\.\s?e\.\s?f\.?\s*|'
    // "for 12 months at 4.5% p.a., starting 28-Nov-2026 and maturing on".
    // "Started 3 Sep 2026" on an app's booking card (#741).
    r'\b(starting|started|commencing|beginning)\s+(on\s+)?|'
    r'\bfrom\s+|\bvalue date\s*(?:is|of|:)?\s*|'
    // "Start Date 02-Nov-2024" in a text message (#760; "Start dt" is
    // written out first).
    r'\bstart date\s*(?:is|of|:|-)?\s*',
  );
  // A renewal names the day the old term matured and the new term's end:
  // "matured on 13-12-2026 is renewed ... till 13/12/2027" (#696). The
  // renewed deposit's maturity is the one after "till" or "next maturity".
  if (kind == DepositAdviceKind.renewed && !notice) {
    final tillCue = _ci(
      r'\b(till|until|up ?to)\s+|'
      r'\b(next|new|revised|renewed) maturity( date)?\s*(?:is|of|on|:)?\s*',
    );
    final maturedCue = _ci(r'\bmatured\s+(on\s+)?');
    CalDate? till, old;
    for (final l in prose.isEmpty ? lines : prose) {
      till ??= _dateAfter(l, tillCue);
      old ??= _dateAfter(l, maturedCue);
    }
    // Only the day the old term matured gives way, and only to a later
    // day.
    if (till != null &&
        (maturity == null || (old != null && maturity == old)) &&
        (old == null || till > old)) {
      maturity = till;
    }
  }
  for (final l in prose.isEmpty ? lines : prose) {
    start ??= _dateAfter(l, startCue);
    maturity ??= _dateAfter(l, matCue);
  }
  // A sentence split over two paragraphs ("... has been opened for Rs.
  // 3,20,000.00" then "on 08/12/2026 at 7.75% ..."): the second goes on
  // from the first when it starts with a lower case "on" (#715).
  if (start == null) {
    final src = prose.isEmpty ? lines : prose;
    for (var i = 0; i + 1 < src.length && start == null; i++) {
      if (!RegExp(r'^on\s+\d').hasMatch(src[i + 1])) continue;
      start = _dateAfter('${src[i]} ${src[i + 1]}', startCue);
    }
  }
  // "TDR A/c XXXX2657 credited with INR 5,40,000.00 on 13-12-2026": the
  // day a new deposit was credited is the day it was opened (#696).
  if (start == null && kind == DepositAdviceKind.opened) {
    final creditedCue = _ci(
      r'\bcredited with\b(?:(?!matur|due|till|until|upto)'
      r'(?:[^\n.]|\.(?=\d))){0,40}?\bon\s+',
    );
    for (final l in prose.isEmpty ? lines : prose) {
      start ??= _dateAfter(l, creditedCue);
    }
  }
  // "FD no. ...9660 matured. Rs 26,796.48 (maturity proceeds) credited to
  // a/c ...6881 on 22-Nov-2026": a matured advice that names no maturity
  // date was paid out the day it matured.
  if (maturity == null && kind == DepositAdviceKind.matured) {
    final paidCue = _ci(
      r'\b(credited|paid|transferred)\b(?:(?!before|prior|early|prematur)'
      r'(?:[^\n.]|\.(?=[.\d]))){0,40}?\bon\s+',
    );
    for (final l in prose.isEmpty ? lines : prose) {
      maturity ??= _dateAfter(l, paidCue);
    }
  }
  // The subject is a source too, below the body ("FD XXXX1234 renewed till
  // 12-Dec-2027").
  if (!subjectOnly) {
    for (final (f, v, _, _) in _inlineLabels(subj, notice: notice)) {
      if (f == _F.start) start ??= _date(v);
      if (f == _F.maturity) maturity ??= _date(v);
      if (f == _F.rate && rate == null) {
        final r = _rate(v);
        if (r != null && r >= 10 && r <= 2000) rate = r;
      }
    }
    start ??= _dateAfter(subj, startCue);
    maturity ??= _dateAfter(subj, matCue);
    if (rate == null) {
      final r = _proseRate(subj);
      if (r != null && r >= 10 && r <= 2000) rate = r;
    }
  }

  // A text message's dates by where their labels stand (#758).
  // A maturity date bound to its own label wins over one a sentence's cue
  // found ("matured on 21 Nov 2026 and has been rolled over ... Maturity
  // dt 21 Feb 2027": the old term's end, then the new one's).
  if (sms != null) {
    start ??= sms.start;
    if (sms.maturity != null && !labelledMaturity) maturity = sms.maturity;
  }

  // An opening advice's field table with a bare "Date : 22/12/2026" next to
  // its "Maturity date": the day the deposit was opened. Only a line among
  // the labelled fields, and only a date before the maturity.
  if (start == null &&
      maturity != null &&
      kind == DepositAdviceKind.opened &&
      !uncertain) {
    for (var i = 0; i < lines.length && start == null; i++) {
      final sp = _split(lines[i]);
      if (sp == null || _normLabel(sp.$1) != 'date') continue;
      final near = [
        for (var j = i - 2; j <= i + 2; j++)
          if (j != i && j >= 0 && j < lines.length) lines[j],
      ].where(_isFieldLine).length;
      final d = _date(sp.$2);
      if (near >= 2 && d != null && maturity > d) start = d;
    }
  }

  // The facts must agree with each other: a deposit matures after it
  // starts. A date read from a sentence gives way to a labelled one.
  if (start != null && maturity != null && !(maturity > start)) {
    if (!labelledStart) {
      start = null;
    } else if (!labelledMaturity) {
      maturity = null;
    }
  }

  (int?, int?)? tenure = p[_F.tenure] == null ? null : _tenure(p[_F.tenure]!);
  if (tenure == null) {
    for (final l in prose) {
      final m = _ci(
        r'\b(?:for|tenure(?: of)?|period of|term of)\s+'
        r'((?:\d+\s*(?:years?|yrs?|months?|mths?|days?|[ymd])\b\s*)+)',
      ).firstMatch(l);
      if (m != null) {
        tenure = _tenure(m[1]!);
        break;
      }
    }
  }

  // Deposit number: the labelled one, else the deposit's own number in the
  // advice's sentences, else the subject; never the account it was funded
  // from or paid out to.
  String? last4 = p[_F.number] == null ? null : _last4(p[_F.number]!);
  // "Deposit no.", "TD A/C", "FD A/C NO", "Term Deposit Account No.",
  // "Deposit Confirmation" (an attachment name), "Account No.": the words
  // right before the deposit's own number.
  final numberCue = _ci(
    r'(?:(deposit|\bFD|\bTD|(?:\be-?)?S?TDR|FDR|receipt|confirmation|certificate|'
    // An Islamic term investment's own number (#696).
    r'(?<=\bterm )investment|(?<=\bmudaraba )investment|'
    r'(?<=\bmudarabah )investment|(?<=\bwakala )investment)\b'
    r'(?:\s+(?:account|a/c|ac))?|(?:account|a/?c|contract|deal)\.? ?(?=no\b|number\b|#)|'
    r'reference)\.?\s*(?:no\.?|number|num|#)?\s*[:#.\-]?\s*'
    r'(?:is\s+)?\(?',
  );
  String? fromText(String l) {
    final own = l.replaceAll(_otherAccountRe, ' ');
    final mask = _maskRe.firstMatch(own);
    if (mask != null) return mask[1] ?? mask[2];
    for (final m in numberCue.allMatches(own)) {
      // "Fixed Deposit (Quarterly Interest Payout) 5614/01372135".
      // "Time Deposit (5 Year TD) account 2278703539 has been opened"
      // (#741): the scheme's term in brackets, then the word "account".
      final rest = own
          .substring(m.end)
          .replaceFirst(RegExp(r'^\s*\(?[^()\d]{1,40}\)\s*'), '')
          .replaceFirst(
            _ci(
              r'^\s*\(?\s*\d{1,2}[ \-]*(years?|yrs?|months?|days?)\b[^()\d]{0,20}'
              r'\)\s*((account|a/c)\b\.?\s*(no\b\.?|number)?\s*[:#.\-]?\s*)?',
            ),
            '',
          );
      // "TD A/c *0150 is rolled over" (#745): one mask mark before the
      // last four digits, right after the deposit's own words.
      final oneMark = RegExp(r'^[*xX•]\s?(\d{4})(?![\d,.%/])').firstMatch(rest);
      if (oneMark != null) return oneMark[1];
      final n = RegExp(r'^\(?\s*(\d[\d\-/ ]{4,24}\d)').firstMatch(rest);
      if (n != null) {
        final got = _lastFourOfFull(n[1]!);
        if (got != null) return got;
      }
      // A company deposit's number with a branch prefix: "deposit no.
      // MDU89629074", "Deposit No: CHN68339545".
      // "Receipt no. SFL-88231945" (#741): a dash after the prefix.
      final alnum = RegExp(r'^\(?\s*[A-Z]{1,5}-?(\d{6,20})\b').firstMatch(rest);
      if (alnum != null) {
        final d = alnum[1]!;
        return d.substring(d.length - 4);
      }
      // "FD 8694 booked", "Deposit 9487 of Rs. 2,50,000.00": a deposit
      // known by its last four digits alone.
      if (m[1] != null) {
        final four = _ci(
          r'^(\d{4})(?![\d,.%/\-])(?=\s*(booked|opened|placed|of\b|for\b|'
          r'matur|renew|rolled|closed|has\b|is\b|was\b|:|\||-\s))',
        ).firstMatch(rest);
        if (four != null) return four[1];
      }
    }
    // "has been opened (0754217873360576)": a bare number in brackets.
    final br = RegExp(r'\((\d[\d\- ]{4,24}\d)\)').firstMatch(own);
    if (br != null) return _lastFourOfFull(br[1]!);
    return null;
  }

  if (last4 == null) {
    for (var i = 0; i < lines.length && last4 == null; i++) {
      if (pr.used.contains(i)) continue;
      last4 = fromText(lines[i]);
    }
  }
  // A text message's run-together fields (#760): "Maturity proceeds Rs
  // 2,10,400.50 of deposit no 5012338841 credited ..." became a label line
  // whose value still names the deposit's own number.
  if (last4 == null && smsBody != null) {
    for (var i = 0; i < lines.length && last4 == null; i++) {
      if (pr.used.contains(i)) last4 = fromText(lines[i]);
    }
  }
  last4 ??= fromText(subj);
  // A forwarded advice: the subject the user kept may name it too.
  final outerSubj = subject.replaceAll(_ci(r'^\s*((fwd?|fw|re)\s*:\s*)+'), '');
  if (outerSubj != subj) last4 ??= fromText(outerSubj);
  // A subject-only advice prints the deposit's bare number.
  if (last4 == null && subjectOnly) {
    final n = RegExp(r'(?<![\d.,])\d{9,20}(?![\d.,]*\d)').firstMatch(subj);
    if (n != null) last4 = n[0]!.substring(n[0]!.length - 4);
  }

  final closedOn = p[_F.closedOn] == null ? null : _date(p[_F.closedOn]!);
  // A maturity payout that names no deposit number (#760): "Your
  // Corporate Fixed Deposit has matured on 27-DEC-2026 and the proceeds
  // have been credited", "maturity proceeds of 38,319.48 USD of your
  // deposit credited ... Start dt 02-Nov-2024". Still the bank's advice of
  // a deposit paid out, read when it names its bank, the amount paid and a
  // date of the deposit; it can't be matched to a saved deposit by number.
  final payoutAdvice =
      kind == DepositAdviceKind.matured &&
      votedMatured &&
      matAmount != null &&
      bank.isNotEmpty &&
      (maturity != null || start != null);
  if (principal == null && last4 == null && !payoutAdvice) return null;
  // An acknowledgement names a new deposit only with its term: a maturity
  // date or a tenure.
  if (acknowledgedOnly && maturity == null && tenure == null) return null;
  // A fintech app's notice that "your Federal Bank FD of ₹20,000 has been
  // withdrawn early" (#745) names no deposit number or date: the deposit
  // the user holds there, closed, by its bank and amount.
  // The bank must be one the mail names, never an app's own name.
  final appClosure =
      kind == DepositAdviceKind.closed &&
      principal != null &&
      bank.isNotEmpty &&
      depositBankInText(text)?.name == bank &&
      _ci(
        r'\byour\b[^\n.]{0,50}\b(FD|fixed deposit|term deposit|deposit)\b'
        r'(?:[^\n.]|\.(?=\d)){0,60}?\b(has been|was|is)\s+(successfully\s+)?'
        r'(withdrawn|closed|broken|encashed|redeemed|liquidated)\b',
      ).hasMatch(kindText);
  if (last4 == null &&
      start == null &&
      maturity == null &&
      closedOn == null &&
      !uncertain &&
      !appClosure) {
    return null;
  }

  // "Currency : USD" above a bare "Principal : 157,000.00": the labelled
  // currency, before the bank's home currency.
  String? labelledCurrency;
  for (final l in lines) {
    final sp = _split(l);
    if (sp == null ||
        !RegExp(r'^(deposit |fd |td |account )?(currency|ccy)( code)?$')
            .hasMatch(_normLabel(sp.$1))) {
      continue;
    }
    final c = _ci(r'^\s*(AED|INR|USD|EUR|GBP)\b').firstMatch(sp.$2);
    if (c != null) {
      labelledCurrency = c[1]!.toUpperCase();
      break;
    }
  }
  final currency =
      principal?.currency ??
      matAmount?.currency ??
      labelledCurrency ??
      (country == 'IN' ? 'INR' : (country == 'AE' ? 'AED' : null));
  if (currency == null) return null;
  // Rupees are only placed with Indian banks, dirhams with UAE banks.
  // A global bank's country stays what its mail says.
  // A dirham or rupee deposit at a global bank is held in that country too
  // (#752): only its other currencies say nothing of where.
  if (country.isEmpty && bank.isNotEmpty) {
    if (currency == 'INR') country = 'IN';
    if (currency == 'AED') country = 'AE';
  }
  // An Indian bank's UAE branch takes dirham deposits; an Indian branch
  // never does (FCNR deposits are in other currencies). The branch and its
  // currency win over the brand's home country (#696).
  if (country == 'IN' && currency == 'AED') country = 'AE';

  Compounding? comp;
  DepositPayout? payout;
  bool? autoRenew;
  final po = p[_F.payout]?.toLowerCase() ?? '';
  if (po.isNotEmpty) {
    if (po.contains('cumulative') || po.contains('reinvest')) {
      payout = DepositPayout.cumulative;
    } else if (po.contains('monthly')) {
      payout = DepositPayout.periodic;
      comp = Compounding.monthly;
    } else if (po.contains('quarterly')) {
      payout = DepositPayout.periodic;
      comp = Compounding.quarterly;
    }
    if (po.contains('renew')) autoRenew = true;
    if (po.contains('credit to')) autoRenew = false;
  }

  return DepositAdvice(
    kind: kind,
    bank: bank,
    country: country,
    currency: currency,
    principalMinor: principal?.minor ?? 0,
    rateBps: rate,
    startOn: start,
    maturesOn: maturity,
    tenureMonths: tenure?.$1,
    tenureDays: tenure?.$2,
    maturityAmountMinor: matAmount?.minor,
    last4: last4,
    compounding: comp,
    payout: payout,
    autoRenew: autoRenew,
    openedOrRenewed: uncertain,
    renewalNotice: notice,
  );
}
