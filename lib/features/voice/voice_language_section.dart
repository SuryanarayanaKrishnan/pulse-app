import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'voice_language_model.dart';
import 'voice_language_providers.dart';

const _title = 'Hindi and Hinglish voice';

/// Settings: the optional Hindi and Hinglish voice. Free for everyone.
class VoiceLanguageSection extends ConsumerWidget {
  const VoiceLanguageSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kIsWeb) return const SizedBox.shrink();
    final spec = ref.watch(voiceLanguageStoreProvider).spec;
    final fits = ref.watch(voiceLanguageFitsProvider);
    final state = ref.watch(voiceLanguageProvider);
    final ctl = ref.read(voiceLanguageProvider.notifier);
    const what =
        'Say payments in Hindi, or Hindi and English mixed. Free. '
        'What you say stays on this phone.';
    final subtitle = switch (state) {
      VoiceLanguageReady(gaveUp: true) =>
        'Turned off: this phone ran out of memory with it. Remove it to get '
            '${spec.installedMb} MB back. English voice still works.',
      VoiceLanguageReady() when fits == false =>
        'Downloaded, but this phone does not have enough memory to run it. '
            'Remove it to get ${spec.installedMb} MB back.',
      VoiceLanguageReady() =>
        'On. Takes ${spec.installedMb} MB. '
            'What you say stays on this phone.',
      _ when fits == false =>
        'Not offered here: it needs a phone with 6 GB of memory or more. '
            'English voice works as before.',
      _ => what,
    };
    final row = ListRow(
      key: const Key('voice_language_row'),
      leading: const IconWell(Icons.mic_none_rounded),
      title: _title,
      subtitle: subtitle,
      subtitleMaxLines: null,
      stackTrailingOnLargeText: true,
      trailing: state is VoiceLanguageReady
          ? TextButton(
              key: const Key('voice_language_remove'),
              onPressed: () => _remove(context, ctl, spec),
              child: const Text('Remove'),
            )
          : null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(indent: ListRow.leadingInset, children: [row]),
        if (_below(context, ref, state, fits, spec, ctl) case final w?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: w,
          ),
      ],
    );
  }

  Widget? _below(
    BuildContext context,
    WidgetRef ref,
    VoiceLanguageState state,
    bool? fits,
    VoiceLanguageSpec spec,
    VoiceLanguageController ctl,
  ) {
    final tt = context.tt;
    switch (state) {
      case VoiceLanguageBusy(:final unpacking, :final percent):
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              unpacking
                  ? 'Unpacking, $percent%. A few minutes; keep Pulse open.'
                  : 'Downloading, $percent% of ${spec.archiveMb} MB. '
                        'Keep Pulse open.',
              style: tt.bodyMedium,
            ),
            const SizedBox(height: Space.sm),
            LinearProgressIndicator(
              key: const Key('voice_language_progress'),
              value: percent <= 0 ? null : percent / 100,
              semanticsLabel: _title,
            ),
            const SizedBox(height: Space.sm),
            PrimaryButton(
              key: const Key('voice_language_stop'),
              label: 'Stop',
              secondary: true,
              onPressed: ctl.stop,
            ),
          ],
        );
      case VoiceLanguageAbsent(:final arrived, :final problem)
          when fits ?? false:
        final left = (spec.archiveMb * (1 - arrived)).round();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (problem != null) ...[
              Text(
                _why(problem, spec),
                key: const Key('voice_language_problem'),
                style: tt.bodyMedium,
              ),
              const SizedBox(height: Space.sm),
            ],
            PrimaryButton(
              key: const Key('voice_language_download'),
              label: arrived > 0
                  ? 'Carry on ($left MB left)'
                  : 'Download (${spec.archiveMb} MB)',
              secondary: true,
              onPressed: () => _download(context, ref, ctl, left),
            ),
            const SizedBox(height: Space.sm),
            Text(
              'Use Wi-Fi. It takes ${spec.installedMb} MB on the phone, and '
              'more for a few minutes while it unpacks.',
              style: tt.bodySmall,
            ),
            if (arrived > 0)
              TextButton(
                key: const Key('voice_language_discard'),
                onPressed: ctl.remove,
                child: const Text('Delete what was downloaded'),
              ),
          ],
        );
      default:
        return null;
    }
  }

  static String _why(
    VoiceLanguageProblem p,
    VoiceLanguageSpec spec,
  ) => switch (p) {
    VoiceLanguageProblem.network =>
      'The connection stopped. What arrived is kept, so you can carry on.',
    VoiceLanguageProblem.space =>
      'Not enough free space. It needs about '
          '${((spec.archiveBytes + spec.installedBytes) / 1e9 + 0.2).toStringAsFixed(1)} GB '
          'free while it unpacks, then ${spec.installedMb} MB.',
    VoiceLanguageProblem.checksum =>
      'The file was not the one Pulse was tested with, so it was thrown '
          'away. Try again later.',
    VoiceLanguageProblem.other =>
      'That did not work. English voice still works. Try again.',
  };

  Future<void> _download(
    BuildContext context,
    WidgetRef ref,
    VoiceLanguageController ctl,
    int megabytes,
  ) async {
    if (!await ref.read(voiceLanguageWifiProvider)()) {
      if (!context.mounted) return;
      final go = await confirmAction(
        context,
        title: 'You are not on Wi-Fi',
        message: 'This would use $megabytes MB of your mobile data.',
        confirm: 'Download anyway',
        cancel: 'Wait for Wi-Fi',
        destructive: false,
        confirmKey: const Key('voice_language_mobile_ok'),
      );
      if (go != true) return;
    }
    await ctl.download();
  }

  Future<void> _remove(
    BuildContext context,
    VoiceLanguageController ctl,
    VoiceLanguageSpec spec,
  ) async {
    final go = await confirmAction(
      context,
      title: 'Remove $_title?',
      message:
          'Frees ${spec.installedMb} MB. English voice still works. '
          'You can download it again.',
      confirm: 'Remove',
      confirmKey: const Key('voice_language_remove_ok'),
    );
    if (go == true) await ctl.remove();
  }
}

