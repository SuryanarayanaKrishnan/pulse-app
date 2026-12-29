/// The allow-list of product analytics.
///
/// Nothing leaves the phone unless it is described here. An event that is not
/// listed is dropped; a property that is not listed, or whose value is not one
/// of its allowed values, is dropped. Every property is a fixed choice, a
/// yes/no, or a coarse bucket, so free text, amounts, merchants, names and
/// contacts cannot be expressed at all.
///
/// The Privacy screen renders this same list, so what people read is what the
/// code enforces.
library;

import 'package:flutter/foundation.dart';

/// A property's allowed values.
@immutable
sealed class PropSpec {
  const PropSpec(this.description);

  /// One plain sentence for the Privacy screen.
  final String description;

  bool accepts(Object? value);

  /// Short human form of the allowed values ("one of: a, b" / "yes or no").
  String get shape;
}

/// One of a fixed set of words. Buckets are enums too (`lt_5`, `few`, ...).
class EnumProp extends PropSpec {
  const EnumProp(super.description, this.values);
  final List<String> values;

  @override
  bool accepts(Object? value) => value is String && values.contains(value);

  @override
  String get shape => 'one of: ${values.join(', ')}';
}

class BoolProp extends PropSpec {
  const BoolProp(super.description);

  @override
  bool accepts(Object? value) => value is bool;

  @override
  String get shape => 'yes or no';
}

/// One analytics event.
@immutable
class EventSpec {
  const EventSpec(
    this.name,
    this.group,
    this.what, {
    this.props = const {},
    this.oncePerInstall = false,
  });

  final String name;

  /// Heading on the Privacy screen.
  final String group;

  /// Plain sentence: when it is sent.
  final String what;
  final Map<String, PropSpec> props;

  /// Sent at most once per install (the `first_*` milestones).
  final bool oncePerInstall;
}

abstract final class AnalyticsSchema {
  // ---- Shared value sets (also used by the event factories). ----

  /// Default spending categories, plus `custom` for any category you made.
  /// (A test keeps this in step with the app's default categories.)
  static const categories = [
    'salary', 'groceries', 'dining', 'transport', 'car_loan', 'home_loan',
    'rent', 'utilities', 'telecom', 'fixed_expenses', 'education', 'health',
    'shopping', 'travel', 'entertainment', 'family', 'savings',
    'cc_payment', 'fees', 'other', 'custom', //
  ];
  static const triggers = ['manual', 'auto', 'resume', 'daily', 'setup'];
  static const durations = ['lt_5s', '5_30s', '30_120s', 'gt_120s'];
  static const sizes = ['<1MB', '1-10MB', '10-100MB', '>100MB'];
  static const backupReasons = [
    'offline', 'signed_out', 'storage_full', 'provider_unavailable',
    'keys_missing', 'wrong_passphrase', 'other', //
  ];
  static const syncReasons = [
    'offline', 'signed_out', 'too_new', 'integrity', 'keys_missing', 'other', //
  ];
  static const restoreReasons = [
    'wrong_passphrase', 'not_found', 'incomplete', 'corrupt', 'too_new', //
    'other',
  ];
  static const sources = ['cloud', 'file'];

  /// The family vault's entry types (a test keeps this in step with `VaultType`).
  static const vaultTypes = [
    'bank', 'card', 'loan', 'insurance', 'investment', 'property', 'crypto',
    'subscription', 'digital', 'documents', 'identity', //
  ];

  /// The built-in Home widgets (a test keeps this in step with `DashKind`).
  static const dashboardWidgetKinds = [
    'safe_to_spend', 'budget_progress', 'upcoming', 'card_rewards',
    'net_worth', 'spend_by_category', 'cash_flow', 'savings_rate',
    'split_balances', 'recent_captures', 'goals', 'best_moves', 'review',
    'health', 'cap_watch', 'overrun', 'family', 'monthly_close', //
  ];

  /// Every feature intro's id (a test keeps this in step with the intro
  /// registry and the old keys it reads).
  static const introIds = [
    'tour',
    'tip_home', 'tip_budget', 'tip_cards', 'tip_splits', 'tip_wealth',
    'walkthrough_home', 'walkthrough_budget', 'walkthrough_cards',
    'walkthrough_splits', 'walkthrough_wealth', 'walkthrough_categories',
    'walkthrough_vault', 'walkthrough_capture', 'walkthrough_plus',
    'card_cap_near', 'card_shared_cap', 'card_which_card', 'card_statements',
    'card_review', 'card_roundups', 'card_combos', 'card_recurring',
    'card_goals', 'card_reports', 'card_household', 'card_ask_pulse',
    'card_backup', 'card_vault', 'card_salary_plan', 'card_benefits',
    'card_automations',
    'quick_button', 'wealth_kinds', //
  ];

