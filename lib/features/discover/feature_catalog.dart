import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';

/// One place in the app a person can go to, with the words they might
/// search for it by.
class PulseFeature {
  const PulseFeature({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.route,
    required this.group,
    this.keywords = const [],
  });
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final String route;
  final String group;

  /// Extra search words ("repeat" finds Recurring, "joint" finds Household).
  final List<String> keywords;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final hay = '$title $subtitle $group ${keywords.join(' ')}'.toLowerCase();
    return q.split(RegExp(r'\s+')).every(hay.contains);
  }
}

/// Every feature that is not one of the five tabs. Titles match the screens
/// they open, so what is searched for is what is found.
const pulseFeatures = <PulseFeature>[
  PulseFeature(
    id: 'ai',
    title: 'On-device AI',
    subtitle: 'Turn it on, download the model, ask Pulse anything',
    icon: Icons.auto_awesome_outlined,
    route: Routes.ai,
    group: 'AI',
    keywords: ['assistant', 'ask', 'chat', 'model', 'offline', 'qwen', 'smart'],
  ),
  PulseFeature(
    id: 'activity',
    title: 'All payments',
    subtitle: 'Every payment, searchable, by day or in a calendar',
    icon: Icons.receipt_long_outlined,
    route: Routes.activity,
    group: 'Money',
    keywords: [
      'activity',
      'transactions',
      'history',
      'payments',
      'spending',
      'list',
    ],
  ),
  PulseFeature(
    id: 'calendar',
    title: 'Spending calendar',
    subtitle: 'See what you spent on each day of the month',
    icon: Icons.calendar_month_rounded,
    route: '${Routes.activity}?view=calendar',
    group: 'Money',
    keywords: ['day', 'month', 'date', 'daily'],
  ),
  PulseFeature(
    id: 'split-tx',
    title: 'Split a payment',
    subtitle: 'Share a cost with anyone: a friend, roommate or partner',
    icon: Icons.call_split_rounded,
    route: Routes.splits,
    group: 'Together',
    keywords: [
      'split',
      'share',
      'bill',
      'friends',
      'owe',
      'settle',
      'aani',
      'roommate',
      'housemate',
      'rent',
      'paid back',
    ],
  ),
  PulseFeature(
    id: 'which-card',
    title: 'Which card should I use?',
    subtitle: 'The best card for this payment, before you pay',
    icon: Icons.bolt_rounded,
    route: Routes.whichCard,
    group: 'Cards',
    keywords: ['best', 'checkout', 'cashback', 'pay'],
  ),
  PulseFeature(
    id: 'offers',
    title: 'Welcome offers',
    subtitle: 'Sign-up bonuses on cards worth getting',
    icon: Icons.redeem_outlined,
    route: Routes.cards,
    group: 'Cards',
    keywords: ['bonus', 'sign up', 'new card', 'apply', 'offer'],
  ),
  PulseFeature(
    id: 'plus',
    title: 'Pulse Plus',
    subtitle: 'Niche card intel and AI summaries',
    icon: Icons.workspace_premium_outlined,
    route: Routes.plus,
    group: 'Settings',
    keywords: ['premium', 'upgrade', 'subscription', 'paid'],
  ),
  PulseFeature(
    id: 'recurring',
    title: 'Recurring',
    subtitle: 'Bills, subscriptions and repeat rules',
    icon: Icons.event_repeat_rounded,
    route: Routes.recurring,
    group: 'Money',
    keywords: ['repeat', 'rules', 'subscription', 'bills', 'monthly'],
  ),
  PulseFeature(
    id: 'household',
    title: 'Household',
    subtitle: 'Share budgets and goals with your partner or family',
    icon: Icons.home_work_outlined,
    route: Routes.household,
    group: 'Together',
    keywords: [
      'joint',
      'partner',
      'couple',
      'switch',
      'shared',
      'spouse',
      'family',
      'invite',
      'members',
    ],
  ),
  PulseFeature(
    id: 'reports',
    title: 'Reports',
    subtitle: 'Where the month went',
    icon: Icons.grid_view_rounded,
    route: Routes.reports,
    group: 'Money',
    keywords: ['treemap', 'spending', 'trend', 'insights'],
  ),
  PulseFeature(
    id: 'remittances',
    title: 'Sent home',
    subtitle: 'Money sent abroad, the rate and fee you got',
    icon: Icons.flight_takeoff_rounded,
    route: Routes.remittances,
    group: 'Money',
    keywords: [
      'remittance',
      'remit',
      'transfer',
      'abroad',
      'wise',
      'al ansari',
      'lulu',
      'exchange rate',
      'family',
    ],
  ),
  PulseFeature(
    id: 'goals',
    title: 'Goals',
    subtitle: 'Save toward something, track how close you are',
    icon: Icons.flag_outlined,
    route: Routes.goals,
    group: 'Money',
    keywords: ['saving', 'target', 'savings'],
  ),
  PulseFeature(
    id: 'categories',
    title: 'Categories & budgets',
    subtitle: 'Add your own, set budgets and icons',
    icon: Icons.category_outlined,
    route: Routes.categories,
    group: 'Money',
    keywords: ['budget', 'limit', 'icons'],
  ),
  PulseFeature(
    id: 'automations',
    title: 'Auto-sort',
    subtitle: 'Pulse sorts your payments by shop name',
    icon: Icons.auto_mode_rounded,
    route: Routes.automations,
    group: 'Money',
    keywords: ['rules', 'categorise', 'merchant', 'automations', 'sort'],
  ),
  PulseFeature(
    id: 'statements',
    title: 'Check my statements',
    subtitle: 'Check your bank statement matches what Pulse saw',
    icon: Icons.fact_check_outlined,
    route: Routes.statements,
    group: 'Money',
    keywords: ['statement', 'reconcile', 'pdf'],
  ),
  PulseFeature(
    id: 'review',
    title: 'Review',
    subtitle: 'Payments that need a quick look',
    icon: Icons.inbox_outlined,
    route: Routes.review,
    group: 'Money',
    keywords: ['uncategorised', 'inbox'],
  ),
  PulseFeature(
    id: 'combos',
    title: 'Card combos',
    subtitle: 'Card pairs that earn more together',
    icon: Icons.layers_outlined,
    route: Routes.cardsRanked,
    group: 'Cards',
    keywords: ['best moves', 'stack', 'cashback', 'savings', 'rewards'],
  ),
  PulseFeature(
    id: 'vault',
    title: 'Family vault',
    subtitle: 'Emergency access for the people you trust',
    icon: Icons.lock_outline_rounded,
    route: Routes.legacy,
    group: 'Together',
    keywords: ['legacy', 'emergency', 'will', 'documents'],
  ),
  PulseFeature(
    id: 'backup',
    title: 'Backup',
    subtitle: 'A safe copy, so a new phone gets your money back',
    icon: Icons.cloud_upload_outlined,
    route: Routes.backup,
    group: 'Settings',
    keywords: ['restore', 'export'],
  ),
  PulseFeature(
    id: 'privacy',
    title: 'Privacy',
    subtitle: 'What is shared, and what never leaves this phone',
    icon: Icons.shield_outlined,
    route: Routes.privacy,
    group: 'Settings',
    keywords: ['analytics', 'data'],
  ),
  PulseFeature(
    id: 'connections',
    title: 'Connections',
    subtitle: 'Gmail, bank texts, Apple Pay and email receipts, on or off',
    icon: Icons.power_outlined,
    route: Routes.connections,
    group: 'Settings',
    keywords: [
      'gmail',
      'email',
      'statements',
      'sms',
      'texts',
      'apple pay',
      'shortcut',
      'receipts',
      'connect',
      'turn on',
      'turn off',
      'capture',
    ],
  ),
  PulseFeature(
    id: 'salary',
    title: 'Salary',
    subtitle: 'Set your pay day and amount by hand',
    icon: Icons.payments_outlined,
    route: '/settings/money',
    group: 'Settings',
    keywords: ['pay', 'income', 'payday', 'paycheck'],
  ),
  PulseFeature(
    id: 'look',
    title: 'Theme and colour',
    subtitle: 'Light, dark, Sage or Stone, currency, notifications',
    icon: Icons.palette_outlined,
    route: '/settings/look',
    group: 'Settings',
    keywords: ['appearance', 'dark', 'light', 'sage', 'stone', 'currency'],
  ),
  PulseFeature(
    id: 'help',
    title: 'Help and about',
    subtitle: 'Replay the tour, report a bug, version',
    icon: Icons.help_outline_rounded,
    route: '/settings/help',
    group: 'Settings',
    keywords: ['tour', 'tips', 'bug', 'feedback', 'shake', 'walkthrough'],
  ),
  PulseFeature(
    id: 'settings',
    title: 'Settings',
    subtitle: 'Connections, money, family, backup and more',
    icon: Icons.settings_outlined,
    route: Routes.settings,
    group: 'Settings',
    keywords: ['preferences'],
  ),
];

PulseFeature featureById(String id) =>
    pulseFeatures.firstWhere((f) => f.id == id);
