import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../backup/backup_providers.dart';
import '../../core/analytics/privacy_controller.dart';
import '../../core/entitlement/entitlement.dart';
import '../../core/router/router.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import '../../core/privacy/reset_everything.dart';
import '../auth/session.dart';
import '../discover/all_features_sheet.dart';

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
                leading: IconWell(Icons.power_outlined),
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
                leading: const IconWell(Icons.auto_awesome_outlined),
                title: 'On-device AI',
                subtitle: 'Ask Pulse questions. Works without internet. You can turn it off.',
                chevron: true,
                onTap: () => context.push(Routes.ai),
              ),
              ListRow(
                leading: const IconWell(Icons.payments_outlined),
                title: 'Money',
                subtitle: 'Salary, categories, auto-sorting, statements',
                chevron: true,
                onTap: () => context.push(Routes.settingsSection('money')),
              ),
              ListRow(
                leading: const IconWell(Icons.people_outline_rounded),
                title: 'Family and household',
                subtitle: 'Shared budget, members, family vault',
                chevron: true,
                onTap: () => context.push(Routes.settingsSection('family')),
              ),
              ListRow(
                leading: const IconWell(Icons.cloud_done_outlined),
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
                leading: const IconWell(Icons.privacy_tip_outlined),
                title: 'Privacy and security',
                subtitle: ref.watch(privacyControllerProvider).sharing
                    ? 'Sharing anonymous usage'
                    : 'Not sharing anything',
                chevron: true,
                onTap: () => context.push(Routes.privacy),
              ),
              ListRow(
                leading: const IconWell(Icons.palette_outlined),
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
                leading: IconWell(Icons.workspace_premium_outlined),
                title: 'Pulse Plus',
                subtitle: ref.watch(entitlementProvider).isPlus
                    ? 'On (test billing)'
                    : 'Niche card intel and AI summaries',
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
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sign out and clear this phone?'),
      content: const Text(
        'Everything stored on this phone is removed: your transactions, cards, '
        'budgets and settings. If you have a backup you can restore it after '
        'signing back in.',
      ),
      actions: [
        TextButton(
          key: const Key('sign_out_cancel'),
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('sign_out_confirm'),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Sign out'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final holder = ref.read(databaseHolderProvider.notifier);
  holder.useOwn();
  await resetEverything(
    session: ref.read(sessionProvider),
    db: ref.read(databaseHolderProvider),
  );
}
