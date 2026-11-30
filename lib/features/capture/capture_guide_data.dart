import '../../capture/capture_source.dart';
import '../../core/env/env.dart';

/// What the one tap on a guide step does besides moving on.
enum GuideAction { openShortcuts, install, test }

/// A drawing of the iOS screen the person should be looking at. Data only, so
/// the guide stays testable; [IosMock] draws it.
class MockSpec {
  const MockSpec({
    this.title,
    this.rows = const [],
    this.tab,
    this.plus = false,
    this.search,
    this.button,
    this.highlightPlus = false,
    this.highlightTab = false,
    this.highlightSearch = false,
    this.highlightButton = false,
    this.caption,
  });

  /// Navigation title, centred.
  final String? title;
  final List<MockRow> rows;

  /// Selected bottom tab (0 Shortcuts, 1 Automation, 2 Gallery). Null hides
  /// the tab bar.
  final int? tab;

  /// Shows a + at the top right.
  final bool plus;
  final String? search;
  final String? button;
  final bool highlightPlus;
  final bool highlightTab;
  final bool highlightSearch;
  final bool highlightButton;

  /// Small grey line under the rows, as iOS shows under a group.
  final String? caption;
}

class MockRow {
  const MockRow(
    this.label, {
    this.value,
    this.hint = false,
    this.highlight = false,
    this.check = false,
    this.chip,
  });
  final String label;

  /// Grey text on the right, such as "Choose".
  final String? value;

  /// Draws the label faded, like a field that is still empty.
  final bool hint;
  final bool highlight;
  final bool check;

  /// A blue variable chip drawn after the label, such as "Shortcut Input".
  final String? chip;
}

class GuideStep {
  const GuideStep(this.title, this.body, {this.mock, this.action});
  final String title;
  final String body;
  final MockSpec? mock;
  final GuideAction? action;
}

/// Text a person can send themselves to prove the bank SMS automation runs.
const bankSmsTestText = 'Purchase of AED 12.00 at TEST using card ending 0000';

/// Hint under every guide: iOS wording changes between versions.
const guideLooksDifferent =
    'Looks different on your phone? Shake it to send us a screenshot.';

const _automations = ['Time of Day', 'Alarm', 'Message', 'Email', 'Wallet'];

List<MockRow> _triggerRows(String pick) => [
  for (final t in _automations) MockRow(t, highlight: t == pick),
];

/// The hand-held steps for [source]. Every label is the one iOS 17 and 18
/// show in the Shortcuts app. [link] is the iCloud share link of the one
/// shortcut that can be shared (screenshot); null when it is not published.
List<GuideStep> guideFor(CaptureSource source, {Uri? link}) => switch (source) {
  CaptureSource.wallet => _wallet,
  CaptureSource.bankSms => _sms,
  CaptureSource.screenshot => _screenshot(link),
  CaptureSource.nudge => const [],
};

/// Whether the guide for [source] is hand-built. Apple does not let anyone
/// share an automation, so wallet and bank SMS are always built by the user.
bool guideNeedsLink(CaptureSource s) => s == CaptureSource.screenshot;

const _intro =
    'Apple only lets you build this yourself, so Pulse cannot do it '
    'for you. It takes about a minute and you only do it once.';