/// In the voice sheet while it listens: how far the download is, and Stop.
/// Nothing when there is no download going.
class VoiceLanguageProgressLine extends ConsumerWidget {
  const VoiceLanguageProgressLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(voiceLanguageProvider);
    if (state is! VoiceLanguageBusy) return const SizedBox.shrink();
    return Padding(
      key: const Key('voice_language_line'),
      padding: const EdgeInsets.only(top: Space.lg),
      child: Column(
        children: [
          Text(
            state.unpacking
                ? 'Setting up $_title, ${state.percent}%'
                : 'Downloading $_title, ${state.percent}% of '
                      '${ref.watch(voiceLanguageStoreProvider).spec.archiveMb} '
                      'MB. English works now.',
            textAlign: TextAlign.center,
            style: context.tt.bodySmall,
          ),
          TextButton(
            key: const Key('voice_language_line_stop'),
            onPressed: ref.read(voiceLanguageProvider.notifier).stop,
            child: const Text('Stop download'),
          ),
        ],
      ),
    );
  }
}

/// In the voice sheet, when nothing could be done with what was said: one
/// mention of the download, ever, on a phone that has Hindi in its languages.
class VoiceLanguageOffer extends ConsumerStatefulWidget {
  const VoiceLanguageOffer({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  ConsumerState<VoiceLanguageOffer> createState() => _OfferState();
}

class _OfferState extends ConsumerState<VoiceLanguageOffer> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    takeVoiceLanguageOffer(ref).then((show) {
      if (mounted && show) setState(() => _show = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Padding(
      key: const Key('voice_language_offer'),
      padding: const EdgeInsets.only(top: Space.xl),
      child: Column(
        children: [
          Text(
            'Speaking Hindi or Hinglish? A free download understands it, on '
            'this phone only.',
            textAlign: TextAlign.center,
            style: context.tt.bodyMedium,
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                key: const Key('voice_language_offer_open'),
                onPressed: widget.onOpen,
                child: const Text('See it'),
              ),
              TextButton(
                key: const Key('voice_language_offer_no'),
                onPressed: () => setState(() => _show = false),
                child: const Text('No thanks'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
