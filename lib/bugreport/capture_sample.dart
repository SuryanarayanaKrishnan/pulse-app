import 'report.dart';
import 'transport.dart';

/// Turns a real bank text into a sample that is safe to send: amounts become
/// 9s in the same shape (`1,250.75` -> `9,999.99`), card, account, phone and
/// reference numbers become `0000`, names after "Dear", emails and links are
/// removed. Wording, bank name, merchant and dates stay, because those are
/// what the parser has to learn. Used by "This was wrong" and "A text was
/// missed" so real misses flow into the labelled corpus without anyone's
/// numbers.
String anonymiseBankText(String input) {
  final keep = <String>[];
  String hold(String s) {
    keep.add(s);
    return '\u0001${keep.length - 1}\u0002';
  }

  var t = input.replaceAll(RegExp(r'\s+'), ' ').trim();
  // Emails and links first.
  t = t.replaceAll(RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+'), 'user@example.com');
  t = t.replaceAll(
    RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false),
    'https://example.com',
  );
  // "Dear Ahmed," -> "Dear Customer,"
  t = t.replaceAllMapped(
    RegExp(
      r"\b(Dear|Hi|Hello)\s+(?!customer\b|client\b|valued\b)[A-Z][A-Za-z'.-]*(?:\s+[A-Z][A-Za-z'.-]*){0,2}",
    ),
    (m) => '${m[1]} Customer',
  );
  // Dates and times stay as written.
  t = t.replaceAllMapped(
    RegExp(
      r'\b\d{1,2}[-/ ](?:[A-Za-z]{3,9}|\d{1,2})[-/ ]\d{2,4}\b|\b\d{1,2}:\d{2}(?::\d{2})?(?:\s?[AP]M)?\b|\b\d{1,2}[A-Za-z]{3}\d{2,4}\b',
      caseSensitive: false,
    ),
    (m) => hold(m[0]!),
  );
  // Amounts: digits become 9s, separators stay.
  const cur =
      'AED|USD|EUR|GBP|SAR|INR|PKR|QAR|KWD|BHD|OMR|EGP|CHF|JPY|Dhs?\\.?';
  String nines(String s) => s.replaceAll(RegExp(r'\d'), '9');
  t = t.replaceAllMapped(
    RegExp(
      '((?:$cur)\\s?)(\\d[\\d,]*(?:\\.\\d+)?|\\.\\d+)',
      caseSensitive: false,
    ),
    (m) => hold('${m[1]}${nines(m[2]!)}'),
  );
  t = t.replaceAllMapped(
    RegExp('(\\d[\\d,]*(?:\\.\\d+)?)(\\s?(?:$cur)\\b)', caseSensitive: false),
    (m) => hold('${nines(m[1]!)}${m[2]}'),
  );
  // Every other run of 4+ digits (cards, accounts, phones, references).
  t = t.replaceAll(RegExp(r'\d{4,}'), '0000');
  // Short leftover digits that sit next to a card marker (x12, *12).
  t = t.replaceAllMapped(
    RegExp(r'([xX*•]{1,}\s?)\d{1,3}\b'),
    (m) => '${m[1]}000',
  );
  return t.replaceAllMapped(
    RegExp('\u0001(\\d+)\u0002'),
    (m) => keep[int.parse(m[1]!)],
  );
}

/// What the app understood when the person pressed "This was wrong".
enum CaptureFeedbackKind {
  wrongLogged('A logged payment was wrong'),
  missed('A bank text was not captured');

  const CaptureFeedbackKind(this.label);
  final String label;
}

/// The report for the bug-report pipeline. Its first line becomes the issue
/// title; the fenced `capture-sample` block is machine-readable so
/// `tool/import_capture_reports.py` can turn it into a corpus case.
BugReport buildCaptureReport({
  required CaptureFeedbackKind kind,
  required String text,
  String? sender,
  String? expected,
  String? gotSummary,
  required DeviceSnapshot device,
  required DateTime now,
}) {
  final masked = anonymiseBankText(text);
  final b = StringBuffer()
    ..writeln(
      kind == CaptureFeedbackKind.missed
          ? 'Capture: missed bank text'
          : 'Capture: wrong result',
    )
    ..writeln()
    ..writeln('```capture-sample')
    ..writeln('kind: ${kind.name}')
    ..writeln('sender: ${_cleanSender(sender)}')
    ..writeln('text: $masked');
  if (expected != null && expected.trim().isNotEmpty) {
    b.writeln('expected: ${anonymiseBankText(expected)}');
  }
  if (gotSummary != null && gotSummary.trim().isNotEmpty) {
    b.writeln('got: ${anonymiseBankText(gotSummary)}');
  }
  b.writeln('```');
  return BugReport(
    category: BugCategory.bug,
    note: b.toString(),
    device: device,
    logLines: const [],
    createdAt: now,
  );
}

/// Bank sender IDs are public; anything that looks like a phone number is not.
String _cleanSender(String? s) {
  final v = (s ?? '').trim();
  if (v.isEmpty) return 'unknown';
  if (RegExp(r'\d{6,}').hasMatch(v)) return 'phone-number';
  return v.length > 30 ? v.substring(0, 30) : v;
}

/// Sends one anonymised sample to the bug-report issue endpoint. Returns
/// true when it was accepted. Never throws; when the endpoint is not set up
/// (or the phone is offline) nothing is sent and false is returned, so the
/// caller can say so honestly.
Future<bool> sendCaptureFeedback(
  BugReportTransport transport, {
  required CaptureFeedbackKind kind,
  required String text,
  String? sender,
  String? expected,
  String? gotSummary,
  required DeviceSnapshot device,
  DateTime? now,
}) async {
  if (!transport.available || text.trim().isEmpty) return false;
  final report = buildCaptureReport(
    kind: kind,
    text: text,
    sender: sender,
    expected: expected,
    gotSummary: gotSummary,
    device: device,
    now: now ?? DateTime.now().toUtc(),
  );
  return (await transport.send(report)).ok;
}
