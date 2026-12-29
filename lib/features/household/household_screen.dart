import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/network/cloud_access.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/plural.dart';
import '../../core/utils/money.dart';
import '../../core/household/household_models.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../family/family_screen.dart' show PendingInvitesSection;
import '../../core/widgets/widgets.dart';
import '../../data/household_service.dart';
import '../../household/household_providers.dart';
import '../auth/session.dart';
import '../categories/category_picker.dart';
import 'household_common.dart';
import 'invite_scanner.dart';
import 'shared_cards_section.dart';

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

void _requestSignIn(WidgetRef ref) =>
    ref.read(sessionProvider).requestSignIn(next: Routes.household);

/// What a household sheet shows while nobody is signed in: the sign-in block
/// instead of a code that could not work (#726).
class _SignInFirst extends ConsumerWidget {
  const _SignInFirst(this.title);
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SheetScaffold(
    title: title,
    child: NeedsSignIn(
      feature: 'Sharing with your household.',
      detail: 'Your code works on their phone only after you sign in.',
      onSignIn: () {
        Navigator.of(context).pop();
        _requestSignIn(ref);
      },
    ),
  );
}

/// Settings > Household: start or join one, invite, members, shared bills
/// and leaving.
class HouseholdScreen extends ConsumerWidget {
  const HouseholdScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final joint = ref.watch(jointDataProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.settings),
        ),
      ),
      body: AsyncView<JointData?>(
        value: joint,
        loading: const SkeletonList(rows: 4),
        onRetry: () => ref.invalidate(jointDataProvider),
        builder: (j) => j == null ? const _Intro() : _Home(j),
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    Widget point(IconData icon, String title, String body) =>
        ListRow(leading: IconWell(icon), title: title, subtitle: body);
    // What each button is for, right under it.
    Widget caption(String key, String text) => Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Text(
        text,
        key: Key(key),
        textAlign: TextAlign.center,
        style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      children: [
        const ScreenHeader('Household', subtitle: 'Plan money together'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Text(
            'Share a budget, goals and what you own with your partner or family. Everything else stays private. To split a cost, use Splits.',
            style: context.tt.bodyLarge!.copyWith(color: c.textSecondary),
          ),
        ),
        const SizedBox(height: Space.xl),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            point(
              Icons.swap_horiz_rounded,
              'Mine, theirs or shared',
              'Mark any payment, account, asset or goal.',
            ),
            point(
              Icons.lock_outline_rounded,
              'Private stays private',
              'A Private item is never shared with the household.',
            ),
            point(
              Icons.enhanced_encryption_outlined,
              'Locked, only you can read it',
              'Only you and the people you invite can read what is shared. Not even Pulse can.',
            ),
            ListRow(
              key: const Key('household_intro_card'),
              leading: const IconWell(Icons.credit_card_rounded),
              title: 'One card, two people',
              subtitle: 'Spending on a card you both use counts toward one cashback cap.',
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.xxl,
            Space.gutter,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PrimaryButton(
                key: const Key('household_start'),
                label: 'Start a household',
                onPressed: () => showPulseSheet<void>(
                  context,
                  builder: (_) => const CreateHouseholdSheet(),
                ),
              ),
              caption(
                'household_start_hint',
                'You set it up, then invite them with a code.',
              ),
              const SizedBox(height: Space.md),
              PrimaryButton(
                key: const Key('household_join'),
                label: 'Join with a code',
                secondary: true,
                onPressed: () => showPulseSheet<void>(
                  context,
                  full: true,
                  builder: (_) => const JoinHouseholdSheet(),
                ),
              ),
              caption(
                'household_join_hint',
                'Someone invited you? Type or scan their code here.',
              ),
              const SizedBox(height: Space.lg),
              Text(
                'The other person needs Pulse on their own phone and the code you share with them.',
                key: const Key('household_needs'),
                textAlign: TextAlign.center,
                style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
              ),
            ],
          ),
        ),
        // Invites sent before the household started here (the old Family
        // screen) stay visible until they join or are cancelled.
        const PendingInvitesSection(),
      ],
    );
  }
}

