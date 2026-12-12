import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/split_settle.dart' show Counterparty;
import '../../core/engine/types.dart' show Direction;
import '../../core/engine/voice_entry.dart';
import '../../core/learning/learning_controller.dart';
import '../../core/router/router.dart' show rootNavigatorKey;
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/splits_util.dart';
import '../categories/category_picker.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;
import '../transactions/tx_detail_sheet.dart';
import '../../capture/providers.dart' show kvStoreProvider;
import '../splits/auto_settle.dart' show autoSettleServiceProvider;
import '../onboarding/setup_steps.dart'
    show markVoiceUsed, setupProgressProvider;
import 'voice_logger.dart';
import 'offline_voice_recognizer.dart';
import 'voice_recognizer.dart';

/// Opens voice logging over whatever is on screen: it starts listening at
/// once, saves what was said, shows "Recorded" and closes by itself.
Future<void> showVoiceLog([BuildContext? context]) async {
  final ctx = context ?? rootNavigatorKey.currentContext;
  if (ctx == null || _open) return;
  // In the demo household a payment is not logged: "Make it yours" instead,
  // as Add does.
  if (demoTakesOver(ctx, DemoAction.addPayment)) return;
  _open = true;
  try {
    await showPulseSheet<void>(ctx, builder: (_) => const VoiceLogSheet());
  } finally {
    _open = false;
  }
}

/// One voice sheet at a time, however many doors asked (a double tap, the
/// app icon shortcut arriving while the button was tapped).
bool _open = false;

enum _Stage { listening, saving, saved, check, problem }

class VoiceLogSheet extends ConsumerStatefulWidget {
  const VoiceLogSheet({super.key, this.autoClose = const Duration(seconds: 3)});

  /// How long "Recorded" stays before the sheet closes by itself. Any touch
  /// on the sheet keeps it open.
  final Duration autoClose;

  @override
  ConsumerState<VoiceLogSheet> createState() => _VoiceLogSheetState();
}

class _VoiceLogSheetState extends ConsumerState<VoiceLogSheet> {
  _Stage _stage = _Stage.listening;
  String _words = '';
  VoiceDraft? _draft;
  VoiceSaved? _saved;
  VoiceProblem? _problem;
  Timer? _closeTimer;
  late final VoiceRecognizer _mic;
  List<String> _people = const [];
  List<String> _merchants = const [];
  Map<String, String> _pastCategory = const {};

  @override
  void initState() {
    super.initState();
    _mic = VoiceEndpointer(
      ref.read(voiceRecognizerProvider),
      isComplete: (t) => voiceSentenceComplete(t, knownPeople: _people),
    );
    unawaited(_listen());
  }

  @override
  void dispose() {
    // Closed by any route (a test tearing down, a link replacing it): the
    // next door must be able to open it again.
    _open = false;
    _closeTimer?.cancel();
    if (_stage == _Stage.listening) unawaited(_mic.cancel());
    super.dispose();
  }

  Future<void> _listen() async {
    setState(() {
      _stage = _Stage.listening;
      _words = '';
      _draft = null;
      _saved = null;
      _problem = null;
    });
    List<SplitGroup> groups = const [];
    try {
      groups = await ref.read(repositoryProvider).splitGroups();
    } on Object {
      // Splitting still works with names as heard.
    }
    _people = [for (final p in splitPeople(groups)) p.name];
    try {
      final txs = await ref.read(repositoryProvider).transactions();
      _merchants = frequentMerchants([for (final t in txs) t.merchant]);
      _pastCategory = voicePastCategories([
        for (final t in txs) (t.merchant, t.category.id, t.date),
      ]);
    } on Object {
      // The built-in UAE merchants still go in as hints.
    }
    if (!mounted) return;
    await _mic.listen(
      hints: voiceHints(people: _people, merchants: _merchants),
      onHeard: _onHeard,
      onProblem: (p) {
        if (!mounted || _stage != _Stage.listening) return;
        setState(() {
          _stage = _Stage.problem;
          _problem = p;
        });
      },
    );
  }

