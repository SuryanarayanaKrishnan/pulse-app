import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../household/household_providers.dart';
import '../household/household_common.dart';
import 'pending_invites.dart';

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Invites still waiting for the person to join. Invites that the joined
/// members answer are dropped here, so the list never lies.
final pendingInviteListProvider = FutureProvider<List<PendingInvite>>((
  ref,
) async {
  final j = await ref.watch(jointDataProvider.future);
  final store = ref.watch(pendingInvitesProvider);
  if (j != null) {
    await store.dropJoined([
      for (final m in j.members)
        if (m.id != j.me) m.name,
    ]);
  }
  return store.all();
});

/// What goes into the message: the household code and how to use it. The
/// code is the key to the household, so it only ever travels through the app
/// you pick (WhatsApp, Messages), never through Pulse's servers.
String inviteMessage({required String name, required String code}) =>
    'Hi $name, I would like us to plan money together on Pulse. '
    'Install Pulse, open Settings > Household > Join with a code, and paste this:\n\n'
    '$code\n\n'
    'It opens what we share, so keep it between us.';

Future<void> _shareInvite({
  required String name,
  required String code,
  String? phone,
  bool whatsapp = false,
}) async {
  final text = inviteMessage(name: name, code: code);
  if (whatsapp && phone != null) {
    final uri = Uri.parse(
      'https://wa.me/${phone.replaceFirst('+', '')}?text=${Uri.encodeComponent(text)}',
    );
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Object {
      // fall through to the share sheet
    }
  }
  await SharePlus.instance.share(
    ShareParams(text: text, subject: 'Join my Pulse household'),
  );
}

/// People invited to the household who have not joined yet, with "Share
/// again" and "Cancel". Shown on the Household screen (the old Family screen
/// is part of it now). Nothing when no one is waiting.
class PendingInvitesSection extends ConsumerWidget {
  const PendingInvitesSection({super.key});

  Future<void> _again(
    BuildContext context,
    WidgetRef ref,
    PendingInvite p,
  ) async {
    final code = await ref.read(householdServiceProvider).inviteCode();
    if (!context.mounted) return;
    if (code == null) {
      _toast(context, 'This phone needs a new household code first.');
      return;
    }
    await _shareInvite(name: p.name, code: code, phone: p.phone);
  }

  Future<void> _cancel(WidgetRef ref, PendingInvite p) async {
    await ref.read(pendingInvitesProvider).cancel(p.id);
    ref.invalidate(pendingInviteListProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final pending = ref.watch(pendingInviteListProvider).value ?? const [];
    if (pending.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Waiting to join'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final p in pending)
              ListRow(
                key: Key('pending_${p.id}'),
                leading: MemberAvatar(p.name),
                title: p.name,
                subtitle: '${p.relation} · code shared, not joined yet',
                subtitleColor: c.warning,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextAction(
                      'Share again',
                      key: Key('pending_again_${p.id}'),
                      onTap: () => unawaited(_again(context, ref, p)),
                    ),
                    const SizedBox(width: Space.md),
                    TextAction(
                      'Cancel',
                      key: Key('pending_cancel_${p.id}'),
                      color: c.textTertiary,
                      onTap: () => unawaited(_cancel(ref, p)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
