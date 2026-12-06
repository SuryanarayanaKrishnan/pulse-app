import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/auto_capture_state.dart';
import '../../capture/capture_source.dart';
import '../../capture/ingest_queue.dart' show lastCaptureVerdict;
import '../../capture/providers.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'capture_guide_screen.dart';
import 'capture_paths.dart';

const _snoozeKey = 'capture.card_snooze';
const _ackKey = 'capture.working_ack';

/// The Home card for auto-capture. iPhone only, one card, always optional.
final autoCaptureCardProvider =
    FutureProvider.autoDispose<AutoCaptureCardState>((ref) async {
      if (!ref.watch(iosCaptureProvider)) return AutoCaptureCardState.none;
      // Re-check whenever a capture is read, so "Turn on auto-capture" turns
      // into "working" the moment a text or tap arrives, without leaving
      // Home (tester report 2026-12-06: card stayed after a text logged).
      void recheck() => ref.invalidateSelf();
      lastCaptureVerdict.addListener(recheck);
      ref.onDispose(() => lastCaptureVerdict.removeListener(recheck));
      final svc = ref.watch(captureServiceProvider);
      final kv = ref.watch(kvStoreProvider);
      await svc.drain();
      final paths = CapturePath.guided;
      final first = <CaptureSource, DateTime?>{};
      final done = <CaptureSource, DateTime?>{};
      final empty = <CaptureSource, DateTime?>{};
      for (final s in paths) {
        first[s] = await svc.sourceFirstSeen(s);
        empty[s] = await svc.sourceEmptyRunAt(s);
        done[s] = DateTime.tryParse(await kv.read(guideDoneKey(s)) ?? '');
      }
      return evaluateAutoCaptureCard(
        paths: paths,
        firstSeen: first,
        guideDone: done,
        snoozedUntil: DateTime.tryParse(await kv.read(_snoozeKey) ?? ''),
        workingAcked: await kv.read(_ackKey) == '1',
        now: ref.read(captureClockProvider)(),
        emptyRun: empty,
      );
    });

class AutoCaptureCard extends ConsumerWidget {
  const AutoCaptureCard({super.key});

  Future<void> _snooze(WidgetRef ref, Duration d) async {
    await ref
        .read(kvStoreProvider)
        .write(
          _snoozeKey,
          ref.read(captureClockProvider)().add(d).toIso8601String(),
        );
    ref.invalidate(autoCaptureCardProvider);
  }

  Future<void> _ack(WidgetRef ref) async {
    await ref.read(kvStoreProvider).write(_ackKey, '1');
    ref.invalidate(autoCaptureCardProvider);
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    CaptureSource s,
  ) async {
    await context.push<bool>('${Routes.captureGuide}/${s.name}');
    ref.invalidate(autoCaptureCardProvider);
    ref.invalidate(captureProgressProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(autoCaptureCardProvider).value;
    if (st == null || st.kind == AutoCaptureCardKind.none) {
      return const SizedBox.shrink();
    }
    final c = context.pc;
    final src = st.source ?? CaptureSource.wallet;
    final name = switch (src) {
      CaptureSource.wallet => 'Apple Pay',
      CaptureSource.bankSms => 'bank texts',
      CaptureSource.screenshot => 'screenshots',
      CaptureSource.nudge => 'orders',
    };
    final (
      IconData icon,
      Color color,
      String title,
      String body,
    ) = switch (st.kind) {
      AutoCaptureCardKind.working => (
        Icons.check_circle_rounded,
        c.positive,
        'Auto-capture working ✓',
        'A $name payment just arrived on its own.',
      ),
      AutoCaptureCardKind.fixInput => (
        Icons.error_outline_rounded,
        c.warning,
        src == CaptureSource.bankSms
            ? 'Bank texts arrive empty'
            : 'Apple Pay taps arrive empty',
        'Your automation runs, but iOS passes Pulse no details, so nothing '
            'is logged. A one-time fix: about a minute.',
      ),
      AutoCaptureCardKind.checkSetup => (
        Icons.help_outline_rounded,
        c.warning,
        'Nothing from $name yet',
        'You set it up, but nothing has come through. A quick check usually '
            'fixes it.',
      ),
      AutoCaptureCardKind.next => (
        Icons.bolt_rounded,
        c.accent,
        'Next: add $name',
        'About a minute. Optional.',
      ),
      _ => (
        Icons.bolt_rounded,
        c.accent,
        'Turn on auto-capture',
        'Payments log themselves, no typing. About a minute, and you can skip '
            'it. Pulse works without it.',
      ),
    };
    final working = st.kind == AutoCaptureCardKind.working;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        Space.sm,
      ),
      child: Container(
        key: const Key('auto_capture_card'),
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(color: c.border, width: 0.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.tt.titleSmall),
                  const SizedBox(height: Space.xs),
                  Text(
                    body,
                    style: context.tt.bodyMedium!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.xl,
                    runSpacing: Space.xs,
                    children: [
                      if (working) ...[
                        TextAction(
                          'Add another',
                          key: const Key('auto_capture_more'),
                          onTap: () async {
                            await _ack(ref);
                            if (context.mounted) {
                              context.push(Routes.applePaySetup);
                            }
                          },
                        ),
                        TextAction(
                          'Got it',
                          key: const Key('auto_capture_ack'),
                          color: c.textSecondary,
                          onTap: () => _ack(ref),
                        ),
                      ] else ...[
                        TextAction(
                          switch (st.kind) {
                            AutoCaptureCardKind.checkSetup => 'Check setup',
                            AutoCaptureCardKind.fixInput => 'Fix it',
                            _ => 'Show me how',
                          },
                          key: const Key('auto_capture_open'),
                          onTap: () => _open(context, ref, src),
                        ),
                        TextAction(
                          'Not now',
                          key: const Key('auto_capture_later'),
                          color: c.textSecondary,
                          onTap: () => _snooze(
                            ref,
                            st.kind == AutoCaptureCardKind.start
                                ? const Duration(days: 7)
                                : const Duration(days: 3),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
