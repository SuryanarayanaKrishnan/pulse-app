import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/capture_platform.dart' show CaptureStatus;
import '../../capture/providers.dart';
import '../../capture/shortcut_links.dart';
import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/widgets.dart';
import '../../data/gmail_fill_providers.dart';

/// Which steps this phone needs so a new email starts a check with Pulse
/// closed (#754, #755).
enum LiveMailWay {
  /// iOS 27 and later: an automation on the Gmail app's alert.
  iosAlert,

  /// Older iOS: an automation on an email in Apple Mail.
  iosMail,

  /// Android: Notification access.
  android,
}

/// The first iOS whose automations can start from an app's notification.
const notificationTriggerIos = 27;

final liveMailWayProvider = Provider<LiveMailWay>((ref) {
  if (!kIsWeb && Platform.isAndroid) return LiveMailWay.android;
  final ios = ref.watch(iosMajorVersionProvider);
  return ios == null || ios >= notificationTriggerIos
      ? LiveMailWay.iosAlert
      : LiveMailWay.iosMail;
});

const checkMailAction = 'Check for new mail';

/// The steps, in order. Plain words: iOS words its screens a little
/// differently between versions.
List<(String, String)> liveMailSteps(LiveMailWay way) => switch (way) {
  LiveMailWay.iosAlert => [
    (
      'Let Gmail tell you about bank emails',
      'In the Gmail app, open Settings, your account, Email notifications. '
          'Gmail alerts only for Primary unless you change it, and bank '
          'emails often go to Updates.',
    ),
    (
      'Start an automation',
      'Tap Open Shortcuts below, pick Notification, then choose the Gmail '
          'app. No filter is needed.',
    ),
    (
      'Let it run by itself',
      'Choose Run Immediately, or turn off Confirm Before Run.',
    ),
    (
      'Add the action',
      'Search for ${Env.appName}, add "$checkMailAction", then tap Done.',
    ),
  ],
  LiveMailWay.iosMail => [
    (
      'Have your Gmail in Apple Mail',
      'iPhone Settings, Apps, Mail, Mail Accounts. Then tap Fetch New Data '
          'and pick the shortest time: Apple Mail looks for Gmail on a '
          'timer, so this way can take a while.',
    ),
    (
      'Start an automation',
      'Tap Open Shortcuts below, pick Email, and choose your Gmail under '
          'Account.',
    ),
    ('Let it run by itself', 'Choose Run Immediately.'),
    (
      'Add the action',
      'Search for ${Env.appName}, add "$checkMailAction", then tap Done.',
    ),
  ],
  LiveMailWay.android => [
    (
      'Allow Notification access',
      'Tap the button below and switch ${Env.appName} on. The alert of a '
          'mail app is only a signal: ${Env.appName} does not read what it '
          'says, it looks in the Gmail you connected.',
    ),
    (
      'Let Gmail tell you about bank emails',
      'In the Gmail app, open Settings, your account, Email notifications. '
          'Gmail alerts only for Primary unless you change it, and bank '
          'emails often go to Updates.',
    ),
  ],
};

/// "Working. The last new email was in Pulse 14 seconds after it arrived."
String liveMailStatus(MailAlertStatus s, {DateTime? now}) {
  final last = s.last;
  if (last == null) {
    return 'Not used yet. New emails show when you open ${Env.appName}.';
  }
  final d = s.delaySeconds;
  if (d == null) {
    return 'Working. Last check ${_ago(last, now ?? AppClock.now())}.';
  }
  final took = d < 120
      ? '$d ${d == 1 ? 'second' : 'seconds'}'
      : d < 7200
      ? '${(d / 60).round()} minutes'
      : '${(d / 3600).round()} hours';
  return 'Working. The last new bank email was here $took after it arrived.';
}

String _ago(DateTime t, DateTime now) {
  final m = now.difference(t).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m ${m == 1 ? 'minute' : 'minutes'} ago';
  final h = m ~/ 60;
  if (h < 48) return '$h ${h == 1 ? 'hour' : 'hours'} ago';
  return '${h ~/ 24} days ago';
}

Future<void> showLiveMailSheet(BuildContext context) =>
    showPulseSheet<void>(context, builder: (_) => const LiveMailSheet());

class LiveMailSheet extends ConsumerStatefulWidget {
  const LiveMailSheet({super.key});
  @override
  ConsumerState<LiveMailSheet> createState() => _LiveMailSheetState();
}

class _LiveMailSheetState extends ConsumerState<LiveMailSheet>
    with WidgetsBindingObserver {
  CaptureStatus? _access;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    ref.invalidate(mailAlertStatusProvider);
    _load();
  }

  Future<void> _load() async {
    if (ref.read(liveMailWayProvider) != LiveMailWay.android) return;
    final s = await ref.read(captureServiceProvider).status();
    if (mounted) setState(() => _access = s);
  }

  @override
  Widget build(BuildContext context) {
    final way = ref.watch(liveMailWayProvider);
    final status = ref.watch(mailAlertStatusProvider).value;
    final steps = liveMailSteps(way);
    final on = _access?.notificationAccess ?? false;
    final c = context.pc;
    return SheetScaffold(
      title: 'New emails, sooner',
      subtitle:
          'A new bank email can start a check by itself, with ${Env.appName} '
          'closed.',
      footer: PrimaryButton(
        key: const Key('live_mail_open'),
        label: way == LiveMailWay.android
            ? (on ? 'Notification access is on' : 'Open settings')
            : 'Open Shortcuts',
        secondary: on,
        onPressed: () => way == LiveMailWay.android
            ? ref.read(captureServiceProvider).openNotificationAccessSettings()
            : ref.read(urlOpenerProvider)(ShortcutDeepLinks.createAutomation),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            status == null ? '' : liveMailStatus(status),
            key: const Key('live_mail_status'),
            style: context.tt.bodyMedium!.copyWith(
              color: status?.last == null ? c.textSecondary : c.positive,
            ),
          ),
          const SizedBox(height: Space.lg),
          for (final (i, (title, body)) in steps.indexed) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Text('${i + 1}', style: context.tt.titleSmall),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.tt.titleSmall),
                      const SizedBox(height: Space.xs),
                      Text(body, style: context.tt.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
          ],
        ],
      ),
    );
  }
}
