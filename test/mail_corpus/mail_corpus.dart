/// Synthetic transaction-mail corpus and its scoring harness (#511).
///
/// The corpus lives in `test/fixtures/mail_corpus/`: every email there is
/// INVENTED (names, amounts, ids). `existing_refs.json` points at the older
/// receipt fixtures instead of copying them.
///
/// A [MailClassifier] reads one [CorpusMail] and says what kind of mail it
/// is and what it extracted. [scoreCorpus] runs one over the whole set and
/// reports precision and recall per kind plus extraction accuracy.
/// [currentPipelineClassifier] is what the app does today (#511): the bank
/// search plus the any-sender receipt search, then the transaction-mail
/// detector, the bank alert parsers and the receipt parser.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/mail_detector.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_parsers.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/core/engine/sms_parser.dart';

const corpusDir = 'test/fixtures/mail_corpus';

/// Every kind a mail can be labelled with. [notTransaction] is the negative.
const mailKinds = [
  'receipt',
  'order',
  'invoice',
  'subscription_renewal',
  'renewal_reminder',
  'refund',
  'bank_alert',
  'statement',
];
const notTransaction = 'NOT_TRANSACTION';

class MailExpectation {
  const MailExpectation({
    required this.kind,
    this.merchant,
    this.amountMinor,
    this.currency,
    this.date,
    this.dueDate,
  });

  final String kind;
  final String? merchant;
  final int? amountMinor;
  final String? currency;
  final CalDate? date;
  final CalDate? dueDate;

  bool get isTransaction => kind != notTransaction;

  static MailExpectation fromJson(Map<String, Object?> j) => MailExpectation(
    kind: j['kind'] as String,
    merchant: j['merchant'] as String?,
    amountMinor: j['amount'] == null ? null : _minor(j['amount'] as String),
    currency: j['currency'] as String?,
    date: j['date'] == null ? null : _day(j['date'] as String),
    dueDate: j['due_date'] == null ? null : _day(j['due_date'] as String),
  );
}

int _minor(String s) {
  final p = s.split('.');
  final frac = (p.length > 1 ? p[1] : '').padRight(2, '0').substring(0, 2);
  return int.parse(p[0]) * 100 + int.parse(frac);
}

CalDate _day(String iso) {
  final p = iso.split('-').map(int.parse).toList();
  return CalDate(p[0], p[1], p[2]);
}

/// One email of the corpus.
class CorpusMail {
  const CorpusMail({
    required this.id,
    required this.fromName,
    required this.fromAddress,
    required this.subject,
    required this.receivedAt,
    required this.text,
    required this.html,
    required this.attachments,
    required this.expect,
  });

  final String id;
  final String fromName;
  final String fromAddress;
  final String subject;

  /// UTC instant the email arrived.
  final DateTime receivedAt;

  /// Plain-text body (null when the email only has HTML).
  final String? text;
  final String? html;

  /// Attachment file names only; nothing is ever downloaded.
  final List<String> attachments;
  final MailExpectation expect;

  /// The From header as Gmail shows it: `Name <address>`.
  String get from =>
      fromName.isEmpty ? fromAddress : '$fromName <$fromAddress>';

  /// The body the app reads: plain text, or the HTML as text.
  String get bodyText => text ?? htmlToText(html ?? '');
}

/// What a classifier says about one email.
class MailVerdict {
  const MailVerdict({
    required this.kind,
    this.merchant,
    this.amountMinor,
    this.currency,
    this.date,
    this.dueDate,
  });

  const MailVerdict.none() : this(kind: notTransaction);

  final String kind;
  final String? merchant;
  final int? amountMinor;
  final String? currency;

  /// A naive (local) date-time is read as written; a UTC one is moved to
  /// Dubai time first.
  final DateTime? date;
  final DateTime? dueDate;

  bool get isTransaction => kind != notTransaction;
}

typedef MailClassifier = MailVerdict Function(CorpusMail mail);

// ---- loading ----------------------------------------------------------------

