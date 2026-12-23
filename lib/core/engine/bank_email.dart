/// Bank alert emails read from Gmail on the phone: turning a Gmail API message
/// into the short text the capture parser reads, and the Gmail search that
/// finds only bank mail. Pure Dart; no network here.
library;

import 'dart:convert';

import 'indian_banks.dart' show indianBankDomains;
import 'institutions.dart';

/// One email, reduced to what the parser needs. The body is never stored.
class BankEmail {
  const BankEmail({
    required this.id,
    required this.from,
    required this.subject,
    required this.receivedAt,
    required this.body,
  });

  /// Gmail message id: stable, so a message read twice is one message.
  final String id;
  final String from;
  final String subject;
  final DateTime receivedAt;
  final String body;

  /// What goes to the parser: the subject (banks often put the amount there)
  /// and the top of the body, with footers, offers and legal text cut off so
  /// an "AED 500 cashback" banner under the alert is never read as a spend.
  String get alertText {
    final b = trimAlertBody(body);
    final s = subject.trim();
    if (s.isEmpty) return b;
    if (b.isEmpty) return s;
    return '$s. $b';
  }
}

/// Where an email's own content ends and the bank's boilerplate starts.
final _footer = RegExp(
  r'(this is (a|an) (system|auto|computer)[- ]?generated|'
  r'do not reply|please do not respond|disclaimer|'
  r'unsubscribe|privacy policy|terms and conditions apply|'
  r'to stop receiving|you are receiving this|'
  r'if you (did not|didn.t) (make|authori[sz]e|perform)|'
  r'for any (queries|clarification)|call us on|'
  r'download (our|the) app|follow us on|'
  r'warm regards|kind regards|best regards|yours sincerely|sincerely,|'
  r'©|copyright)',
  caseSensitive: false,
);

/// Longest body the parser sees. Alerts are a few sentences; anything after
/// that is a newsletter.
const maxAlertChars = 700;

String trimAlertBody(String body) {
  var t = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  final m = _footer.firstMatch(t);
  // A footer word in the first few characters is the greeting line of a
  // template, not the end of the alert.
  if (m != null && m.start > 20) t = t.substring(0, m.start).trim();
  if (t.length > maxAlertChars) t = t.substring(0, maxAlertChars);
  return t;
}

/// Plain text of an HTML email: tags out, entities decoded, block elements
/// become line breaks so cells do not run into each other.
String htmlToText(String html) {
  var t = html
      .replaceAll(
        RegExp(
          r'<(script|style|head)[^>]*>.*?</\1>',
          dotAll: true,
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(r'</(p|div|tr|li|h\d|table)>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'</t[dh]>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  const entities = {
    '&nbsp;': ' ',
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
  };
  entities.forEach((k, v) => t = t.replaceAll(k, v));
  t = t.replaceAllMapped(
    RegExp(r'&#(\d{1,5});'),
    (m) => String.fromCharCode(int.parse(m[1]!)),
  );
  return t.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
}

String _b64url(String data) {
  var s = data.replaceAll('-', '+').replaceAll('_', '/');
  while (s.length % 4 != 0) {
    s += '=';
  }
  return utf8.decode(base64.decode(s), allowMalformed: true);
}

/// A Gmail API message (`format=full`) as a [BankEmail]. Null when it has no
/// readable text. Plain text wins over HTML; attachments are ignored.
BankEmail? bankEmailFromGmail(Map<String, Object?> msg) {
  final id = msg['id'];
  final payload = msg['payload'];
  if (id is! String || payload is! Map) return null;
  String header(String name) {
    for (final h in (payload['headers'] as List?) ?? const []) {
      if (h is Map && '${h['name']}'.toLowerCase() == name) {
        return '${h['value'] ?? ''}';
      }
    }
    return '';
  }

  String? plain, html;
  void walk(Object? part) {
    if (part is! Map) return;
    final mime = '${part['mimeType'] ?? ''}'.toLowerCase();
    final filename = '${part['filename'] ?? ''}';
    final body = part['body'];
    final data = body is Map ? body['data'] : null;
    if (filename.isEmpty && data is String && data.isNotEmpty) {
      try {
        if (mime == 'text/plain') plain ??= _b64url(data);
        if (mime == 'text/html') html ??= _b64url(data);
      } on FormatException {
        // A broken part: try the others.
      }
    }
    for (final p in (part['parts'] as List?) ?? const []) {
      walk(p);
    }
  }

  walk(payload);
  // Some banks send a plain part that only says "view this email in a
  // browser": prefer the HTML when the plain part is tiny.
  String body;
  if (plain != null && (html == null || plain!.trim().length >= 40)) {
    body = plain!;
  } else if (html != null) {
    body = htmlToText(html!);
  } else {
    body = '${msg['snippet'] ?? ''}';
  }
  final ms = int.tryParse('${msg['internalDate'] ?? ''}');
  final at = ms != null
      ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
      : null;
  if (at == null) return null;
  final subject = header('subject');
  if (body.trim().isEmpty && subject.trim().isEmpty) return null;
  return BankEmail(
    id: id,
    from: header('from'),
    subject: subject,
    receivedAt: at,
    body: body,
  );
}

/// Pay-later and wallet providers whose emails carry payments and due dates
/// (Tabby). They are not banks, so they are listed apart.
const nonBankEmailDomains = ['tabby.ai'];

/// Every domain the Gmail search asks for.
List<String> bankEmailDomains() {
  final out = <String>{
    for (final ds in institutions.emailDomainsByKey.values) ...ds,
    ...nonBankEmailDomains,
    ...indianBankDomains,
  }.toList()..sort();
  return out;
}

/// Gmail search for bank alert emails since [after] (a whole day: Gmail's
/// `after:` is date-only, the overlap is harmless because every message has
/// a stable id). Statement emails with a PDF are left to the statement import;
/// promotions are left out by Gmail's own tab. [before] bounds the older
/// stretch read by the 12-month look-back (#428); `before:` is date-only and
/// excludes that day, so callers pass the day after the last one they want.
String bankAlertQuery(
  DateTime after, {
  List<String>? domains,
  DateTime? before,
}) {
  final ds = domains ?? bankEmailDomains();
  final from = ds.map((d) => 'from:$d').join(' OR ');
  String day(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}/'
      '${t.month.toString().padLeft(2, '0')}/'
      '${t.day.toString().padLeft(2, '0')}';
  final upTo = before == null ? '' : ' before:${day(before)}';
  return '($from) after:${day(after)}$upTo -filename:pdf -category:promotions';
}
