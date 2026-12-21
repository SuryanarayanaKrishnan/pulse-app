import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/engine/bank_email.dart' show bankEmailDomains;
import '../../core/engine/institutions.dart' show institutions;
import '../../core/engine/statement_import.dart' show StatementImportException;
import '../../core/utils/app_clock.dart';
import '../statements.dart' show EmailConnection, GmailAccess;
import 'database.dart';
import 'gmail_fill.dart';

/// Gmail search for statement emails from banks since [after]: a PDF
/// attached and a statement-like subject. Promotions are left out.
String statementEmailQuery(DateTime after, {List<String>? domains}) {
  final ds = domains ?? bankEmailDomains();
  final from = ds.map((d) => 'from:$d').join(' OR ');
  final y = after.year.toString().padLeft(4, '0');
  final m = after.month.toString().padLeft(2, '0');
  final d = after.day.toString().padLeft(2, '0');
  return '($from) filename:pdf '
      '(subject:statement OR subject:estatement OR subject:"e-statement" '
      'OR subject:"كشف") '
      'after:$y/$m/$d -category:promotions';
}

/// How far back the first read of a mailbox looks for statements: a year,
/// so every card's last statement is in, plus a month of slack.
const gmailStatementFirstDays = 400;

/// Reads a statement through the phone's own import, as an uploaded PDF is
/// read (passwords saved on this phone, lines become transactions, card
/// details are filled from the summary). Returns false for a file that was
/// already on the phone.
typedef StatementUploader = Future<bool> Function(
  Uint8List bytes,
  String filename,
  String? institution,
);

/// Brings statement PDFs from Gmail onto this phone without Pulse's server
/// (#492): the phone searches the mailbox, downloads each PDF and reads it
/// here. Replaces the server's fetch when Gmail is connected on the phone.
///
/// Each email is handled once (its id is remembered); a file this phone
/// cannot read is not tried again, and a locked one waits in Statements for
/// its password, as with the server route. Offline: tried again next time.
class GmailStatementPull {
  GmailStatementPull({
    required this.db,
    required this.upload,
    GmailFileReader Function(Future<String> Function({bool fresh}) token)?
    readerFor,
    this.maxMessages = 60,
  }) : _readerFor = readerFor ?? ((t) => HttpGmailReader(t));

  final PulseDatabase db;
  final StatementUploader upload;
  final GmailFileReader Function(Future<String> Function({bool fresh}) token)
  _readerFor;

  /// The newest statement emails read in one go; the rest come next time.
  final int maxMessages;

  static const seenKey = 'gmail.statements.seen';
  static const _keep = 2000;
  static String markKey(String email) =>
      'gmail.statements.after.${email.toLowerCase()}';

  /// Reads new statement emails of [conn]. Returns how many statements came
  /// in. Never throws: a mailbox that needs signing in again is skipped.
  Future<int> pull(
    EmailConnection conn,
    Future<GmailAccess?> Function(String connectionId) access,
  ) async {
    GmailAccess? current;
    Future<String> token({bool fresh = false}) async {
      final c = current;
      if (!fresh && c != null && c.expiresAt.isAfter(AppClock.now())) {
        return c.token;
      }
      final next = await access(conn.id);
      if (next == null) throw StateError('Gmail is not available');
      current = next;
      return next.token;
    }

    final started = AppClock.now();
    final seen = await _seen();
    var changed = false;
    var brought = 0;
    var failures = 0;
    try {
      final reader = _readerFor(token);
      final mark = await db.setting(markKey(conn.email));
      final last = mark == null ? null : DateTime.tryParse(mark);
      final after = last != null
          ? last.subtract(const Duration(days: 2))
          : started.subtract(const Duration(days: gmailStatementFirstDays));
      final query = statementEmailQuery(after.toUtc());
      final ids = <String>[];
      String? page;
      do {
        final r = await reader.search(query, pageToken: page);
        ids.addAll(r.ids);
        page = r.next;
      } while (page != null && ids.length < maxMessages);
      final fresh = [
        for (final id in ids)
          if (!seen.contains(id)) id,
      ].take(maxMessages).toList();
      final truncated =
          ids.where((id) => !seen.contains(id)).length > fresh.length;
      for (final id in fresh) {
        try {
          final msg = await reader.message(id);
          final from = _header(msg, 'from');
          final institution = institutions.fromEmailAddress(from);
          for (final f in pdfAttachments(msg)) {
            final bytes = await reader.attachment(id, f.attachmentId);
            if (bytes.isEmpty) continue;
            try {
              if (await upload(bytes, f.filename, institution)) brought++;
            } on StatementImportException {
              // Locked (kept in Statements until its password is saved) or
              // not a statement this phone can read: not fetched again.
            }
          }
          seen.add(id);
          changed = true;
        } on Object {
          // Offline or a Gmail hiccup: this email is tried again next time.
          failures++;
        }
      }
      if (failures == 0 && !truncated) {
        await db.putSetting(
          markKey(conn.email),
          started.toUtc().toIso8601String(),
        );
      }
    } on Object {
      // Needs signing in again, or offline: the bank-email fill shows it.
    }
    if (changed) await _saveSeen(seen);
    return brought;
  }

  Future<Set<String>> _seen() async {
    final raw = await db.setting(seenKey);
    if (raw == null) return <String>{};
    try {
      return {...(jsonDecode(raw) as List).cast<String>()};
    } on Object {
      return <String>{};
    }
  }

  Future<void> _saveSeen(Set<String> seen) {
    final list = seen.toList();
    final kept = list.length > _keep ? list.sublist(list.length - _keep) : list;
    return db.putSetting(seenKey, jsonEncode(kept));
  }
}

String _header(Map<String, Object?> msg, String name) {
  final payload = msg['payload'];
  if (payload is! Map) return '';
  for (final h in (payload['headers'] as List?) ?? const []) {
    if (h is Map && '${h['name']}'.toLowerCase() == name) {
      return '${h['value'] ?? ''}';
    }
  }
  return '';
}

/// One PDF file attached to an email.
@immutable
class GmailPdf {
  const GmailPdf(this.filename, this.attachmentId);
  final String filename;
  final String attachmentId;
}

/// Every PDF attachment of a Gmail message (`format=full`), however deep in
/// the message's parts it sits.
List<GmailPdf> pdfAttachments(Map<String, Object?> msg) {
  final out = <GmailPdf>[];
  void walk(Object? part) {
    if (part is! Map) return;
    final name = '${part['filename'] ?? ''}';
    final body = part['body'];
    final attId = body is Map ? body['attachmentId'] : null;
    final isPdf =
        name.toLowerCase().endsWith('.pdf') ||
        '${part['mimeType']}'.toLowerCase() == 'application/pdf';
    if (isPdf && attId is String && attId.isNotEmpty) {
      out.add(GmailPdf(name.isEmpty ? 'statement.pdf' : name, attId));
    }
    for (final p in (part['parts'] as List?) ?? const []) {
      walk(p);
    }
  }

  walk(msg['payload']);
  return out;
}