class _Home extends ConsumerStatefulWidget {
  const _Home(this.j);
  final JointData j;

  @override
  ConsumerState<_Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<_Home> {
  JointData get j => widget.j;

  @override
  void initState() {
    super.initState();
    // Back from signing in: share now, so an earlier "sign in" error does
    // not stay on the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ref.read(cloudAccessProvider).isReady) return;
      final svc = ref.read(householdServiceProvider);
      if (svc.status.lastSuccess != null) return;
      // A failure is on the status row.
      unawaited(svc.sync().catchError((_) => const HouseholdSyncResult()));
    });
  }

  Future<void> _updateNow() async {
    try {
      final r = await ref.read(householdServiceProvider).sync();
      if (!mounted) return;
      if (!r.canShare) {
        _toast(context, "Sharing isn't available in this version of Pulse.");
      }
      ref.invalidate(jointDataProvider);
    } catch (_) {
      // The status row says what went wrong.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final signedOut = ref.watch(cloudAccessProvider).canSignIn;
    final status = ref.watch(householdStatusProvider);
    final svc = ref.read(householdServiceProvider);
    final keyMissing = status.keyMissing;
    final rot = ref.watch(householdRotationProvider).value;
    final removedMe = rot?.removed ?? false;
    final notice = removedMe ? null : rot?.notice;
    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      children: [
        ScreenHeader(j.config.name, subtitle: 'Household'),
        if (keyMissing)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.lg,
            ),
            child: SurfaceCard(
              child: Text(
                'This phone no longer has the household key (it is never part of a backup). Ask for a new invite, or leave and join again.',
                style: context.tt.bodyMedium,
              ),
            ),
          ),
        if (removedMe)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.lg,
            ),
            child: SurfaceCard(
              child: Text(
                'You were removed from this household. This phone has stopped sharing with it. Leave to clear it; everything of yours stays on this phone.',
                key: const Key('removed_notice'),
                style: context.tt.bodyMedium,
              ),
            ),
          ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.lg,
            ),
            child: SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${notice.name} changed the household code. Sharing continues once you enter the new one, which they give you in person or over a chat you trust.',
                    key: const Key('rotation_notice'),
                    style: context.tt.bodyMedium,
                  ),
                  const SizedBox(height: Space.md),
                  PrimaryButton(
                    key: const Key('adopt_open'),
                    label: 'Enter the new code',
                    onPressed: () => showPulseSheet<void>(
                      context,
                      full: true,
                      builder: (_) => const AdoptCodeSheet(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SectionHeader('Members', top: 0),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final m in j.members)
              ListRow(
                key: Key('member_${m.name}'),
                leading: MemberAvatar(m.name, me: m.id == j.me),
                title: m.name,
                subtitle: m.id == j.me ? 'You' : 'In your household',
                trailing: m.id == j.me || keyMissing || removedMe
                    ? null
                    : TextAction(
                        'Remove',
                        key: Key('remove_${m.name}'),
                        onTap: () => _confirmRemove(context, ref, m),
                      ),
              ),
            if (!keyMissing && !removedMe)
              ListRow(
                key: const Key('household_invite'),
                leading: IconWell(Icons.add_rounded, color: c.calm),
                title: 'Invite someone',
                titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
                onTap: () => showPulseSheet<void>(
                  context,
                  full: true,
                  builder: (_) => const InviteSheet(),
                ),
              ),
            if (!keyMissing && !removedMe)
              ListRow(
                key: const Key('household_rotate'),
                leading: IconWell(Icons.key_rounded, color: c.calm),
                title: 'Change household code',
                subtitle: 'After someone left, or if a code may have leaked.',
                onTap: () => _confirmRotate(context, ref),
              ),
          ],
        ),
        const PendingInvitesSection(),
        const SectionHeader('What you share'),
        RowGroup(
          children: [
            ListRow(
              title: 'Share my items',
              subtitle:
                  'Items of yours not marked Private count in joint totals.',
              trailing: Switch(
                key: const Key('share_mine'),
                value: j.shareMine,
                onChanged: (v) async {
                  try {
                    await svc.setShareMine(v);
                  } catch (_) {
                    if (context.mounted) _toast(context, _notSaved);
                  }
                  ref.invalidate(jointDataProvider);
                },
              ),
            ),
          ],
        ),
        // Splitting a cost lives in one place, Splits, for anyone: partner,
        // roommate or friend. The household shares budgets and goals.
        RowGroup(
          children: [
            ListRow(
              key: const Key('household_split_pointer'),
              leading: const IconWell(Icons.call_split_rounded),
              title: 'Split rent or a bill',
              subtitle: 'Do it in Splits, with anyone. Only your share counts in your budget.',
              chevron: true,
              onTap: () => context.go(Routes.splits),
            ),
          ],
        ),
        // How a card's cashback cap counts when two people spend on it.
        const HouseholdCardsSection(),
        const SectionHeader('Sharing status'),
        RowGroup(
          children: [
            ListRow(
              key: const Key('household_status'),
              title: signedOut
                  ? 'Not sharing yet'
                  : status.running
                  ? 'Syncing…'
                  : status.error != null
                  ? 'Not updated'
                  : _statusLine(status),
              subtitle: signedOut
                  ? 'Sign in to share with your household. Codes you gave out work after that.'
                  : status.running
                  ? null
                  : status.error ?? 'Locked so only your household can read it. Not even Pulse can.',
              subtitleMaxLines: null,
              subtitleColor: status.error != null && !signedOut
                  ? c.textSecondary
                  : c.textTertiary,
              trailing: signedOut
                  ? TextAction(
                      'Sign in',
                      key: const Key('household_sign_in'),
                      onTap: () => _requestSignIn(ref),
                    )
                  : status.running || keyMissing || removedMe
                  ? null
                  : TextAction(
                      'Update now',
                      key: const Key('household_update'),
                      onTap: _updateNow,
                    ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.xxl,
            Space.gutter,
            0,
          ),
          child: PrimaryButton(
            key: const Key('household_leave'),
            label: 'Leave household',
            secondary: true,
            destructive: true,
            onPressed: () => _confirmLeave(context, ref),
          ),
        ),
      ],
    );
  }

  String _statusLine(HouseholdStatus s) {
    final t = s.lastSuccess;
    if (t == null) return 'Not updated yet';
    final d = AppClock.now().difference(t);
    if (d.inMinutes < 1) return 'Updated just now';
    if (d.inMinutes < 60) return 'Updated ${d.inMinutes} min ago';
    if (d.inHours < 24) return 'Updated ${d.inHours} h ago';
    return 'Updated ${counted(d.inDays, 'day')} ago';
  }

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    HMember m,
  ) async {
    final ok = await confirmAction(
      context,
      title: 'Remove ${m.name}?',
      message:
          'The household moves to a new code. Everyone else has to enter it (you give it to them in person or over a chat you trust), '
          'and the person you remove can no longer read anything new. They keep what they already saw.',
      cancel: 'Cancel',
      confirm: 'Remove',
      confirmKey: const Key('remove_confirm'),
    );
    if (ok != true) return;
    final String code;
    try {
      code = await ref.read(householdServiceProvider).removeMember(m.id);
    } catch (_) {
      if (context.mounted) {
        _toast(context, "Couldn't remove ${m.name}. Try again.");
      }
      return;
    } finally {
      invalidateHousehold(ref);
    }
    if (context.mounted) {
      await showPulseSheet<void>(
        context,
        full: true,
        builder: (_) => NewCodeSheet(code: code, removed: m.name),
      );
    }
  }

  Future<void> _confirmRotate(BuildContext context, WidgetRef ref) async {
    if (ref.read(cloudAccessProvider).canSignIn) {
      return showPulseSheet<void>(
        context,
        builder: (_) => const _SignInFirst('Change household code'),
      );
    }
    final ok = await confirmAction(
      context,
      title: 'Change the household code?',
      message: 'The household moves to a new code. Everyone has to enter it, and anyone holding the old code can no longer read anything new.',
      cancel: 'Cancel',
      confirm: 'Change',
      destructive: false,
      confirmKey: const Key('rotate_confirm'),
    );
    if (ok != true) return;
    final String code;
    try {
      code = await ref.read(householdServiceProvider).rotateKey();
    } catch (_) {
      if (context.mounted) {
        _toast(context, "Couldn't change the code. Try again.");
      }
      return;
    } finally {
      invalidateHousehold(ref);
    }
    if (context.mounted) {
      await showPulseSheet<void>(
        context,
        full: true,
        builder: (_) => NewCodeSheet(code: code),
      );
    }
  }

  Future<void> _confirmLeave(BuildContext context, WidgetRef ref) async {
    final ok = await confirmAction(
      context,
      title: 'Leave this household?',
      message:
          'Your shared items are withdrawn from everyone else, and this phone forgets the household. '
          'Everything of yours stays here. What others already saw cannot be taken back.',
      cancel: 'Cancel',
      confirm: 'Leave',
      confirmKey: const Key('leave_confirm'),
    );
    if (ok != true) return;
    final bool told;
    try {
      told = await ref.read(householdServiceProvider).leave();
    } catch (_) {
      if (context.mounted) _toast(context, "Couldn't leave. Try again.");
      return;
    } finally {
      invalidateHousehold(ref);
    }
    if (context.mounted) {
      _toast(
        context,
        told ? 'You left the household' : "You left. We couldn't tell the others, so they may still see what you shared before.",
      );
    }
  }
}

