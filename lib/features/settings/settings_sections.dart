import 'learning_stats_row.dart';
import 'pay_cycle_sheet.dart' show PayCycleSheet, payCycleSummary;
import 'salary_sheet.dart' show SalarySheet, salarySummary;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../backup/backup_providers.dart';
import '../../bugreport/launcher.dart';
import '../../bugreport/settings.dart';
import '../../backup/backup_state.dart';
import '../../household/household_providers.dart';
import '../../sync/sync_providers.dart';
import '../sync/sync_screen.dart';
import '../../core/entitlement/tier_copy.dart';
import '../../core/logos/merchant_logos.dart';
import '../../core/privacy/app_lock.dart';
import '../../core/analytics/privacy_controller.dart';
import '../../core/env/env.dart';
import '../../core/router/router.dart';
import '../../core/theme/mood.dart';
import '../../core/theme/theme_mode.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart' show renewalHeadsUpProvider;
import '../cards/digit_widgets.dart';
import '../cards/upsell_widgets.dart';
import '../../data/card_upsell_providers.dart';
import '../rewards/reward_moment.dart';
import '../coach/coach_progress.dart';
import '../discover/all_features_sheet.dart';
import '../film/film_routes.dart';
import '../onboarding/start_choice.dart';
import '../tour/nudges.dart';
import '../tour/tour_progress.dart';
import '../assistant/quick_button.dart';

/// A settings sub-page: a title and a few grouped rows.
class _Page extends StatelessWidget {
  const _Page(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        onPressed: () => context.popOrHome(Routes.settings),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      children: children,
    ),
  );
}

/// Opens one of the settings groups by name (`/settings/:section`).
class SettingsSectionScreen extends StatelessWidget {
  const SettingsSectionScreen(this.section, {super.key});
  final String section;
  @override
  Widget build(BuildContext context) => switch (section) {
    'money' => const MoneySettings(),
    'family' => const FamilySettings(),
    'data' => const DataSettings(),
    'look' => const LookSettings(),
    _ => const HelpSettings(),
  };
}

class MoneySettings extends ConsumerWidget {
  const MoneySettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final rules = ref.watch(rulesProvider).value;
    final statements = ref.watch(statementsProvider).value;
    final attention = statements?.where((s) => s.needsAttention).length ?? 0;
    final skipped = ref.watch(dismissedDigitsProvider);
    final hidden =
        ref.watch(dismissedUpsellsProvider).value ?? const <String>{};
    return _Page('Money', [
      const SectionHeader('Money'),
      RowGroup(
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            leading: const IconWell(Icons.category_outlined),
            title: 'Categories & budgets',
            chevron: true,
            onTap: () => context.push(Routes.categories),
          ),
          ListRow(
            key: const Key('settings_salary'),
            leading: const IconWell(Icons.payments_outlined),
            title: 'Salary',
            subtitle: switch (ref.watch(manualSalaryProvider).value) {
              final s? => salarySummary(s),
              null => 'Set it by hand, or we find it in your bank alerts',
            },
            chevron: true,
            onTap: () => showPulseSheet<void>(
              context,
              builder: (_) =>
                  SalarySheet(current: ref.read(manualSalaryProvider).value),
            ),
          ),
          ListRow(
            key: const Key('settings_paycycle'),
            leading: const IconWell(Icons.date_range_rounded),
            title: 'Budget month',
            subtitle: payCycleSummary(ref.watch(payCycleProvider).value),
            chevron: true,
            onTap: () => showPulseSheet<void>(
              context,
              builder: (_) =>
                  PayCycleSheet(current: ref.read(payCycleProvider).value),
            ),
          ),
          ListRow(
            leading: const IconWell(Icons.auto_mode_rounded),
            title: 'Auto-sort',
            subtitle: rules == null
                ? null
                : '${rules.length} ${rules.length == 1 ? 'rule' : 'rules'}',
            chevron: true,
            onTap: () => context.push(Routes.automations),
          ),
          ListRow(
            leading: const IconWell(Icons.fact_check_outlined),
            title: 'Check my statements',
            subtitle: statements == null
                ? null
                : (attention == 0
                      ? 'All statements match'
                      : '$attention need you'),
            subtitleColor: attention == 0 ? null : c.warning,
            chevron: true,
            onTap: () => context.push(Routes.statements),
          ),
        ],
      ),
      // Things you hid or skipped are for undoing, not daily use: one
      // summary row with the counts, the rows one tap away (#399).
      if (skipped.isNotEmpty || hidden.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        DisclosureSection(
          key: const Key('settings_hidden_skipped'),
          storageKey: 'settings.money.hidden',
          headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          leading: const IconWell(Icons.undo_rounded),
          title: 'Hidden and skipped',
          summary: [
            if (skipped.isNotEmpty)
              '${skipped.length} card ${skipped.length == 1 ? 'digit' : 'digits'} skipped',
            if (hidden.isNotEmpty)
              '${hidden.length} card ${hidden.length == 1 ? 'suggestion' : 'suggestions'} hidden',
          ].join(' · '),
          children: [
            if (skipped.isNotEmpty) ...[
              const SectionHeader('Card digits you skipped'),
              RowGroup(
                indent: ListRow.leadingInset,
                children: [
                  for (final d in skipped.toList()..sort())
                    ListRow(
                      leading: const IconWell(Icons.undo_rounded),
                      title: 'Ask again about ••$d',
                      subtitle: 'You said these alerts are not yours',
                      onTap: () {
                        ref.read(dismissedDigitsProvider.notifier).restore(d);
                        ref.invalidate(digitSuggestionsProvider);
                      },
                    ),
                ],
              ),
            ],
            if (hidden.isNotEmpty) ...[
              const SectionHeader('Card suggestions'),
              RowGroup(
                indent: ListRow.leadingInset,
                children: [
                  ListRow(
                    key: const Key('settings_hidden_suggestions'),
                    leading: const IconWell(Icons.undo_rounded),
                    title: 'Hidden card suggestions',
                    subtitle: '${hidden.length} hidden. Tap to show any again.',
                    chevron: true,
                    onTap: () => showHiddenSuggestions(context),
                  ),
                ],
              ),
            ],
          ],
        ),
      ],
    ]);
  }
}

