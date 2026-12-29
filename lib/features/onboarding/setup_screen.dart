import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/providers.dart' show iosCaptureProvider;
import '../../core/analytics/analytics.dart';
import '../../core/env/env.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../capture/capture_setup_sheet.dart';
import '../goals/goal_sheet.dart';
import '../statements/statement_actions.dart';
import '../../data/providers.dart' show emailConnectionsProvider, goalsProvider;
import 'everything_found_screen.dart' show EverythingFoundLink;
import 'setup_country_screen.dart';
import 'setup_steps.dart';

/// The first thing a new person sees after the intro (or after leaving the
/// demo): one list of the basics that make Pulse usable, in order, with one
/// big button for the next step. Every step can be skipped, the list picks up
/// where the person left off, and Home keeps a "Finish setting up" card until
/// every step is done or skipped. Each step opens the screen that already
/// does that job (the capture guide, Salary, Build my budget, the card
/// picker, statements), so nothing here is a second copy of a feature.
class SetupScreen extends ConsumerWidget {
  const SetupScreen({super.key});

  void _finish(BuildContext context, WidgetRef ref) {
    final session = ref.read(sessionProvider);
    ref
        .read(analyticsProvider)
        .track(AnalyticsEvent.onboardingStepCompleted('connect_sources'));
    if (!session.connected) {
      // The router moves on: to the feature tapped in the demo, or Home.
      session.finishConnect();
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.home);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final progress = ref.watch(setupProgressProvider).value;
    final next = progress?.next;
    // India today: no bank's emails or statements are known, so past months
    // are not promised as the way to start.
    final noHistory =
        progress?.items.any(
          (i) => i.step == SetupStep.history && i.note != null,
        ) ??
        false;
    final firstRun = !ref.watch(sessionProvider).connected;
    // Which country's banks first (#725): it sets the currency everything
    // after it is typed in. Only a new person is asked.
    if (firstRun && ref.watch(askCountryProvider)) {
      return SetupCountryScreen(onLater: () => _finish(context, ref));
    }
    return Scaffold(
      // The button bar is the Scaffold's own, so a note (a statement just
      // read, with "Start fresh") floats above it instead of covering the
      // next step (release QA, 2026-12-09).
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            Space.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (progress == null)
                const SizedBox(height: 52)
              else if (next != null) ...[
                PrimaryButton(
                  key: const Key('setup-next'),
                  label: 'Start: ${next.step.title}',
                  onPressed: () => openSetupStep(context, ref, next.step),
                ),
                const SizedBox(height: Space.sm),
                TextAction(
                  'Skip this step',
                  key: const Key('setup-skip'),
                  color: c.textSecondary,
                  onTap: () {
                    Haptics.tap();
                    skipSetupStep(ref, next.step);
                  },
                ),
              ] else
                PrimaryButton(
                  key: const Key('setup-finish'),
                  label: progress.doneCount == progress.total
                      ? 'All set. Go to Home'
                      : 'Go to Home',
                  onPressed: () => _finish(context, ref),
                ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, Space.sm, Space.md, 0),
                child: TextAction(
                  firstRun ? 'Later' : 'Close',
                  key: const Key('setup-later'),
                  color: c.textSecondary,
                  onTap: () => _finish(context, ref),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  Space.lg,
                ),
                children: [
                  Text(
                    'Set up ${Env.appName}',
                    key: const Key('setup-title'),
                    style: context.tt.displayMedium,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    noHistory
                        ? 'Start with your salary and budget. Skip anything '
                              'and finish it later from Home.'
                        : 'Start with last month: add your bank emails or a '
                              'statement and see where it went. About 5 '
                              'minutes. Skip anything and finish it later '
                              'from Home.',
                    style: context.tt.bodyLarge!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  if (progress != null) SetupProgressBar(progress),
                  const SizedBox(height: Space.lg),
                  const EverythingFoundLink(onHome: false),
                  if (progress != null)
                    RowGroup(
                      padding: EdgeInsets.zero,
                      indent: ListRow.leadingInset,
                      children: [
                        for (var i = 0; i < progress.items.length; i++)
                          _StepRow(
                            index: i + 1,
                            item: progress.items[i],
                            isNext: progress.items[i].step == next?.step,
                          ),
                      ],
                    ),
                  const _SavingPrompt(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Saving for something?": optional, so it is no step and is not counted.
/// Opens the goal sheet; gone once there is a goal (#729).
class _SavingPrompt extends ConsumerWidget {
  const _SavingPrompt();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(goalsProvider).value;
    if (goals == null || goals.isNotEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: RowGroup(
        padding: EdgeInsets.zero,
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            key: const Key('setup-goal'),
            leading: IconWell(Icons.flag_rounded, color: context.pc.calm),
            title: 'Saving for something?',
            subtitle: 'A trip, a car, a cushion. Optional.',
            chevron: true,
            onTap: () async {
              Haptics.tap();
              final messenger = ScaffoldMessenger.of(context);
              final id = await showPulseSheet<String>(
                context,
                full: true,
                builder: (_) => const GoalSheet(),
              );
              if (id == null) return;
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('Goal saved. You can follow it on Home.'),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// "3 of 7 done" with one segment per step.
class SetupProgressBar extends StatelessWidget {
  const SetupProgressBar(this.progress, {super.key, this.showCount = true});
  final SetupProgress progress;
  final bool showCount;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // One spoken summary instead of a row of decorative segments; the
    // visible count stays for sighted users.
    return Semantics(
      label: 'Setup progress: ${progress.doneCount} of ${progress.total} done',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < progress.items.length; i++) ...[
              if (i > 0) const SizedBox(width: Space.xs),
              Expanded(
                child: AnimatedContainer(
                  duration: reduceMotion ? Duration.zero : Motion.base,
                  height: 4,
                  decoration: BoxDecoration(
                    color: switch (progress.items[i].state) {
                      SetupState.done => c.accent,
                      SetupState.skipped => c.textTertiary,
                      SetupState.waiting => c.warning,
                      SetupState.todo => c.border,
                    },
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
            if (showCount) ...[
              const SizedBox(width: Space.md),
              Text(
                '${progress.doneCount} of ${progress.total} done',
                key: const Key('setup-count'),
                style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StepRow extends ConsumerWidget {
  const _StepRow({
    required this.index,
    required this.item,
    required this.isNext,
  });
  final int index;
  final SetupItem item;
  final bool isNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final done = item.state == SetupState.done;
    final skipped = item.state == SetupState.skipped;
    final waiting = item.state == SetupState.waiting;
    final Widget leading = done
        ? Icon(Icons.check_circle_rounded, color: c.positive, size: 28)
        : waiting
        ? Icon(Icons.hourglass_top_rounded, color: c.warning, size: 24)
        : Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isNext ? c.accent : Colors.transparent,
              border: Border.all(
                color: isNext ? c.accent : c.border,
                width: 1.5,
              ),
            ),
            child: Text(
              '$index',
              style: context.tt.labelMedium!.copyWith(
                color: isNext ? c.onAccent : c.textSecondary,
              ),
            ),
          );
    return ListRow(
      key: Key('setup-step-${item.step.name}'),
      leading: SizedBox(width: 32, child: Center(child: leading)),
      title: item.step.title,
      titleStyle: done
          ? context.tt.bodyLarge!.copyWith(color: c.textSecondary)
          : null,
      subtitle: done
          ? 'Done'
          : skipped
          ? 'Skipped. Tap to do it now.'
          : item.note ?? item.step.why,
      chevron: true,
      onTap: () => openSetupStep(context, ref, item.step),
    );
  }
}

/// Opens the screen that does [step], then refreshes the list. Shared by the
/// setup list and Home's "Finish setting up" card.
Future<void> openSetupStep(
  BuildContext context,
  WidgetRef ref,
  SetupStep step,
) async {
  Haptics.tap();
  final iphone = ref.read(iosCaptureProvider);
  switch (step) {
    case SetupStep.voice:
      await context.push<bool>(Routes.setupVoice);
    case SetupStep.walletTaps:
      await context.push<bool>('${Routes.captureGuide}/wallet');
    case SetupStep.bankTexts:
      if (iphone) {
        await context.push<bool>('${Routes.captureGuide}/bankSms');
      } else {
        await showCaptureSetupSheet(context);
      }
    case SetupStep.salary:
      final saved = await context.push<bool>(Routes.setupMoney);
      // Straight on to the budget, built from that salary.
      if (saved == true && context.mounted) {
        ref.invalidate(setupProgressProvider);
        final p = await ref.read(setupProgressProvider.future);
        if (context.mounted && p.stateOf(SetupStep.budget) == SetupState.todo) {
          await context.push<void>(Routes.budgetSetup);
        }
      }
    case SetupStep.budget:
      await context.push<void>(Routes.budgetSetup);
    case SetupStep.cards:
      await context.push<bool>(Routes.setupCards);
    case SetupStep.history:
      final filled = await showPulseSheet<bool>(
        context,
        builder: (_) => const _HistorySheet(),
      );
      // A statement was read: show what it found before anything else
      // (#337). Gmail lands there from its own fill screen.
      if (filled == true && context.mounted) {
        await context.push<void>(Routes.everythingFound);
      }
  }
  ref.invalidate(setupProgressProvider);
}

/// Fill the months before Pulse: a statement file or Gmail. Both optional.
class _HistorySheet extends ConsumerWidget {
  const _HistorySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    return SheetScaffold(
      title: 'Fill past months?',
      subtitle:
          'A statement, your bank emails or the sheet you kept before bring '
          'in past months, so your spending and budget have something to go '
          'on. Or start fresh from today.',
      child: RowGroup(
        padding: EdgeInsets.zero,
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            key: const Key('setup-statement'),
            leading: IconWell(Icons.upload_file_rounded, color: c.calm),
            title: 'Fill from a card statement',
            subtitle: 'PDF, CSV or Excel. Read on this phone.',
            chevron: true,
            onTap: () async {
              final ok = await uploadStatement(context, ref);
              if (ok && context.mounted) Navigator.of(context).maybePop(true);
            },
          ),
          ListRow(
            key: const Key('setup-gmail'),
            leading: IconWell(Icons.mail_rounded, color: c.calm),
            title: 'Fill from Gmail',
            subtitle: 'Reads 6 months of bank emails. Read-only.',
            chevron: true,
            onTap: () async {
              final ok = await connectGmail(context, ref);
              if (ok && context.mounted) Navigator.of(context).maybePop();
            },
          ),
          // Several mailboxes are supported (Settings > Connections, "Use a
          // different email"): once one is in, offer the same flow here.
          if (ref.watch(emailConnectionsProvider).value?.isNotEmpty ?? false)
            ListRow(
              key: const Key('setup-gmail-another'),
              leading: IconWell(Icons.alternate_email_rounded, color: c.calm),
              title: 'Add another email',
              subtitle: 'The Gmail your bank emails, if it is a different one.',
              chevron: true,
              onTap: () async {
                final ok = await connectGmail(context, ref);
                if (ok && context.mounted) Navigator.of(context).maybePop();
              },
            ),
          ListRow(
            key: const Key('setup-import'),
            leading: IconWell(Icons.table_view_rounded, color: c.calm),
            title: 'Move from a sheet or another app',
            subtitle: 'Excel, Google Sheets, CSV or a budget app export.',
            chevron: true,
            onTap: () async {
              // Imported payments are history too: like a statement, they
              // land straight on "Everything found" (openSetupStep).
              final filled = await context.push<bool>(Routes.budgetImport);
              if (context.mounted) {
                Navigator.of(context).maybePop(filled == true ? true : null);
              }
            },
          ),
          ListRow(
            key: const Key('setup-start-fresh'),
            leading: IconWell(Icons.today_rounded, color: c.calm),
            title: 'Start fresh from today',
            subtitle: 'No history. New payments appear as they happen.',
            chevron: true,
            onTap: () async {
              await skipSetupStep(ref, SetupStep.history);
              if (context.mounted) Navigator.of(context).maybePop();
            },
          ),
        ],
      ),
    );
  }
}

/// Home's "Finish setting up" line: stays until every basic is done or
/// skipped, names the next one, and opens the setup list in one tap.
class SetupHomeCard extends ConsumerWidget {
  const SetupHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider).demo) return const SizedBox.shrink();
    final progress = ref.watch(setupProgressProvider).value;
    final next = progress?.next;
    if (progress == null || next == null) return const SizedBox.shrink();
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const Key('home-setup-card'),
        padding: const EdgeInsets.fromLTRB(
          Space.lg,
          Space.md,
          Space.md,
          Space.md,
        ),
        onTap: () => context.push(Routes.setup),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconWell(next.step.icon, color: c.accent),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Finish setting up · ${progress.doneCount} of '
                        '${progress.total} done',
                        style: context.tt.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Next: ${next.step.title}',
                        style: context.tt.bodySmall!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.textTertiary),
              ],
            ),
            const SizedBox(height: Space.sm),
            SetupProgressBar(progress, showCount: false),
          ],
        ),
      ),
    );
  }
}

/// First-run Home under the setup card: what Home will show once each basic
/// is in, so an empty screen still says what Pulse is for. Each row opens
/// the step that fills it in.
class SetupHomePreview extends ConsumerWidget {
  const SetupHomePreview({super.key});

