/// Monthly close: statements, reconciliation, statement passwords and mail
/// connections.
library;

/// UAE institutions the backend can parse, by canonical key.
const institutions = <String, String>{
  'enbd': 'Emirates NBD',
  'adcb': 'ADCB',
  'fab': 'First Abu Dhabi Bank',
  'mashreq': 'Mashreq',
  'rakbank': 'RAKBANK',
  'dib': 'Dubai Islamic Bank',
  'adib': 'Abu Dhabi Islamic Bank',
  'hsbc': 'HSBC UAE',
  'citi': 'Citi UAE',
  'cbd': 'Commercial Bank of Dubai',
  'eib': 'Emirates Islamic',
  'liv': 'Liv',
  'sib': 'Sharjah Islamic Bank',
};

String institutionName(String? key) =>
    key == null ? 'Statement' : (institutions[key] ?? key);

/// How a bank builds the PDF password, shown while the user enters it. Only
/// banks whose statement email spells it out are listed; the rest get the
/// generic line. Examples use made-up numbers.
const _passwordHints = <String, String>{
  'fab':
      'Your birth year followed by the last 4 digits of your registered '
      'mobile number. For example, 1980 and a mobile ending 4567 make 19804567.',
  'sib': 'Your date of birth as ddmmyy. For example, 5 March 1980 is 050380.',
  'mashreq':
      'Your date of birth as ddmmyyyy. For example, 5 March 1980 is 05031980.',
  'enbd':
      'The first 4 letters of your name in lowercase, then your birth day and '
      'month as ddmm. For example, Sara with a 5 March birthday is sara0503.',
  'eib':
      'The first 4 letters of your name in lowercase, then your birth day and '
      'month as ddmm. For example, Sara with a 5 March birthday is sara0503.',
  'hsbc':
      'Your date of birth as ddmmyy followed by 6 digits: for a card '
      'statement the last 6 of the card number, for an account statement the '
      'middle 6 of the account number (001-123456-001 gives 123456).',
  'adcb':
      'Your ADCB Customer ID. If you do not know it, call ADCB on '
      '600 56 2626.',
};

String statementPasswordHint(String? institution) =>
    _passwordHints[institution] ??
    'The statement email usually says how the password is made, often from '
        'your date of birth, mobile number or card digits.';

enum ParseStatus {
  pending,
  parsed,
  failed,
  needsReview,
  skipped,
  needsPassword;

  static ParseStatus fromWire(String? s) => switch (s) {
    'parsed' => parsed,
    'failed' => failed,
    'needs_review' => needsReview,
    'skipped' => skipped,
    'needs_password' => needsPassword,
    _ => pending,
  };
}

enum ReconStatus {
  pending,
  matched,
  mismatch;

  static ReconStatus fromWire(String? s) => switch (s) {
    'matched' => matched,
    'mismatch' => mismatch,
    _ => pending,
  };
}

/// What the user sees for one statement, collapsed from parse and
/// reconciliation status.
enum CloseState {
  matched,
  mismatch,
  needsPassword,
  needsAccount,
  processing,

  /// Read fine, but the file has no balances to check against.
  imported,
  failed,
}

class Statement {
  const Statement({
    required this.id,
    required this.institution,
    required this.accountLabel,
    required this.parse,
    required this.recon,
    this.accountId,
    this.periodStart,
    this.periodEnd,
    this.diff,
    this.source = 'upload',
    this.filename,
    this.parseError,
    this.fileSha256,
    this.summary = const {},
    this.cardNotSet = false,
    this.isCard = true,
    this.last4,
  });

  final String id;

  /// Pulse could not tell which card this is for: its payments are in, on a
  /// placeholder, and the person can set the card whenever they like.
  final bool cardNotSet;

  /// A credit card statement (else a bank account's).
  final bool isCard;

  /// Last four digits printed on the statement, when read.
  final String? last4;

  /// What the parser read off the statement (last4, limit, dates), when known.
  final Map<String, Object?> summary;

  /// Canonical institution key (e.g. `enbd`), when known.
  final String? institution;
  final String? accountId;
  final String accountLabel;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final ParseStatus parse;
  final ReconStatus recon;

  /// Computed minus printed closing balance (AED) when mismatched.
  final double? diff;

  /// `upload` | `gmail`
  final String source;
  final String? filename;
  final String? parseError;

  /// Hash of the original file, so a copy already on this phone is not fetched again.
  final String? fileSha256;

  CloseState get state => switch (parse) {
    ParseStatus.needsPassword => CloseState.needsPassword,
    ParseStatus.needsReview => CloseState.needsAccount,
    ParseStatus.failed || ParseStatus.skipped => CloseState.failed,
    ParseStatus.pending => CloseState.processing,
    ParseStatus.parsed => switch (recon) {
      ReconStatus.matched => CloseState.matched,
      ReconStatus.mismatch => CloseState.mismatch,
      ReconStatus.pending => CloseState.imported,
    },
  };

  bool get needsAttention =>
      state != CloseState.matched &&
      state != CloseState.processing &&
      state != CloseState.imported;

