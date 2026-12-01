import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_memory.dart';
import '../../core/ai/ai_providers.dart';
import '../../core/ai/ai_review_providers.dart';
import '../../core/ai/ai_settings.dart';
import '../../core/ai/model_catalog.dart';
import '../../core/engine/sms_parser.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// The on-device AI: the off switch, the model download and a place to try a
/// bank message. Everything runs on this phone; nothing is sent anywhere.
class AiScreen extends ConsumerWidget {
  const AiScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pref = ref.watch(aiPreferenceProvider);
    final tier = ref.watch(aiTierProvider);
    final model = ref.watch(aiModelProvider);
    final profile = ref.watch(deviceProfileProvider).value;
    final off = pref == AiPreference.off;
    final offered = aiDownloadOffered(preference: pref, tier: tier);
    final tt = context.tt;
    return Scaffold(
      appBar: AppBar(
        title: const Text('On-device AI'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.settings),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: Text(
              'A small model that lives on this phone. It only steps in when '
              'Pulse cannot read a bank message by itself. Free, private, and '
              'never sent anywhere. Pulse works fully without it.',
              style: tt.bodyMedium,
            ),
          ),
          const SectionHeader('Switch'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              ListRow(
                key: const Key('ai_switch_row'),
                leading: const IconWell(Icons.auto_awesome_outlined),
                title: 'Use on-device AI',
                subtitle: off
                    ? 'Off. Pulse reads messages with rules only.'
                    : tier == AiTier.none
                    ? 'On, but this phone is too small to run it.'
                    : model is AiInstalled
                    ? 'On'
                    : 'On once a model is downloaded',
                trailing: Switch(
                  key: const Key('ai_switch'),
                  value: !off,
                  onChanged: (v) => ref
                      .read(aiPreferenceProvider.notifier)
                      .set(v ? AiPreference.auto : AiPreference.off),
                ),
              ),
              ListRow(
                leading: const IconWell(Icons.memory_outlined),
                title: 'This phone',
                subtitle: _phoneLine(profile, tier),
              ),
            ],
          ),
          if (offered) ...[
            const SectionHeader('Model'),
            _ModelSection(state: model, tier: tier),
          ],
          const SectionHeader('Payment check'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.gutter),
            child: _CheckBox(),
          ),
          const SectionHeader('What Pulse remembers'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.gutter),
            child: _MemoryBox(),
          ),
          const SectionHeader('Try a bank message'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.gutter),
            child: _TryBox(),
          ),
        ],
      ),
    );
  }

  static String _phoneLine(dynamic profile, AiTier tier) {
    final gb = profile == null || profile.ramMb <= 0
        ? null
        : (profile.ramMb / 1024).toStringAsFixed(1);
    final ram = gb == null ? 'Memory unknown' : '$gb GB memory';
    return switch (tier) {
      AiTier.none => '$ram. Too small for the AI, so rules only.',
      AiTier.small => '$ram. Can run the small model.',
      AiTier.standard => '$ram. Can run the better model.',
    };
  }
}

class _ModelSection extends ConsumerWidget {
  const _ModelSection({required this.state, required this.tier});
  final AiModelState state;
  final AiTier tier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = context.tt;
    final ctl = ref.read(aiModelProvider.notifier);
    switch (state) {
      case AiInstalled(:final option):
        return RowGroup(
          indent: ListRow.leadingInset,
          children: [
            ListRow(
              key: const Key('ai_model_installed'),
              leading: const IconWell(Icons.check_circle_outline_rounded),
              title: option.label,
              subtitle: 'Downloaded, ${option.sizeMb} MB',
              trailing: TextButton(
                key: const Key('ai_remove'),
                onPressed: ctl.remove,
                child: const Text('Remove'),
              ),
            ),
          ],
        );
      case AiDownloading(:final option, :final percent):
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Downloading ${option.label}', style: tt.bodyMedium),
              const SizedBox(height: Space.sm),
              LinearProgressIndicator(
                key: const Key('ai_progress'),
                value: percent <= 0 ? null : percent / 100,
              ),
              const SizedBox(height: Space.xs),
              Text('$percent%', style: tt.bodySmall),
            ],
          ),
        );
      case AiNotInstalled() || AiFailed():
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (state case AiFailed(:final message)) ...[
                Text(message, style: tt.bodyMedium),
                const SizedBox(height: Space.sm),
              ],
              for (final m in modelsFor(tier)) ...[
                PrimaryButton(
                  key: Key('ai_download_${m.id}'),
                  label: 'Download ${m.label} (${m.sizeMb} MB)',
                  secondary: m != modelsFor(tier).first,
                  onPressed: () => ctl.download(m),
                ),
                const SizedBox(height: Space.sm),
              ],
              Text(
                'Use Wi-Fi. The file is downloaded once and stays on this phone.',
                style: tt.bodySmall,
              ),
            ],
          ),
        );
    }
  }
}

