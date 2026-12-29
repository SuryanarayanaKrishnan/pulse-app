import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/engine/bank_email.dart';
import '../../core/entitlement/mail_access.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/types.dart';
import '../../core/utils/app_clock.dart';
import '../api/api_exception.dart';
import '../statements.dart';
import 'database.dart';
import 'gmail_lookback.dart';
import 'ingest_pipeline.dart';

/// One page of a Gmail search.
class GmailPage {
  const GmailPage(this.ids, this.next);
  final List<String> ids;
  final String? next;
}

/// The two Gmail calls the fill needs. Read-only; runs on the phone.
abstract class GmailReader {
  Future<GmailPage> search(String query, {String? pageToken});
  Future<Map<String, Object?>> message(String id);
}

/// Gmail's REST API with an access token from [GmailAccess]. The token is
/// fetched again once if Google says it expired.
class HttpGmailReader implements GmailReader {
  HttpGmailReader(this._token, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me',
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );

  final Future<String> Function({bool fresh}) _token;
  final Dio _dio;

  Future<Response<Map<String, Object?>>> _get(
    String path,
    Map<String, Object?> q,
  ) async {
    Future<Response<Map<String, Object?>>> go(String t) => _dio.get(
      path,
      queryParameters: q,
      options: Options(headers: {'Authorization': 'Bearer $t'}),
    );
    try {
      return await go(await _token());
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) rethrow;
      return go(await _token(fresh: true));
    }
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    final r = await _get('/messages', {
      'q': query,
      'maxResults': 500,
      'pageToken': ?pageToken,
    });
    final j = r.data ?? const {};
    return GmailPage([
      for (final m in (j['messages'] as List?) ?? const [])
        if (m is Map && m['id'] is String) m['id']! as String,
    ], j['nextPageToken'] as String?);
  }

  @override
  Future<Map<String, Object?>> message(String id) async =>
      (await _get('/messages/$id', {'format': 'full'})).data ?? const {};
}

enum GmailFillPhase {
  connecting,
  searching,
  reading,
  done,
  needsSignIn,
  failed,
}

/// What the fill screen shows while bank emails are read.
@immutable
class GmailFillProgress {
  const GmailFillProgress({
    this.phase = GmailFillPhase.connecting,
    this.found = 0,
    this.read = 0,
    this.added = 0,
    this.matched = 0,
    this.alreadyImported = 0,
    this.newCards = const [],
    this.newestDay,
    this.oldestDay,
    this.truncated = false,
    this.lookbackDay,
    this.lookbackDone = false,
    this.fullHistory = true,
  });

  final GmailFillPhase phase;

  /// Bank emails in the window, and how many are read so far.
  final int found, read;

  /// New payments, and payments already in Pulse that the email confirmed
  /// (a text, a tap, a typed payment).
  final int added, matched;

  /// Left out because a sheet or statement already covers that day.
  final int alreadyImported;

  /// Cards and accounts found in the emails that Pulse did not have.
  final List<String> newCards;
  final CalDate? newestDay, oldestDay;

  /// More bank emails matched than one fill reads: the oldest were left
  /// unread and the "read up to" mark was not advanced, so the next fill
  /// tries the same window again instead of silently skipping history.
  final bool truncated;

  /// How far back this mailbox is read (#428): the oldest day read to the
  /// end, and whether that is the full year. Older months still to read
  /// are read on the next fills.
  final CalDate? lookbackDay;
  final bool lookbackDone;

  /// False on the free plan (#576): the first scan read the last
  /// [freeMailFirstScanDays] days and older months wait for Plus.
  final bool fullHistory;

  bool get running =>
      phase == GmailFillPhase.connecting ||
      phase == GmailFillPhase.searching ||
      phase == GmailFillPhase.reading;

  double get fraction => found == 0 ? 0 : (read / found).clamp(0, 1);

