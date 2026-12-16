import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/network/cloud_access.dart';
import '../../core/router/router.dart';
import '../../core/splitshare/split_share.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/split_share_service.dart';
import '../../share/split_share_providers.dart';
import 'split_widgets.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;

/// The text sent to a friend: one line to read, the code on its own line.
/// Their phone finds the code inside the whole message.
String inviteMessage(SplitInvite inv, String fromName, {bool direct = false}) =>
    direct
    ? 'Hi ${inv.memberName}, I keep what we split on Pulse, so we both see '
          'who owes whom. Copy this whole message, then open Pulse > Splits '
          '> Join a group.\n\n${inv.encode()}'
    : 'Hi ${inv.memberName}, I added you to "${inv.groupName}" on Pulse so '
          'we can split bills. Copy this whole message, then open Pulse > '
          'Splits > Join a group.\n\n${inv.encode()}';

/// "Invite to Pulse": the people in a group who do not see it yet. Shown
/// only where groups can be shared (a signed-in build with a server).
class InviteRow extends ConsumerWidget {
  const InviteRow(this.group, {super.key});
  final SplitGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final svc = ref.watch(splitShareServiceProvider);
    if (svc == null || !svc.available) return const SizedBox.shrink();
    final waiting = group.members
        .where((m) => m.id != 'me' && !m.onPulse)
        .toList();
    if (waiting.isEmpty) return const SizedBox.shrink();
    final c = context.pc;
    return ListRow(
      key: const Key('group-invite'),
      leading: IconWell(Icons.send_rounded, color: c.calm),
      title: 'Invite to Pulse',
      titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
      subtitle: 'They see this group and confirm payments',
      onTap: () => showPulseSheet<void>(
        context,
        full: true,
        builder: (_) => InviteSheet(group: group),
      ),
    );
  }
}

/// Pick who to invite; each gets their own code by WhatsApp or any app.
class InviteSheet extends ConsumerStatefulWidget {
  const InviteSheet({super.key, required this.group});
  final SplitGroup group;
  @override
  ConsumerState<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<InviteSheet> {
  final _me = TextEditingController();
  final _sent = <String>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(splitShareServiceProvider)?.myName().then((n) {
      if (mounted && n != null && _me.text.isEmpty) _me.text = n;
    });
  }

  @override
  void dispose() {
    _me.dispose();
    super.dispose();
  }

  Future<void> _send(Member m) async {
    final name = _me.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Type your name so ${m.name} knows who it is.');
      return;
    }
    final svc = ref.read(splitShareServiceProvider)!;
    try {
      final inv = await svc.invite(widget.group.id, m.id, myName: name);
      // Put the group on the relay now, so it is there when they join.
      svc.sync(widget.group.id).ignore();
      await SharePlus.instance.share(
        ShareParams(
          text: inviteMessage(inv, name, direct: widget.group.isDirect),
        ),
      );
      if (mounted) {
        setState(() {
          _sent.add(m.id);
          _error = null;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() => _error = "Couldn't make the invite. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(cloudAccessProvider);
    final people = widget.group.members
        .where((m) => m.id != 'me' && !m.onPulse)
        .toList();
    return SheetScaffold(
      title: 'Invite to Pulse',
      subtitle:
          'Each person gets their own code. Only the people you invite can '
          'read this group; our server only stores it locked.',
      child: !access.isReady
          ? const NeedsSignIn(
              feature: 'Sharing a group with friends.',
              compact: true,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('invite-my-name'),
                  controller: _me,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Your name, as friends see it',
                  ),
                ),
                const SizedBox(height: Space.md),
                RowGroup(
                  indent: ListRow.leadingInset,
                  children: [
                    for (final m in people)
                      ListRow(
                        leading: MemberAvatar(m),
                        title: m.name,
                        subtitle: _sent.contains(m.id)
                            ? 'Sent. Their phone shows the group once they join.'
                            : null,
                        trailing: TextAction(
                          _sent.contains(m.id) ? 'Send again' : 'Send',
                          key: Key('invite-${m.id}'),
                          onTap: () => _send(m),
                        ),
                      ),
                  ],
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
              ],
            ),
    );
  }
}

/// Opens the join sheet. It looks for an invite in what was copied, so the
/// usual path is: copy the WhatsApp message, tap Join a group, tap Join.
Future<void> showJoinGroupSheet(BuildContext context) async {
  if (demoTakesOver(context, DemoAction.splits)) return;
  return _showJoinGroupSheet(context);
}

Future<void> _showJoinGroupSheet(BuildContext context) => showPulseSheet<void>(
  context,
  full: true,
  builder: (_) => const JoinGroupSheet(),
);

class JoinGroupSheet extends ConsumerStatefulWidget {
  const JoinGroupSheet({super.key});
  @override
  ConsumerState<JoinGroupSheet> createState() => _JoinGroupSheetState();
}

class _JoinGroupSheetState extends ConsumerState<JoinGroupSheet> {
  final _text = TextEditingController();
  SplitInvite? _found;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      final f = SplitInvite.find(_text.text);
      if (f?.encode() != _found?.encode()) setState(() => _found = f);
    });
    Clipboard.getData(Clipboard.kTextPlain).then((d) {
      final t = d?.text;
      if (!mounted || t == null || SplitInvite.find(t) == null) return;
      _text.text = t;
    }).ignore();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final svc = ref.read(splitShareServiceProvider);
    if (svc == null || !svc.available) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final inv = await svc.join(_text.text);
      try {
        await svc.sync(inv.groupId);
      } catch (_) {
        // Offline: the group is there; its expenses arrive on the next sync.
      }
      invalidateLedger(ref);
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      router.push('${Routes.group}/${inv.groupId}');
    } on SplitJoinError catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = "Couldn't join just now. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(cloudAccessProvider);
    final svc = ref.watch(splitShareServiceProvider);
    final f = _found;
    return SheetScaffold(
      title: 'Join a group',
      subtitle: 'Paste the message a friend sent you from Pulse.',
      footer: access.isReady && svc != null && svc.available
          ? PrimaryButton(
              key: const Key('join-group'),
              label: f == null
                  ? 'Join'
                  : 'Join ${f.groupName} as ${f.memberName}',
              loading: _busy,
              onPressed: f == null ? null : _join,
            )
          : null,
      child: !access.isReady || svc == null || !svc.available
          ? const NeedsSignIn(
              feature: "Joining a friend's group.",
              compact: true,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('join-code'),
                  controller: _text,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    hintText: 'Paste the message or the PULSE-SP1 code',
                  ),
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
              ],
            ),
    );
  }
}

/// Pulls a shared group's news when its screen opens.
class SyncGroupOnOpen extends ConsumerStatefulWidget {
  const SyncGroupOnOpen(this.groupId, {super.key});
  final String groupId;
  @override
  ConsumerState<SyncGroupOnOpen> createState() => _SyncGroupOnOpenState();
}

class _SyncGroupOnOpenState extends ConsumerState<SyncGroupOnOpen> {
  @override
  void initState() {
    super.initState();
    final svc = ref.read(splitShareServiceProvider);
    if (svc != null && svc.available) svc.sync(widget.groupId).ignore();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
