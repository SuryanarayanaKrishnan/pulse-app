import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/analytics/event_schema.dart';
import '../../core/learning/learning_controller.dart';
import '../../core/privacy/app_lock.dart';
import '../../core/privacy/data_flows.dart';
import '../../core/privacy/screen_privacy.dart';
import '../../core/router/router.dart';
import '../../core/analytics/privacy_controller.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../backup/backup_widgets.dart';

/// Settings > Privacy. Plain words; the event list below is generated from
/// [AnalyticsSchema], the same list the code enforces.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final privacy = ref.watch(privacyControllerProvider);
    final c = context.pc;
    final small = context.tt.bodySmall!.copyWith(color: c.textSecondary);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(),
        ),
      ),
      body: ListenableBuilder(
        listenable: privacy,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: Space.xxxl),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your money stays yours',
                    style: context.tt.headlineSmall,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    'Pulse does its work on this phone. This page lists what is '
                    'kept here and every way something can leave it. It is '
                    'written from the same list the app is checked against.',
                    style: context.tt.bodyMedium,
                  ),
                ],
              ),
            ),
            const SectionHeader('Stays on this phone'),
            RowGroup(
              indent: ListRow.leadingInset,
              children: [
                for (final s in localStores)
                  ListRow(
                    leading: const IconWell(Icons.phone_iphone_rounded),
                    title: s.title,
                    subtitle: s.text,
                    subtitleMaxLines: null,
                  ),
              ],
            ),
            const SectionHeader('App lock'),
            const _LockSection(),
            const SectionHeader('Can leave this phone'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Text(
                'Everything below is off until you turn it on, or carries '
                'nothing about you. Nothing else is sent.',
                style: small,
              ),
            ),
            for (final f in dataFlows.where((f) => f.id != 'platform'))
              _FlowBlock(f),
            const SectionHeader('Without internet'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Callout(
                icon: Icons.wifi_off_rounded,
                title: 'Everything on this phone keeps working',
                text:
                    'Logging payments, budgets, cards, goals, assets and the '
                    'vault need no connection. Only things that involve '
                    'someone else wait: backup and sync, shared splits, '
                    'Gmail statements and fresh prices. They catch up when '
                    'you are back online, and prices show the last saved '
                    'value until then.',
              ),
            ),
            const SectionHeader('Anonymous usage'),
            RowGroup(
              indent: ListRow.leadingInset,
              children: [
                ListRow(
                  leading: const IconWell(Icons.insights_outlined),
                  title: 'Share anonymous usage',
                  subtitle: privacy.sharing
                      ? 'On. Thank you.'
                      : (privacy.asked ? 'Off' : 'Off until you choose'),
                  trailing: Switch(
                    key: const Key('usage-switch'),
                    value: privacy.sharing,
                    onChanged: (v) => privacy.setSharing(v),
                  ),
                ),
                if (privacy.sharing)
                  ListRow(
                    leading: const IconWell(Icons.tag_rounded),
                    title: 'Your anonymous id',
                    subtitle:
                        'A random code starting ${_short(privacy.installId)}. '
                        'It changes on its own every few months.',
                    trailing: TextAction(
                      'Reset anonymous id',
                      onTap: () => privacy.resetId(),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.md,
                Space.gutter,
                0,
              ),
              child: Text(
                'The id is made up at random. It is not linked to your account, '
                'your phone or your name, and it is deleted when you turn this off.',
                style: small,
              ),
            ),
            const SectionHeader('Help improve categories'),
            const _LearningSection(),
            const SectionHeader('Never shared, whatever you choose'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Callout(
                icon: Icons.lock_outline_rounded,
                title: 'Never',
                text:
                    'Amounts, merchants, names, contacts or message text. '
                    'Not even a rounded amount. Only fixed choices and rough buckets, '
                    'like "a small sync" or "wrong card". The one exception is '
                    'the shop names and categories described under Help improve '
                    'categories, and only if you turn that on.',
              ),
            ),
            const SectionHeader('Exactly what is shared when this is on'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Text(
                'This list is built from the same rules the app enforces. '
                'Anything not on it is never sent.',
                style: small,
              ),
            ),
            for (final g in AnalyticsSchema.grouped.entries) ...[
              SectionHeader(g.key, top: Space.xl),
              RowGroup(children: [for (final e in g.value) _EventRow(e)]),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.xl,
                Space.gutter,
                0,
              ),
              child: Text(
                'We also note which main screens are opened (for example Home or Cards), '
                'never a screen that carries a name or an id.',
                style: small,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _short(String? id) =>
      id == null || id.length < 6 ? '...' : '${id.substring(0, 6)}...';
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.spec);
  final EventSpec spec;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final sub = context.tt.bodySmall!.copyWith(color: c.textSecondary);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter,
        vertical: Space.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            spec.name,
            style: context.tt.titleSmall!.copyWith(fontFamily: 'monospace'),
          ),
          const SizedBox(height: 2),
          Text(
            spec.oncePerInstall ? '${spec.what} Sent once.' : spec.what,
            style: context.tt.bodyMedium,
          ),
          const SizedBox(height: Space.xs),
          if (spec.props.isEmpty)
            Text('Contains: nothing else.', style: sub)
          else
            for (final p in spec.props.entries)
              Text(
                '${p.key}: ${p.value.description}, ${p.value.shape}',
                style: sub,
              ),
        ],
      ),
    );
  }
}