List<CorpusMail> loadMailCorpus({String dir = corpusDir}) {
  final out = <CorpusMail>[];
  final files =
      Directory(dir)
          .listSync()
          .whereType<File>()
          .where(
            (f) =>
                f.path.endsWith('.json') && !f.path.endsWith('thresholds.json'),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    final list = jsonDecode(f.readAsStringSync()) as List;
    for (final raw in list) {
      final j = Map<String, Object?>.from(raw as Map);
      out.add(_mail(j));
    }
  }
  return out;
}

CorpusMail _mail(Map<String, Object?> j) {
  var text = j['text'] as String?;
  var html = j['html'] as String?;
  var fromName = '', fromAddress = '', subject = j['subject'] as String? ?? '';
  final from = j['from'];
  if (from is Map) {
    fromName = from['name'] as String? ?? '';
    fromAddress = from['address'] as String? ?? '';
  }
  // A reference to an older fixture: read it, split off its From/Subject.
  String? readRef(String key) {
    final p = j[key] as String?;
    if (p == null) return null;
    var body = File('test/fixtures/$p').readAsStringSync();
    final lines = body.split('\n');
    if (lines.first.startsWith('From:')) {
      final f = lines[0].substring(5).trim();
      final m = RegExp(r'^(.*?)\s*<([^>]+)>$').firstMatch(f);
      if (fromAddress.isEmpty) {
        fromName = m?.group(1) ?? '';
        fromAddress = m?.group(2) ?? f;
      }
      if (subject.isEmpty) subject = lines[1].substring(8).trim();
      body = lines.skip(2).join('\n').trim();
    }
    return body;
  }

  text ??= readRef('text_file');
  html ??= readRef('html_file');
  return CorpusMail(
    id: j['id'] as String,
    fromName: fromName,
    fromAddress: fromAddress,
    subject: subject,
    receivedAt: DateTime.parse(j['date'] as String).toUtc(),
    text: text,
    html: html,
    attachments: [
      for (final a in (j['attachments'] as List? ?? const [])) '$a',
    ],
    expect: MailExpectation.fromJson(
      Map<String, Object?>.from(j['expect'] as Map),
    ),
  );
}

// ---- today's code path ------------------------------------------------------

bool _domainIn(String address, Iterable<String> domains) {
  final at = address.lastIndexOf('@');
  if (at < 0) return false;
  final d = address.substring(at + 1).toLowerCase();
  return domains.any((x) => d == x || d.endsWith('.$x'));
}

/// What the app does since #511: bank mail (the bank search and the
/// statement import) and any-sender transaction mail ([gmailReceiptQuery],
/// checked with [receiptQueryFinds]) are read by [detectMail] for the kind;
/// bank alerts keep the bank parsers' amounts, everything else is what
/// [parseReceipt] stores.
MailVerdict currentPipelineClassifier(CorpusMail m) {
  // The phone reads times on its own clock: Dubai here.
  final u = m.receivedAt.toUtc().add(dubaiOffset);
  final local = DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);
  final bank = _domainIn(m.fromAddress, bankEmailDomains());
  if (!bank &&
      !receiptQueryFinds(from: m.from, subject: m.subject, text: m.bodyText)) {
    return const MailVerdict.none();
  }
  final body = m.text ?? m.html ?? '';
  final isHtml = m.text == null;
  final d = detectMail(
    from: m.from,
    subject: m.subject,
    body: body,
    receivedAt: local,
    isHtml: isHtml,
  );
  if (!d.isTransaction) return const MailVerdict.none();
  if (bank) {
    if (d.kind == MailKind.bankAlert || d.kind == MailKind.refund) {
      final e = BankEmail(
        id: m.id,
        from: m.from,
        subject: m.subject,
        receivedAt: m.receivedAt,
        body: m.bodyText,
      );
      final t = defaultParserRegistry.parse(
        e.alertText,
        sender: m.from,
        receivedAt: m.receivedAt,
      );
      if (t != null) {
        return MailVerdict(
          kind: d.kind.wire,
          merchant: t.merchantRaw,
          amountMinor: t.amountMinor,
          currency: t.currency,
          date: t.postedAt ?? m.receivedAt,
        );
      }
    }
    return MailVerdict(
      kind: d.kind.wire,
      merchant: d.merchant,
      amountMinor: d.amountMinor,
      currency: d.currency,
      date: d.date,
      dueDate: d.dueDate,
    );
  }
  final r = parseReceipt(
    ReceiptMessage(
      id: m.id,
      from: m.from,
      subject: m.subject,
      body: body,
      receivedAt: local,
      isHtml: isHtml,
    ),
  );
  final kind = MailKind.fromWire(r.mailKind) ?? d.kind;
  if (kind == MailKind.notTransaction) return const MailVerdict.none();
  return MailVerdict(
    kind: kind.wire,
    merchant: r.merchantName,
    amountMinor: r.totalMinor,
    currency: r.totalMinor == null ? null : r.currency,
    date: r.when,
    dueDate: r.dueDate,
  );
}

