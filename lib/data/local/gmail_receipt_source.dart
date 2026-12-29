import 'dart:convert';

import '../../core/engine/bank_email.dart';
import '../../core/entitlement/mail_access.dart';
import '../../core/engine/receipts/receipt_models.dart';
import '../../core/engine/receipts/receipt_source.dart';
import '../../core/utils/app_clock.dart';
import '../statements.dart';
import 'gmail_fill.dart';

/// App/receipt emails from every connected Gmail (#404), reusing the same
/// short-lived read-only token as the bank-email fill — no second OAuth.
/// The narrow [gmailReceiptQuery] is the only search run; bodies are handed
/// to the parser and dropped, extracted fields only are kept downstream.
/// A mailbox that needs re-auth is skipped; the others still read.
///
/// Receipts from any sender are Plus (#576): on the free plan the source
/// reports itself unconfigured, so a scan reads nothing and changes none of
/// its marks, and only the first connected mailbox would ever be read.
class GmailBackedReceiptSource implements TargetedReceiptSource {
  GmailBackedReceiptSource({
    required this.connections,
    required this.access,
    GmailReader Function(Future<String> Function({bool fresh}) token)?
    readerFor,
    this.maxPerMailbox = 500,
    MailAccess Function()? plan,
  }) : _readerFor = readerFor ?? ((t) => HttpGmailReader(t)),
       _plan = plan ?? (() => MailGate.current);

  final Future<List<EmailConnection>> Function() connections;
  final Future<GmailAccess?> Function(String connectionId) access;
  final GmailReader Function(Future<String> Function({bool fresh}) token)
  _readerFor;
  final int maxPerMailbox;
  final MailAccess Function() _plan;

  /// Configured on Plus whenever the app can hold a Gmail connection; with
  /// none connected [fetch] simply returns nothing.
  @override
  bool get isConfigured => _plan().anySender;

  @override
  bool get lastFetchComplete => _complete;
  var _complete = true;

  @override
  Future<List<ReceiptMessage>> fetch({
    required DateTime since,
    DateTime? until,
  }) async {
    _complete = true;
    final out = <ReceiptMessage>[];
    final plan = _plan();
    if (!plan.anySender) return out;
    final active = [
      for (final c in await connections())
        if (c.active) c,
    ];
    for (final conn in plan.secondMailbox ? active : active.take(1)) {
      try {
        out.addAll(await _fetchMailbox(conn, since, until));
      } on Object {
        // Needs re-auth / offline for this mailbox: skip it this run.
        _complete = false;
        continue;
      }
    }
    out.sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    return out;
  }

  @override
  Future<List<ReceiptMessage>> fetchNew(
    Map<String, Set<String>> newIds, {
    required DateTime since,
  }) async {
    _complete = true;
    final out = <ReceiptMessage>[];
    final plan = _plan();
    if (!plan.anySender || newIds.values.every((s) => s.isEmpty)) return out;
    final active = [
      for (final c in await connections())
        if (c.active) c,
    ];
    for (final conn in plan.secondMailbox ? active : active.take(1)) {
      final only = newIds[conn.id];
      if (only == null || only.isEmpty) continue;
      try {
        out.addAll(await _fetchMailbox(conn, since, null, only: only));
      } on Object {
        _complete = false;
      }
    }
    out.sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    return out;
  }

  final _tokens = <String, GmailAccess>{};

  /// With [only], messages outside that set are found but never read, and
  /// one that cannot be read counts as not complete.
  Future<List<ReceiptMessage>> _fetchMailbox(
    EmailConnection conn,
    DateTime since,
    DateTime? until, {
    Set<String>? only,
  }) async {
    Future<String> token({bool fresh = false}) async {
      final c = _tokens[conn.id];
      if (!fresh && c != null && c.expiresAt.isAfter(AppClock.now())) {
        return c.token;
      }
      final next = await access(conn.id);
      if (next == null) throw StateError('Gmail is not available');
      _tokens[conn.id] = next;
      return next.token;
    }

    final reader = _readerFor(token);
    final ids = <String>[];
    String? page;
    do {
      final r = await reader.search(
        gmailReceiptQuery(since, until: until),
        pageToken: page,
      );
      ids.addAll(r.ids);
      page = r.next;
    } while (page != null && ids.length < maxPerMailbox);

    final wanted = only == null ? ids : ids.where(only.contains);
    final out = <ReceiptMessage>[];
    for (final id in wanted.take(maxPerMailbox)) {
      try {
        final raw = await reader.message(id);
        final mail = bankEmailFromGmail(raw);
        if (mail == null) continue;
        out.add(
          ReceiptMessage(
            // Mailbox-scoped: the same receipt in two inboxes is two
            // messages; the service collapses the resend by content.
            id: 'gmail:${conn.id}:${mail.id}',
            from: mail.from,
            subject: mail.subject,
            body: mail.body,
            receivedAt: mail.receivedAt,
            html: gmailHtmlPart(raw),
          ),
        );
      } on Object {
        // One unreadable message never blocks the rest.
        if (only != null) _complete = false;
        continue;
      }
    }
    return out;
  }
}

/// The first HTML part of a Gmail API message that is not an attachment,
/// decoded; null when it has none.
String? gmailHtmlPart(Map<String, Object?> msg) {
  String? found;
  void walk(Object? part) {
    if (found != null || part is! Map) return;
    final mime = '${part['mimeType'] ?? ''}'.toLowerCase();
    final body = part['body'];
    final data = body is Map ? body['data'] : null;
    if (mime == 'text/html' &&
        '${part['filename'] ?? ''}'.isEmpty &&
        data is String &&
        data.isNotEmpty) {
      try {
        var s = data.replaceAll('-', '+').replaceAll('_', '/');
        while (s.length % 4 != 0) {
          s += '=';
        }
        found = utf8.decode(base64.decode(s), allowMalformed: true);
      } on FormatException {
        // A broken part: try the others.
      }
    }
    for (final p in (part['parts'] as List?) ?? const []) {
      walk(p);
    }
  }

  walk(msg['payload']);
  return found;
}