const _notSaved = "Couldn't save that. Try again.";

// ---- create ------------------------------------------------------------------------

class CreateHouseholdSheet extends ConsumerStatefulWidget {
  const CreateHouseholdSheet({super.key});
  @override
  ConsumerState<CreateHouseholdSheet> createState() => _CreateState();
}

class _CreateState extends ConsumerState<CreateHouseholdSheet> {
  final _house = TextEditingController(text: 'Our household');
  final _me = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _house.dispose();
    _me.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(householdServiceProvider)
          .create(householdName: _house.text, myName: _me.text);
      invalidateHousehold(ref);
      Haptics.success();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _error = "Couldn't start the household. Try again.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ref.watch(cloudAccessProvider).canSignIn
      ? const _SignInFirst('Start a household')
      : SheetScaffold(
          title: 'Start a household',
          subtitle: 'You can invite someone right after.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('household_name'),
                controller: _house,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Household name'),
              ),
              const SizedBox(height: Space.md),
              TextField(
                key: const Key('household_myname'),
                controller: _me,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Your first name'),
                onChanged: (_) => setState(() {}),
              ),
              if (_error != null) ...[
                const SizedBox(height: Space.sm),
                Text(
                  _error!,
                  style: context.tt.bodySmall!.copyWith(
                    color: context.pc.negative,
                  ),
                ),
              ],
              const SizedBox(height: Space.xl),
              PrimaryButton(
                key: const Key('household_create'),
                label: 'Create',
                loading: _busy,
                onPressed: _me.text.trim().isEmpty ? null : _create,
              ),
            ],
          ),
        );
}