/// The "Help improve categories" switch. Separate from, and independent of,
/// anonymous usage. Off by default.
class _LearningSection extends ConsumerWidget {
  const _LearningSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final learning = ref.watch(learningControllerProvider);
    final small = context.tt.bodySmall!.copyWith(
      color: context.pc.textSecondary,
    );
    return ListenableBuilder(
      listenable: learning,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                leading: const IconWell(Icons.auto_awesome_outlined),
                title: 'Help improve categories',
                subtitle: learning.optIn
                    ? 'On. Thank you.'
                    : 'Off. Nothing is shared.',
                trailing: Switch(
                  key: const Key('learning-switch'),
                  value: learning.optIn,
                  onChanged: (v) async {
                    final analytics = ref.read(analyticsProvider);
                    await learning.setOptIn(v);
                    analytics.track(AnalyticsEvent.learningOptIn(v));
                  },
                ),
              ),
              ListRow(
                leading: const IconWell(Icons.visibility_outlined),
                title: 'See what would be shared',
                subtitle: 'Exactly what would be sent, before anything is.',
                chevron: true,
                onTap: () => context.push(Routes.learningPreview),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: Text(
              'When you fix a category and confirm it, Pulse can learn that '
              'this shop usually belongs in that category, and share it so '
              'categories get better for everyone. What would leave your '
              'phone: a shop name in plain lower case (for example '
              '"spinneys") with a category and a small count, once a week, '
              'and only for shops you confirmed at least twice. A few are '
              'left out at random on purpose. Never amounts, dates, '
              'accounts, your name, an id, message text, phone numbers, '
              'emails or anything that looks like a person. Turning it off '
              'deletes anything waiting to be shared. This is separate from '
              'anonymous usage above.',
              style: small,
            ),
          ),
        ],
      ),
    );
  }
}

/// One way data can leave, in the order the person would ask about it.
class _FlowBlock extends StatelessWidget {
  const _FlowBlock(this.flow);
  final DataFlow flow;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final sub = context.tt.bodySmall!.copyWith(color: c.textSecondary);
    Widget line(String label, String text) => Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: context.tt.bodySmall!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(text: text),
          ],
        ),
        style: context.tt.bodySmall,
      ),
    );
    return Padding(
      key: Key('flow-${flow.id}'),
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(flow.title, style: context.tt.titleSmall),
          Text(flow.trigger.label, style: sub),
          line('Sent:', flow.leaves),
          line('Never:', flow.never),
          line('Offline:', flow.offline),
        ],
      ),
    );
  }
}

/// Face ID / fingerprint / passcode lock for the whole app.
class _LockSection extends ConsumerWidget {
  const _LockSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    final screen = ref.watch(screenPrivacyProvider);
    final small = context.tt.bodySmall!.copyWith(
      color: context.pc.textSecondary,
    );
    return ListenableBuilder(
      listenable: Listenable.merge([lock, screen]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                leading: const IconWell(Icons.face_unlock_outlined),
                title: 'Lock Pulse',
                subtitle: lock.enabled
                    ? 'On. Face ID, fingerprint or your phone passcode.'
                    : (lock.supported
                          ? 'Off'
                          : 'Set a passcode on this phone to use this.'),
                trailing: Switch(
                  key: const Key('lock-switch'),
                  value: lock.enabled,
                  onChanged: lock.supported || lock.enabled
                      ? (v) => _toggle(context, lock, v)
                      : null,
                ),
              ),
              if (lock.enabled)
                ListRow(
                  leading: const IconWell(Icons.timer_outlined),
                  title: 'Ask again',
                  subtitle: lock.delay.label,
                  trailing: PopupMenuButton<LockDelay>(
                    key: const Key('lock-delay'),
                    tooltip: 'Ask again',
                    icon: const Icon(Icons.expand_more_rounded),
                    onSelected: lock.setDelay,
                    itemBuilder: (_) => [
                      for (final d in LockDelay.values)
                        PopupMenuItem(value: d, child: Text(d.label)),
                    ],
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: Text(
              'Pulse only hears yes or no from the phone. Your face and '
              'fingerprint never reach Pulse. This choice stays on this phone.',
              style: small,
            ),
          ),
          const SizedBox(height: Space.lg),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                key: const Key('switcher-cover-row'),
                leading: const IconWell(Icons.layers_outlined),
                title: 'Cover Pulse in the app switcher',
                subtitle: screen.coverForcedByLock
                    ? 'Always on while the lock is on.'
                    : 'Shows a plain screen there instead of your money.',
                onTap: screen.coverForcedByLock
                    ? null
                    : () => screen.setCoverInSwitcher(!screen.coverInSwitcher),
                trailing: Switch(
                  key: const Key('switcher-cover-switch'),
                  value: screen.coverInSwitcher,
                  onChanged: screen.coverForcedByLock
                      ? null
                      : screen.setCoverInSwitcher,
                ),
              ),
              ListRow(
                key: const Key('hide-lock-screen-row'),
                leading: const IconWell(Icons.notifications_off_outlined),
                title: 'Hide amounts on the lock screen',
                subtitle: screen.hideOnLockScreen
                    ? 'Notifications keep amounts and shops off a locked '
                          'phone. The iPhone widget hides its numbers too.'
                    : 'Notifications show the amount and shop.',
                onTap: () =>
                    screen.setHideOnLockScreen(!screen.hideOnLockScreen),
                trailing: Switch(
                  key: const Key('hide-lock-screen-switch'),
                  value: screen.hideOnLockScreen,
                  onChanged: screen.setHideOnLockScreen,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _toggle(
    BuildContext context,
    AppLockController lock,
    bool on,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (on) {
      final r = await lock.enable();
      if (r == LockEnableResult.notSupported) {
        messenger?.showSnackBar(
          const SnackBar(
            content: Text('Set a passcode or Face ID on this phone first.'),
          ),
        );
      }
    } else {
      await lock.disable();
    }
  }
}
