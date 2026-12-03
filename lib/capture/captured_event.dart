import 'package:flutter/foundation.dart';

import '../data/api/dto.dart';
import '../data/api/ingest_api.dart';
import 'apple_shortcut.dart';
import 'capture_source.dart';
import 'ingest_queue.dart';
import 'shortcut_links.dart' show setupTestMarker;

/// A raw SMS or notification handed over by the Android layer.
@immutable
class CapturedEvent {
  const CapturedEvent({
    required this.id,
    required this.kind,
    required this.body,
    required this.timestamp,
    this.sender,
    this.title,
    this.app,
    this.shortcut,
    this.diag,
  });

  /// What an iPhone automation passed when it passed nothing usable
  /// ("payment_unset", "message_empty"...). Never payment data.
  final String? diag;

  /// An automation ran but handed over nothing to read: a Wallet tap with no
  /// amount, or a bank-text run with no text. Proof the automation runs, and
  /// a sign its input is not mapped.
  bool get isEmptyRun =>
      (shortcut?.isPlaceholder ?? false) ||
      (kind == 'sms' && body.trim().isEmpty);

  /// The guide's "Test it" input, sent through the shortcut by Pulse
  /// itself. Proves the shortcut and its input work; never a transaction.
  bool get isSetupTest {
    final tx = shortcut;
    final text = tx != null ? tx.merchant : body;
    return text.toUpperCase().contains(setupTestMarker);
  }

  /// An item the iOS App Intent left in the native inbox: its fields are
  /// already structured, so no parsing is needed.
  factory CapturedEvent.fromShortcut(
    String id,
    ShortcutTransaction tx, {
    String? diag,
  }) => CapturedEvent(
    id: id,
    kind: 'apple_shortcut',
    body: '',
    timestamp: tx.timestamp,
    shortcut: tx,
    diag: diag,
  );

  /// Set for [kind] `apple_shortcut`.
  final ShortcutTransaction? shortcut;

  /// Which guided iPhone capture path produced this event, or null for
  /// Android notifications.
  CaptureSource? get source {
    final tx = shortcut;
    if (tx != null) {
      return tx.viaNudge
          ? CaptureSource.nudge
          : (tx.viaScreenshot
                ? CaptureSource.screenshot
                : CaptureSource.wallet);
    }
    return kind == 'sms' ? CaptureSource.bankSms : null;
  }

  /// Stable id computed natively (hash of sender/app + text + day) so the live
  /// receiver and the inbox backfill produce the same id for the same message.
  final String id;

  /// `sms` or `notification`.
  final String kind;
  final String body;
  final DateTime timestamp;
  final String? sender;
  final String? title;

  /// Android package name for notifications.
  final String? app;

  factory CapturedEvent.fromMap(Map<Object?, Object?> m) => CapturedEvent(
    id: m['id']! as String,
    kind: m['kind']! as String,
    body: (m['body'] as String?) ?? '',
    sender: m['sender'] as String?,
    title: m['title'] as String?,
    app: m['app'] as String?,
    timestamp: DateTime.fromMillisecondsSinceEpoch((m['ts'] as num).toInt()),
  );

  PendingIngest toPending(DateTime now) {
    final tx = shortcut;
    if (tx != null) return tx.toPending(now);
    final isSms = kind == 'sms';
    // Tabby puts the amount in the notification title and the card limit in
    // the body, so the parser needs both.
    final tabby = !isSms && (app ?? '').toLowerCase().contains('tabby');
    final dto = IngestRequestDto(
      rawText: tabby && (title ?? '').isNotEmpty ? '$title. $body' : body,
      institution: tabby ? 'tabby' : null,
      sender: isSms ? sender : null,
      title: isSms ? null : title,
      appName: isSms ? null : app,
      receivedAt: timestamp,
      externalId: id,
    );
    return PendingIngest(
      id: id,
      channel: isSms ? IngestChannel.sms : IngestChannel.notification,
      payload: dto.toJson(),
      createdAt: now,
    );
  }
}