// ---- scoring ----------------------------------------------------------------

class KindScore {
  KindScore(this.kind);
  final String kind;
  int tp = 0, fp = 0, fn = 0;
  int get labelled => tp + fn;

  /// NaN when nothing was predicted as this kind.
  double get precision => tp + fp == 0 ? double.nan : tp / (tp + fp);
  double get recall => labelled == 0 ? double.nan : tp / labelled;
}

class Miss {
  const Miss(this.mail, this.verdict, this.problems);
  final CorpusMail mail;
  final MailVerdict verdict;
  final List<String> problems;

  @override
  String toString() {
    final e = mail.expect;
    String amt(int? m, String? c) =>
        m == null ? '-' : '${c ?? '?'} ${(m / 100).toStringAsFixed(2)}';
    return '${mail.id.padRight(22)} ${problems.join(', ')}\n'
        '    from: ${mail.from} | ${mail.subject}\n'
        '    want: ${e.kind} ${e.merchant ?? ''} ${amt(e.amountMinor, e.currency)} ${e.date ?? ''}'
        '${e.dueDate != null ? ' due ${e.dueDate}' : ''}\n'
        '    got:  ${verdict.kind} ${verdict.merchant ?? ''} '
        '${amt(verdict.amountMinor, verdict.currency)} ${_dayOf(verdict.date) ?? ''}'
        '${verdict.dueDate != null ? ' due ${_dayOf(verdict.dueDate)}' : ''}';
  }
}

