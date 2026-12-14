import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/capture_source.dart';
import '../../capture/providers.dart';
import '../../capture/shortcut_links.dart';
import '../../core/env/env.dart';
import '../../core/router/router.dart' show Routes;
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
  const CaptureGuideScreen({
    super.key,
    required this.source,
    this.atTest = false,
  });
  final CaptureSource source;

  /// Opened by Shortcuts coming back from a test run: show the test step.
  final bool atTest;

  @override
  ConsumerState<CaptureGuideScreen> createState() => _CaptureGuideScreenState();
}

class _CaptureGuideScreenState extends ConsumerState<CaptureGuideScreen> {
  int _i = 0;
  DateTime? _testStart;
  DateTime? _last;

  /// When the automation last ran with nothing to read.
  DateTime? _empty;

  /// When the guide's test input last came through the shortcut.
  DateTime? _setupTest;
  Timer? _poll;

  CaptureSource get _src => widget.source;

  CaptureSetupPack get _pack => ref.read(captureSetupPackProvider);

  bool get _oneLink => _pack.oneLink(_src, ref.read(iosMajorVersionProvider));

  @override
  void initState() {
    super.initState();
    if (widget.atTest) _i = 1 << 20; // clamped to the last step in build
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
    if (widget.atTest) unawaited(_check());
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
    final setupTest = await svc.sourceSetupTestAt(_src);
    if (mounted) {
      setState(() {
        _last = last;
        _empty = empty;
        _setupTest = setupTest;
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
    if (mounted) _leave(passed);
  }

  /// Shortcuts reopens Pulse with a link, which can leave this screen alone
  /// on the stack, so closing falls back to the setup list.
  void _leave(bool result) {
    if (context.canPop()) {
      context.pop(result);
    } else {
      context.go(Routes.applePaySetup);
    }
  }

  Future<void> _runTest() async {
    Haptics.tap();
    final now = ref.read(captureClockProvider)();
    SetupTestReturn.startedAt[_src] = now;
    setState(() {});
    await _open(
      ShortcutDeepLinks.runTest(_pack.nameFor(_src), setupTestText(_src), _src),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final oneLink = _oneLink;
    final steps = guideFor(_src, oneLink: oneLink);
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
          tooltip: 'Close guide',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => _leave(false),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, 40),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (i + 1) / steps.length,
              // Progress semanticsValue must be numeric (a percentage);
              // the step count rides in the label instead.
              semanticsLabel:
                  'Guide progress, step ${i + 1} of ${steps.length}',
              semanticsValue: '${((i + 1) / steps.length * 100).round()}%',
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
          if (step.shot != null) ...[
            const SizedBox(height: Space.lg),
            ClipRRect(
              key: const Key('guide_shot'),
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(step.shot!, fit: BoxFit.fitWidth),
            ),
          ] else if (step.mock != null) ...[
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
          if (step.action == GuideAction.createAutomation)
            PrimaryButton(
              key: const Key('guide_create'),
              label: 'Open Shortcuts',
              icon: Icons.open_in_new_rounded,
              onPressed: () => _open(ShortcutDeepLinks.createAutomation),
            ),
          if (step.action == GuideAction.addShortcut &&
              _pack.linkFor(_src) != null)
            PrimaryButton(
              key: const Key('guide_add'),
              label: 'Add to Shortcuts',
              icon: Icons.add_rounded,
              onPressed: () => _open(_pack.linkFor(_src)!),
            ),
          if (step.action == GuideAction.openShortcut)
            PrimaryButton(
              key: const Key('guide_open_shortcut'),
              label: 'Open it',
              icon: Icons.open_in_new_rounded,
              onPressed: () =>
                  _open(ShortcutDeepLinks.openShortcut(_pack.nameFor(_src))),
            ),
          if (step.action == GuideAction.runTest) _runTestPanel(context),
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
                      ? () => _finish(
                          oneLink
                              ? _runState() == RunTestState.passed
                              : state == TestState.passed,
                        )
                      : () => setState(() => _i = i + 1),
                ),
              ),
            ],
          ),
          if (last &&
              (oneLink
                  ? _runState() != RunTestState.passed
                  : state != TestState.passed))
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

  RunTestState _runState() => evaluateRunTest(
    startedAt: SetupTestReturn.startedAt[_src],
    now: ref.read(captureClockProvider)(),
    setupTestAt: _setupTest,
    emptyRunAt: _empty,
    returned: SetupTestReturn.last?.source == _src
        ? SetupTestReturn.last
        : null,
  );

  Widget _runTestPanel(BuildContext context) {
    final c = context.pc;
    final st = _runState();
    final ok = st == RunTestState.passed;
    final bad = !{
      RunTestState.idle,
      RunTestState.waiting,
      RunTestState.passed,
    }.contains(st);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimaryButton(
          key: const Key('guide_run_test'),
          label: bad ? 'Test again' : 'Test it',
          onPressed: _runTest,
        ),
        const SizedBox(height: Space.md),
        SurfaceCard(
          child: Row(
            children: [
              Icon(
                ok
                    ? Icons.check_circle_rounded
                    : (bad
                          ? Icons.error_outline_rounded
                          : Icons.hourglass_empty_rounded),
                color: ok ? c.positive : (bad ? c.negative : c.textTertiary),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  runTestMessage(
                    st,
                    _src,
                    _pack.nameFor(_src),
                    SetupTestReturn.last?.error,
                  ),
                  key: const Key('guide_run_status'),
                  style: context.tt.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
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
          'automation, tap the blue words inside Record bank text and choose '
          'Shortcut Input, then tap it again and choose Content. If there is '
          'no blue word, delete the action and add it with Search Actions '
          'instead of the app list.'
    : 'The automation ran, but iOS passed ${Env.appName} only the shop name, '
          'not the amount. Open the automation and tap the arrow on Record '
          'payment. Tap Amount, choose Shortcut Input, then tap the blue '
          'Shortcut Input and choose Amount. Do the same for Merchant (choose '
          'Merchant) and Card (choose Card or Pass). Tap the tick.';

/// What the one-link "Test it" panel says. Every failure names the one thing
/// to do next.
String runTestMessage(
  RunTestState st,
  CaptureSource s,
  String name,
  String? error,
) {
  final what = s == CaptureSource.bankSms
      ? 'Your next bank text'
      : 'Your next Apple Pay payment';
  return switch (st) {
    RunTestState.idle => 'Tap Test it.',
    RunTestState.waiting => 'Checking...',
    RunTestState.passed =>
      'Working ✓ $what will show up in ${Env.appName} on its own. If it '
          'does not, open the shortcut and check the switch at the top is '
          'green.',
    RunTestState.notFound =>
      'Shortcuts could not find "$name". Go back to step 1, tap Add to '
          'Shortcuts, then tap Add Shortcut.',
    RunTestState.error =>
      'Shortcuts stopped with: ${error ?? 'an error'}. Tap Test again. If it '
          'says the same, shake your phone to send it to us.',
    RunTestState.cancelled => 'The test was stopped. Tap Test again.',
    RunTestState.ranEmpty =>
      'The shortcut ran but passed ${Env.appName} nothing. Delete "$name" '
          'in Shortcuts, then go back to step 1 and add it again.',
    RunTestState.noArrival =>
      'Nothing reached ${Env.appName}. Check "$name" is in Shortcuts. If it '
          'is, delete it, then go back to step 1 and add it again.',
  };
}
