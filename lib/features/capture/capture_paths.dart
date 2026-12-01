import '../../capture/capture_source.dart';
import '../../capture/shortcut_links.dart';
import '../../core/env/env.dart';

/// What the setup list says for one auto-capture path. None of it is
/// required: the app works fully with manual entry and statement import, and
/// auto-capture only saves typing. The how-to lives in capture_guide_data.dart.
class CapturePath {
  const CapturePath({
    required this.source,
    required this.title,
    required this.why,
    required this.testHint,
    required this.failHint,
    this.canRunNow = false,
  });

  final CaptureSource source;
  final String title;
  final String why;
  final String testHint;
  final String failHint;

  /// Offers a "Run it now" button that runs the shortcut by name.
  final bool canRunNow;

  String get shortcutName => source.shortcutName;

  /// The paths offered, best payoff first. "Ask then Capture" still works for
  /// anyone who built it, but is not offered.
  static const guided = [
    CaptureSource.wallet,
    CaptureSource.bankSms,
    CaptureSource.screenshot,
  ];

  static final all = <CapturePath>[
    CapturePath(
      source: CaptureSource.wallet,
      title: 'Apple Pay and Wallet cards',
      why:
          'The biggest win. Every tap-to-pay, including Tabby, lands in '
          '${Env.appName} on its own. About a minute.',
      testHint: 'Tap Start test, then pay with any card you ticked.',
      failHint:
          'No payment arrived. Check the automation says Run Immediately and '
          'that the card you paid with is ticked. Still nothing? Delete it '
          'and start again, but scroll to the top of the app list and tap '
          'New Blank Automation, then Add Action, ${Env.appName}, Record '
          'Payment.',
    ),
    CapturePath(
      source: CaptureSource.bankSms,
      title: 'Bank texts',
      why:
          'Bank alerts are read on this phone, one automation for every bank. '
          'One-time codes are dropped.',
      testHint: 'Tap Start test, then wait for your next bank alert.',
      failHint:
          'No text arrived within 30 seconds. Check Message Contains says AED and '
          'the automation says Run Immediately. A text you send to yourself '
          'may not trigger it; if so, have someone else send it.',
    ),
    CapturePath(
      source: CaptureSource.screenshot,
      title: 'Screenshot with a double tap',
      why:
          'For Tabby and apps that send no text: with the payment on screen, '
          'double-tap the back of the phone. The screenshot is read on the '
          'phone and thrown away.',
      testHint:
          'Tap Start test, screenshot a receipt or alert with an amount, then '
          'double-tap the back of the phone.',
      failHint:
          'Nothing arrived. Take the screenshot first, make sure it shows an '
          'amount such as "AED 45.00", and allow Photos access. Check Back '
          'Tap points at Capture to Pulse.',
    ),
    CapturePath(
      source: CaptureSource.nudge,
      title: 'Ask after shopping apps',
      why: 'When you close a shopping app, one tap logs the order.',
      testHint: 'Screenshot an order screen, then close that shopping app.',
      failHint: 'Nothing arrived. Check the app you closed is ticked.',
    ),
  ];

  static CapturePath of(CaptureSource s) =>
      all.firstWhere((p) => p.source == s);
}