  GmailFillProgress copyWith({
    GmailFillPhase? phase,
    int? found,
    int? read,
    int? added,
    int? matched,
    int? alreadyImported,
    List<String>? newCards,
    CalDate? newestDay,
    CalDate? oldestDay,
    bool? truncated,
    CalDate? lookbackDay,
    bool? lookbackDone,
    bool? fullHistory,
  }) => GmailFillProgress(
    phase: phase ?? this.phase,
    found: found ?? this.found,
    read: read ?? this.read,
    added: added ?? this.added,
    matched: matched ?? this.matched,
    alreadyImported: alreadyImported ?? this.alreadyImported,
    newCards: newCards ?? this.newCards,
    newestDay: newestDay ?? this.newestDay,
    oldestDay: oldestDay ?? this.oldestDay,
    truncated: truncated ?? this.truncated,
    lookbackDay: lookbackDay ?? this.lookbackDay,
    lookbackDone: lookbackDone ?? this.lookbackDone,
    fullHistory: fullHistory ?? this.fullHistory,
  );
}

/// How far back the first fill reads: six months of bank emails is enough to
/// see every card, its bill cycle and a typical month, and stays quick.
const gmailFirstFillDays = 183;

/// Every later fill starts this far before the last one ended, so an email
/// that arrived late is not missed (each message is read once anyway).
const gmailOverlapDays = 2;

/// Most emails one fill reads.
const gmailMaxMessages = 3000;

/// Reads bank alert emails from Gmail **on this phone** and runs each one
/// through the same pipeline as a bank text, so one purchase is one payment
/// whichever way it arrived. Newest emails first: this month is on screen
/// within seconds while older months keep filling in.
///
/// What it never does: upload an email body, or keep more than the alert
/// text (subject plus the top of the body, footers cut) that the ingest
/// pipeline stores on this phone only, never synced, so a payment is never
/// counted twice; add a payment to a
/// stretch the person imported from a sheet or a statement; pop a "Logged"
/// banner for history.
class GmailFillService {
  GmailFillService({
    required this.db,
    required this.pipeline,
    required this.access,
    GmailReader Function(Future<String> Function({bool fresh}) token)?
    readerFor,
    this.batchSize = 25,
    this.concurrency = 6,
    this.maxMessages = gmailMaxMessages,
  }) : _readerFor = readerFor ?? ((t) => HttpGmailReader(t));

  final PulseDatabase db;
  final IngestPipeline pipeline;
  final Future<GmailAccess?> Function(String connectionId) access;
  final GmailReader Function(Future<String> Function({bool fresh}) token)
  _readerFor;
  final int batchSize, concurrency, maxMessages;

  static String syncedKey(String email) =>
      'gmail.filled.${email.toLowerCase()}';

  /// When this mailbox was last read to the end, or null before the first
  /// fill. Kept in the ledger database, so a restored phone carries on from
  /// there instead of starting over.
  Future<DateTime?> lastFilled(String email) async {
    final v = await db.setting(syncedKey(email));
    return v == null ? null : DateTime.tryParse(v);
  }

  /// Reads [conn]'s bank and card alerts. [access] is the person's plan
  /// (#576); without one, the plan [MailGate] holds. Free: the first scan
  /// reads [freeMailFirstScanDays] days and no older months; it marks how
  /// far back it read, so an upgrade later reads the rest of the year once.
  Stream<GmailFillProgress> run(EmailConnection conn, {MailAccess? access}) {
    final out = StreamController<GmailFillProgress>();
    unawaited(
      _run(conn, out.add, access ?? MailGate.current).whenComplete(out.close),
    );
    return out.stream;
  }

