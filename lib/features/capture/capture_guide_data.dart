import '../../capture/capture_source.dart';
import '../../core/env/env.dart';

/// What the one tap on a guide step does besides moving on.
enum GuideAction {
  openShortcuts,

  /// Opens Shortcuts straight on New Automation.
  createAutomation,

  /// Opens the ready-made shortcut's iCloud link (one-link setup).
  addShortcut,

  /// Opens the added shortcut so its switch can be turned on.
  openShortcut,

  /// Runs the added shortcut with test input and checks it arrived.
  runTest,
  test,
  pasteText,
}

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
  const GuideStep(this.title, this.body, {this.mock, this.action, this.shot});
  final String title;
  final String body;
  final MockSpec? mock;

  /// A real iPhone screenshot of this step (assets/guide/), shown instead of
  /// the drawn [mock]. Taken from a working setup on iOS 26.
  final String? shot;
  final GuideAction? action;
}

/// Text a person can send themselves to prove the bank SMS automation runs.
const bankSmsTestText = 'Purchase of AED 12.00 at TEST using card ending 0000';

/// Said up front in both guides: an automation cannot read the past, so
/// history has to come from a statement or Gmail ("Fill past months").
const guideFromNow =
    'This logs payments from now on: past ones cannot be read back. '
    'Fill past months with a statement or Gmail in setup.';

/// Hint under every guide: iOS wording changes between versions.
const guideLooksDifferent =
    'Looks different on your phone? Shake it to send us a screenshot.';

/// The automation editor as current iOS shows it: an Automation card, a When
/// card, and a Do card whose action is a collapsed row until tapped.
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
/// shows. Nothing needs building: Apple's own pickers do the work. When
/// [oneLink] is true (iOS 27 or later and a ready-made shortcut exists),
/// the shared shortcut carries the automation and setup is three steps.
List<GuideStep> guideFor(CaptureSource source, {bool oneLink = false}) =>
    switch (source) {
      CaptureSource.wallet => oneLink ? _walletLink : _wallet,
      CaptureSource.bankSms => oneLink ? _smsLink : _sms,
      CaptureSource.screenshot => _screenshot,
      CaptureSource.nudge => const [],
    };

// ---- one-link setup (iOS 27 and later) ------------------------------------

GuideStep _addStep(String what, String covers) => GuideStep(
  'Add the $what shortcut',
  'Tap the button below. Shortcuts opens with ${Env.appName}\'s ready-made '
      'automation. Tap Add Shortcut. $covers $guideFromNow',
  action: GuideAction.addShortcut,
  mock: const MockSpec(
    title: 'Add Shortcut',
    button: 'Add Shortcut',
    highlightButton: true,
  ),
);

GuideStep _turnOnStep(String name) => GuideStep(
  'Switch it on',
  'Apple adds shared automations switched off. Tap Open it below, then tap '
      'the switch at the top so it turns green. Then come back here.',
  action: GuideAction.openShortcut,
  mock: MockSpec(
    title: name,
    rows: const [MockRow('Automation', toggle: true, highlight: true)],
  ),
);

final _walletLink = <GuideStep>[
  _addStep(
    'Apple Pay',
    'Every card in Wallet is covered, Tabby too. Nothing leaves this phone.',
  ),
  _turnOnStep('Pulse Wallet Payment'),
  const GuideStep(
    'Test it',
    'Tap Test it. Your phone jumps to Shortcuts for a second and comes back. '
        'No money moves and nothing is added to your spending.',
    action: GuideAction.runTest,
  ),
];

final _smsLink = <GuideStep>[
  _addStep(
    'bank text',
    'It catches texts from every bank. One-time codes are dropped on this '
        'phone.',
  ),
  _turnOnStep('Pulse Bank SMS'),
  const GuideStep(
    'Test it',
    'Tap Test it. Your phone jumps to Shortcuts for a second and comes back. '
        'Nothing is added to your spending.',
    action: GuideAction.runTest,
  ),
];

// ---- hand-built setup (older iOS, or before a ready-made link exists) -----

const _start =
    'Tap the button below. Shortcuts opens on New Automation. If it opens '
    'somewhere else, tap Automation at the bottom, then + at the top right.';