class _TryBox extends ConsumerStatefulWidget {
  const _TryBox();
  @override
  ConsumerState<_TryBox> createState() => _TryBoxState();
}

class _TryBoxState extends ConsumerState<_TryBox> {
  final _text = TextEditingController();
  String? _result;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    String describe(ParsedTransaction p) =>
        '${p.direction.name} ${(p.amountMinor / 100).toStringAsFixed(2)} ${p.currency}'
        '${p.merchantRaw == null ? '' : ' at ${p.merchantRaw}'}'
        '${p.last4 == null ? '' : ', card ${p.last4}'}';
    String out;
    try {
      final byRules = defaultParserRegistry.parse(t);
      if (byRules != null) {
        out = 'Rules read it: ${describe(byRules)}';
      } else {
        final byAi = await ref.read(aiSmsFallbackProvider).parse(t);
        out = byAi != null
            ? 'The AI read it: ${describe(byAi)}. Check it looks right.'
            : ref.read(aiAllowedProvider)
            ? 'Not read. This does not look like a payment message.'
            : 'Rules could not read it, and the AI is off or not downloaded.';
      }
    } on Object {
      out = 'Could not read that message.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _result = out;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('ai_try_text'),
          controller: _text,
          minLines: 3,
          maxLines: 6,
          inputFormatters: [LengthLimitingTextInputFormatter(600)],
          decoration: const InputDecoration(
            hintText: 'Paste a bank text here',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: Space.sm),
        PrimaryButton(
          key: const Key('ai_try_button'),
          label: 'How would Pulse read this?',
          loading: _busy,
          onPressed: _run,
        ),
        if (_result != null) ...[
          const SizedBox(height: Space.md),
          Text(_result!, key: const Key('ai_try_result'), style: tt.bodyMedium),
        ],
      ],
    );
  }
}

/// The twice-a-day look at payments waiting for a tap, plus a button to run
/// it now.
class _CheckBox extends ConsumerStatefulWidget {
  const _CheckBox();
  @override
  ConsumerState<_CheckBox> createState() => _CheckBoxState();
}

class _CheckBoxState extends ConsumerState<_CheckBox> {
  String? _result;
  bool _busy = false;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _result = null;
    });
    final r = await ref.read(aiReviewRunnerProvider).runNow();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = r == null || !r.ran
          ? 'Nothing was checked. The AI needs to be on and downloaded.'
          : r.changed == 0
          ? 'Looked at ${r.looked}, changed none.'
          : 'Looked at ${r.looked}, moved ${r.changed}. See them in Review.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    final allowed = ref.watch(aiAllowedProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Twice a day, at 7 am and 7 pm, the AI re-reads recent payments that are still waiting for your tap and moves them to a better category when it is sure. Each move shows in Review with a "Move it back" button. It runs when you open the app, on this phone, with no internet.',
          style: tt.bodySmall,
        ),
        const SizedBox(height: Space.md),
        PrimaryButton(
          key: const Key('ai_check_now'),
          label: _busy ? 'Checking…' : 'Check now',
          secondary: true,
          onPressed: allowed && !_busy ? _run : null,
        ),
        if (_result != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            _result!,
            key: const Key('ai_check_result'),
            style: tt.bodyMedium,
          ),
        ],
      ],
    );
  }
}

/// What the assistant has been told or taught, with a way to clear it.
class _MemoryBox extends ConsumerStatefulWidget {
  const _MemoryBox();
  @override
  ConsumerState<_MemoryBox> createState() => _MemoryBoxState();
}

class _MemoryBoxState extends ConsumerState<_MemoryBox> {
  late Future<List<MemoryEntry>> _items = ref.read(aiMemoryProvider).all();

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    return FutureBuilder<List<MemoryEntry>>(
      future: _items,
      builder: (context, snap) {
        final l = [
          for (final e in snap.data ?? const <MemoryEntry>[])
            if (e.kind != MemoryKind.done) e,
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.isEmpty
                  ? 'Nothing yet. Tell the assistant "remember that I get paid on the 25th", or move a payment back in Review, and it will keep that here, on this phone only.'
                  : l.map((e) => '• ${e.text}').join('\n'),
              key: const Key('ai_memory_text'),
              style: tt.bodyMedium,
            ),
            if (l.isNotEmpty) ...[
              const SizedBox(height: Space.sm),
              TextButton(
                key: const Key('ai_memory_clear'),
                onPressed: () async {
                  await ref.read(aiMemoryProvider).clear();
                  if (!mounted) return;
                  setState(() => _items = ref.read(aiMemoryProvider).all());
                },
                child: const Text('Forget all'),
              ),
            ],
          ],
        );
      },
    );
  }
}