  Future<void> _run(
    EmailConnection conn,
    void Function(GmailFillProgress) emit,
    MailAccess plan,
  ) async {
    var p = GmailFillProgress(fullHistory: plan.fullHistory);
    emit(p);
    final started = AppClock.now();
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

    try {
      await token();
    } on ApiException catch (e) {
      emit(
        p.copyWith(
          phase: e.code == 'gmail_needs_reauth' || e.statusCode == 409
              ? GmailFillPhase.needsSignIn
              : GmailFillPhase.failed,
        ),
      );
      return;
    } on Object {
      emit(p.copyWith(phase: GmailFillPhase.failed));
      return;
    }
    final reader = _readerFor(token);
    final last = await lastFilled(conn.email);
    final firstDays = plan.fullHistory
        ? gmailFirstFillDays
        : freeMailFirstScanDays;
    final after = last != null
        ? last.subtract(const Duration(days: gmailOverlapDays))
        : started.subtract(Duration(days: firstDays));
    final historic =
        last == null || started.difference(last) > const Duration(days: 1);
    final lookback = GmailLookback(db);
    // Older months (and the back-fill after an upgrade) are Plus (#576).
    final older = plan.fullHistory
        ? await lookback.window(conn.email, started: started, last: last)
        : null;
    // A free first scan marks the oldest day it reads, so the look-back
    // starts right below it once the person upgrades: nothing skipped,
    // nothing read twice.
    CalDate? freeMark;
    if (!plan.fullHistory &&
        last == null &&
        await lookback.reached(conn.email) == null) {
      freeMark = toDubaiDate(after);
    }

    // 1. Which emails: newest first (Gmail's order).
    p = p.copyWith(
      phase: GmailFillPhase.searching,
      lookbackDay:
          older?.until ?? freeMark ?? await lookback.reached(conn.email),
      lookbackDone: older == null && plan.fullHistory,
    );
    emit(p);
    final ids = <String>[];
    var olderFound = const LookbackSearch({}, truncated: false);
    try {
      String? page;
      do {
        final r = await reader.search(
          bankAlertQuery(toDubaiDate(after).toUtcMidnight()),
          pageToken: page,
        );
        ids.addAll(r.ids);
        page = r.next;
        p = p.copyWith(found: ids.length);
        emit(p);
      } while (page != null && ids.length < maxMessages);
      if (page != null || ids.length > maxMessages) {
        // Newest first: the cap drops the oldest. Say so and keep the old
        // mark below, rather than advancing past unread history.
        if (ids.length > maxMessages) ids.length = maxMessages;
        p = p.copyWith(truncated: true);
      }
      // Then the older months up to a year back (#428), on what is left of
      // this fill's budget. Recent emails first, so they are never cut.
      if (older != null && !p.truncated && ids.length < maxMessages) {
        olderFound = await GmailLookback.search(
          reader,
          older,
          ids,
          max: maxMessages,
          onPage: () => emit(p = p.copyWith(found: ids.length)),
        );
      }
    } on Object catch (e) {
      debugPrint('Gmail search failed: $e');
      emit(p.copyWith(phase: _phaseFor(e)));
      return;
    }

    final cardsBefore = await _accountIds();
    final elsewhere = await _otherMailboxes(
      ids.toSet(),
      older?.from.toUtcMidnight().subtract(dubaiOffset) ?? after,
    );
    p = p.copyWith(phase: GmailFillPhase.reading, found: ids.length);
    emit(p);

    // 2. Read and log them, a batch at a time. Each batch goes into the
    // ledger oldest first, so a hold is seen before the charge that settles
    // it, the way it happened.
    var failures = 0;
    DateTime? oldestOlder;
    for (var i = 0; i < ids.length; i += batchSize) {
      final batch = ids.sublist(i, (i + batchSize).clamp(0, ids.length));
      final mails = <BankEmail>[];
      for (var j = 0; j < batch.length; j += concurrency) {
        final chunk = batch.sublist(
          j,
          (j + concurrency).clamp(0, batch.length),
        );
        final got = await Future.wait(
          chunk.map((id) async {
            try {
              return bankEmailFromGmail(await reader.message(id));
            } on Object catch (e) {
              debugPrint('Gmail message $id failed: $e');
              failures++;
              return null;
            }
          }),
        );
        mails.addAll(got.whereType<BankEmail>());
      }
      mails.sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
      for (final m in mails.where((m) => olderFound.ids.contains(m.id))) {
        if (oldestOlder == null || m.receivedAt.isBefore(oldestOlder)) {
          oldestOlder = m.receivedAt;
        }
      }
      var added = p.added, matched = p.matched, covered = p.alreadyImported;
      CalDate? newest = p.newestDay, oldest = p.oldestDay;
      for (final m in mails) {
        if (elsewhere.has(m)) {
          // The same email, already read from another connected Gmail.
          matched++;
          continue;
        }
        final o = await pipeline.ingest(
          IngestInput(
            channel: TxnSource.email,
            rawText: m.alertText,
            sender: m.from,
            receivedAt: m.receivedAt,
            externalId: 'gmail:${m.id}',
            historic: historic || olderFound.ids.contains(m.id),
          ),
        );
        switch (o.status) {
          case IngestStatus.stored:
            added++;
          case IngestStatus.merged:
            matched++;
          case IngestStatus.ignored
              when o.reason == 'covered_by_import' ||
                  o.reason == 'covered_by_statement':
            covered++;
          default:
            break;
        }
        if (o.status == IngestStatus.stored ||
            o.status == IngestStatus.merged) {
          final d = toDubaiDate(m.receivedAt);
          if (newest == null || d > newest) newest = d;
          if (oldest == null || d < oldest) oldest = d;
        }
      }
      p = p.copyWith(
        read: (i + batch.length).clamp(0, ids.length),
        added: added,
        matched: matched,
        alreadyImported: covered,
        newCards: await _newCards(cardsBefore),
        newestDay: newest,
        oldestDay: oldest,
      );
      emit(p);
    }

    // 3. Done. A run with failed messages keeps the old mark, so they are
    // tried again next time (messages already read are skipped by their id).
    if (failures == 0 && !p.truncated) {
      await db.putSetting(
        syncedKey(conn.email),
        started.toUtc().toIso8601String(),
      );
    }
    if (failures == 0 && freeMark != null && !p.truncated) {
      await lookback.mark(conn.email, freeMark);
    }
    if (failures == 0 && older != null && !p.truncated) {
      final mark = await lookback.record(
        conn.email,
        older,
        truncated: olderFound.truncated,
        oldestRead: oldestOlder,
      );
      p = p.copyWith(lookbackDay: mark, lookbackDone: mark <= older.from);
    }
    await pipeline.reprocessPending();
    emit(p.copyWith(phase: GmailFillPhase.done));
  }