  void _onHeard(Heard h) {
    if (!mounted || _stage != _Stage.listening) return;
    setState(() => _words = h.text);
    if (!h.isFinal) return;
    if (h.text.trim().isEmpty && h.alternatives.isEmpty) {
      setState(() {
        _stage = _Stage.problem;
        _problem = VoiceProblem.silence;
      });
      return;
    }
    final memory = ref.read(merchantMemoryProvider);
    VoiceDraft read(String t) => parseVoiceEntry(
      t,
      knownPeople: _people,
      knownMerchants: _merchants,
      spoken: true,
      // What they chose for this place, else what it was filed under last.
      rememberedCategory: (m) =>
          memory.lookup(m)?.category ?? _pastCategory[voiceMerchantKey(m)],
    );
    var d = read(h.text);
    // The recogniser may read the sentence more than one way; keep the
    // reading that makes the most whole payment (an amount, then what it
    // was for, then where). Ties keep the first.
    for (final alt in h.alternatives) {
      final a = read(alt);
      if (voiceDraftScoreFor(a, _people) > voiceDraftScoreFor(d, _people)) {
        d = a;
      }
    }
    _draft = d;
    if (d.ready) {
      unawaited(_save(d));
    } else {
      setState(() => _stage = _Stage.check);
    }
  }

