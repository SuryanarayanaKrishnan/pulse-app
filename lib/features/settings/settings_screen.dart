import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../backup/backup_providers.dart';
import '../../core/analytics/privacy_controller.dart';
import '../../core/billing/billing_config.dart';
import '../../core/entitlement/entitlement.dart';
import '../../core/router/router.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import '../../core/privacy/reset_everything.dart';
import '../auth/session.dart';
import '../discover/all_features_sheet.dart';
import '../plus/plus_store_paywall.dart' show plusStatusLine;

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final gmail = ref.watch(emailConnectionsProvider).value ?? const [];
    final onCount = gmail.where((g) => g.active).length;
    final backup = ref.watch(backupStateProvider);
    final email = signedInEmail();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          RowGroup(
            children: [
              ListRow(
                leading: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    email == null
                        ? Icons.phone_iphone_rounded
                        : Icons.person_outline_rounded,
                    color: c.textSecondary,
                  ),
                ),
                title: email ?? 'This phone',
                subtitle: email == null
                    ? 'Your money stays on this phone'
                    : 'Signed in',
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          RowGroup(
            children: [
              ListRow(
                key: const Key('settings_search'),
                leading: const IconWell(Icons.search_rounded),
                title: 'Search',
                subtitle: 'Find a setting, screen, card or payment',
                chevron: true,
                onTap: () => showAllFeaturesSheet(context),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                key: const Key('settings_connections'),
                leading: IconWell(Icons.power_outlined, color: c.accent),
                title: 'Connections',
                subtitle: 'Gmail, bank texts, Apple Pay',
                trailing: onCount == 0
                    ? null
                    : Text('$onCount on', style: context.tt.bodySmall),
                chevron: true,
                onTap: () => context.push(Routes.connections),
              ),
              ListRow(
                key: const Key('settings_ai'),
                leading: IconWell(Icons.auto_awesome_outlined, color: c.accent),
                title: 'On-device AI',
                subtitle: 'Ask Pulse questions. Works without internet. You can turn it off.',
                chevron: true,
                onTap: () => context.push(Routes.ai),
              ),
              ListRow(
                leading: IconWell(Icons.payments_outlined, color: c.positive),
                title: 'Money',
                subtitle: 'Salary, categories, auto-sorting, statements',
                chevron: true,
                onTap: () => context.push(Routes.settingsSection('money')),
              ),
              ListRow(
                leading: IconWell(
                  Icons.people_outline_rounded,
                  color: c.accent,
                ),
                title: 'Family and household',
                subtitle: 'Partner, shared card, joint budget, family vault',
                chevron: true,
                onTap: () => context.push(Routes.settingsSection('family')),
              ),
              ListRow(
                leading: IconWell(Icons.cloud_done_outlined, color: c.accent),
                title: 'Backup and devices',
                subtitle: backup.enabled ? 'Backup is on' : 'Backup is off',
                subtitleColor:
                    backup.cloud && backup.needsAttention(DateTime.now())
                    ? c.warning
                    : null,
                chevron: true,
                onTap: () => context.push(Routes.settingsSection('data')),
              ),
              ListRow(
                leading: IconWell(
                  Icons.privacy_tip_outlined,
                  color: c.positive,
                ),
                title: 'Privacy and security',
                subtitle: ref.watch(privacyControllerProvider).sharing
                    ? 'Sharing anonymous usage'
                    : 'Not sharing anything',
                chevron: true,
                onTap: () => context.push(Routes.privacy),
              ),
              ListRow(
                leading: IconWell(Icons.palette_outlined, color: c.accent),
                title: 'Look and notifications',
                subtitle: 'Theme, colour, currency',
                chevron: true,
                onTap: () => context.push(Routes.settingsSection('look')),
              ),
              ListRow(
                leading: const IconWell(Icons.help_outline_rounded),
                title: 'Help and about',
                subtitle: 'Tour, report a bug, version',
                chevron: true,
                onTap: () => context.push(Routes.settingsSection('help')),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                leading: IconWell(
                  Icons.workspace_premium_outlined,
                  color: c.warning,
                ),
                title: 'Pulse Plus',
                subtitle: ref.watch(billingModeProvider) == BillingMode.store
                    ? plusStatusLine(ref.watch(entitlementProvider))
                    : ref.watch(entitlementProvider).isPlus
                    ? 'On (test billing)'
                    : 'Niche card intel and Ask Pulse',
                chevron: true,
                onTap: () => context.push(Routes.plus),
              ),
            ],
          ),
          const SizedBox(height: Space.xxl),
          Center(
            child: TextAction(
              'Sign out',
              color: c.negative,
              onTap: () => _confirmSignOut(context, ref),
            ),
          ),
        ],
      ),
    );
  }
}

/// Signing out clears this phone completely, so ask once first.
Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
  final ok = await confirmAction(
    context,
    title: 'Sign out and clear this phone?',
    message:
        'Everything stored on this phone is removed: your transactions, cards, '
        'budgets and settings. If you have a backup you can restore it after '
        'signing back in.',
    cancel: 'Cancel',
    confirm: 'Sign out',
    cancelKey: const Key('sign_out_cancel'),
    confirmKey: const Key('sign_out_confirm'),
  );
  if (ok != true) return;
  final holder = ref.read(databaseHolderProvider.notifier);
  holder.useOwn();
  await resetEverything(
    session: ref.read(sessionProvider),
    db: ref.read(databaseHolderProvider),
  );
}