  GmailFillPhase _phaseFor(Object e) {
    if (e is ApiException && e.code == 'gmail_needs_reauth') {
      return GmailFillPhase.needsSignIn;
    }
    if (e is DioException &&
        (e.response?.statusCode == 401 || e.response?.statusCode == 403)) {
      return GmailFillPhase.needsSignIn;
    }
    return GmailFillPhase.failed;
  }

  /// Bank emails already read from another connected Gmail, from [after]
  /// on. A bank that writes to two of a person's addresses sends the same
  /// alert to each, under a different Gmail id; the second copy is the same
  /// payment (#216). [own] is every message this mailbox holds in that
  /// stretch, so its own earlier reads never count as "elsewhere".
  Future<_SeenElsewhere> _otherMailboxes(
    Set<String> own,
    DateTime after,
  ) async {
    final seen = _SeenElsewhere();
    final rows = await (db.select(
      db.rawIngests,
    )..where((r) => r.channel.equals(TxnSource.email.wire))).get();
    for (final r in rows) {
      try {
        final p = jsonDecode(r.payload) as Map;
        final ext = '${p['external_id'] ?? ''}';
        if (!ext.startsWith('gmail:') || own.contains(ext.substring(6))) {
          continue;
        }
        final at = DateTime.tryParse('${p['received_at']}');
        if (at == null || at.isBefore(after)) continue;
        seen.add('${p['raw_text'] ?? ''}', '${p['sender'] ?? ''}', at);
      } on Object {
        continue;
      }
    }
    return seen;
  }

  Future<Set<String>> _accountIds() async => {
    for (final a in await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get())
      a.id,
  };

  /// Cards and accounts that appeared during this fill, as "Bank ••1234".
  Future<List<String>> _newCards(Set<String> before) async {
    final rows = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    return [
      for (final a in rows)
        if (!before.contains(a.id))
          [
            if ((a.institution ?? '').isNotEmpty) a.institution,
            if ((a.last4 ?? '').isNotEmpty) '••${a.last4}' else a.name,
          ].join(' '),
    ];
  }
}

/// Alerts read from other mailboxes, by their words and sender. Gmail stamps
/// each mailbox's copy a little apart, so a copy within [window] is the same
/// email.
class _SeenElsewhere {
  static const window = Duration(minutes: 10);
  final _at = <String, List<DateTime>>{};

  static String _key(String text, String sender) =>
      '${sender.toLowerCase()}|'
      '${text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase()}';

  void add(String text, String sender, DateTime at) =>
      (_at[_key(text, sender)] ??= []).add(at);

  bool has(BankEmail m) =>
      _at[_key(m.alertText, m.from)]?.any(
        (t) => t.difference(m.receivedAt).abs() <= window,
      ) ??
      false;
}