  Future<void> _save(VoiceDraft d) async {
    setState(() => _stage = _Stage.saving);
    final repo = ref.read(repositoryProvider);
    try {
      final custom = await ref.read(repositoryProvider).categories();
      final saved = await saveVoiceDraft(repo, d, categories: custom);
      ref
          .read(analyticsProvider)
          .track(
            AnalyticsEvent.manualTransactionAdded(
              category: saved.category.name,
            ),
          );
      if (d.isSplit) {
        ref.read(analyticsProvider).track(AnalyticsEvent.splitExpenseAdded);
      }
      // Shows in a bug report's activity log which recogniser heard it.
      ref
          .read(analyticsProvider)
          .track(
            AnalyticsEvent.voiceHeardBy(OfflineVoiceRecognizer.lastEngine),
          );
      // "Got 200 back from Omar": when Omar owes me on a split, this settles
      // it (with an Undo) and the line stops counting as income; when it is
      // not clear, the app asks once; otherwise it stays money in.
      final who = d.repaidBy;
      if (who != null) {
        unawaited(
          ref
              .read(autoSettleServiceProvider)
              .handle(
                Counterparty(name: who, direction: Direction.credit),
                (saved.amount * 100).round(),
                txId: saved.txId,
              ),
        );
      }
      invalidateLedger(ref);
      // The voice step of setup is done the first time a payment is saved.
      await markVoiceUsed(ref.read(kvStoreProvider));
      ref.invalidate(setupProgressProvider);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _saved = saved;
        _stage = _Stage.saved;
      });
      _closeTimer = Timer(widget.autoClose, () {
        if (mounted) Navigator.of(context).maybePop();
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.problem;
        _problem = VoiceProblem.failed;
      });
    }
  }

  /// Any touch on "Recorded" keeps the sheet open.
  void _hold() {
    _closeTimer?.cancel();
    _closeTimer = null;
  }

  Future<void> _undo() async {
    _hold();
    final s = _saved;
    if (s == null) return;
    final repo = ref.read(repositoryProvider);
    try {
      await undoVoiceSaved(repo, s);
    } on Object {
      // Already gone.
    }
    invalidateLedger(ref);
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _changeCategory() async {
    _hold();
    final s = _saved;
    if (s == null) return;
    final c = await pickCategory(context, selected: s.category);
    if (c == null || !mounted) return;
    try {
      await ref.read(repositoryProvider).recategorise(s.txId, c);
    } on Object {
      return;
    }
    invalidateLedger(ref);
    if (!mounted) return;
    setState(
      () => _saved = VoiceSaved(
        txId: s.txId,
        amount: s.amount,
        myShare: s.myShare,
        merchant: s.merchant,
        category: c,
        income: s.income,
        groupId: s.groupId,
        expenseId: s.expenseId,
        splitWith: s.splitWith,
        paidBy: s.paidBy,
      ),
    );
  }

  /// The form, filled with what was heard.
  void _typeIt() {
    final d = _draft;
    final nav = Navigator.of(context);
    final root = rootNavigatorKey.currentContext ?? context;
    nav.maybePop();
    showPulseSheet<void>(
      root,
      builder: (_) => AddManualTxSheet(
        initialAmount: d?.currency == 'AED' ? d?.amount : null,
        initialMerchant: d?.merchant,
        initialCategory: SpendCategory.byId(d?.categoryId),
        initialNote: d == null || d.currency == 'AED' || d.amount == null
            ? null
            : '${d.currency} ${Money.number(d.amount!, decimals: true)}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (_stage) {
      _Stage.listening || _Stage.saving => _Listening(
        words: _words,
        saving: _stage == _Stage.saving,
        onDone: () => _mic.stop(),
      ),
      _Stage.saved => _Recorded(
        saved: _saved!,
        heard: _draft?.transcript ?? '',
        onUndo: _undo,
        onCategory: _changeCategory,
        onAnother: () {
          _hold();
          _listen();
        },
      ),
      _Stage.check => _Check(draft: _draft!, onRetry: _listen, onType: _typeIt),
      _Stage.problem => _Problem(
        problem: _problem ?? VoiceProblem.failed,
        onRetry: _listen,
        onType: _typeIt,
      ),
    };
    return Listener(
      onPointerDown: (_) => _hold(),
      // The standard sheet: scrolls when the result card is taller than a
      // small phone, and keeps clear of the home indicator.
      child: SheetScaffold(
        child: AnimatedSwitcher(
          duration: Motion.base,
          switchInCurve: Motion.curve,
          child: KeyedSubtree(key: ValueKey(_stage), child: body),
        ),
      ),
    );
  }
}

/// A breathing microphone and the words as they arrive.
class _Listening extends StatefulWidget {
  const _Listening({
    required this.words,
    required this.saving,
    required this.onDone,
  });
  final String words;
  final bool saving;
  final VoidCallback onDone;

  @override
  State<_Listening> createState() => _ListeningState();
}

class _ListeningState extends State<_Listening>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final heard = widget.words.trim();
    return Column(
      key: const Key('voice_listening'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.saving ? 'Saving…' : 'Listening…',
          style: context.tt.titleMedium?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.xl),
        GestureDetector(
          onTap: widget.saving ? null : widget.onDone,
          child: Semantics(
            button: true,
            label: 'Done speaking',
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final t = Curves.easeInOut.transform(_pulse.value);
                return Container(
                  width: 96 + 24 * t,
                  height: 96 + 24 * t,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.accent.withValues(alpha: 0.10 + 0.08 * t),
                  ),
                  child: child,
                );
              },
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.accent,
                ),
                child: Icon(
                  Icons.mic_rounded,
                  size: 38,
                  color: c.isDark ? c.bg : Colors.white,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.xl),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Text(
            heard.isEmpty
                ? 'Say “50 at Carrefour”\nor “100 at VOX, split with KP”'
                : heard,
            key: const Key('voice_words'),
            textAlign: TextAlign.center,
            style: heard.isEmpty
                ? context.tt.bodyLarge?.copyWith(color: c.textTertiary)
                : context.tt.titleLarge,
          ),
        ),
        const SizedBox(height: Space.lg),
        if (!widget.saving)
          TextAction(
            'Done',
            key: const Key('voice_done'),
            onTap: widget.onDone,
          ),
      ],
    );
  }
}

/// The animation that says it was saved, and what was saved.
class _Recorded extends StatelessWidget {
  const _Recorded({
    required this.saved,
    this.heard = '',
    required this.onUndo,
    required this.onCategory,
    required this.onAnother,
  });
  final VoiceSaved saved;

