import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/demo/demo_gate.dart';
import '../../core/session/visit_log.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import '../../data/statements.dart';
import '../coach/coach.dart' show coachOpen;
import '../tour/intro/intro_scheduler.dart';
import '../tour/tour_progress.dart';
import 'statements_screen.dart' show PasswordSheet;

const _askedKey = 'statements.locked_asked';

/// Statement prompts are for the person's own ledger: the demo has no
/// password to enter and no card to add.
bool ownLedger(WidgetRef ref) {
  final db = ref.watch(localDatabaseProvider);
  return db != null && !DemoGate.isDemo(db);
}

/// A statement prompt opens by itself only on the person's own ledger (not
/// the demo or a preview) and only while Home is the screen in front, so it
/// never covers another tab or a sheet the person is using. Nor a
/// walkthrough (#664): not while one is open or about to open (the intro
/// scheduler's lock holds the blocking slot from the moment it is granted),
/// nor over another important prompt holding the screen. Prompts that call
/// this should rebuild when the lock changes ([watchIntroLock]), so a
/// prompt held back asks once the walkthrough closes.
/// Never in the first session (#731): the card on Home is there to tap
/// until then.
bool canAutoAsk(BuildContext context, WidgetRef ref) {
  if (!ownLedger(ref)) return false;
  if (ref.read(visitLogProvider).firstSession) return false;
  if (!TickerMode.valuesOf(context).enabled) return false;
  if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
  if (coachOpen.value > 0) return false;
  final lock = ref.read(introProvider.notifier).promptLock.value;
  return !lock.walkthroughUp && !lock.promptHeld;
}

/// Rebuilds the caller whenever the intro scheduler's lock changes, so a
/// prompt [canAutoAsk] held back looks again once a walkthrough closes.
void watchIntroLock(WidgetRef ref) =>
    ref.watch(introProvider.select((s) => s.lock));

/// Holds the screen for an important prompt while [ask] runs: no intro
/// (a walkthrough, a tip, a card) starts over its sheet.
Future<T> withPromptHold<T>(
  WidgetRef ref,
  String reason,
  Future<T> Function() ask,
) async {
  final hold = ref.read(introProvider.notifier).holdPrompt(reason);
  try {
    return await ask();
  } finally {
    hold.release();
  }
}

/// Statements Pulse found (Gmail, an upload) that the saved details could not
/// open. The person is asked, never left to find them: the first time a bank's
/// statement is locked the password sheet opens by itself, once; after that a
/// card on Home stays until the password is saved. The password is kept in
/// this phone's secure storage and opens that bank's statements from then on.
class LockedStatementPrompt extends ConsumerStatefulWidget {
  const LockedStatementPrompt({super.key});
  @override
  ConsumerState<LockedStatementPrompt> createState() =>
      _LockedStatementPromptState();
}

class _LockedStatementPromptState extends ConsumerState<LockedStatementPrompt> {
  bool _asking = false;

  /// One locked statement per bank, newest first.
  static List<Statement> lockedByBank(List<Statement> all) {
    final byBank = <String, Statement>{};
    for (final s in all) {
      if (s.state != CloseState.needsPassword) continue;
      final k = s.institution ?? '?';
      final seen = byBank[k];
      final a = s.periodEnd, b = seen?.periodEnd;
      if (seen == null || (a != null && (b == null || a.isAfter(b)))) {
        byBank[k] = s;
      }
    }
    return byBank.values.toList();
  }

  Future<void> _ask(Statement s, {bool unprompted = false}) async {
    if (_asking) return;
    _asking = true;
    try {
      await withPromptHold(
        ref,
        'locked_statement',
        () => showPulseSheet<void>(
          context,
          unprompted: unprompted,
          builder: (_) =>
              PasswordSheet(institution: s.institution, statementId: s.id),
        ),
      );
      ref.invalidate(statementsProvider);
      invalidateLedger(ref);
    } finally {
      _asking = false;
    }
  }

  /// Opens the sheet by itself for a bank not asked about before.
  Future<void> _maybeAutoAsk(List<Statement> locked) async {
    if (_asking || locked.isEmpty || !canAutoAsk(context, ref)) return;
    final kv = ref.read(tourKvProvider);
    final asked = (await kv.read(_askedKey) ?? '')
        .split(',')
        .where((x) => x.isNotEmpty)
        .toSet();
    final fresh = locked
        .where((s) => !asked.contains(s.institution ?? '?'))
        .firstOrNull;
    // Looked again after the wait: the person may have moved to another tab
    // meanwhile, and a sheet opening there would stop their scroll (#215).
    // Not asked yet, so it is asked next time Home is in front.
    if (fresh == null || !mounted || !canAutoAsk(context, ref)) return;
    asked.add(fresh.institution ?? '?');
    await kv.write(_askedKey, asked.join(','));
    if (mounted) await _ask(fresh, unprompted: true);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(statementsProvider).value ?? const <Statement>[];
    final locked = lockedByBank(all);
    if (locked.isEmpty || !ownLedger(ref)) return const SizedBox.shrink();
    watchIntroLock(ref);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeAutoAsk(locked);
    });
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const Key('locked_statements_card'),
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final s in locked)
              ListRow(
                key: Key('locked_statement_${s.id}'),
                leading: IconWell(Icons.lock_outline_rounded, color: c.warning),
                title: s.institution == null
                    ? 'A statement is locked'
                    : '${institutionName(s.institution)} statement is locked',
                subtitle:
                    'Enter its password once. Pulse keeps it on this '
                    'phone and opens the next ones itself.',
                chevron: true,
                onTap: () => _ask(s),
              ),
          ],
        ),
      ),
    );
  }
}