final _wallet = <GuideStep>[
  GuideStep(
    'Every Apple Pay tap, logged for you',
    '$_intro Tabby and every card in Wallet are covered. Nothing leaves this '
        'phone.',
  ),
  const GuideStep(
    'Open Shortcuts',
    'Tap Open Shortcuts below. Then tap Automation at the bottom.',
    action: GuideAction.openShortcuts,
    mock: MockSpec(title: 'Shortcuts', tab: 0, highlightTab: true),
  ),
  const GuideStep(
    'Tap the plus',
    'On the Automation tab, tap + at the top right (it may say New Automation).',
    mock: MockSpec(
      title: 'Automation',
      tab: 1,
      plus: true,
      highlightPlus: true,
    ),
  ),
  GuideStep(
    'Choose Wallet',
    'Scroll down the list and tap Wallet.',
    mock: MockSpec(title: 'New Automation', rows: _triggerRows('Wallet')),
  ),
  const GuideStep(
    'Pick your cards',
    'Tap Card and tick the cards you pay with. Leave Merchant and Category '
        'alone.',
    mock: MockSpec(
      title: 'Wallet',
      rows: [
        MockRow('Card', value: 'Choose', highlight: true),
        MockRow('Category', value: 'Choose'),
        MockRow('Merchant', value: 'Choose'),
      ],
    ),
  ),
  const GuideStep(
    'Choose Run Immediately',
    'Under the cards, tap Run Immediately. If you see Notify When Run, turn it '
        'off. Then tap Next.',
    mock: MockSpec(
      title: 'Wallet',
      rows: [
        MockRow('Run Immediately', check: true, highlight: true),
        MockRow('Run After Confirmation'),
        MockRow('Notify When Run', value: 'Off'),
      ],
      button: 'Next',
    ),
  ),
  const GuideStep(
    'New Blank Automation',
    'Tap New Blank Automation, then Add Action.',
    mock: MockSpec(
      title: 'New Automation',
      rows: [MockRow('New Blank Automation', highlight: true)],
    ),
  ),
  GuideStep(
    'Find ${Env.appName}',
    'In the search box type ${Env.appName}. Under ${Env.appName} tap '
        'Record Payment.',
    mock: MockSpec(
      title: 'Add Action',
      search: Env.appName,
      highlightSearch: true,
      rows: [MockRow('Record Payment', highlight: true)],
    ),
  ),
  const GuideStep(
    'Fill in Amount',
    'Tap the faded Amount field and pick Shortcut Input from the list above '
        'the keyboard. A blue Shortcut Input chip appears.',
    mock: MockSpec(
      title: 'New Automation',
      rows: [
        MockRow('Record', chip: 'Shortcut Input', highlight: true),
        MockRow('Amount', hint: true),
      ],
    ),
  ),
  const GuideStep(
    'Make that chip say Amount',
    'Tap the blue Shortcut Input chip and choose Amount from the list. The '
        'chip now says Amount.',
    mock: MockSpec(
      title: 'Amount',
      rows: [
        MockRow('Shortcut Input'),
        MockRow('Amount', check: true, highlight: true),
        MockRow('Merchant'),
        MockRow('Card'),
      ],
    ),
  ),
  const GuideStep(
    'Do the same for Merchant',
    'Tap Merchant, pick Shortcut Input, tap the blue chip and choose '
        'Merchant. Card is optional, skip it. Then tap Done.',
    mock: MockSpec(
      title: 'New Automation',
      rows: [
        MockRow('Amount', chip: 'Amount'),
        MockRow('Merchant', chip: 'Merchant', highlight: true),
        MockRow('Card', hint: true),
      ],
      button: 'Done',
      highlightButton: true,
    ),
  ),
  const GuideStep(
    'Try it',
    'Tap Start test, then pay with a card you ticked. Even a small Apple Pay '
        'payment works. We will show a tick when it arrives.',
    action: GuideAction.test,
  ),
];