  static const _rows = [
    (
      SetupStep.salary,
      Icons.account_balance_wallet_outlined,
      'Safe pace per day',
      'One number for today, counted to payday',
    ),
    (
      SetupStep.cards,
      Icons.credit_card_rounded,
      'Card bills and the card to use',
      'Due dates, cashback left and the best card for each shop',
    ),
    (
      SetupStep.bankTexts,
      Icons.receipt_long_outlined,
      'Where your money went',
      'Every payment logged from your bank alerts',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider).demo) return const SizedBox.shrink();
    final progress = ref.watch(setupProgressProvider).value;
    if (progress == null || progress.complete) return const SizedBox.shrink();
    final c = context.pc;
    final steps = {for (final i in progress.items) i.step};
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        0,
      ),
      child: Column(
        key: const Key('home-setup-preview'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What Home will show',
            style: context.tt.titleSmall!.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (step, icon, title, what) in _rows)
                  if (steps.contains(step))
                    _PreviewRow(
                      key: Key('home-preview-${step.name}'),
                      icon: icon,
                      title: title,
                      what: what,
                      step: step,
                      done: progress.stateOf(step) == SetupState.done,
                      waiting: progress.stateOf(step) == SetupState.waiting,
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewRow extends ConsumerWidget {
  const _PreviewRow({
    super.key,
    required this.icon,
    required this.title,
    required this.what,
    required this.step,
    required this.done,
    this.waiting = false,
  });
  final IconData icon;
  final String title;
  final String what;
  final SetupStep step;
  final bool done;
  final bool waiting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    return ListRow(
      leading: IconWell(icon, color: done ? c.positive : c.calm),
      title: title,
      subtitle: done
          ? '$what. Ready.'
          : waiting
          ? '$what. Waiting for the first bank text.'
          : '$what. Needs ${step.title.toLowerCase()}.',
      trailing: done
          ? Icon(Icons.check_circle_rounded, color: c.positive)
          : waiting
          ? Icon(Icons.hourglass_top_rounded, color: c.warning)
          : Icon(Icons.chevron_right_rounded, color: c.textTertiary),
      onTap: done ? null : () => openSetupStep(context, ref, step),
    );
  }
}