class DataSettings extends ConsumerWidget {
  const DataSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final backup = ref.watch(backupStateProvider);
    final sync = ref.watch(syncStatusProvider);
    return _Page('Backup and devices', [
      const SectionHeader('Your data'),
      RowGroup(
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            leading: const IconWell(Icons.cloud_done_outlined),
            title: 'Backup',
            subtitle: backup.enabled
                ? (backup.destination == BackupDestination.file
                      ? 'Saved to a file, locked'
                      : backedUpAgo(backup.lastSuccess, DateTime.now()))
                : 'Keep your data safe when you change phones',
            subtitleColor: backup.cloud && backup.needsAttention(DateTime.now())
                ? c.warning
                : null,
            chevron: true,
            onTap: () => context.push(Routes.backup),
          ),
          ListRow(
            leading: const IconWell(Icons.sync_rounded),
            title: 'Use on two phones',
            subtitle: syncSubtitle(sync, DateTime.now()),
            subtitleColor: sync.lastError != null ? c.warning : null,
            chevron: true,
            onTap: () => context.push(Routes.sync),
          ),
        ],
      ),
    ]);
  }
}

class FamilySettings extends ConsumerWidget {
  const FamilySettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final household = ref.watch(jointDataProvider).value;
    return _Page('Family and household', [
      const SectionHeader('Household'),
      RowGroup(
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            key: const Key('settings_household'),
            leading: const IconWell(Icons.home_outlined),
            title: 'Household',
            subtitle: household == null
                ? 'Partner, shared card, joint budget and goals'
                : '${household.config.name} · ${household.members.length} ${household.members.length == 1 ? 'member' : 'members'}',
            chevron: true,
            onTap: () => context.push(Routes.household),
          ),
          ListRow(
            leading: const IconWell(Icons.shield_outlined),
            title: 'Family vault',
            subtitle: 'Where things are, for the people who would need them',
            chevron: true,
            onTap: () => context.push(Routes.legacy),
          ),
        ],
      ),
    ]);
  }
}