  /// Why an intro showed (a test keeps this in step with `IntroKind`).
  static const introKinds = [
    'contextual', 'first_visit', 'whats_new', 'queue', 'reintro',
    'spotlight', 'prompted', //
  ];

  /// Where an intro showed (a test keeps this in step with `IntroSurface`).
  static const introSurfaces = [
    'walkthrough', 'home_card', 'screen_card', 'tip', 'quick_tip', //
  ];

  static const _intro = EnumProp('Which feature intro', introIds);
  static const _introKind = EnumProp('Why it showed', introKinds);
  static const _introSurface = EnumProp(
    'Where it showed: a walkthrough, a card or a tip',
    introSurfaces,
  );

  // ---- Films (#676): the intro film and the Pulse Plus film. ----

  /// Which film.
  static const films = ['intro', 'plus'];

  /// Where a film was opened (a test keeps this in step with `FilmSource`).
  static const filmSources = [
    'welcome',
    'settings',
    'paywall',
    'tour',
    'intro',
  ];

  /// Every film chapter's fixed id (a test keeps this in step with the
  /// films' chapters).
  static const filmChapterIds = [
    'auto_capture',
    'cards',
    'safe_to_spend',
    'right_card',
    'privacy',
    'more_plus',
    'plus_mail_history',
    'plus_any_sender',
    'plus_statements',
    'plus_second_mailbox',
    'plus_reminders',
    'plus_ask',
    'plus_card_intel',
    'plus_stay_free',
  ];

  static const _film = EnumProp('Which film: the intro or Pulse Plus', films);
  static const _filmSource = EnumProp('Where it was opened', filmSources);
  static const _filmChapter = EnumProp('Which chapter', filmChapterIds);

  static const _trigger = EnumProp('What started it', triggers);
  static const _duration = EnumProp(
    'How long it took, in coarse buckets',
    durations,
  );