CalDate? _dayOf(DateTime? d) {
  if (d == null) return null;
  return d.isUtc ? toDubaiDate(d) : CalDate(d.year, d.month, d.day);
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// A merchant is right when one name contains the other ("Careem" and
/// "Careem Food"), ignoring case, spaces and punctuation.
bool merchantMatches(String? want, String? got) {
  if (want == null || got == null) return false;
  final a = _norm(want), b = _norm(got);
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  if (math.min(a.length, b.length) < 3) return false;
  return a.contains(b) || b.contains(a);
}

class CorpusScore {
  CorpusScore(this.total);
  final int total;
  final Map<String, KindScore> kinds = {
    for (final k in mailKinds) k: KindScore(k),
  };
  final detect = KindScore('any transaction');
  final List<Miss> misses = [];
  int extracted = 0, amountOk = 0, merchantOk = 0, dateOk = 0;
  int dueLabelled = 0, dueOk = 0;

  double _ratio(int a, int b) => b == 0 ? double.nan : a / b;
  double get amountAccuracy => _ratio(amountOk, extracted);
  double get merchantAccuracy => _ratio(merchantOk, extracted);
  double get dateAccuracy => _ratio(dateOk, extracted);
  double get dueDateAccuracy => _ratio(dueOk, dueLabelled);

  /// Flat metric map, keyed as in `thresholds.json`.
  Map<String, double> get metrics => {
    'detect.precision': detect.precision,
    'detect.recall': detect.recall,
    for (final k in kinds.values) ...{
      '${k.kind}.precision': k.precision,
      '${k.kind}.recall': k.recall,
    },
    'extract.amount': amountAccuracy,
    'extract.merchant': merchantAccuracy,
    'extract.date': dateAccuracy,
    'extract.due_date': dueDateAccuracy,
  };

  String report() {
    String pct(double v) =>
        v.isNaN ? '    -' : (v * 100).toStringAsFixed(1).padLeft(5);
    final b = StringBuffer()
      ..writeln('Mail corpus: $total emails')
      ..writeln('kind                   n   precision  recall')
      ..writeln(
        '${'any transaction'.padRight(20)} ${detect.labelled.toString().padLeft(3)}   '
        '${pct(detect.precision)}    ${pct(detect.recall)}',
      );
    for (final k in kinds.values) {
      b.writeln(
        '${k.kind.padRight(20)} ${k.labelled.toString().padLeft(3)}   '
        '${pct(k.precision)}    ${pct(k.recall)}',
      );
    }
    b
      ..writeln(
        'extraction over $extracted found transactions: '
        'amount ${pct(amountAccuracy)}%, merchant ${pct(merchantAccuracy)}%, '
        'date ${pct(dateAccuracy)}%',
      )
      ..writeln(
        'due date over $dueLabelled found reminders/bills: ${pct(dueDateAccuracy)}%',
      )
      ..writeln('misses: ${misses.length}');
    return b.toString();
  }

  String missReport() => misses.map((m) => m.toString()).join('\n');
}

CorpusScore scoreCorpus(List<CorpusMail> corpus, MailClassifier classify) {
  final s = CorpusScore(corpus.length);
  for (final m in corpus) {
    MailVerdict v;
    try {
      v = classify(m);
    } on Object catch (e) {
      v = const MailVerdict.none();
      s.misses.add(Miss(m, v, ['threw $e']));
      continue;
    }
    final e = m.expect;
    final problems = <String>[];
    // Detection.
    if (e.isTransaction && v.isTransaction) {
      s.detect.tp++;
    } else if (e.isTransaction) {
      s.detect.fn++;
      problems.add('missed');
    } else if (v.isTransaction) {
      s.detect.fp++;
      problems.add('false positive');
    }
    // Kind.
    if (e.isTransaction || v.isTransaction) {
      if (e.kind == v.kind) {
        s.kinds[e.kind]!.tp++;
      } else {
        if (e.isTransaction) s.kinds[e.kind]!.fn++;
        if (v.isTransaction) {
          s.kinds[v.kind]?.fp++;
          if (e.isTransaction) problems.add('kind ${v.kind}');
        }
      }
    }
    // Extraction, only where both say it is a transaction.
    if (e.isTransaction && v.isTransaction) {
      s.extracted++;
      if (v.amountMinor == e.amountMinor && v.currency == e.currency) {
        s.amountOk++;
      } else {
        problems.add('amount');
      }
      if (merchantMatches(e.merchant, v.merchant)) {
        s.merchantOk++;
      } else {
        problems.add('merchant');
      }
      if (_dayOf(v.date) == e.date) {
        s.dateOk++;
      } else {
        problems.add('date');
      }
      if (e.dueDate != null) {
        s.dueLabelled++;
        if (_dayOf(v.dueDate) == e.dueDate) {
          s.dueOk++;
        } else {
          problems.add('due date');
        }
      }
    }
    if (problems.isNotEmpty) s.misses.add(Miss(m, v, problems));
  }
  return s;
}

/// Thresholds from `thresholds.json`: metric name to its floor.
Map<String, double> loadThresholds({String dir = corpusDir}) {
  final j = jsonDecode(File('$dir/thresholds.json').readAsStringSync()) as Map;
  final m = Map<String, Object?>.from(j['floors'] as Map);
  return {for (final e in m.entries) e.key: (e.value as num).toDouble()};
}

/// Metrics below their floor ("NaN" counts as 0: nothing found at all).
List<String> belowThresholds(CorpusScore s, Map<String, double> floors) {
  final out = <String>[];
  final metrics = s.metrics;
  for (final f in floors.entries) {
    final v = metrics[f.key];
    if (v == null) {
      out.add('${f.key}: unknown metric');
      continue;
    }
    final got = v.isNaN ? 0.0 : v;
    if (got + 1e-9 < f.value) {
      out.add('${f.key}: ${got.toStringAsFixed(3)} < floor ${f.value}');
    }
  }
  return out;
}

/// Today's metrics as a `floors` map (rounded down to 3 decimals; NaN as 0).
String floorsJson(CorpusScore s) {
  final m = {
    for (final e in s.metrics.entries)
      e.key: e.value.isNaN ? 0.0 : (e.value * 1000).floor() / 1000,
  };
  return const JsonEncoder.withIndent('  ').convert(m);
}