/// Look and notifications, progressively disclosed (#342): the two
/// appearance choices people actually change sit on the surface, each
/// labelled; the set-once preferences are one tap deep behind a summary
/// row that already shows their current values. Nothing removed —
/// every row that was here is still here, at most one extra tap away.
class LookSettings extends ConsumerWidget {
  const LookSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget labelled(String label, Widget control) => Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.tt.labelMedium),
          const SizedBox(height: Space.sm),
          control,
        ],
      ),
    );
    return _Page('Look and notifications', [
      const SectionHeader('Appearance'),
      labelled(
        'Theme',
        Segmented<ThemeMode>(
          key: const Key('settings_theme_mode'),
          segments: const {
            ThemeMode.system: 'System',
            ThemeMode.light: 'Light',
            ThemeMode.dark: 'Dark',
          },
          value: ref.watch(themeModeProvider),
          onChanged: (m) => ref.read(themeModeProvider.notifier).set(m),
        ),
      ),
      labelled(
        'Colour mood',
        Segmented<MoodPreference>(
          key: const Key('settings_mood'),
          segments: const {
            MoodPreference.auto: 'Auto',
            MoodPreference.sage: 'Sage',
            MoodPreference.stone: 'Stone',
          },
          value: ref.watch(moodPreferenceProvider),
          onChanged: (m) => ref.read(moodPreferenceProvider.notifier).set(m),
        ),
      ),
      const SectionHeader('Quick button'),
      ValueListenableBuilder<QuickButtonState>(
        valueListenable: quickButtonState,
        builder: (context, qb, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Five choices (Scan joined in #427) no longer fit a segmented
            // control without ellipsising at large text: one row naming
            // the current shortcut, opening the same picker as long-press.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.md,
                Space.gutter,
                0,
              ),
              child: ListRow(
                key: const Key('settings_quick_shortcut'),
                leading: IconWell(qb.shortcut.icon, color: context.pc.accent),
                title: 'One tap on the pill',
                subtitle: 'Chevron shows Scan, Type it, Say it, Ask Pulse',
                trailing: Text(
                  qb.shortcut.choiceName,
                  style: context.tt.bodyMedium,
                ),
                chevron: true,
                onTap: () => showQuickCustomise(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                0,
              ),
              child: TextButton(
                key: const Key('settings_quick_coach_replay'),
                onPressed: replayQuickCoach,
                child: const Text('Show the quick-button tip again'),
              ),
            ),
          ],
        ),
      ),
      if (MerchantLogos.available) ...[
        const SizedBox(height: Space.md),
        const ShopLogosRow(),
      ],
      const SizedBox(height: Space.lg),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: ListenableBuilder(
          listenable: ref.watch(appLockProvider),
          builder: (context, _) {
            final lockOn = ref.read(appLockProvider).enabled;
            return DisclosureSection(
              key: const Key('settings_more_preferences'),
              title: 'More preferences',
              summary:
                  'AED · Due dates and budgets · App lock ${lockOn ? 'on' : 'off'}',
              leading: const IconWell(Icons.tune_rounded),
              children: [
                RowGroup(
                  padding: EdgeInsets.zero,
                  children: [
                    ListRow(
                      dense: true,
                      title: 'Currency',
                      trailing: Text('AED', style: context.tt.bodyMedium),
                    ),
                    ListRow(
                      dense: true,
                      title: 'Notifications',
                      trailing: Text(
                        'Due dates, budgets, renewals',
                        style: context.tt.bodyMedium,
                      ),
                    ),
                    ListRow(
                      key: const Key('settings_renewal_heads_up'),
                      dense: true,
                      title: 'Renewal heads-up',
                      subtitle: '3 days before a subscription renews, a week for yearly ones',
                      trailing: Switch(
                        key: const Key('settings_renewal_heads_up_switch'),
                        value: ref.watch(renewalHeadsUpProvider).value ?? true,
                        onChanged: (v) =>
                            ref.read(renewalHeadsUpProvider.notifier).set(v),
                      ),
                    ),
                    ListRow(
                      key: const Key('settings_app_lock_row'),
                      dense: true,
                      title: 'App lock',
                      subtitle: 'Face ID, fingerprint or passcode',
                      trailing: Text(
                        lockOn ? 'On' : 'Off',
                        style: context.tt.bodyMedium,
                      ),
                      chevron: true,
                      onTap: () => context.push(Routes.privacy),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ]);
  }
}

class HelpSettings extends ConsumerWidget {
  const HelpSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analytics =
        Env.hasPosthog && ref.watch(privacyControllerProvider).sharing
        ? 'PostHog'
        : 'Off';
    return _Page('Help and about', [
      const SectionHeader('Explore'),
      RowGroup(
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            key: const Key('settings_all_features'),
            leading: const IconWell(Icons.apps_rounded),
            title: 'Search',
            subtitle: 'Find any screen, setting, card or payment',
            chevron: true,
            onTap: () => showAllFeaturesSheet(context),
          ),
          if (Env.sampleAllowed &&
              ref.watch(startChoiceProvider) == StartChoice.sample)
            ListRow(
              key: const Key('settings_sample_off'),
              leading: const IconWell(Icons.auto_awesome_rounded),
              title: 'Sample data is on',
              subtitle: ref.watch(databaseHolderProvider) == null
                  ? 'Tap to switch to your own data'
                  : 'Your own data is showing',
              onTap: () async {
                final ok = await ref
                    .read(startChoiceProvider.notifier)
                    .choose(StartChoice.fresh);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? 'Now showing your own data'
                          : 'Restart ${Env.appName} to use your own data',
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      // Tour and tips are for coming back to, not daily use: one summary
      // row, every row one tap away (#399). Search and bug reports stay out.
      const SizedBox(height: Space.lg),
      DisclosureSection(
        key: const Key('settings_tour_disclosure'),
        storageKey: 'settings.help.tour',
        headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        leading: const IconWell(Icons.play_circle_outline_rounded),
        title: 'Tour and tips',
        summary: 'Every feature, the intro film, walkthroughs, tab tips',
        children: [
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                key: const Key('what_pulse_can_do'),
                leading: const IconWell(Icons.auto_awesome_outlined),
                title: 'What Pulse can do',
                subtitle: 'Every feature in one list, with search',
                chevron: true,
                onTap: () => showAllFeaturesSheet(context),
              ),
              ListRow(
                key: const Key('settings_watch_intro'),
                leading: const IconWell(Icons.play_circle_outline_rounded),
                title: 'Watch the intro',
                subtitle: filmLengthLabel(
                  ref.read(introFilmChaptersProvider)(
                    context,
                    FilmSource.settings,
                  ),
                ),
                chevron: true,
                onTap: () => context.push(
                  filmLocation(FilmKind.intro, FilmSource.settings),
                ),
              ),
              ListRow(
                key: const Key('settings_what_plus_adds'),
                leading: const IconWell(Icons.workspace_premium_outlined),
                title: 'What $kPaidTierShortName adds',
                subtitle: filmLengthLabel(
                  ref.read(plusFilmChaptersProvider)(context),
                ),
                chevron: true,
                onTap: () => context.push(
                  filmLocation(FilmKind.plus, FilmSource.settings),
                ),
              ),
              ListRow(
                key: const Key('replay_walkthroughs'),
                leading: const IconWell(Icons.tour_outlined),
                title: 'Replay walkthroughs',
                subtitle: 'Show the guide on every screen again',
                onTap: () async {
                  await ref.read(coachProgressProvider.notifier).resetAll();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Walkthroughs will show again on each screen',
                      ),
                    ),
                  );
                },
              ),
              ListRow(
                leading: const IconWell(Icons.lightbulb_outline_rounded),
                title: 'Reset tips',
                subtitle: 'Show the first-visit tip on each tab again',
                onTap: () async {
                  await ref.read(tourProgressProvider.notifier).resetTips();
                  await ref.read(nudgeProvider.notifier).resetAll();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Tips will show again on each tab'),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
      if (ref.watch(packTipsProvider).isNotEmpty) ...[
        const SizedBox(height: Space.md),
        DisclosureSection(
          key: const Key('settings_pack_tips_disclosure'),
          storageKey: 'settings.help.pack_tips',
          headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          leading: const IconWell(Icons.lightbulb_outline_rounded),
          title: 'Tips from Pulse',
          summary: packTipsSummary([
            for (final t in ref.watch(packTipsProvider).take(5)) t.title,
          ]),
          children: [
            RowGroup(
              children: [
                for (final t in ref.watch(packTipsProvider).take(5))
                  ListRow(
                    key: Key('pack_tip_${t.id}'),
                    leading: const IconWell(Icons.lightbulb_outline_rounded),
                    title: t.title,
                    subtitle: t.body,
                  ),
              ],
            ),
          ],
        ),
      ],
      if (Env.demoData || !Env.useApi) ...[
        const SectionHeader('Demo'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            ListRow(
              leading: IconWell(Icons.contactless_outlined),
              title: 'Simulate a card tap',
              subtitle: 'Shows the live rewards moment',
              onTap: () => simulateCardTap(context, ref),
            ),
          ],
        ),
      ],
      const SectionHeader('Beta tools'),
      RowGroup(
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            key: const Key('settings_shake_row'),
            leading: const IconWell(Icons.vibration_rounded),
            title: 'Shake to report a bug',
            subtitle: 'Shake your phone to send feedback with a screenshot',
            trailing: Switch(
              key: const Key('settings_shake_switch'),
              value: ref.watch(shakeEnabledProvider),
              onChanged: (v) => ref.read(shakeEnabledProvider.notifier).set(v),
            ),
          ),
          const LearningStatsRow(),
          ListRow(
            key: const Key('settings_report_bug'),
            leading: const IconWell(Icons.bug_report_outlined),
            title: 'Report a bug',
            subtitle: 'For when shaking is not an option',
            chevron: true,
            onTap: () => ref.read(bugReportLauncherProvider).launch('settings'),
          ),
        ],
      ),
      const SizedBox(height: Space.lg),
      DisclosureSection(
        key: const Key('settings_about_disclosure'),
        storageKey: 'settings.help.about',
        headerPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        leading: const IconWell(Icons.info_outline_rounded),
        title: 'About',
        // The Logo.dev credit is named here too, so it never hides.
        summary: [
          '${Env.appName} beta',
          'Friends & family',
          if (MerchantLogos.available) 'Logos by Logo.dev',
          'Analytics ${analytics == 'Off' ? 'off' : 'on'}',
        ].join(' · '),
        children: [
          RowGroup(
            children: [
              ListRow(
                dense: true,
                title: '${Env.appName} beta',
                trailing: Text(
                  'Friends & family',
                  style: context.tt.bodyMedium,
                ),
              ),
              if (MerchantLogos.available)
                ListRow(
                  dense: true,
                  title: 'Shop logos',
                  trailing: Text(
                    'Logos provided by Logo.dev',
                    style: context.tt.bodyMedium,
                  ),
                ),
              ListRow(
                dense: true,
                title: 'Analytics',
                trailing: Text(analytics, style: context.tt.bodyMedium),
              ),
            ],
          ),
        ],
      ),
    ]);
  }
}

/// "3 tips, starting with Pay in full before the due date": how many, and
/// the first, so the summary says what is inside.
String packTipsSummary(List<String> titles) {
  final n = titles.length;
  if (n == 0) return 'None right now';
  return n == 1 ? titles.first : '$n tips, starting with ${titles.first}';
}

/// "Shop logos": real logos for well-known shops instead of their initials.
/// On by default; turning it off stops asking Logo.dev for each shop's logo
/// (only the shop's website is sent; see the Privacy screen).
class ShopLogosRow extends StatelessWidget {
  const ShopLogosRow({super.key});
  @override
  Widget build(BuildContext context) {
    final logos = MerchantLogos.instance;
    return ListenableBuilder(
      listenable: logos,
      builder: (context, _) => RowGroup(
        children: [
          ListRow(
            key: const Key('settings_shop_logos'),
            leading: const IconWell(Icons.storefront_outlined),
            title: 'Shop logos',
            subtitle:
                'Show real logos for well-known shops. Only the shop\'s '
                'website is sent, to Logo.dev.',
            trailing: Switch(
              key: const Key('settings_shop_logos_switch'),
              value: logos.enabled,
              onChanged: logos.setEnabled,
            ),
          ),
          ListRow(
            key: const Key('settings_bank_logos'),
            leading: const IconWell(Icons.account_balance_outlined),
            title: 'Bank logos',
            subtitle:
                "Show each bank's logo on its card plate. Only the "
                "bank's public website is sent, to Logo.dev.",
            trailing: Switch(
              key: const Key('settings_bank_logos_switch'),
              value: logos.bankEnabled,
              onChanged: logos.setBankEnabled,
            ),
          ),
        ],
      ),
    );
  }
}