  static const events = <EventSpec>[
    // ---- Getting started ----
    EventSpec(
      'onboarding_started',
      'Getting started',
      'You open the intro for the first time.',
    ),
    EventSpec(
      'onboarding_completed',
      'Getting started',
      'You finish the intro and start using Pulse.',
      oncePerInstall: true,
    ),
    EventSpec(
      'onboarding_step_completed',
      'Getting started',
      'You finish a step of the intro.',
      props: {
        'step': EnumProp('Which step', [
          'intro_1',
          'sign_in',
          'connect_sources',
          'setup_cards',
          'setup_capture',
          'setup_statement',
          'restore_cloud',
          'restore_file',
        ]),
      },
    ),
    EventSpec('tour_started', 'Getting started', 'The short tour begins.'),
    EventSpec(
      'tour_step_viewed',
      'Getting started',
      'You see a tour page.',
      props: {
        'step': EnumProp('Which page', [
          'safe_to_spend',
          'right_card',
          'auto_capture',
          'net_worth',
        ]),
      },
    ),
    EventSpec(
      'tour_skipped',
      'Getting started',
      'You skip the tour.',
      props: {
        'step': EnumProp('Which page you were on', [
          'safe_to_spend',
          'right_card',
          'auto_capture',
          'net_worth',
        ]),
      },
    ),
    EventSpec(
      'tour_completed',
      'Getting started',
      'You reach the end of the tour.',
    ),
    EventSpec(
      'demo_started',
      'Getting started',
      'A new install opens on the demo household.',
    ),
    EventSpec(
      'demo_exit_tapped',
      'Getting started',
      'You leave the demo to start with your own money.',
      props: {
        'from': EnumProp('What you tapped', [
          'start',
          'add_payment',
          'cards',
          'budget',
          'splits',
          'wealth',
          'capture',
          'account',
        ]),
      },
    ),
    // ---- Films ----
    EventSpec(
      'film_started',
      'Getting started',
      'A short film about Pulse or Pulse Plus starts playing.',
      props: {'film': _film, 'source': _filmSource},
    ),
    EventSpec(
      'film_chapter_viewed',
      'Getting started',
      'A chapter of a film comes up.',
      props: {'film': _film, 'chapter': _filmChapter},
    ),
    EventSpec(
      'film_skipped',
      'Getting started',
      'You skip a film.',
      props: {'film': _film, 'chapter': _filmChapter},
    ),
    EventSpec(
      'film_completed',
      'Getting started',
      'A film plays to its end.',
      props: {'film': _film},
    ),
    EventSpec(
      'film_plus_tapped',
      'Getting started',
      'You tap "See what Plus adds" at the end of the intro film.',
      props: {'source': _filmSource},
    ),
    EventSpec('signup_completed', 'Getting started', 'You sign in.'),
    EventSpec(
      'source_connected',
      'Getting started',
      'You connect a way for Pulse to see payments.',
      props: {
        'type': EnumProp('Which kind of source', [
          'gmail',
          'sms',
          'wallet_notifications',
          'apple_pay_shortcut',
          'statement_upload',
        ]),
      },
    ),

    // ---- First times (once each) ----
    EventSpec(
      'first_capture',
      'First times',
      'The first payment is captured automatically.',
      oncePerInstall: true,
    ),
    EventSpec(
      'first_card_added',
      'First times',
      'You add your first card.',
      oncePerInstall: true,
    ),
    EventSpec(
      'first_budget_set',
      'First times',
      'You set your first budget.',
      oncePerInstall: true,
    ),
    EventSpec(
      'first_split_settled',
      'First times',
      'Your first shared expense is settled.',
      oncePerInstall: true,
    ),
    EventSpec(
      'app_returned',
      'First times',
      'You open Pulse again about a day, or about a week, after the first time.',
      props: {
        'bucket': EnumProp('Roughly how long after your first day', [
          'd1',
          'd7',
        ]),
      },
    ),

    // ---- Everyday use ----
    EventSpec('statement_uploaded', 'Everyday use', 'You upload a statement.'),
    EventSpec(
      'transaction_recategorized',
      'Everyday use',
      'You move a payment to another category.',
      props: {
        'from': EnumProp('Category it was in', categories),
        'to': EnumProp('Category you chose', categories),
      },
    ),
    EventSpec(
      'manual_transaction_added',
      'Everyday use',
      'You add a payment by hand.',
      props: {'category': EnumProp('Its category', categories)},
    ),
    EventSpec(
      'recategorise_scope',
      'Everyday use',
      'You choose how far a category change reaches.',
      props: {
        'scope': EnumProp(
          'Just that payment, future ones, or past and future',
          ['once', 'future', 'all'],
        ),
      },
    ),
    EventSpec(
      'review_swiped',
      'Everyday use',
      'You swipe a payment in Review.',
      props: {
        'direction': EnumProp(
          'Right if it looked right, left if you fixed it',
          ['right', 'left'],
        ),
      },
    ),
    EventSpec(
      'review_inbox_zero',
      'Everyday use',
      'You finish everything in Review.',
    ),
    EventSpec(
      'dashboard_customised',
      'Everyday use',
      'You change a widget on your Home dashboard.',
      props: {
        'action': EnumProp('What you did', [
          'added',
          'removed',
          'resized',
          'moved',
          'calm_accepted',
          'calm_declined',
        ]),
        'widget': EnumProp('Which widget', dashboardWidgetKinds),
      },
    ),
    EventSpec(
      'goal_created',
      'Everyday use',
      'You set a goal.',
      props: {
        'type': EnumProp('Saving up, or paying something down', [
          'save',
          'paydown',
        ]),
      },
    ),
    EventSpec('goal_completed', 'Everyday use', 'A goal reaches its target.'),
    EventSpec('household_created', 'Everyday use', 'You start a household.'),
    EventSpec(
      'household_member_joined',
      'Everyday use',
      'You join a household with an invite.',
    ),
    EventSpec(
      'budget_mode_changed',
      'Everyday use',
      'You switch the Budget between flex groups and single categories.',
      props: {
        'mode': EnumProp('Flex groups, or every category on its own', [
          'flex',
          'category',
        ]),
      },
    ),
    EventSpec(
      'recurring_confirmed',
      'Everyday use',
      'You confirm a recurring payment Pulse found.',
      props: {
        'cadence': EnumProp('How often it repeats', [
          'weekly',
          'fortnightly',
          'monthly',
          'quarterly',
          'half_yearly',
          'yearly',
          'custom',
        ]),
      },
    ),
    EventSpec(
      'report_viewed',
      'Everyday use',
      'You open a spending report.',
      props: {
        'view': EnumProp('By category or by household member', [
          'category',
          'member',
        ]),
      },
    ),
    EventSpec(
      'receipt_matched',
      'Everyday use',
      'An email receipt is linked to a payment on this phone.',
      props: {
        'merchant': EnumProp(
          'Which shop family (never the order, items or amounts)',
          ['noon', 'talabat', 'careem', 'other'],
        ),
      },
    ),
    EventSpec(
      'budget_suggested',
      'Everyday use',
      'You use the one-step budget Pulse drafted for you.',
      props: {'history': BoolProp('Whether your past spending was used')},
    ),
    EventSpec(
      'budget_imported',
      'Everyday use',
      'You bring a budget from a sheet into Pulse.',
      props: {
        'source': EnumProp('A file, or a Google Sheets link', ['file', 'link']),
        'history': BoolProp('Whether past payments came with it'),
        'items': EnumProp(
          'How many lines it had (never their names or amounts)',
          ['few', 'some', 'many'],
        ),
      },
    ),
    EventSpec(
      'money_moved',
      'Everyday use',
      'You move money between two categories in a month.',
    ),
    EventSpec('budget_created', 'Everyday use', 'You create a budget.'),
    EventSpec(
      'overrun_viewed',
      'Everyday use',
      'Pulse shows you a category that is over its budget.',
      props: {
        'kind': EnumProp(
          'One-off, recurring, worth watching, or too early to tell',
          ['one_off', 'pattern', 'watch', 'early'],
        ),
        'surface': EnumProp('Where it was shown', ['budget', 'home']),
      },
    ),
    EventSpec(
      'overrun_marked_one_off',
      'Everyday use',
      'You mark an overspend as a one-off.',
      props: {'category': EnumProp('Category it was in', categories)},
    ),
    EventSpec(
      'overrun_ceiling_raised',
      'Everyday use',
      'You accept a higher monthly budget Pulse suggested.',
      props: {'category': EnumProp('Category it was in', categories)},
    ),
    EventSpec(
      'overrun_raise_undone',
      'Everyday use',
      'You undo a higher monthly budget you had accepted.',
      props: {'category': EnumProp('Category it was in', categories)},
    ),
    EventSpec('card_added', 'Everyday use', 'You add a card.'),
    EventSpec(
      'card_check_shown',
      'Everyday use',
      'Pulse tells you whether you used the best card.',
      props: {
        'result': EnumProp('Right card or not', ['right', 'wrong']),
        'estimated': BoolProp('Whether the answer was an estimate'),
      },
    ),
    EventSpec(
      'card_check_wrong',
      'Everyday use',
      'The card check says another card would have been better.',
      props: {
        'missed_bucket': EnumProp('Rough size of the missed reward, in AED', [
          'lt_5',
          '5_20',
          'gt_20',
        ]),
      },
    ),
    EventSpec(
      'card_recommendation_viewed',
      'Everyday use',
      'You look at a card recommendation.',
      props: {
        'category': EnumProp('Where you saw it', ['detail', 'which_card']),
      },
    ),
    EventSpec(
      'card_suggestion_shown',
      'Everyday use',
      'Pulse suggests a card you do not hold. Only that it was shown, never which card.',
      props: {
        'surface': EnumProp('Where you saw it', ['which_card']),
      },
    ),
    EventSpec(
      'card_suggestion_tapped',
      'Everyday use',
      'You open that suggested card.',
      props: {
        'surface': EnumProp('Where you saw it', ['which_card']),
      },
    ),
    EventSpec(
      'permission_granted',
      'Everyday use',
      'You allow Android to share bank alerts with Pulse.',
      props: {
        'permission': EnumProp('Which permission', [
          'sms_receive',
          'sms_read',
          'notification_access',
        ]),
      },
    ),
    EventSpec(
      'permission_denied',
      'Everyday use',
      'You decline one of those permissions.',
      props: {
        'permission': EnumProp('Which permission', [
          'sms_receive',
          'sms_read',
          'notification_access',
        ]),
      },
    ),

    // ---- Family vault ----
    EventSpec(
      'vault_entry_added',
      'Family vault',
      'You add an item to your family vault.',
      props: {
        'type': EnumProp(
          'What kind of item (never its name, place or value)',
          vaultTypes,
        ),
      },
    ),
    EventSpec(
      'vault_exported',
      'Family vault',
      'You share the emergency sheet or make an emergency file.',
      props: {
        'kind': EnumProp('A plain-text sheet, or a sealed file', [
          'sheet',
          'sealed',
        ]),
      },
    ),

    // ---- Voice ----
    EventSpec(
      'voice_heard_by_own',
      'Voice logging',
      "A payment said out loud was heard by Pulse's own on-phone model.",
    ),
    EventSpec(
      'voice_heard_by_own_hindi',
      'Voice logging',
      'A payment said out loud was heard by the Hindi and Hinglish voice the person downloaded, on the phone.',
    ),
    EventSpec(
      'voice_heard_by_backup',
      'Voice logging',
      "A payment said out loud was heard by the phone's own recogniser.",
    ),
    EventSpec(
      'voice_heard_by_backup_after_load_failed',
      'Voice logging',
      "Pulse's model failed to load, so the phone's recogniser heard it.",
    ),

    // ---- Splits ----
    EventSpec(
      'split_expense_added',
      'Shared expenses',
      'You add a shared expense.',
    ),
    EventSpec(
      'split_group_created',
      'Shared expenses',
      'You create a group to split bills.',
      props: {
        'members': EnumProp('How many other people it starts with', [
          'none',
          'few',
          'many',
        ]),
      },
    ),
    EventSpec(
      'split_action_failed',
      'Shared expenses',
      'A Splits action does not finish. Only which action and a general reason are recorded.',
      props: {
        'action': EnumProp('Which action', [
          'create_group',
          'add_expense',
          'add_people',
          'settle',
          'confirm',
        ]),
        'reason': EnumProp('A general reason', [
          'not_supported',
          'offline',
          'invalid',
          'storage',
          'other',
        ]),
      },
    ),
    EventSpec(
      'split_auto_settled',
      'Shared expenses',
      'Pulse marks a shared expense as paid back.',
      props: {
        'match': EnumProp('How sure the match was', [
          'phone',
          'iban',
          'exactName',
          'fuzzyName',
        ]),
        'partial': BoolProp('Whether only part was paid'),
        'direction': EnumProp('Money going out or coming in', [
          'debit',
          'credit',
        ]),
      },
    ),
    EventSpec(
      'split_settle_undone',
      'Shared expenses',
      'You undo an automatic settle.',
    ),
    EventSpec(
      'split_settle_asked',
      'Shared expenses',
      'Pulse asks you to confirm a possible settle.',
      props: {
        'match': EnumProp('How sure the match was', [
          'phone',
          'iban',
          'exactName',
          'fuzzyName',
        ]),
      },
    ),

    // ---- Categories ----
    EventSpec(
      'learning_opt_in',
      'Help improve categories',
      'You turn "Help improve categories" on or off. Only the yes or no is recorded, never what would be shared.',
      props: {'enabled': BoolProp('Whether it is now on')},
    ),

    // ---- Backup and sync ----
    EventSpec(
      'backup_enabled',
      'Backup and sync',
      'You turn on encrypted backup.',
      oncePerInstall: false,
      props: {
        'secret_kind': EnumProp('Recovery phrase or passphrase', [
          'phrase',
          'passphrase',
        ]),
        'destination': EnumProp('Cloud or a file', ['cloud', 'file']),
      },
    ),
    EventSpec(
      'backup_completed',
      'Backup and sync',
      'A backup finishes.',
      props: {
        'trigger': _trigger,
        'size_bucket': EnumProp('Backup size, in coarse buckets', sizes),
        'duration': _duration,
      },
    ),
    EventSpec(
      'backup_failed',
      'Backup and sync',
      'A backup does not finish.',
      props: {
        'trigger': _trigger,
        'reason': EnumProp('A general reason', backupReasons),
      },
    ),
    EventSpec('backup_exported', 'Backup and sync', 'You save a backup file.'),
    EventSpec(
      'backup_passphrase_changed',
      'Backup and sync',
      'You change your backup passphrase.',
    ),
    EventSpec(
      'backup_cloud_deleted',
      'Backup and sync',
      'You delete your cloud backup.',
    ),
    EventSpec('backup_disabled', 'Backup and sync', 'You turn backup off.'),
    // ---- Beta feedback ----
    EventSpec(
      'bug_report_opened',
      'Beta feedback',
      'You open the bug report sheet. Nothing you write or capture is recorded.',
      props: {
        'source': EnumProp('Shake or Settings', ['shake', 'settings']),
      },
    ),
    EventSpec(
      'bug_report_sent',
      'Beta feedback',
      'You send or share a bug report. Only how it was sent is recorded, never its content.',
      props: {
        'method': EnumProp('Share sheet or issue tracker', ['local', 'issue']),
      },
    ),

    EventSpec(
      'sync_enabled',
      'Backup and sync',
      'You turn on sync between your devices.',
    ),
    EventSpec(
      'sync_started',
      'Backup and sync',
      'A sync starts.',
      props: {'trigger': _trigger},
    ),
    EventSpec(
      'sync_completed',
      'Backup and sync',
      'A sync finishes.',
      props: {
        'trigger': _trigger,
        'changes_bucket': EnumProp('How much changed', ['none', 'few', 'many']),
        'duration': _duration,
      },
    ),
    EventSpec(
      'sync_failed',
      'Backup and sync',
      'A sync does not finish.',
      props: {
        'trigger': _trigger,
        'reason': EnumProp('A general reason', syncReasons),
      },
    ),
    EventSpec(
      'restore_started',
      'Backup and sync',
      'You start restoring a backup.',
      props: {'source': EnumProp('Cloud or a file', sources)},
    ),
    EventSpec(
      'restore_completed',
      'Backup and sync',
      'A restore finishes.',
      props: {'source': EnumProp('Cloud or a file', sources)},
    ),
    EventSpec(
      'restore_failed',
      'Backup and sync',
      'A restore does not finish.',
      props: {
        'source': EnumProp('Cloud or a file', sources),
        'reason': EnumProp('A general reason', restoreReasons),
      },
    ),
    // ---- Feature intros ----
    EventSpec(
      'intro_shown',
      'Feature intros',
      'A walkthrough, tip or card introducing a feature appears.',
      props: {'intro': _intro, 'kind': _introKind, 'surface': _introSurface},
    ),
    EventSpec(
      'intro_tapped',
      'Feature intros',
      'You tap a feature intro to try the feature.',
      props: {'intro': _intro, 'kind': _introKind, 'surface': _introSurface},
    ),
    EventSpec(
      'intro_dismissed',
      'Feature intros',
      'You close a feature intro without trying the feature.',
      props: {'intro': _intro, 'kind': _introKind, 'surface': _introSurface},
    ),
    EventSpec(
      'intro_used',
      'Feature intros',
      'You start using a feature that has an intro (so it stops showing).',
      props: {'intro': _intro, 'surface': _introSurface},
    ),
  ];