// ---- join --------------------------------------------------------------------------

class JoinHouseholdSheet extends ConsumerStatefulWidget {
  const JoinHouseholdSheet({super.key});
  @override
  ConsumerState<JoinHouseholdSheet> createState() => _JoinState();
}

class _JoinState extends ConsumerState<JoinHouseholdSheet> {
  final _code = TextEditingController();
  final _me = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _me.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => _code.text = d!.text!.trim());
  }

  Future<void> _scan() async {
    final code = await scanInviteCode(context);
    if (code != null && mounted) setState(() => _code.text = code);
  }

  Future<void> _join() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(householdServiceProvider)
          .join(code: _code.text, myName: _me.text);
      invalidateHousehold(ref);
      Haptics.success();
      if (mounted) Navigator.of(context).pop();
    } on FormatException {
      if (mounted)
        setState(
          () =>
              _error = "That code doesn't look right. Check it and try again.",
        );
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't join. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(cloudAccessProvider).canSignIn) {
      return const _SignInFirst('Join a household');
    }
    final c = context.pc;
    return SheetScaffold(
      title: 'Join a household',
      subtitle: inviteScannerAvailable
          ? 'Scan the QR code on their phone, or paste the code they sent you.'
          : 'Paste the code from the person who invited you.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('join_code'),
            controller: _code,
            minLines: 3,
            maxLines: 4,
            autocorrect: false,
            style: PulseTheme.amount(c.textPrimary, size: 14),
            decoration: InputDecoration(
              hintText: 'PULSE-HH1-…',
              errorText: _error,
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          Wrap(
            spacing: Space.lg,
            children: [
              TextAction('Paste from clipboard', onTap: _paste),
              if (inviteScannerAvailable) ...[
                TextAction(
                  'Scan QR code',
                  key: const Key('join_scan'),
                  onTap: _scan,
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.sm),
          TextField(
            key: const Key('join_myname'),
            controller: _me,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Your first name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('join_go'),
            label: 'Join',
            loading: _busy,
            onPressed: _code.text.trim().isEmpty || _me.text.trim().isEmpty
                ? null
                : _join,
          ),
        ],
      ),
    );
  }
}

