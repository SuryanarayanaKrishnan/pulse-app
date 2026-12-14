import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/capture_source.dart';
import '../../capture/providers.dart';
import '../../capture/shortcut_links.dart';
import '../../core/analytics/analytics.dart';
import '../../core/env/env.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../coach/coach.dart';
import 'capture_paths.dart';

/// The optional auto-capture list: Wallet payments first, then bank texts and
/// screenshots. Each path opens a one-step-per-screen guide. Nothing here is
/// needed for the app to work; leaving is always one tap.
class ApplePaySetupScreen extends ConsumerStatefulWidget {
  const ApplePaySetupScreen({super.key});
  @override
  ConsumerState<ApplePaySetupScreen> createState() =>
      _ApplePaySetupScreenState();
}

class _ApplePaySetupScreenState extends ConsumerState<ApplePaySetupScreen>
    with WidgetsBindingObserver {
  final _first = <CaptureSource, DateTime?>{};
  final _last = <CaptureSource, DateTime?>{};
  final _testStart = <CaptureSource, DateTime>{};
  final _expanded = <CaptureSource>{};
  bool _expandedInit = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final svc = ref.read(captureServiceProvider);
    await svc.drain();
    final first = <CaptureSource, DateTime?>{};
    final last = <CaptureSource, DateTime?>{};
    for (final s in CapturePath.guided) {
      first[s] = await svc.sourceFirstSeen(s);
      last[s] = await svc.sourceLastSeen(s);
    }
    if (!mounted) return;
    setState(() {
      _first
        ..clear()
        ..addAll(first);
      _last
        ..clear()
        ..addAll(last);
      if (!_expandedInit) {
        _expandedInit = true;
        // Open the first path that is not done yet.
        final next = CapturePath.guided
            .where((s) => first[s] == null)
            .firstOrNull;
        if (next != null) _expanded.add(next);
      }
    });
    ref.invalidate(captureProgressProvider);
  }

  void _toast(String msg) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
  );

  Future<void> _open(Uri uri, String failMsg) async {
    Haptics.tap();
    final ok = await ref.read(urlOpenerProvider)(uri);
    if (!ok && mounted) _toast(failMsg);
  }

  Future<void> _guide(CaptureSource s) async {
    Haptics.tap();
    await context.push<bool>('${Routes.captureGuide}/${s.name}');
    if (mounted) unawaited(_check());
  }

  void _startTest(CaptureSource s) {
    Haptics.tap();
    setState(() => _testStart[s] = ref.read(captureClockProvider)());
    // Keep the state machine moving so a timeout shows without another event.
    unawaited(_check());
  }

  TestState _state(CaptureSource s) => evaluateTest(
    startedAt: _testStart[s],
    lastSeen: _last[s],
    now: ref.read(captureClockProvider)(),
    timeout: s.testTimeout,
  );

  void _finish() {
    final any = _first.values.any((v) => v != null);
    if (any) {
      ref
          .read(analyticsProvider)
          .track(AnalyticsEvent.sourceConnected('apple_pay_shortcut'));
    }
    context.pop(any ? true : null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final done = CapturePath.guided.where((s) => _first[s] != null).length;
    final all = done == CapturePath.guided.length;
    return CoachHost(
      screen: CoachScreen.capture,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Auto-capture'),
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => context.popOrHome(),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, 40),
          children: [
            CoachTarget(
              id: 'steps',
              child: Text(
                '${Env.appName} works fully without this. Auto-capture just '
                'saves you typing: payments appear on their own. Apple makes '
                'you build each one yourself, so every path has a short '
                'guide with pictures. Everything stays on this phone. '
                'These log payments from now on: past taps and texts '
                'cannot be read back, so fill past months with a '
                'statement or Gmail in setup.',
                style: context.tt.bodyLarge!.copyWith(color: c.textSecondary),
              ),
            ),
            const SizedBox(height: Space.md),
            Text(
              '$done of ${CapturePath.guided.length} working',
              key: const Key('capture_progress'),
              style: context.tt.titleMedium!.copyWith(color: c.accent),
            ),
            const SizedBox(height: Space.md),
            for (final p in CapturePath.all.where(
              (p) => CapturePath.guided.contains(p.source),
            ))
              _pathCard(context, p),
            const SizedBox(height: Space.lg),
            PrimaryButton(
              key: const Key('capture_done'),
              label: all ? 'Done' : 'Finish later',
              secondary: !all,
              onPressed: _finish,
            ),
            if (!all) ...[
              const SizedBox(height: Space.sm),
              Center(
                child: Text(
                  'Skipping is fine. Add payments by hand or import a '
                  'statement any time, and finish this later from Settings.',
                  textAlign: TextAlign.center,
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pathCard(BuildContext context, CapturePath p) {
    final c = context.pc;
    final s = p.source;
    final isDone = _first[s] != null;
    final open = _expanded.contains(s);
    return Padding(
      key: Key('path_${s.name}'),
      padding: const EdgeInsets.only(bottom: Space.md),
      child: SurfaceCard(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              key: Key('path_header_${s.name}'),
              onTap: () => setState(() {
                open ? _expanded.remove(s) : _expanded.add(s);
              }),
              child: Row(
                children: [
                  Icon(
                    isDone
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: isDone ? c.positive : c.textTertiary,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.title, style: context.tt.titleSmall),
                        Text(
                          isDone ? 'Working ✓' : 'Not set up yet',
                          style: context.tt.bodySmall!.copyWith(
                            color: isDone ? c.positive : c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: c.textTertiary,
                  ),
                ],
              ),
            ),
            if (open) ...[
              const SizedBox(height: Space.sm),
              Text(p.why, style: context.tt.bodyMedium),
              const SizedBox(height: Space.md),
              PrimaryButton(
                key: Key('guide_${s.name}'),
                label: isDone
                    ? 'Show the steps again'
                    : 'Guide me step by step',
                icon: Icons.format_list_numbered_rounded,
                secondary: isDone,
                onPressed: () => _guide(s),
              ),
              const SizedBox(height: Space.md),
              _testPanel(context, p),
            ],
          ],
        ),
      ),
    );
  }

  Widget _testPanel(BuildContext context, CapturePath p) {
    final c = context.pc;
    final s = p.source;
    final state = _state(s);
    final isDone = _first[s] != null;
    final (IconData icon, Color color, String text) = switch (state) {
      TestState.passed => (
        Icons.check_circle_rounded,
        c.positive,
        'Auto-capture working ✓ That ${_what(s)} reached ${Env.appName}.',
      ),
      TestState.failed => (Icons.error_outline_rounded, c.negative, p.failHint),
      TestState.waiting => (
        Icons.hourglass_empty_rounded,
        c.textTertiary,
        'Waiting for it to arrive. ${p.testHint}',
      ),
      TestState.idle =>
        isDone
            ? (
                Icons.check_circle_rounded,
                c.positive,
                'It has worked before. Test it again any time.',
              )
            : (Icons.hourglass_empty_rounded, c.textTertiary, p.testHint),
    };
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  text,
                  key: Key('test_status_${s.name}'),
                  style: context.tt.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  key: Key('test_${s.name}'),
                  label: state == TestState.failed
                      ? 'Test again'
                      : 'Start test',
                  secondary: true,
                  onPressed: () => _startTest(s),
                ),
              ),
              if (p.canRunNow) ...[
                const SizedBox(width: Space.sm),
                Expanded(
                  child: PrimaryButton(
                    key: Key('run_${s.name}'),
                    label: 'Run it now',
                    secondary: true,
                    onPressed: () {
                      _startTest(s);
                      _open(
                        ShortcutDeepLinks.run(p.shortcutName),
                        'Could not open Shortcuts.',
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  String _what(CaptureSource s) => switch (s) {
    CaptureSource.wallet => 'payment',
    CaptureSource.bankSms => 'bank text',
    CaptureSource.screenshot => 'screenshot',
    CaptureSource.nudge => 'order',
  };
}