  /// Screens that may be reported (fixed paths only; pages with an id in the
  /// address, such as a group or a document, are never reported).
  static const screens = [
    '/onboarding', '/sign-in', '/connect', '/home', '/budget', '/cards',
    '/splits', '/wealth', '/activity', '/settings', '/categories',
    '/automations', '/statements', '/family', '/cards-ranked', '/legacy',
    '/goals',
    '/recurring',
    '/reports',
    '/household',
    '/backup',
    '/backup/setup',
    '/sync',
    '/restore',
    '/tour',
    '/film/intro',
    '/film/plus',
    '/welcome',
    '/privacy',
    '/privacy/learning',
    '/review', //
  ];

  static final _byName = {for (final e in events) e.name: e};

  static EventSpec? specFor(String name) => _byName[name];

  /// Only the properties the schema lists, and only with allowed values.
  /// Returns null for an event that is not in the schema.
  static Map<String, Object>? clean(String name, Map<String, Object?> props) {
    final spec = _byName[name];
    if (spec == null) return null;
    final out = <String, Object>{};
    for (final entry in props.entries) {
      final p = spec.props[entry.key];
      final v = entry.value;
      if (p != null && v != null && p.accepts(v)) out[entry.key] = v;
    }
    return out;
  }

  /// Events grouped for display, in schema order.
  static Map<String, List<EventSpec>> get grouped {
    final m = <String, List<EventSpec>>{};
    for (final e in events) {
      (m[e.group] ??= []).add(e);
    }
    return m;
  }
}