final _wallet = <GuideStep>[
  GuideStep(
    'Start a new automation',
    '$_start Then tap Transaction (some iPhones call it Wallet). About a '
        'minute, once. $guideFromNow',
    action: GuideAction.createAutomation,
    mock: MockSpec(title: 'New Automation', rows: _triggerRows('Transaction')),
  ),
  const GuideStep(
    'Pick cards, Run Immediately, Next',
    'Tap Card and tick the cards you pay with. Tap Run Immediately (not Run '
        'After Confirmation). Leave the rest. Tap Next.',
    mock: MockSpec(
      title: 'Wallet',
      rows: [
        MockRow('Card', value: 'Choose', highlight: true),
        MockRow('Run Immediately', check: true, highlight: true),
        MockRow('Run After Confirmation'),
      ],
      button: 'Next',
    ),
  ),
  GuideStep(
    'Tap Create New Shortcut',
    'iOS asks what the automation should do. Tap Create New Shortcut (some '
        'iPhones call it New Blank Automation). You build the action right '
        'here, inside this automation: no separate shortcut. Do not pick '
        '${Env.appName} from the list of apps: that version cannot receive '
        'the payment.',
    mock: const MockSpec(
      title: 'When I tap any of my Wallet…',
      rows: [
        MockRow('Create New Shortcut', highlight: true),
        MockRow('Phone', value: 'Call Favourites…'),
      ],
    ),
  ),
  GuideStep(
    'Add Record Payment',
    'You now see "Receive transaction as input". Below it, tap Search '
        'Actions, type Record Payment and tap it. It shows as "Record payment '
        'Shortcut Input". Leave Shortcut Input as it is.',
    mock: _search('Record Payment'),
    shot: 'assets/guide/wallet_record_payment.jpg',
  ),
  const GuideStep(
    'Give it the amount, shop and card',
    'iOS only passes the shop name on its own, so point each field at the '
        'payment once. Tap the arrow next to Shortcut Input. Tap Amount, '
        'choose Shortcut Input, then tap the blue Shortcut Input and choose '
        'Amount. Do the same for Merchant (choose Merchant) and Card (choose '
        'Card or Pass). Tap the tick at the top right.',
    mock: MockSpec(
      title: 'When I tap any of my Wallet…',
      rows: [
        MockRow('Record payment', chip: 'Shortcut Input'),
        MockRow('Amount', chip: 'Amount', highlight: true),
        MockRow('Merchant', chip: 'Merchant', highlight: true),
        MockRow('Card', chip: 'Card or Pass', highlight: true),
      ],
    ),
    shot: 'assets/guide/wallet_map_fields.jpg',
  ),
  const GuideStep(
    'Check it says Run Immediately',
    'Back on the automation, the top line must say Run Immediately and Do '
        'says Record Payment. Tap Done.',
    mock: MockSpec(
      title: 'Automation',
      rows: [
        MockRow('Automation', value: 'Run Immediately', highlight: true),
        MockRow('When I tap any of my Wallet passes'),
        MockRow('Record Payment'),
      ],
      button: 'Done',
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
    'Start a new automation',
    '$_start Then tap Message. One automation covers every bank, once. '
        '$guideFromNow',
    action: GuideAction.createAutomation,
    mock: MockSpec(title: 'New Automation', rows: _triggerRows('Message')),
  ),
  const GuideStep(
    'Type AED, Run Immediately, Next',
    'Leave Sender empty. Tap Message Contains and type AED. Tap Run '
        'Immediately (not Run After Confirmation). Tap Next. Texts that are '
        'not payments are ignored on this phone.',
    mock: MockSpec(
      title: 'Message',
      rows: [
        MockRow('Sender', value: 'Choose'),
        MockRow('Message Contains', value: 'AED', highlight: true),
        MockRow('Run Immediately', check: true, highlight: true),
      ],
      button: 'Next',
    ),
  ),
  GuideStep(
    'Tap Create New Shortcut',
    'iOS asks what the automation should do. Tap Create New Shortcut (some '
        'iPhones call it New Blank Automation). You build the action right '
        'here, inside this automation: no separate shortcut. Do not pick '
        '${Env.appName} from the list of apps: that version cannot receive '
        'the text.',
    mock: const MockSpec(
      title: 'When I Get a Message Contai…',
      rows: [
        MockRow('Create New Shortcut', highlight: true),
        MockRow('Phone', value: 'Call Favourites…'),
      ],
    ),
  ),
  GuideStep(
    'Add Record Bank SMS',
    'You now see "Receive messages as input". Below it, tap Search Actions, '
        'type Record Bank SMS and tap it. It shows as "Record bank text '
        'Shortcut Input".',
    mock: _search('Record Bank SMS'),
    shot: 'assets/guide/sms_record_bank_text.jpg',
  ),
  const GuideStep(
    'Tap Shortcut Input, choose Content',
    'Tap the blue words Shortcut Input inside Record bank text and choose '
        'Content (the text of the message). Then tap the tick at the top right.',
    mock: MockSpec(
      title: 'When I Get a Message Contai…',
      rows: [
        MockRow('Receive messages as input'),
        MockRow('Record bank text', chip: 'Content', highlight: true),
      ],
    ),
  ),
  const GuideStep(
    'Check it says Run Immediately',
    'Back on the automation, the top line must say Run Immediately, When says '
        "When I Get a Message Containing 'aed', and Do says Record Bank SMS. "
        'Tap Done.',
    mock: MockSpec(
      title: 'Automation',
      rows: [
        MockRow('Automation', value: 'Run Immediately', highlight: true),
        MockRow("When I Get a Message Containing 'aed'"),
        MockRow('Record Bank SMS'),
      ],
      button: 'Done',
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
