/// Everything that can leave the phone, written down once, in plain words.
///
/// The privacy screen is drawn from this list, and `test/privacy/` fails when
/// code that talks to a network is added without an entry here, or when an
/// entry points at a file that no longer exists. So the screen cannot quietly
/// drift away from what the app does.
library;

/// When a flow runs.
enum FlowTrigger {
  /// Only after the person turns it on or starts it (a switch, a button).
  optIn('Only if you turn it on'),

  /// On from the start, with a switch to turn it off.
  onByDefault('On until you turn it off'),

  /// Runs by itself, but carries nothing about the person.
  automaticNoPersonalData('Automatic, nothing about you');

  const FlowTrigger(this.label);
  final String label;
}

/// One way data can leave the phone.
class DataFlow {
  const DataFlow({
    required this.id,
    required this.title,
    required this.trigger,
    required this.leaves,
    required this.never,
    required this.offline,
    required this.code,
  });

  final String id;
  final String title;
  final FlowTrigger trigger;

  /// What is sent, in plain words.
  final String leaves;

  /// What is not sent.
  final String never;

  /// What happens with no connection.
  final String offline;

  /// Source files that make the call. The test suite checks they exist and
  /// that every file that uses the network is claimed by some flow.
  final List<String> code;
}

/// What is kept on the phone, and where.
class LocalStore {
  const LocalStore(this.title, this.text);
  final String title;
  final String text;
}

const localStores = <LocalStore>[
  LocalStore(
    'Your money',
    'Payments, cards, budgets, goals, assets, splits you keep here and the '
        'family vault live in a database on this phone, locked with a key '
        'kept in the phone\'s secure storage.',
  ),
  LocalStore(
    'Bank messages and notifications',
    'The text of the messages and notifications Pulse reads to log a payment '
        'is read on the phone and stays there. It is never uploaded, and it '
        'is left out of backup and sync.',
  ),
  LocalStore(
    'Statements, photos and documents',
    'Statement files you import, their passwords, and photos of jewellery or '
        'papers are opened and read on the phone.',
  ),
  LocalStore(
    'Categories and habits',
    'Which shop belongs in which category, and what you fixed, is learned and '
        'kept on the phone.',
  ),
];