final _sms = <GuideStep>[
  GuideStep(
    'Bank texts, logged for you',
    '$_intro Make one for each bank. One-time codes are dropped on this '
        'phone.',
  ),
  const GuideStep(
    'Open Shortcuts',
    'Tap Open Shortcuts below. Then tap Automation at the bottom.',
    action: GuideAction.openShortcuts,
    mock: MockSpec(title: 'Shortcuts', tab: 0, highlightTab: true),
  ),
  const GuideStep(
    'Tap the plus',
    'On the Automation tab, tap + at the top right.',
    mock: MockSpec(
      title: 'Automation',
      tab: 1,
      plus: true,
      highlightPlus: true,
    ),
  ),
  GuideStep(
    'Choose Message',
    'Tap Message.',
    mock: MockSpec(title: 'New Automation', rows: _triggerRows('Message')),
  ),
  const GuideStep(
    'Pick your bank',
    'Tap Sender and choose your bank, for example ADCB. Pick it from your '
        'contacts or type the name the texts come from.',
    mock: MockSpec(
      title: 'Message',
      rows: [
        MockRow('Sender', value: 'Choose', highlight: true),
        MockRow('Message Contains', value: 'Choose'),
      ],
    ),
  ),
  const GuideStep(
    'Choose Run Immediately',
    'Tap Run Immediately and turn Notify When Run off. Then tap Next.',
    mock: MockSpec(
      title: 'Message',
      rows: [
        MockRow('Run Immediately', check: true, highlight: true),
        MockRow('Run After Confirmation'),
        MockRow('Notify When Run', value: 'Off'),
      ],
      button: 'Next',
    ),
  ),
  const GuideStep(
    'New Blank Automation',
    'Tap New Blank Automation, then Add Action.',
    mock: MockSpec(
      title: 'New Automation',
      rows: [MockRow('New Blank Automation', highlight: true)],
    ),
  ),
  GuideStep(
    'Find ${Env.appName}',
    'Search ${Env.appName} and tap Record Bank SMS. Message should already '
        'show Shortcut Input. If it does not, tap Message and pick Shortcut '
        'Input. Tap Done.',
    mock: MockSpec(
      title: 'Add Action',
      search: Env.appName,
      highlightSearch: true,
      rows: [MockRow('Record Bank SMS', highlight: true)],
    ),
  ),
  const GuideStep(
    'Another bank?',
    'Repeat the same steps for each bank you get texts from. Each one takes '
        'about 30 seconds. Come back here when you are ready to test.',
  ),
  const GuideStep(
    'Try it',
    'Tap Start test, then have the text below sent to you from your bank or '
        'a friend:\n$bankSmsTestText',
    action: GuideAction.test,
  ),
];

List<GuideStep> _screenshot(Uri? link) => [
  GuideStep(
    'Read any screen by double-tapping',
    'For Tabby and apps that send no text: when a payment is on screen, '
        'tap the back of your phone twice. ${Env.appName} reads the amount '
        'and throws the screenshot away. Nothing leaves this phone.',
  ),
  if (link != null)
    const GuideStep(
      'Add the shortcut',
      'Tap Add Shortcut, then Add Shortcut again. It is called '
          '"Capture to Pulse".',
      action: GuideAction.install,
    )
  else ...[
    const GuideStep(
      'Start a new shortcut',
      'Tap Open Shortcuts, then tap Shortcuts at the bottom and + at the top '
          'right.',
      action: GuideAction.openShortcuts,
      mock: MockSpec(
        title: 'Shortcuts',
        tab: 0,
        plus: true,
        highlightPlus: true,
      ),
    ),
    GuideStep(
      'Add two actions',
      'Search Take Screenshot and add it. Then search ${Env.appName} and add '
          'Capture to Pulse. It connects to the screenshot on its own.',
      mock: const MockSpec(
        title: 'New Shortcut',
        rows: [
          MockRow('Take Screenshot', highlight: true),
          MockRow('Capture to Pulse', highlight: true),
        ],
      ),
    ),
    const GuideStep(
      'Name it',
      'Tap the name at the top, choose Rename, type Capture to Pulse and '
          'tap Done.',
      mock: MockSpec(
        title: 'Capture to Pulse',
        rows: [MockRow('Take Screenshot'), MockRow('Capture to Pulse')],
        button: 'Done',
        highlightButton: true,
      ),
    ),
  ],
  const GuideStep(
    'Set Back Tap',
    'Open Settings, then Accessibility, Touch, Back Tap. Tap Double Tap and '
        'choose Capture to Pulse. On iPhone 15 Pro or newer you can use '
        'Settings, Action Button, Shortcut instead.',
    mock: MockSpec(
      title: 'Double Tap',
      rows: [
        MockRow('None'),
        MockRow('Capture to Pulse', check: true, highlight: true),
      ],
    ),
  ),
  const GuideStep(
    'Try it',
    'Tap Start test. Show any receipt or alert with an amount such as '
        '"AED 45.00" and double-tap the back of the phone.',
    action: GuideAction.test,
  ),
];
