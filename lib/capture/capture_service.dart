import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../core/analytics/analytics.dart';
import '../core/engine/sms_parser.dart' show isOtpMessage;
import 'capture_config.dart';
import 'capture_platform.dart';
import 'capture_source.dart';
import 'captured_event.dart';
import 'ingest_queue.dart';
import 'kv_store.dart';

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
      await platform.configure(config);
      _sub = platform.onPending.listen((_) => unawaited(drain()));
      _timer = Timer.periodic(flushInterval, (_) => unawaited(flush()));
      await drain();
      await backfillIfNeeded();
    } catch (e, s) {
      debugPrint('Capture start failed: $e\n$s');
    }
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
            if (e.shortcut?.isPlaceholder ?? false) {
              if (src != null) await _markSeen(src, now);
              continue;
            }
            await queue.enqueue(e.toPending(now));
            if (src != null) await _markSeen(src, now);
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
    await drain();
    return found;
  }
}