/// Every flow that leaves the phone.
const dataFlows = <DataFlow>[
  DataFlow(
    id: 'backup',
    title: 'Encrypted backup',
    trigger: FlowTrigger.optIn,
    leaves:
        'Your data, scrambled on the phone with a key only you hold, then '
        'uploaded so a new phone can restore it.',
    never:
        'The key or your recovery phrase. We cannot read the backup, and '
        'cannot recover it for you.',
    offline: 'Waits and tries again when you are back online.',
    code: [
      'lib/backup/supabase_backup_provider.dart',
      'lib/backup/backup_providers.dart',
      'lib/backup/backup_controller.dart',
      'lib/backup/restore_flow.dart',
      'lib/backup/background.dart',
    ],
  ),
  DataFlow(
    id: 'sync',
    title: 'Sync between your phones',
    trigger: FlowTrigger.optIn,
    leaves:
        'Changes to the lists you choose to sync (payments, cards, budgets, '
        'goals, assets and similar), scrambled before upload.',
    never:
        'Bank message text, caches, and per-phone settings. These are left '
        'out by an allow-list in the code, so a new kind of data does not '
        'sync until someone adds it on purpose.',
    offline: 'Changes queue on the phone and send later.',
    code: [
      'lib/sync/supabase_sync_transport.dart',
      'lib/sync/sync_providers.dart',
      'lib/core/sync/sync_scope.dart',
    ],
  ),
  DataFlow(
    id: 'household',
    title: 'Household sharing',
    trigger: FlowTrigger.optIn,
    leaves:
        'What you share with people you invite, scrambled with a key that '
        'only the members\' phones hold.',
    never: 'The key. Anything you did not choose to share.',
    offline: 'Shared items update when you are back online.',
    code: [
      'lib/share/relay_transport.dart',
      'lib/household/household_providers.dart',
      'lib/features/family/family_screen.dart',
    ],
  ),
  DataFlow(
    id: 'vault_relay',
    title: 'Family vault hand-over',
    trigger: FlowTrigger.optIn,
    leaves:
        'A sealed file for your nominee, and a one-way fingerprint of the '
        'claim code. The file is opened only with a code you gave them.',
    never: 'The claim code, and the vault contents in readable form.',
    offline: 'Setting up and checking in need a connection.',
    code: ['lib/data/http_relay.dart'],
  ),
  DataFlow(
    id: 'account',
    title: 'Sign-in',
    trigger: FlowTrigger.optIn,
    leaves:
        'Your email address, to send you a sign-in code. Sign-in is needed '
        'only for backup, sync, splitting with other people and Gmail.',
    never: 'Anything from your ledger.',
    offline:
        'Staying signed in works offline. Everything that holds your own '
        'data works without an account.',
    code: [
      'lib/features/auth/session.dart',
      'lib/features/auth/auth_link.dart',
      'lib/features/auth/sign_in_screen.dart',
      'lib/main.dart',
    ],
  ),
  DataFlow(
    id: 'splits',
    title: 'Splits with other people',
    trigger: FlowTrigger.optIn,
    leaves:
        'A group you invite a friend to, scrambled with a key that only the '
        "group's phones hold. To see which contacts use Pulse, only a "
        'one-way fingerprint of each number is checked.',
    never:
        'The key, names, amounts or who is in a group in readable form. '
        'Phone numbers in a group. Splits you keep only for yourself stay on '
        'the phone.',
    offline: 'Splits work offline. Shared changes go out when you are back.',
    code: [
      'lib/share/relay_transport.dart',
      'lib/data/split_share_service.dart',
      'lib/core/splitshare/split_share.dart',
      'lib/data/api/api_pulse_repository.dart',
      'lib/data/api/api_exception.dart',
      'lib/core/network/api_client.dart',
      'lib/core/network/cloud_access.dart',
    ],
  ),
  DataFlow(
    id: 'gmail',
    title: 'Gmail bank emails',
    trigger: FlowTrigger.optIn,
    leaves:
        'If you connect Gmail, our server keeps the read-only Google sign-in '
        '(encrypted) and hands this phone a one-hour key. The phone itself '
        'fetches your banks\' alert emails and reads them there; the '
        'emails never reach our server. Statement PDFs are fetched by the '
        'server as the bank sent them (still locked) and opened on the phone '
        'with a password saved here. In builds that sign in to Google on the '
        'phone, the sign-in stays on this phone too: our server holds no '
        'Gmail key and the phone fetches the statement PDFs itself.',
    never:
        'Your other email (only bank addresses are searched). Nothing is '
        'sent or deleted in your mailbox. The alert text Pulse read is '
        'kept on this phone only, never synced, so nothing counts twice.',
    offline: 'Payments already on the phone stay. New emails wait.',
    code: [
      'lib/features/statements/statement_actions.dart',
      'lib/data/local/gmail_fill.dart',
      'lib/data/local/device_gmail.dart',
      'lib/data/local/gmail_statements.dart',
      'lib/data/mail_background.dart',
      'lib/core/engine/bank_email.dart',
    ],
  ),
  DataFlow(
    id: 'bug_report',
    title: 'Bug reports',
    trigger: FlowTrigger.optIn,
    leaves:
        'What you write, an optional screenshot you can look at first, and '
        'facts about the app and phone such as version and model. The text '
        'is scrubbed of amounts, names, emails, numbers and links first.',
    never: 'Anything you did not review. Nothing is sent until you tap Send.',
    offline: 'You can save the report and share it later.',
    code: ['lib/bugreport/transport.dart'],
  ),
  DataFlow(
    id: 'usage',
    title: 'Anonymous usage',
    trigger: FlowTrigger.optIn,
    leaves:
        'A few anonymous facts about how the app is used, from the exact '
        'list further down this page, under a random id you can reset.',
    never: 'Amounts, merchants, names, contacts or message text.',
    offline: 'Dropped when there is no connection. Nothing builds up.',
    code: ['lib/core/analytics/analytics.dart'],
  ),
  DataFlow(
    id: 'learning',
    title: 'Help improve categories',
    trigger: FlowTrigger.optIn,
    leaves:
        'Shop names in plain lower case with a category and a small count, '
        'once a week, only for shops you have confirmed more than once. You can '
        'preview it first.',
    never: 'Amounts, dates, accounts, names, ids or message text.',
    offline: 'Waits for the next week.',
    code: ['lib/core/learning/http_learning.dart'],
  ),
  DataFlow(
    id: 'content',
    title: 'Updates to cards, tips and settings',
    trigger: FlowTrigger.automaticNoPersonalData,
    leaves:
        'Nothing about you. The phone downloads the latest card catalog, '
        'card news and combos, tips, bank-message wordings and feature '
        'switches. Each is checked against a signature before it is used. '
        'Opening a news source opens that page in your browser.',
    never:
        'Anything from your ledger. Whether a feature switch applies to '
        'you is decided on the phone.',
    offline: 'The app uses what came with it or the last update it downloaded.',
    code: [
      'lib/core/remote_config/remote_config.dart',
      'lib/core/packs/content_packs.dart',
      'lib/data/local/catalog_service.dart',
      'lib/features/cards/welcome_offers_section.dart',
      'lib/features/cards/card_news_section.dart',
    ],
  ),
  DataFlow(
    id: 'prices',
    title: 'Prices for gold, currencies, shares and funds',
    trigger: FlowTrigger.automaticNoPersonalData,
    leaves:
        'Only the ticker or fund name you look up. Gold and currency rates '
        'come from our server. Mutual fund prices are fetched from the '
        'fund registry, and US share prices from a free data site, '
        'directly from the phone.',
    never: 'How much you hold, what you paid, or who you are.',
    offline: 'Shows the last saved prices, marked as saved.',
    code: [
      'lib/data/local/price_service.dart',
      'lib/data/local/live_prices.dart',
      'lib/data/investing_service.dart',
    ],
  ),
  DataFlow(
    id: 'links',
    title: 'Links you open',
    trigger: FlowTrigger.optIn,
    leaves:
        'When you tap a link, or paste a Google Sheets link to import a '
        'budget, the phone fetches that page or sheet. Opening a link '
        'happens outside Pulse, in your browser.',
    never:
        'Anything from your ledger. A PAN is typed on the registrar\'s '
        'own site, never in Pulse.',
    offline: 'Needs a connection, and says so.',
    code: [
      'lib/features/wealth/cas_import_screen.dart',
      'lib/features/budgets/budget_import_screen.dart',
      'lib/capture/shortcut_links.dart',
      'lib/features/cards/card_planner_section.dart',
    ],
  ),
  DataFlow(
    id: 'merchant_logos',
    title: 'Shop logos',
    trigger: FlowTrigger.onByDefault,
    leaves:
        'The website of a well-known shop you paid (for example '
        'carrefouruae.com), sent to Logo.dev to get its logo. Each logo is '
        'kept on the phone and asked for again about once a month.',
    never:
        'Amounts, dates, cards, bank messages or anything about you. Shops '
        'Pulse does not recognise, and pharmacies and clinics, are never '
        'asked about.',
    offline: 'Rows show the shop\'s initials instead.',
    code: ['lib/core/logos/merchant_logos.dart'],
  ),
  DataFlow(
    id: 'platform',
    title: 'Plumbing that carries the flows above',
    trigger: FlowTrigger.automaticNoPersonalData,
    leaves:
        'No data of its own. These files only build the connections used '
        'by the flows listed here.',
    never: 'Nothing extra.',
    offline: 'Not applicable.',
    code: ['lib/data/api/ingest_api.dart', 'lib/data/providers.dart'],
  ),
];
