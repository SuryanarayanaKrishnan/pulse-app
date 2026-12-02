import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/capture_source.dart';
import '../../capture/providers.dart';
import '../../capture/shortcut_links.dart';
import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'capture_guide_data.dart';
import 'capture_paths.dart';
import 'ios_mock.dart';

/// Key under which the time the person finished a guide is kept, so Home can
/// ask gently if nothing has arrived since.
String guideDoneKey(CaptureSource s) => 'capture.guide_done.${s.name}';

/// One big step per screen, with a picture of the iOS screen to look for.
/// iOS does not let an app create an automation, so this is the shortest
/// honest route. Nothing here blocks the app: leaving is always one tap.
class CaptureGuideScreen extends ConsumerStatefulWidget {
  const CaptureGuideScreen({super.key, required this.source});
  final CaptureSource source;

  @override
  ConsumerState<CaptureGuideScreen> createState() => _CaptureGuideScreenState();
}

class _CaptureGuideScreenState extends ConsumerState<CaptureGuideScreen> {
  int _i = 0;
  DateTime? _testStart;
  DateTime? _last;

  /// When the automation last ran with nothing to read.
  DateTime? _empty;
  Timer? _poll;

  CaptureSource get _src => widget.source;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    final svc = ref.read(captureServiceProvider);
    await svc.drain();
    final last = await svc.sourceLastSeen(_src);
    final empty = await svc.sourceEmptyRunAt(_src);
    if (mounted) {
      setState(() {
        _last = last;
        _empty = empty;
      });
    }
    ref.invalidate(captureProgressProvider);
  }

  Future<void> _open(Uri u) async {
    Haptics.tap();
    final ok = await ref.read(urlOpenerProvider)(u);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Shortcuts.')),
      );
    }
  }

  /// Fallback for anyone who would rather not build an automation: add one
  /// copied bank text by hand. It takes the same road as an automation's.
  Future<void> _paste() async {
    Haptics.tap();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final stored = await ref
        .read(captureServiceProvider)
        .ingestText(clip?.text ?? '');
    ref.invalidate(captureProgressProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          stored
              ? 'Bank text added.'
              : 'Copy a bank text first, then tap again.',
        ),
      ),
    );
  }

  Future<void> _finish(bool passed) async {
    try {
      await ref
          .read(kvStoreProvider)
          .write(
            guideDoneKey(_src),
            ref.read(captureClockProvider)().toIso8601String(),
          );
    } catch (_) {}
    if (mounted) context.pop(passed);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final steps = guideFor(_src);
    final i = _i.clamp(0, steps.length - 1);
    final step = steps[i];
    final last = i == steps.length - 1;
    var state = evaluateTest(
      startedAt: _testStart,
      lastSeen: _last,
      now: ref.read(captureClockProvider)(),
      timeout: _src.testTimeout,
    );
    // It ran, but iOS handed over nothing: say so at once, with the fix.
    final start = _testStart, empty = _empty;
    final ranEmpty =
        state != TestState.passed &&
        start != null &&
        empty != null &&
        !empty.isBefore(start);
    if (ranEmpty) state = TestState.failed;
    return Scaffold(
      appBar: AppBar(
        title: Text(CapturePath.of(_src).title),
        leading: IconButton(
          key: const Key('guide_close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(false),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, 40),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (i + 1) / steps.length,
              minHeight: 4,
              backgroundColor: c.border,
              color: c.accent,
            ),
          ),
          const SizedBox(height: Space.md),
          Text(
            'Step ${i + 1} of ${steps.length}',
            key: const Key('guide_step_count'),
            style: context.tt.labelLarge!.copyWith(color: c.accent),
          ),
          const SizedBox(height: Space.sm),
          Text(step.title, style: context.tt.headlineSmall),
          const SizedBox(height: Space.sm),
          Text(
            step.body,
            style: context.tt.bodyLarge!.copyWith(color: c.textSecondary),
          ),
          if (step.mock != null) ...[
            const SizedBox(height: Space.lg),
            IosMock(step.mock!),
          ],
          const SizedBox(height: Space.lg),
          if (step.action == GuideAction.openShortcuts)
            PrimaryButton(
              key: const Key('guide_open'),
              label: 'Open Shortcuts',
              icon: Icons.open_in_new_rounded,
              onPressed: () => _open(ShortcutDeepLinks.open),
            ),
          if (step.action == GuideAction.pasteText)
            PrimaryButton(
              key: const Key('guide_paste'),
              label: 'Paste a bank text instead',
              icon: Icons.content_paste_rounded,
              secondary: true,
              onPressed: _paste,
            ),
          if (step.action == GuideAction.test)
            _testPanel(context, state, ranEmpty: ranEmpty),
          const SizedBox(height: Space.lg),
          Row(
            children: [
              if (i > 0)
                Expanded(
                  child: PrimaryButton(
                    key: const Key('guide_back'),
                    label: 'Back',
                    secondary: true,
                    onPressed: () => setState(() => _i = i - 1),
                  ),
                ),
              if (i > 0) const SizedBox(width: Space.sm),
              Expanded(
                child: PrimaryButton(
                  key: const Key('guide_next'),
                  label: last ? 'Done' : 'Next',
                  onPressed: last
                      ? () => _finish(state == TestState.passed)
                      : () => setState(() => _i = i + 1),
                ),
              ),
            ],
          ),
          if (last && state != TestState.passed)
            Center(
              child: TextAction(
                'Skip the test for now',
                key: const Key('guide_skip'),
                color: c.textSecondary,
                onTap: () => _finish(false),
              ),
            ),
          const SizedBox(height: Space.md),
          Center(
            child: Text(
              guideLooksDifferent,
              textAlign: TextAlign.center,
              style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _testPanel(
    BuildContext context,
    TestState state, {
    bool ranEmpty = false,
  }) {
    final c = context.pc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimaryButton(
          key: const Key('guide_test'),
          label: state == TestState.failed ? 'Test again' : 'Start test',
          onPressed: () {
            Haptics.tap();
            setState(() => _testStart = ref.read(captureClockProvider)());
            unawaited(_check());
          },
        ),
        const SizedBox(height: Space.md),
        SurfaceCard(
          child: Row(
            children: [
              Icon(
                switch (state) {
                  TestState.passed => Icons.check_circle_rounded,
                  TestState.failed => Icons.error_outline_rounded,
                  _ => Icons.hourglass_empty_rounded,
                },
                color: switch (state) {
                  TestState.passed => c.positive,
                  TestState.failed => c.negative,
                  _ => c.textTertiary,
                },
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(key: const Key('guide_status'), switch (state) {
                  TestState.idle => 'Tap Start test first.',
                  TestState.waiting => 'Waiting for it to arrive...',
                  TestState.passed =>
                    'Auto-capture working ✓ It now arrives on its own.',
                  TestState.failed when ranEmpty => emptyRunHint(_src),
                  TestState.failed => CapturePath.of(_src).failHint,
                }, style: context.tt.bodyMedium),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What to say when the automation runs but passes Pulse nothing.
String emptyRunHint(CaptureSource s) => s == CaptureSource.bankSms
    ? 'The automation ran, but iOS passed ${Env.appName} no text. Open the '
          'automation, tap the light blue word Message in Record Bank SMS and '
          'choose Shortcut Input. If there is no Message word, delete the '
          'action and add it with Add Action instead of the app list.'
    : 'The automation ran, but iOS passed ${Env.appName} no payment. Open the '
          'automation, tap the light blue word Payment in Record Payment and '
          'choose Shortcut Input. If there is no Payment word, delete the '
          'action and add it with Add Action instead of the app list.';
