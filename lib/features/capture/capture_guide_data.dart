import '../../capture/capture_source.dart';
import '../../core/env/env.dart';

/// What the one tap on a guide step does besides moving on.
enum GuideAction { openShortcuts, test, pasteText }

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
    this.sections = const [],
    this.editor = false,
    this.highlightDone = false,
  });

  /// Labelled groups, drawn instead of [rows] when not empty.
  final List<MockSection> sections;

  /// Draws the editor's X and Done buttons.
  final bool editor;
  final bool highlightDone;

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

class MockSection {
  const MockSection(this.label, this.rows);
  final String? label;
  final List<MockRow> rows;
}

class MockRow {
  const MockRow(
    this.label, {
    this.menu,
    this.toggle,
    this.chevron = false,
    this.big = false,
    this.value,
    this.hint = false,
    this.highlight = false,
    this.check = false,
    this.chip,
  });
  final String label;

  /// Value shown with the up-down arrows of an iOS pop-up menu.
  final String? menu;

  /// Draws an iOS switch, on or off.
  final bool? toggle;
  final bool chevron;

  /// A collapsed action row: icon above a bold title, chevron on the right.
  final bool big;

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

/// The automation editor as current iOS shows it: an Automation card, a When
/// card, and a Do card whose action is a collapsed row until tapped.
MockSpec _editor({
  String action = 'Record Payment',
  String when = 'When I tap any of your Wallet passes or payment cards',
  bool openAction = false,
  List<MockRow> fields = const [],
  bool hiRun = false,
  bool hiAction = false,
  bool hiDone = false,
}) => MockSpec(
  editor: true,
  highlightDone: hiDone,
  sections: [
    MockSection(null, [
      MockRow('Automation', menu: 'Run Immediately', highlight: hiRun),
      const MockRow('Notify When Run', toggle: false),
    ]),
    MockSection('When', [MockRow(when, chevron: true)]),
    MockSection('Do', [
      MockRow(
        action,
        big: !openAction,
        chevron: !openAction,
        highlight: hiAction,
      ),
      ...fields,
    ]),
  ],
);

MockSpec _blankAutomation() => const MockSpec(
  title: 'Choose an app',
  rows: [
    MockRow('New Blank Automation', highlight: true),
    MockRow('Phone', value: 'Call Favourites…'),
    MockRow('Photos', value: 'Collections…'),
  ],
);

MockSpec _search(String action) => MockSpec(
  title: 'Add Action',
  search: action,
  highlightSearch: true,
  rows: [MockRow('$action (${Env.appName})', highlight: true)],
);

const _automations = [
  'Time of Day',
  'Alarm',
  'Message',
  'Email',
  'Transaction',
];

List<MockRow> _triggerRows(String pick) => [
  for (final t in _automations) MockRow(t, highlight: t == pick),
];

/// The hand-held steps for [source]. Every label is the one iOS 17 and 18
/// shows. Nothing needs building: Apple's own pickers do the work.
List<GuideStep> guideFor(CaptureSource source) => switch (source) {
  CaptureSource.wallet => _wallet,
  CaptureSource.bankSms => _sms,
  CaptureSource.screenshot => _screenshot,
  CaptureSource.nudge => const [],
};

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
    'Choose Transaction',
    'Scroll down the list and tap Transaction. Some iOS versions call it '
        'Wallet. Same thing.',
    mock: MockSpec(title: 'New Automation', rows: _triggerRows('Transaction')),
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
    'Run Immediately, then Next',
    'Tap Run Immediately (not Run After Confirmation). Leave Notify When Run '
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
  GuideStep(
    'Tap New Blank Automation',
    'iOS now shows a list of apps. Do not pick ${Env.appName} there: that '
        'version cannot receive the payment. Tap New Blank Automation at the '
        'top instead.',
    mock: _blankAutomation(),
  ),
  GuideStep(
    'Add Record Payment',
    'Tap Add Action, type Record Payment in the search box, and tap '
        'Record Payment (${Env.appName}).',
    mock: _search('Record Payment'),
  ),
  GuideStep(
    'Tap Payment, choose Shortcut Input',
    'In the action, tap the light blue word Payment. Above the keyboard, '
        'tap Shortcut Input. Then tap Done at the top right.',
    mock: _editor(
      openAction: true,
      fields: const [
        MockRow('Payment', chip: 'Shortcut Input', highlight: true),
      ],
      hiDone: true,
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
    'Catch every bank text',
    'Leave Sender empty (bank names are usually not in your contacts, so iOS '
        'cannot list them). Tap Message Contains and type AED. Texts that '
        'are not payments are ignored on this phone.',
    mock: MockSpec(
      title: 'Message',
      rows: [
        MockRow('Sender', value: 'Choose'),
        MockRow('Message Contains', value: 'AED', highlight: true),
      ],
    ),
  ),
  const GuideStep(
    'Run Immediately, then Next',
    'Tap Run Immediately (not Run After Confirmation). Leave Notify When Run '
        'off. Then tap Next.',
    mock: MockSpec(
      title: 'Message',
      rows: [
        MockRow('Message Contains', value: 'AED'),
        MockRow('Run Immediately', check: true, highlight: true),
        MockRow('Run After Confirmation'),
      ],
      button: 'Next',
    ),
  ),
  GuideStep(
    'Tap New Blank Automation',
    'iOS now shows a list of apps. Do not pick ${Env.appName} there: that '
        'version cannot receive the text. Tap New Blank Automation at the top '
        'instead.',
    mock: _blankAutomation(),
  ),
  GuideStep(
    'Add Record Bank SMS',
    'Tap Add Action, type Record Bank SMS in the search box, and tap '
        'Record Bank SMS (${Env.appName}).',
    mock: _search('Record Bank SMS'),
  ),
  GuideStep(
    'Tap Message, choose Shortcut Input',
    'In the action, tap the light blue word Message. Above the keyboard, '
        'tap Shortcut Input. Then tap Done at the top right.',
    mock: _editor(
      action: 'Record Bank SMS',
      when: 'When I get a message containing AED',
      openAction: true,
      fields: const [
        MockRow('Message', chip: 'Shortcut Input', highlight: true),
      ],
      hiDone: true,
    ),
  ),
  const GuideStep(
    'Try it',
    'Tap Start test, then have the text below sent to you from your bank or '
        'a friend:\n$bankSmsTestText',
    action: GuideAction.test,
  ),
];

final _screenshot = <GuideStep>[
  GuideStep(
    'Read any screen with two taps',
    'For Tabby and apps that send no text: take a normal screenshot of the '
        'payment, then double-tap the back of your phone. ${Env.appName} '
        'reads the amount and throws the screenshot away. Nothing leaves this '
        'phone. Nothing to build.',
  ),
  const GuideStep(
    'Set Back Tap',
    'Open Settings, then Accessibility, Touch, Back Tap. Tap Double Tap and '
        'pick Capture to Pulse from the list. On iPhone 15 Pro or newer you '
        'can use Settings, Action Button instead.',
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
    'Tap Start test. Take a screenshot of anything showing an amount such '
        'as "AED 45.00", then double-tap the back of the phone. The first '
        'time, tap Allow Full Access when iOS asks about Photos.',
    action: GuideAction.test,
  ),
];
