import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;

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

/// What was added to a mailbox since a history mark.
class GmailHistory {
  const GmailHistory({required this.added, required this.mark});

  /// Ids of messages added since the mark. Ids only: no sender, no subject.
  final Set<String> added;

  /// Gmail's history id now: the next mark once these messages were read.
  final String mark;
}

/// Gmail's change list (#753): "what was added since last time?" in one
/// small call, instead of a search and a read of every recent bank email.
abstract class GmailHistoryReader {
  /// The mailbox's history id right now.
  Future<String?> historyId();

  /// Messages added since [mark], or null when Gmail no longer keeps the
  /// history that far back (or there is too much of it): read the normal way.
  Future<GmailHistory?> addedSince(String mark);
}

/// Gmail's REST API with an access token from [GmailAccess]. The token is
/// fetched again once if Google says it expired.
class HttpGmailReader implements GmailReader, GmailHistoryReader {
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

  /// Pages of changes one check reads. More than this since the last check
  /// is not "a few new emails": the normal fill reads it.
  static const maxHistoryPages = 5;

  @override
  Future<String?> historyId() async {
    final v = (await _get('/profile', const {})).data?['historyId'];
    return v == null ? null : '$v';
  }

  @override
  Future<GmailHistory?> addedSince(String mark) async {
    final added = <String>{};
    var now = mark;
    String? page;
    var pages = 0;
    do {
      if (pages++ == maxHistoryPages) return null;
      final Map<String, Object?> j;
      try {
        j =
            (await _get('/history', {
              'startHistoryId': mark,
              'historyTypes': 'messageAdded',
              'maxResults': 500,
              'pageToken': ?page,
            })).data ??
            const {};
      } on DioException catch (e) {
        // Gmail answers 404 for a mark it no longer keeps.
        if (e.response?.statusCode == 404) return null;
        rethrow;
      }
      for (final h in (j['history'] as List?) ?? const []) {
        if (h is! Map) continue;
        for (final a in (h['messagesAdded'] as List?) ?? const []) {
          final m = a is Map ? a['message'] : null;
          final id = m is Map ? m['id'] : null;
          if (id is String) added.add(id);
        }
      }
      if (j['historyId'] != null) now = '${j['historyId']}';
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return GmailHistory(added: added, mark: now);
  }
}

/// What a quick check found (see [GmailFillService.quickCheck]).
@immutable
class QuickMailCheck {
  const QuickMailCheck({
    this.usable = true,
    this.needsSignIn = false,
    this.newIds = const {},
    this.unread = const {},
    this.changed = 0,
    this.newest,
    this.complete = true,
    this.mark,
  });

  /// There is no usable mark: this mailbox has to be read the normal way.
  static const needsFill = QuickMailCheck(usable: false, complete: false);

  /// Offline or Google did not answer: the old mark stays, the next check
  /// asks again.
  static const failed = QuickMailCheck(complete: false);

  final bool usable;
  final bool needsSignIn;

  /// Every message to look at in this check, whoever sent it. Ids only.
  final Set<String> newIds;

  /// Those of [newIds] the bank search did not find.
  final Set<String> unread;

  /// Payments added, or confirmed by the email.
  final int changed;

  /// When Gmail got the newest bank email this check read.
  final DateTime? newest;

  /// Every message this check wanted was read.
  final bool complete;
  final String? mark;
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
    // Taken before the search: anything that arrives while this fill reads
    // is "new" to the next quick check, never lost between the two (#753).
    String? historyMark;
    if (reader is GmailHistoryReader) {
      try {
        historyMark = await (reader as GmailHistoryReader).historyId();
      } on Object {
        // Without a mark the next open simply reads the normal way.
      }
    }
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
      if (historyMark != null) {
        await saveMark(conn.email, historyMark, const {});
      }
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

  // ---- the quick check between fills (#753) ---------------------------------

  static String historyKey(String email) =>
      'gmail.history.${email.toLowerCase()}';

  /// New messages no search has found yet: Gmail's search can trail its own
  /// change list by a few seconds, so they are looked for once more.
  static String waitingKey(String email) =>
      'gmail.waiting.${email.toLowerCase()}';

  /// How long a new message no search finds is looked for again. After that
  /// it is not payment mail; the normal fill still covers it.
  static const waitingFor = Duration(minutes: 10);

  final _tokens = <String, GmailAccess>{};

  Future<String> _cachedToken(String connId, {bool fresh = false}) async {
    final c = _tokens[connId];
    if (!fresh && c != null && c.expiresAt.isAfter(AppClock.now())) {
      return c.token;
    }
    final next = await access(connId);
    if (next == null) throw StateError('Gmail is not available');
    _tokens[connId] = next;
    return next.token;
  }

  Future<Map<String, DateTime>> _waiting(String email) async {
    final raw = await db.setting(waitingKey(email));
    if (raw == null) return {};
    try {
      final oldest = AppClock.now().subtract(waitingFor);
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          if (DateTime.tryParse('${e.value}') case final DateTime at
              when at.isAfter(oldest))
            '${e.key}': at,
      };
    } on Object {
      return {};
    }
  }

