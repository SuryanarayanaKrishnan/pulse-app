import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_memory.dart';
import '../../core/ai/ai_providers.dart';
import '../../core/ai/ai_review_providers.dart';
import '../../core/ai/ai_settings.dart';
import '../../core/ai/model_catalog.dart';
import '../../core/ai/sms_fallback.dart';
import '../../core/engine/sms_parser.dart';
import '../../core/entitlement/entitlement.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../voice/voice_language_section.dart';

/// The on-device AI: the off switch, the download and a place to try a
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
          tooltip: 'Back',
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
              'A small AI that runs on this phone. It helps with Ask Pulse '
              'questions, bank messages and statement rows that Pulse cannot '
              'work out by its own rules, and it checks payments waiting in '
              'Review. What it reads stays on this phone. Budgets, cards and '
              'everyday questions work without it.',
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
                    ? 'Off. Pulse works with its own rules only.'
                    : tier == AiTier.none
                    ? 'On, but this phone is too small to run it.'
                    : model is AiInstalled
                    ? 'On'
                    : 'On once it is downloaded',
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
            const SectionHeader('Download'),
            _ModelSection(state: model, tier: tier),
          ],
          const SectionHeader('Voice'),
          const VoiceLanguageSection(),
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
      AiTier.small => '$ram. Can run the smaller one.',
      AiTier.standard => '$ram. Can run the one with better answers.',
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
    final plus = ref.watch(canUseProvider(PlusFeature.aiSummaries));
    switch (state) {
      // Without Plus, the model is not offered: send them to Plus first, and
      // the download comes after (Surya, 2026-12-13).
      case AiNotInstalled() || AiFailed() when !plus:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The on-device AI comes with Pulse Pro. Once you have Pro, '
                'download it here, once, over Wi-Fi. Bank texts, emails, '
                'statements and voice all work without it.',
                key: const Key('ai_needs_plus'),
                style: tt.bodyMedium,
              ),
              const SizedBox(height: Space.md),
              PrimaryButton(
                key: const Key('ai_see_plus'),
                label: 'See Pro',
                onPressed: () => context.push(Routes.plus),
              ),
            ],
          ),
        );
      case AiInstalled(:final option):
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RowGroup(
              indent: ListRow.leadingInset,
              children: [
                ListRow(
                  key: const Key('ai_model_installed'),
                  leading: const IconWell(Icons.check_circle_outline_rounded),
                  title: 'On-device AI',
                  subtitle: plus
                      ? 'Downloaded, ${option.sizeLabel}'
                      : 'Downloaded, ${option.sizeLabel}. Starts working '
                            'with Pro.',
                  trailing: TextButton(
                    key: const Key('ai_remove'),
                    onPressed: ctl.remove,
                    child: const Text('Remove'),
                  ),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(
                Space.gutter,
                Space.md,
                Space.gutter,
                0,
              ),
              child: _SelfTest(),
            ),
          ],
        );
      case AiDownloading(:final option, :final percent):
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Downloading ${option.sizeLabel}', style: tt.bodyMedium),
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
                  label: modelsFor(tier).length == 1
                      ? 'Download (${m.sizeLabel})'
                      : 'Download ${m.label} (${m.sizeLabel})',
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

/// What to tell the person when neither the rules nor the AI read a message.
/// An AI fault must never read as "not a payment".
String tryOutcomeText(SmsAiOutcome o, {required bool allowed}) {
  if (!allowed) {
    return 'Rules could not read it, and the AI is off or not downloaded.';
  }
  return switch (o) {
    SmsAiOutcome.modelFault =>
      'The AI could not run on this phone just now, so it did not read this. '
          'Your message may well be a payment. Try again, or add it by hand.',
    SmsAiOutcome.modelNotReady => 'The AI is downloaded but did not start. Close and reopen Pulse, then try again.',
    SmsAiOutcome.unreadableReply =>
      'The AI answered, but not in a form Pulse could use. Add it by hand.',
    SmsAiOutcome.failedChecks => 'The AI thought this was a payment but its numbers did not match the message, so Pulse ignored it. Add it by hand.',
    SmsAiOutcome.notWorthAsking =>
      'Not read: this is not a payment. It looks like an offer, a bill or '
          'statement notice, a code, or it names no card, account or shop. '
          'Pulse never logs these.',
    _ => 'Not read. The AI says this is not a payment (an offer, reminder or balance notice).',
  };
}

/// One tap to see whether the downloaded model really runs on this phone,
/// with the reason when it does not. Also clears a past failure.
class _SelfTest extends ConsumerStatefulWidget {
  const _SelfTest();
  @override
  ConsumerState<_SelfTest> createState() => _SelfTestState();
}

class _SelfTestState extends ConsumerState<_SelfTest> {
  bool _busy = false;
  String? _result;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _result = null;
    });
    final rt = ref.read(modelRuntimeProvider);
    rt.retry();
    String out;
    try {
      if (!ref.read(aiAllowedProvider)) {
        out = 'The AI is switched off. Turn on "Use on-device AI" above.';
      } else {
        final reply = await ref
            .read(aiLocalModelProvider)
            .generate('Reply with one word: OK', maxTokens: 8);
        out = reply.trim().isEmpty
            ? 'The AI started but gave an empty answer. Try Remove, then download again.'
            : 'The AI is working on this phone.';
      }
    } on Object catch (e) {
      final why = rt.lastError ?? '$e';
      out =
          'The AI could not run on this phone: '
          '${why.length > 160 ? '${why.substring(0, 160)}…' : why}. '
          'Close other apps and try again, or Remove and download again.';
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
    final err = ref.read(modelRuntimeProvider).lastError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_result == null && err != null) ...[
          Text(
            'The AI stopped after an error: $err',
            key: const Key('ai_last_error'),
            style: tt.bodyMedium,
          ),
          const SizedBox(height: Space.sm),
        ],
        PrimaryButton(
          key: const Key('ai_selftest'),
          label: err == null ? 'Test the AI' : 'Try again',
          secondary: true,
          loading: _busy,
          onPressed: _run,
        ),
        if (_result != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            _result!,
            key: const Key('ai_selftest_result'),
            style: tt.bodyMedium,
          ),
        ],
      ],
    );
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
        final fb = ref.read(aiSmsFallbackProvider);
        final byAi = await fb.parse(t);
        out = byAi != null
            ? 'The AI read it: ${describe(byAi)}. Check it looks right.'
            : tryOutcomeText(
                fb.lastOutcome,
                allowed: ref.read(aiAllowedProvider),
              );
        final said = fb.lastReply?.trim();
        if (byAi == null && said != null && said.isNotEmpty) {
          out +=
              '\n\nThe AI said: '
              '${said.length > 200 ? '${said.substring(0, 200)}…' : said}';
        }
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