  /// The words as heard, small under the result, so a mishear is visible.
  final String heard;
  final VoidCallback onUndo;
  final VoidCallback onCategory;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final split = saved.splitLine;
    return Column(
      key: const Key('voice_recorded'),
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeOutBack,
          builder: (context, t, _) => Transform.scale(
            scale: 0.6 + 0.4 * t,
            child: Opacity(
              opacity: t.clamp(0, 1),
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.positive.withValues(alpha: 0.14),
                ),
                child: CustomPaint(painter: _TickPainter(t, c.positive)),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        Text('Recorded', style: context.tt.headlineMedium),
        const SizedBox(height: Space.sm),
        Text(
          saved.headline,
          key: const Key('voice_headline'),
          textAlign: TextAlign.center,
          style: context.tt.titleMedium,
        ),
        if (split != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            split,
            key: const Key('voice_split'),
            textAlign: TextAlign.center,
            style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ],
        if (heard.trim().isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          Text(
            'Heard “${heard.trim().toLowerCase()}”',
            key: const Key('voice_heard'),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.tt.bodySmall?.copyWith(color: c.textTertiary),
          ),
        ],
        const SizedBox(height: Space.md),
        ActionChip(
          key: const Key('voice_category'),
          avatar: const Icon(Icons.edit_outlined, size: 16),
          label: Text(saved.category.label),
          onPressed: onCategory,
        ),
        const SizedBox(height: Space.lg),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextAction('Undo', key: const Key('voice_undo'), onTap: onUndo),
            const SizedBox(width: Space.xl),
            TextAction(
              'Say another',
              key: const Key('voice_again'),
              onTap: onAnother,
            ),
          ],
        ),
      ],
    );
  }
}

/// Draws the tick as [t] goes 0 -> 1.
class _TickPainter extends CustomPainter {
  _TickPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final path = Path()
      ..moveTo(w * 0.30, w * 0.52)
      ..lineTo(w * 0.45, w * 0.66)
      ..lineTo(w * 0.72, w * 0.38);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * t.clamp(0, 1)), p);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t || old.color != color;
}

/// Heard something, but not enough to save without a look.
class _Check extends StatelessWidget {
  const _Check({
    required this.draft,
    required this.onRetry,
    required this.onType,
  });
  final VoiceDraft draft;
  final VoidCallback onRetry;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final foreign = draft.amount != null && draft.currency != 'AED';
    return Column(
      key: const Key('voice_check'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          foreign ? 'Check the AED amount' : 'I did not catch the amount',
          style: context.tt.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.sm),
        Text(
          '“${draft.transcript}”',
          textAlign: TextAlign.center,
          style: context.tt.bodyLarge?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.xl),
        PrimaryButton(
          label: 'Try again',
          icon: Icons.mic_rounded,
          onPressed: onRetry,
        ),
        const SizedBox(height: Space.sm),
        PrimaryButton(label: 'Type it', secondary: true, onPressed: onType),
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({
    required this.problem,
    required this.onRetry,
    required this.onType,
  });
  final VoiceProblem problem;
  final VoidCallback onRetry;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final (title, body) = switch (problem) {
      VoiceProblem.denied => (
        'Pulse needs the microphone',
        'Allow Microphone and Speech Recognition for Pulse in your phone’s Settings.',
      ),
      VoiceProblem.unavailable => (
        'Voice is not available on this phone',
        'You can type the payment instead.',
      ),
      VoiceProblem.silence => (
        'I did not hear anything',
        'Tap Try again and speak after the tone.',
      ),
      VoiceProblem.failed => ('That did not work', 'Try again, or type it.'),
    };
    return Column(
      key: const Key('voice_problem'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: context.tt.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.sm),
        Text(
          body,
          textAlign: TextAlign.center,
          style: context.tt.bodyLarge?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.xl),
        if (problem != VoiceProblem.unavailable) ...[
          PrimaryButton(
            label: 'Try again',
            icon: Icons.mic_rounded,
            onPressed: onRetry,
          ),
          const SizedBox(height: Space.sm),
        ],
        PrimaryButton(label: 'Type it', secondary: true, onPressed: onType),
      ],
    );
  }
}

/// Letters and digits of a merchant name, lower case: "Set Al Sham" and
/// "SET AL-SHAM" share one key.
String voiceMerchantKey(String m) =>
    m.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// The category each merchant was last filed under in [history]
/// (merchant, category id, date), leaving out "other" and income.
Map<String, String> voicePastCategories(
  Iterable<(String, String, DateTime)> history,
) {
  final latest = <String, (String, DateTime)>{};
  for (final (merchant, category, date) in history) {
    if (category == 'other' || category == 'salary') continue;
    final k = voiceMerchantKey(merchant);
    if (k.isEmpty) continue;
    final seen = latest[k];
    if (seen == null || date.isAfter(seen.$2)) latest[k] = (category, date);
  }
  return {for (final e in latest.entries) e.key: e.value.$1};
}