  /// Moves [email]'s mark to [mark]. [waiting] are new messages no search
  /// found yet; each is looked for again until [waitingFor] has passed.
  Future<void> saveMark(String email, String mark, Set<String> waiting) async {
    final before = await _waiting(email);
    final now = AppClock.now().toUtc();
    await db.transaction(() async {
      await db.putMark(historyKey(email), mark);
      await db.putMark(
        waitingKey(email),
        jsonEncode({
          for (final id in waiting) id: (before[id] ?? now).toIso8601String(),
        }),
      );
    });
  }

  /// Reads only the bank emails that arrived since the last read (#753).
  ///
  /// Gmail is asked which messages were added since the saved mark. None:
  /// done, nothing is searched or read. Some: the same bank search as a fill
  /// runs, and only emails that are both new and found by it are read, so no
  /// other mail is ever opened. The caller moves the mark ([saveMark]) once
  /// receipts from the same new mail are in too.
  ///
  /// [retries] is for a check started by a mail alert: something did arrive,
  /// so if Gmail does not show it yet it is asked again after each wait.
  Future<QuickMailCheck> quickCheck(
    EmailConnection conn, {
    List<Duration> retries = const [],
  }) async {
    final mark = await db.setting(historyKey(conn.email));
    final last = await lastFilled(conn.email);
    final reader = _readerFor(
      ({bool fresh = false}) => _cachedToken(conn.id, fresh: fresh),
    );
    // A reader that cannot tell what is new waits for the next fill.
    if (reader is! GmailHistoryReader) return QuickMailCheck.failed;
    if (mark == null || last == null) return QuickMailCheck.needsFill;
    try {
      final waiting = (await _waiting(conn.email)).keys.toSet();
      var attempt = 0;
      var ids = <String>{};
      var bank = <String>[];
      String now;
      while (true) {
        final h = await (reader as GmailHistoryReader).addedSince(mark);
        if (h == null) return QuickMailCheck.needsFill;
        now = h.mark;
        ids = {...h.added, ...waiting};
        if (ids.isNotEmpty) {
          bank = [
            for (final id in await _bankIds(reader, last))
              if (ids.contains(id)) id,
          ];
        }
        // Something new that the bank search does not find is almost always
        // other mail: one more look is enough.
        final most = ids.isEmpty ? retries.length : min(1, retries.length);
        if (bank.isNotEmpty || attempt >= most) break;
        await Future<void>.delayed(retries[attempt++]);
      }
      if (ids.isEmpty) return QuickMailCheck(mark: now);

      final elsewhere = bank.isEmpty
          ? _SeenElsewhere()
          : await _otherMailboxes(
              bank.toSet(),
              last.subtract(const Duration(days: gmailOverlapDays)),
            );
      final mails = <BankEmail>[];
      var complete = true;
      for (final id in bank) {
        try {
          final m = bankEmailFromGmail(await reader.message(id));
          if (m != null) mails.add(m);
        } on Object catch (e) {
          debugPrint('Gmail message $id failed: ${e.runtimeType}');
          complete = false;
        }
      }
      mails.sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
      var changed = 0;
      for (final m in mails) {
        if (elsewhere.has(m)) continue;
        final o = await pipeline.ingest(
          IngestInput(
            channel: TxnSource.email,
            rawText: m.alertText,
            sender: m.from,
            receivedAt: m.receivedAt,
            externalId: 'gmail:${m.id}',
            // Mail moved in or restored late is history, not a new payment.
            historic:
                AppClock.now().difference(m.receivedAt) >
                const Duration(days: 1),
          ),
        );
        if (o.status == IngestStatus.stored ||
            o.status == IngestStatus.merged) {
          changed++;
        }
      }
      if (mails.isNotEmpty) await pipeline.reprocessPending();
      return QuickMailCheck(
        newIds: ids,
        unread: ids.difference(bank.toSet()),
        changed: changed,
        newest: mails.isEmpty ? null : mails.last.receivedAt,
        complete: complete,
        mark: now,
      );
    } on Object catch (e) {
      debugPrint('Gmail check failed: ${e.runtimeType}');
      return _phaseFor(e) == GmailFillPhase.needsSignIn
          ? const QuickMailCheck(needsSignIn: true, complete: false)
          : QuickMailCheck.failed;
    }
  }

  /// The ids a fill would read right now, newest first.
  Future<List<String>> _bankIds(GmailReader reader, DateTime last) async {
    final after = last.subtract(const Duration(days: gmailOverlapDays));
    final ids = <String>[];
    String? page;
    do {
      final r = await reader.search(
        bankAlertQuery(toDubaiDate(after).toUtcMidnight()),
        pageToken: page,
      );
      ids.addAll(r.ids);
      page = r.next;
    } while (page != null && ids.length < maxMessages);
    return ids;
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
