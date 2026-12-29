import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../capture/kv_store.dart';
import '../../core/privacy/screen_privacy.dart';

/// Local reminders for document dates and SIPs. Scheduled on the phone; no
/// push service and no server involved.
abstract class Reminders {
  Future<void> init();

  /// Asks the OS for permission; true when allowed (or not needed).
  Future<bool> requestPermission();

  /// Whether the OS shows them, without asking. Null when it cannot be told.
  Future<bool?> allowed();
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
  });
  Future<void> cancel(int id);
}

class NoopReminders implements Reminders {
  const NoopReminders();
  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<bool?> allowed() async => null;
  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
  }) async {}
  @override
  Future<void> cancel(int id) async {}
}

/// Android channel names. The private one is created by `PrivacyChannel.kt`
/// as hidden on the lock screen; the same names are used here so the plugin
/// never renames it.
const remindersChannelName = 'Reminders';
const privateRemindersChannelName = 'Reminders, hidden when locked';

class LocalNotificationReminders implements Reminders {
  LocalNotificationReminders({
    FlutterLocalNotificationsPlugin? plugin,
    Future<bool> Function()? hideOnLockScreen,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _hideOnLockScreen =
           hideOnLockScreen ??
           (() => readHideOnLockScreen(SharedPrefsKvStore()));
  final FlutterLocalNotificationsPlugin _plugin;

  /// Read when each reminder is scheduled, so it also holds for reminders
  /// set up with no app open.
  final Future<bool> Function() _hideOnLockScreen;
  bool _ready = false;

  @override
  Future<void> init() async {
    if (_ready || kIsWeb) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    await init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null)
      return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  @override
  Future<bool?> allowed() async {
    if (kIsWeb) return false;
    await init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) return android.areNotificationsEnabled();
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return (await ios?.checkPermissions())?.isEnabled;
  }

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
  }) async {
    if (kIsWeb) return;
    await init();
    // The instant is what matters, so schedule in UTC and avoid needing the
    // device's zone name.
    final when = tz.TZDateTime.from(at.toUtc(), tz.UTC);
    final hide = await _hideOnLockScreen();
    final text = reminderNoticeText(
      NoticeText(title, body),
      hide: hide,
      platform: defaultTargetPlatform,
    );
    await _plugin.zonedSchedule(
      id: id,
      title: text.title,
      body: text.body,
      scheduledDate: when,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          hide ? privateRemindersChannelId : 'pulse_reminders',
          hide ? privateRemindersChannelName : remindersChannelName,
          channelDescription: 'Document dates and fund SIPs',
          importance: Importance.defaultImportance,
          visibility: hide ? NotificationVisibility.private : null,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancel(int id) async {
    if (kIsWeb) return;
    await init();
    await _plugin.cancel(id: id);
  }
}

/// Test double that remembers what was scheduled.
class RecordingReminders implements Reminders {
  final Map<int, (String, String, DateTime)> scheduled = {};
  bool permitted = true;
  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => permitted;
  @override
  Future<bool?> allowed() async => permitted;
  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
  }) async => scheduled[id] = (title, body, at);
  @override
  Future<void> cancel(int id) async => scheduled.remove(id);
}