  Statement copyWith({ParseStatus? parse, ReconStatus? recon, double? diff}) =>
      Statement(
        id: id,
        institution: institution,
        accountId: accountId,
        accountLabel: accountLabel,
        periodStart: periodStart,
        periodEnd: periodEnd,
        parse: parse ?? this.parse,
        recon: recon ?? this.recon,
        diff: diff ?? this.diff,
        source: source,
        filename: filename,
        parseError: parseError,
        summary: summary,
        cardNotSet: cardNotSet,
        isCard: isCard,
        last4: last4,
      );
}

class ReconLine {
  const ReconLine({
    required this.date,
    required this.description,
    required this.amount,
    this.credit = false,
    this.reason,
    this.transactionId,
  });
  final DateTime date;
  final String description;
  final double amount;
  final bool credit;

  /// For an own-account movement: why it looks like one ("Paying your Tabby
  /// card"). Null for ordinary lines.
  final String? reason;

  /// The ledger row behind this line, when there is one: what a fix acts on.
  final String? transactionId;
}

/// A statement-created row and the captured payment it probably duplicates,
/// for the one-tap "Same purchase" fix.
class ReconMerge {
  const ReconMerge({
    required this.statementLine,
    required this.captured,
    required this.why,
  });

  /// What the bank lists (already a row in the ledger).
  final ReconLine statementLine;

  /// What Pulse captured earlier.
  final ReconLine captured;
  final String why;
}

class Reconciliation {
  const Reconciliation({
    required this.statementId,
    required this.status,
    this.opening,
    this.closing,
    this.computedClosing,
    this.diff,
    this.linked = 0,
    this.statementOnly = const [],
    this.capturedOnly = const [],
    this.ownTransfers = const [],
    this.added = const [],
    this.late = const [],
    this.merges = const [],
    this.matchedPercent,
    this.warnings = const [],
  });
  final String statementId;
  final ReconStatus status;
  final double? opening;
  final double? closing;
  final double? computedClosing;
  final double? diff;

  /// Statement lines matched to something Pulse had already captured.
  final int linked;

  /// On the statement, never captured (added to the ledger from the
  /// statement).
  final List<ReconLine> statementOnly;

  /// Captured in the period but not on the statement.
  final List<ReconLine> capturedOnly;

  /// Statement lines that are money moving between your own accounts or
  /// paying one of your cards. Not spending, so not "missing" either.
  final List<ReconLine> ownTransfers;

  /// Lines Pulse had missed that the statement import added to the ledger.
  final List<ReconLine> added;

  /// Captured in the last days of the period: the bank may list them on the
  /// next statement, so they are not counted as extra.
  final List<ReconLine> late;

  /// Captured payments that look like a statement line seen twice.
  final List<ReconMerge> merges;

  /// Share of the statement's purchases Pulse had already captured, 0 to 100.
  /// Null when nothing else captured this account (the statement is then the
  /// only record, so a percentage would mean nothing).
  final int? matchedPercent;
  final List<String> warnings;

  /// Purchases on the statement Pulse had not captured.
  int get missing => added.length + statementOnly.length;

  /// Captured payments the bank does not list.
  int get extra => capturedOnly.length;

  /// Nothing left to look at.
  bool get clean => missing == 0 && extra == 0;
}

class StatementPassword {
  const StatementPassword(this.institution, this.updatedAt);
  final String institution;
  final DateTime updatedAt;
}

class EmailConnection {
  const EmailConnection({
    required this.id,
    required this.email,
    required this.status,
    this.lastSyncedAt,
  });
  final String id;
  final String email;

  /// `active` | `needs_reauth` | ...
  final String status;
  final DateTime? lastSyncedAt;
  bool get active => status == 'active';
}

/// Google's consent page asks which account to use every time
/// (`prompt=select_account`), so the Gmail that Pulse reads is a choice and
/// never just the account the browser happens to be signed in to. Bank
/// statements often go to another address than the one used to sign in to
/// Pulse (#216). Other values of `prompt` (such as `consent`) are kept and
/// every other parameter is left exactly as the server wrote it. Only
/// Google's own consent page is changed.
Uri withGoogleAccountChooser(Uri u) {
  if (u.host != 'accounts.google.com') return u;
  final prompts = <String>[];
  final kept = <String>[];
  for (final pair in u.query.split('&')) {
    if (pair.isEmpty) continue;
    final i = pair.indexOf('=');
    final key = Uri.decodeQueryComponent(i < 0 ? pair : pair.substring(0, i));
    if (key != 'prompt') {
      kept.add(pair);
      continue;
    }
    final value = i < 0 ? '' : Uri.decodeQueryComponent(pair.substring(i + 1));
    for (final v in value.split(' ')) {
      // `none` must stand alone; it would hide the chooser.
      if (v.isNotEmpty && v != 'none' && !prompts.contains(v)) prompts.add(v);
    }
  }
  if (!prompts.contains('select_account')) prompts.add('select_account');
  kept.add('prompt=${Uri.encodeComponent(prompts.join(' '))}');
  return u.replace(query: kept.join('&'));
}

/// A Gmail access token handed to the phone (about an hour).
class GmailAccess {
  const GmailAccess({
    required this.token,
    required this.email,
    required this.expiresAt,
  });
  final String token;
  final String email;
  final DateTime expiresAt;
}

class UploadResult {
  const UploadResult({required this.id, required this.duplicate});
  final String id;
  final bool duplicate;
}
