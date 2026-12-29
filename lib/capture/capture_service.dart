import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../core/analytics/analytics.dart';
import '../core/engine/sms_parser.dart'
    show defaultParserRegistry, isOtpMessage;
import 'capture_config.dart';
import 'capture_platform.dart';
import '../bugreport/bug_log.dart';
import 'capture_source.dart';
import 'captured_event.dart';
import 'ingest_queue.dart';
import 'kv_store.dart';
import 'last_month_mark.dart';
import '../core/engine/dates.dart' show toDubaiDate;
import '../core/engine/institutions.dart';
import 'user_senders.dart';

/// Orchestrates automatic capture: permission flows, draining the native
/// buffer into the persistent [IngestQueue], one-time SMS backfill and uploads.
class CaptureService {
  CaptureService({
    required this.platform,
    required this.queue,
    required this.kv,
    required this.analytics,
    this.config = const CaptureConfig(),
    this.flushInterval = const Duration(minutes: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final CapturePlatform platform;
  final IngestQueue queue;
  final KvStore kv;
  final Analytics analytics;
  final CaptureConfig config;
  final Duration flushInterval;
  final DateTime Function() _clock;

  static const backfillFlagKey = 'capture.sms_backfill_done';

  /// ISO time of the first Apple Pay Shortcut payment received. The guided
  /// iPhone setup watches this to confirm the automation really runs.
  static const shortcutSeenKey = 'capture.shortcut_first_seen';

  Future<DateTime?> shortcutFirstSeen() =>
      sourceFirstSeen(CaptureSource.wallet);

  /// When the first event of [s] arrived, or null if none has yet.
  Future<DateTime?> sourceFirstSeen(CaptureSource s) async {
    final v = await kv.read(s.firstSeenKey);
    return v == null ? null : DateTime.tryParse(v);
  }

  /// When the latest event of [s] arrived. Lets "Test it" tell a fresh event
  /// from one that arrived before the test started.
  Future<DateTime?> sourceLastSeen(CaptureSource s) async {
    final v = await kv.read(s.lastSeenKey);
    return v == null ? null : DateTime.tryParse(v);
  }

  /// When the guide's test input last came through [s]'s shortcut.
  Future<DateTime?> sourceSetupTestAt(CaptureSource s) async {
    final v = await kv.read(s.setupTestKey);
    return v == null ? null : DateTime.tryParse(v);
  }

  /// When [s]'s automation last ran but passed nothing to read, or null when
  /// a real item has arrived since.
  Future<DateTime?> sourceEmptyRunAt(CaptureSource s) async {
    final v = await kv.read(s.emptyRunKey);
    return v == null ? null : DateTime.tryParse(v);
  }

  Future<void> _markSeen(CaptureSource s, DateTime now) async {
    if (await kv.read(s.firstSeenKey) == null) {
      await kv.write(s.firstSeenKey, now.toIso8601String());
    }
    await kv.write(s.lastSeenKey, now.toIso8601String());
  }

  StreamSubscription<void>? _sub;
  Timer? _timer;
  bool _started = false;
  bool _draining = false;
  bool _drainAgain = false;

  /// Starts listening. Safe to call repeatedly; no-op where capture is
  /// unsupported (iOS, web, tests).
  Future<void> start() async {
    if (_started || !platform.supported) return;
    _started = true;
    try {
      await _applyConfig();
      _sub = platform.onPending.listen((_) => unawaited(drain()));
      _timer = Timer.periodic(flushInterval, (_) => unawaited(flush()));
      await drain();
      await backfillIfNeeded();
    } catch (e, s) {
      debugPrint('Capture start failed: $e\n$s');
    }
  }

  late final UserSenders _userSenders = UserSenders(kv);

  /// Pushes the built-in filter plus the person's own bank senders to the
  /// native layer, which persists it for when the app is closed.
  Future<void> _applyConfig() async {
    final mine = await _userSenders.read();
    defaultParserRegistry.setUserSenders(mine);
    await platform.configure(
      config.withExtraSenders([...mine, ...institutions.allSmsSenders]),
    );
  }

  /// Pushes the sender filter again (after a rule pack added sender IDs).
  Future<void> refreshFilter() => _applyConfig();

  /// Banks the person added by showing a text.
  Future<List<String>> addedBanks() => _userSenders.read();

  /// Recent texts that look like a payment, for the "pick one" list. Empty
  /// when reading texts is not allowed.
  Future<List<InboxMessage>> recentPaymentTexts() async {
    if (!platform.supported) return const [];
    try {
      return await platform.recentMessages();
    } on Object catch (e) {
      debugPrint('Recent texts unavailable: $e');
      return const [];
    }
  }

  /// Starts reading texts from [sender] from now on and imports its last
  /// [CaptureConfig.backfillDays] days. Returns how many were found, or null
  /// when [sender] is not usable.
  Future<int?> addBank(String sender) async {
    final id = await _userSenders.add(sender);
    if (id == null) return null;
    if (!platform.supported) return 0;
    await _applyConfig();
    try {
      final n = await platform.backfillSms(days: config.backfillDays);
      await drain();
      return n;
    } on Object catch (e) {
      // Reading old texts may not be allowed; new ones are still captured.
      debugPrint('Bank history import skipped: $e');
      return 0;
    }
  }

  Future<void> removeBank(String sender) async {
    await _userSenders.remove(sender);
    if (platform.supported) await _applyConfig();
  }

  Future<void> dispose() async {
    _timer?.cancel();
    await _sub?.cancel();
    _started = false;
  }

  /// Call when the app returns to the foreground.
  Future<void> onResumed() async {
    if (!_started) return;
    await drain();
  }

  // ---- manual text ------------------------------------------------------------

  /// Takes one bank text that did not arrive through an automation: a
  /// `pulse://ingest?text=..` link, or text pasted into the app. It goes the
  /// same way as an automation's text, so the test step and Home count it.
  /// Returns false when there is nothing to store: empty text or a one-time
  /// code (never queued, parsed or stored).
  ///
  /// The id comes from sender, text and day, so opening the same link twice
  /// does not add a second payment.
  Future<bool> ingestText(String text, {String? sender}) async {
    final body = text.trim();
    if (body.isEmpty || isOtpMessage(body)) return false;
    final now = _clock();
    final from = sender?.trim();
    final day = '${now.year}-${now.month}-${now.day}';
    final id = sha1
        .convert(utf8.encode('${from ?? ''}|${body.toLowerCase()}|$day'))
        .toString()
        .substring(0, 24);
    final event = CapturedEvent(
      id: 'link:$id',
      kind: 'sms',
      body: body,
      sender: (from == null || from.isEmpty) ? null : from,
      timestamp: now,
    );
    await queue.enqueue(event.toPending(now));
    await _markSeen(CaptureSource.bankSms, now);
    await flush();
    return true;
  }

  // ---- queue ---------------------------------------------------------------

  /// Moves everything from the native buffer into the persistent queue, then
  /// uploads. Coalesces overlapping calls.
  Future<void> drain() async {
    if (!platform.supported) return;
    if (_draining) {
      _drainAgain = true;
      return;
    }
    _draining = true;
    try {
      do {
        _drainAgain = false;
        final events = await platform.peekPending();
        if (events.isNotEmpty) {
          final now = _clock();
          for (final e in events) {
            // One-time codes are never queued, parsed or stored anywhere.
            if (isOtpMessage(e.body) || isOtpMessage(e.title ?? '')) continue;
            final src = e.source;
            if (e.isSetupTest) {
              // The guide's own test went through the shortcut: the shortcut
              // is installed and passes its input. Not a payment.
              if (src != null) {
                await kv.write(src.setupTestKey, now.toIso8601String());
                await kv.remove(src.emptyRunKey);
              }
              BugLog.instance.event(
                'capture_setup_test_${src?.name.toLowerCase() ?? 'unknown'}',
              );
              continue;
            }
            if (e.isEmptyRun) {
              // The automation runs but passes nothing. That is not "working":
              // remember it so Home shows the one-time fix, and log what iOS
              // handed over so a bug report says it.
              if (src != null)
                await kv.write(src.emptyRunKey, now.toIso8601String());
              BugLog.instance.event(
                'capture_empty_${src?.name.toLowerCase() ?? 'unknown'}',
              );
              final d = e.diag;
              if (d != null) BugLog.instance.error('Capture empty run: $d');
              continue;
            }
            await queue.enqueue(e.toPending(now));
            if (src != null) {
              await _markSeen(src, now);
              await kv.remove(src.emptyRunKey);
            }
          }
          // Only after the items are durably queued.
          await platform.ackPending([for (final e in events) e.id]);
        }
      } while (_drainAgain);
    } catch (e, s) {
      debugPrint('Capture drain failed: $e\n$s');
    } finally {
      _draining = false;
    }
    await flush();
  }

  Future<FlushResult> flush({bool force = false}) async {
    try {
      final r = await queue.flush(force: force);
      if (r.sent > 0) analytics.track(AnalyticsEvent.firstCapture);
      return r;
    } catch (e) {
      debugPrint('Capture flush failed: $e');
      return FlushResult(remaining: queue.pendingCount.value);
    }
  }

  // ---- permissions -----------------------------------------------------------

  Future<CaptureStatus> status() async {
    if (!platform.supported) return CaptureStatus.unsupported;
    return platform.status();
  }

  /// Asks for RECEIVE_SMS and READ_SMS, reports analytics, and runs the
  /// one-time backfill when reading is allowed.
  Future<CaptureStatus> requestSmsPermissions() async {
    final before = await status();
    final after = await platform.requestSmsPermissions();
    if (!before.smsReceive) _track('sms_receive', after.smsReceive);
    if (!before.smsRead) _track('sms_read', after.smsRead);
    if (after.smsRead) await backfillIfNeeded();
    return after;
  }

  Future<void> openNotificationAccessSettings() =>
      platform.openNotificationAccessSettings();

  Future<void> openAppSettings() => platform.openAppSettings();

  /// Call after the user comes back from the notification-access screen;
  /// records whether they granted it.
  Future<CaptureStatus> onReturnedFromNotificationSettings(
    CaptureStatus before,
  ) async {
    final after = await status();
    if (!before.notificationAccess) {
      _track('notification_access', after.notificationAccess);
    }
    if (after.notificationAccess) unawaited(drain());
    return after;
  }

  void _track(String permission, bool granted) => analytics.track(
    granted
        ? AnalyticsEvent.permissionGranted(permission)
        : AnalyticsEvent.permissionDenied(permission),
  );

  // ---- backfill --------------------------------------------------------------

  /// Reads the last [CaptureConfig.backfillDays] days of bank SMS once.
  /// Returns how many messages were found (0 if skipped).
  Future<int> backfillIfNeeded() async {
    if (!platform.supported) return 0;
    if (await kv.read(backfillFlagKey) != null) return 0;
    final s = await platform.status();
    if (!s.smsRead) return 0;
    final found = await platform.backfillSms(days: config.backfillDays);
    await kv.write(backfillFlagKey, _clock().toUtc().toIso8601String());
    // Past payments came in: "Where last month went" is offered (#729).
    if (found > 0) await offerLastMonth(kv, toDubaiDate(_clock()));
    await drain();
    return found;
  }
}