// ---- invite ------------------------------------------------------------------------

/// The invite: a QR code and the same code as text. It contains the
/// household key, so it is shown only on this phone and never sent through
/// Pulse's servers.
class InviteSheet extends ConsumerWidget {
  const InviteSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(cloudAccessProvider).canSignIn) {
      return const _SignInFirst('Invite someone');
    }
    final code = ref.watch(_inviteCodeProvider).value;
    return SheetScaffold(
      title: 'Invite someone',
      subtitle: inviteScannerAvailable
          ? 'They choose Join with a code in Pulse and scan this QR code, or paste the text.'
          : 'They choose Join with a code in Pulse and paste this. Scanning the QR with a camera gives the same text.',
      child: code == null ? const SizedBox(height: 200) : _CodeBody(code),
    );
  }
}

/// Shown right after removing a member or changing the code: the new code
/// for everyone who stays. The old one no longer opens anything new.
class NewCodeSheet extends StatelessWidget {
  const NewCodeSheet({super.key, required this.code, this.removed});
  final String code;
  final String? removed;

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'New household code',
    subtitle: removed == null
        ? 'Give this to everyone who stays, in person or over a chat you trust. They open Household and tap Enter the new code.'
        : '$removed is out. Give this to everyone who stays, in person or over a chat you trust. They open Household and tap Enter the new code.',
    child: _CodeBody(code),
  );
}

class _CodeBody extends StatelessWidget {
  const _CodeBody(this.code);
  final String code;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            key: const Key('invite_qr'),
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: QrImageView(
              data: code,
              size: 208,
              version: QrVersions.auto,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
              backgroundColor: Colors.white,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.square,
                color: Color(0xFF111111),
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.square,
                color: Color(0xFF111111),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        SurfaceCard(
          child: SelectableText(
            code,
            key: const Key('invite_code'),
            style: PulseTheme.amount(c.textPrimary, size: 13),
          ),
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: PrimaryButton(
                label: 'Copy code',
                secondary: true,
                icon: Icons.copy_rounded,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (context.mounted) _toast(context, 'Code copied');
                },
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: PrimaryButton(
                label: 'Share',
                secondary: true,
                icon: Icons.ios_share_rounded,
                onPressed: () => SharePlus.instance.share(
                  ShareParams(text: code, subject: 'Join my Pulse household'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        Text(
          'This code opens your household. Anyone who has it can read what you share, so pass it in person or in a chat you trust, and only to the people you mean.',
          style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
        ),
      ],
    );
  }
}

/// A remaining member enters the new code after someone was removed or the
/// code was changed. Keeps their name and everything of theirs.
class AdoptCodeSheet extends ConsumerStatefulWidget {
  const AdoptCodeSheet({super.key});
  @override
  ConsumerState<AdoptCodeSheet> createState() => _AdoptState();
}

class _AdoptState extends ConsumerState<AdoptCodeSheet> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => _code.text = d!.text!.trim());
  }

  Future<void> _scan() async {
    final code = await scanInviteCode(context);
    if (code != null && mounted) setState(() => _code.text = code);
  }

  Future<void> _adopt() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(householdServiceProvider).adoptRotation(_code.text);
      invalidateHousehold(ref);
      Haptics.success();
      if (mounted) Navigator.of(context).pop();
    } on FormatException {
      if (mounted)
        setState(
          () =>
              _error = "That code doesn't look right. Check it and try again.",
        );
    } on StateError {
      if (mounted)
        setState(
          () => _error =
              'That is the code you already have. Ask for the new one.',
        );
    } catch (_) {
      if (mounted)
        setState(() => _error = "Couldn't save the code. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SheetScaffold(
      title: 'Enter the new code',
      subtitle: inviteScannerAvailable
          ? 'Scan the QR code on their phone, or paste the code they sent you.'
          : 'Paste the new code from the person who changed it.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('adopt_code'),
            controller: _code,
            minLines: 3,
            maxLines: 4,
            autocorrect: false,
            style: PulseTheme.amount(c.textPrimary, size: 14),
            decoration: InputDecoration(
              hintText: 'PULSE-HH1-…',
              errorText: _error,
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          Wrap(
            spacing: Space.lg,
            children: [
              TextAction('Paste from clipboard', onTap: _paste),
              if (inviteScannerAvailable) ...[
                TextAction(
                  'Scan QR code',
                  key: const Key('adopt_scan'),
                  onTap: _scan,
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('adopt_go'),
            label: 'Continue sharing',
            loading: _busy,
            onPressed: _code.text.trim().isEmpty ? null : _adopt,
          ),
        ],
      ),
    );
  }
}

final _inviteCodeProvider = FutureProvider.autoDispose<String?>(
  (ref) => ref.watch(householdServiceProvider).inviteCode(),
);

// ---- joint limits (opened from the Budget screen) ------------------------------------

/// Pick a category and set a joint monthly limit on it.
Future<void> addJointLimit(BuildContext context, WidgetRef ref) async {
  final cat = await pickCategory(
    context,
    includeIncome: false,
    title: 'Category to share',
  );
  if (cat == null || !context.mounted) return;
  await showPulseSheet<void>(
    context,
    builder: (_) =>
        JointLimitSheet(categoryId: cat.id, categoryLabel: cat.label),
  );
}

class JointLimitSheet extends ConsumerStatefulWidget {
  const JointLimitSheet({
    super.key,
    required this.categoryId,
    required this.categoryLabel,
    this.existing,
  });
  final String categoryId, categoryLabel;
  final HLimit? existing;
  @override
  ConsumerState<JointLimitSheet> createState() => _LimitState();
}

class _LimitState extends ConsumerState<JointLimitSheet> {
  late final _amount = TextEditingController(
    text: widget.existing == null
        ? ''
        : (widget.existing!.limitMinor / 100).round().toString(),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int? get _minor {
    final v = Money.parseTyped(_amount.text);
    return v == null ? null : (v * 100).round();
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: '${widget.categoryLabel} limit',
    subtitle: 'A monthly limit for the whole household.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('limit_amount'),
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            hintText: 'Amount per month',
            prefixIcon: CurrencyPrefix('AED'),
            prefixIconConstraints: kCurrencyPrefixConstraints,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('limit_save'),
          label: 'Save',
          onPressed: _minor == null
              ? null
              : () async {
                  final svc = ref.read(householdServiceProvider);
                  await svc.saveLimit(
                    HLimit(
                      id: widget.existing?.id ?? svc.newRowId(),
                      categoryId: widget.categoryId,
                      limitMinor: _minor!,
                    ),
                  );
                  ref.invalidate(jointDataProvider);
                  if (context.mounted) Navigator.of(context).pop();
                },
        ),
        if (widget.existing != null) ...[
          const SizedBox(height: Space.sm),
          TextAction(
            'Remove limit',
            color: context.pc.negative,
            onTap: () async {
              await ref
                  .read(householdServiceProvider)
                  .deleteLimit(widget.existing!.id);
              ref.invalidate(jointDataProvider);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ],
    ),
  );
}
