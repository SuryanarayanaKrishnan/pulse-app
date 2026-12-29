/// How each stage of the voice sheet looks. No state of the conversation
/// lives here; the sheet hands everything in.
library;

import '../../core/engine/card_choice.dart';
import '../../core/source/payment_source.dart' show sourceBankName;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/engine/voice_entry.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../assistant/answers/answer_view.dart';
import '../assistant/connect_mail_card.dart';
import '../transactions/paid_with.dart' show cardLabel, cashbackLine;
import 'voice_logger.dart';
import 'voice_outcome.dart';
import 'voice_recognizer.dart';

/// What can be said, a line at a time while nobody has spoken yet.
const voiceHintLines = [
  'Say “50 at Carrefour”\nor “100 at VOX, split with KP”',
  '“How much did I spend\non food this month?”',
  '“Make it 60” or “undo that”\nfixes the last one',
  '“Moved 2,000 to savings”\nor “Omar paid me back 150”',
];

/// The same, short, for when nothing to do was heard.
const voiceExamples = [
  '“50 at Carrefour”',
  '“How much did I spend on food?”',
  '“Undo that”',
  '“Omar paid me back 150”',
];

/// A breathing microphone and the words as they arrive.
class VoiceListeningView extends StatefulWidget {
  const VoiceListeningView({
    super.key,
    required this.words,
    required this.saving,
    this.savingLabel = 'Saving…',
    required this.onDone,
  });
  final String words;

  /// Working on what was heard: the mic is off and Done is gone.
  final bool saving;

  /// What the top line says then.
  final String savingLabel;
  final VoidCallback onDone;

  @override
  State<VoiceListeningView> createState() => _ListeningState();
}

class _ListeningState extends State<VoiceListeningView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  int _hint = 0;
  Timer? _turn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn?.cancel();
    // Reduced motion: every example stands still, all at once.
    if (MediaQuery.disableAnimationsOf(context)) return;
    _turn = Timer.periodic(const Duration(seconds: 3), (_) {
      if (widget.words.trim().isNotEmpty || widget.saving) return;
      setState(() => _hint = (_hint + 1) % voiceHintLines.length);
    });
  }

  @override
  void dispose() {
    _turn?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final heard = widget.words.trim();
    return Column(
      key: const Key('voice_listening'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.saving ? widget.savingLabel : 'Listening…',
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
                // Fixed 120 stage: the halo breathes inside it, so the
                // words and Done below never jump up and down, and
                // reduced motion holds a still halo.
                final t = reduced
                    ? 0.5
                    : Curves.easeInOut.transform(_pulse.value);
                return SizedBox(
                  width: 120,
                  height: 120,
                  child: Center(
                    child: Container(
                      width: 96 + 24 * t,
                      height: 96 + 24 * t,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.accent.withValues(alpha: 0.10 + 0.08 * t),
                      ),
                      child: child,
                    ),
                  ),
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
          child: TweenAnimationBuilder<double>(
            // Fades each new example in; one line on screen at a time.
            key: ValueKey(heard.isEmpty ? _hint : -1),
            tween: Tween(begin: heard.isEmpty && !reduced ? 0 : 1, end: 1),
            duration: Motion.base,
            builder: (context, t, child) => Opacity(opacity: t, child: child),
            child: Text(
              heard.isNotEmpty
                  ? heard
                  : reduced
                  ? voiceHintLines.join('\n')
                  : voiceHintLines[_hint],
              key: const Key('voice_words'),
              textAlign: TextAlign.center,
              style: heard.isEmpty
                  ? context.tt.bodyLarge?.copyWith(color: c.textTertiary)
                  : context.tt.titleLarge,
            ),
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
/// Card not said, or more than one fits: big colourful one-tap chips,
/// suggested best card first. Never make the person say it again.
/// False for money sent, moved or taken out: no card is best for it.
bool voiceIsPurchase(VoiceDraft d) =>
    isCardPurchase(category: d.categoryId, merchant: d.merchant);

class VoiceAskCardView extends StatelessWidget {
  const VoiceAskCardView({
    super.key,
    required this.draft,
    required this.cards,
    required this.onPick,
    this.aedAmount,
    this.banks = const [],
  });
  final VoiceDraft draft;

  /// [VoiceDraft.amount] in AED, for the cashback lines; null with no rate.
  final double? aedAmount;
  final List<CreditCard> cards;

  /// Your accounts, offered first for money sent or taken out.
  final List<BankAccount> banks;

  /// Chosen account id; null is cash.
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final cat = SpendCategory.byId(draft.categoryId) ?? SpendCategory.other;
    final amt = draft.amount ?? 0;
    final hint = draft.cardHint;
    final purchase = voiceIsPurchase(draft);
    return Column(
      key: const Key('voice_ask_card'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          purchase ? 'Which card?' : 'Where did it come from?',
          textAlign: TextAlign.center,
          style: context.tt.headlineMedium,
        ),
        const SizedBox(height: Space.sm),
        Text(
          // As said: "₹500.00", "AED 50.00" (#633).
          '${Money.fmt(amt, draft.currency)} · ${draft.merchant ?? cat.label}',
          textAlign: TextAlign.center,
          style: context.tt.titleMedium,
        ),
        const SizedBox(height: Space.xs),
        Text(
          hint == null || hint == 'card'
              ? (purchase
                    ? 'Tap the card you paid with'
                    : 'Tap the account it left')
              : 'You said “$hint” — tap the one you meant',
          textAlign: TextAlign.center,
          style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.lg),
        for (final b in banks) ...[
          _cardChip(
            context,
            key: Key('voice_account_${b.id}'),
            gradient: null,
            icon: Icons.account_balance_outlined,
            title: sourceBankName(bank: b.bank, name: b.name),
            subtitle: b.last4 == null ? b.kind.label : '••${b.last4}',
            best: false,
            onTap: () => onPick(b.id),
          ),
          const SizedBox(height: Space.sm),
        ],
        for (final (i, card) in cards.indexed) ...[
          _cardChip(
            context,
            key: Key('voice_card_${card.id}'),
            gradient: card.gradient,
            title: cardLabel(card),
            subtitle: !purchase
                ? 'Card'
                : (aedAmount == null
                          ? null
                          : cashbackLine(card, cat, aedAmount!)) ??
                      'No cashback on this',
            best: purchase && i == 0,
            onTap: () => onPick(card.id),
          ),
          const SizedBox(height: Space.sm),
        ],
        _cardChip(
          context,
          key: const Key('voice_card_cash'),
          gradient: null,
          title: 'Cash',
          subtitle: purchase ? 'No card, no cashback' : 'Cash in hand',
          best: false,
          onTap: () => onPick(null),
        ),
      ],
    );
  }

  Widget _cardChip(
    BuildContext context, {
    required Key key,
    required List<Color>? gradient,
    required String title,
    required String subtitle,
    required bool best,
    required VoidCallback onTap,
    IconData icon = Icons.payments_outlined,
  }) {
    final c = context.pc;
    return Semantics(
      button: true,
      label: '$title, $subtitle${best ? ', best for this' : ''}',
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
            horizontal: Space.lg,
            vertical: Space.md,
          ),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: best ? c.accent : c.border,
              width: best ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 30,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: gradient == null || gradient.isEmpty
                      ? null
                      : LinearGradient(colors: gradient),
                  color: gradient == null || gradient.isEmpty
                      ? c.surfaceElevated
                      : null,
                ),
                child: gradient == null
                    ? Icon(icon, size: 18, color: c.calm)
                    : null,
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: context.tt.titleMedium),
                    Text(
                      subtitle,
                      style: context.tt.bodySmall?.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (best)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.sm,
                    vertical: Space.xs,
                  ),
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Best for this',
                    style: context.tt.labelSmall?.copyWith(color: c.accent),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class VoiceRecordedView extends StatelessWidget {
  const VoiceRecordedView({
    super.key,
    required this.saved,
    this.alsoSaved = const [],
    this.heard = '',
    required this.onUndo,
    required this.onCategory,
    required this.onCard,
    this.onEdit,
    required this.onAnother,
  });
  final VoiceSaved saved;

  /// Opens the payment to fix its name, amount, day or note; null when the
  /// payment is someone else's (their split share).
  final VoidCallback? onEdit;

  /// The payments saved before [saved] from the same sentence.
  final List<VoiceSaved> alsoSaved;

  /// The words as heard, small under the result, so a mishear is visible.
  final String heard;
  final VoidCallback onUndo;
  final VoidCallback onCategory;
  final VoidCallback onCard;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final split = saved.splitLine;
    return Column(
      key: const Key('voice_recorded'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Tick(),
        const SizedBox(height: Space.lg),
        Text(
          alsoSaved.isEmpty
              ? 'Recorded'
              : 'Recorded ${alsoSaved.length + 1} payments',
          style: context.tt.headlineMedium,
        ),
        const SizedBox(height: Space.sm),
        for (final (i, one) in alsoSaved.indexed)
          Text(
            one.headline,
            key: Key('voice_also_$i'),
            textAlign: TextAlign.center,
            style: context.tt.titleMedium,
          ),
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
        if (saved.newPeople.isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          Text(
            '${saved.newPeople.join(', ')} '
            '${saved.newPeople.length == 1 ? 'is' : 'are'} new · added to Splits',
            key: const Key('voice_new_people'),
            textAlign: TextAlign.center,
            style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ],
        if (saved.note != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            'Note: ${saved.note}',
            key: const Key('voice_note'),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ],
        if (heard.trim().isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          _Heard(heard),
        ],
        const SizedBox(height: Space.md),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Space.sm,
          children: [
            ActionChip(
              key: const Key('voice_category'),
              avatar: const Icon(Icons.edit_outlined, size: 16),
              label: Text(saved.category.label),
              onPressed: onCategory,
            ),
            if (!saved.income)
              ActionChip(
                key: const Key('voice_card_chip'),
                avatar: const Icon(Icons.credit_card_rounded, size: 16),
                label: Text(saved.cardLabel ?? 'Cash · add card'),
                onPressed: onCard,
              ),
            if (onEdit != null)
              ActionChip(
                key: const Key('voice_edit'),
                avatar: const Icon(Icons.tune_rounded, size: 16),
                label: const Text('Edit'),
                onPressed: onEdit,
              ),
          ],
        ),
        const SizedBox(height: Space.lg),
        _DoneActions(onUndo: onUndo, onAnother: onAnother),
      ],
    );
  }
}

/// The animation that says it is done.
class _Tick extends StatelessWidget {
  const _Tick();

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return TweenAnimationBuilder<double>(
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
    );
  }
}

/// Undo (when there is something to undo) and Say another.
class _DoneActions extends StatelessWidget {
  const _DoneActions({required this.onUndo, required this.onAnother});
  final VoidCallback? onUndo;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: Space.xl,
    children: [
      if (onUndo != null)
        TextAction('Undo', key: const Key('voice_undo'), onTap: onUndo),
      TextAction(
        'Say another',
        key: const Key('voice_again'),
        onTap: onAnother,
      ),
    ],
  );
}

/// The words as heard, small, so a mishear is visible.
class _Heard extends StatelessWidget {
  const _Heard(this.words);
  final String words;

  @override
  Widget build(BuildContext context) => Text(
    'Heard “${words.trim().toLowerCase()}”',
    key: const Key('voice_heard'),
    textAlign: TextAlign.center,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: context.tt.bodySmall?.copyWith(color: context.pc.textTertiary),
  );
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
class VoiceCheckView extends StatelessWidget {
  const VoiceCheckView({
    super.key,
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
    final foreign =
        draft.amount != null && draft.currency != draft.homeCurrency;
    return Column(
      key: const Key('voice_check'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          foreign
              ? 'Check the ${draft.homeCurrency} amount'
              : 'I did not catch the amount',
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

class VoiceProblemView extends StatelessWidget {
  const VoiceProblemView({
    super.key,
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

/// One answer to tap.
class VoiceChoice {
  const VoiceChoice({
    required this.id,
    required this.label,
    this.detail,
    required this.onTap,
  });

  /// `voice_choice_<id>` is its key.
  final String id;
  final String label;
  final String? detail;
  final VoidCallback onTap;
}

/// One short question, with the likely answers to tap. It listens too, so
/// saying the answer works as well.
class VoiceClarifyView extends StatelessWidget {
  const VoiceClarifyView({
    super.key,
    required this.question,
    required this.heard,
    required this.choices,
    required this.words,
    required this.hearing,
    required this.onMic,
    required this.onType,
    this.typeLabel = 'Type it',
    required this.onCancel,
  });
  final String question;

  /// The sentence being asked about.
  final String heard;
  final List<VoiceChoice> choices;

  /// The answer as it arrives.
  final String words;
  final bool hearing;
  final VoidCallback onMic;
  final VoidCallback onType;
  final String typeLabel;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final said = words.trim();
    return Column(
      key: const Key('voice_clarify'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            question,
            key: const Key('voice_question'),
            textAlign: TextAlign.center,
            style: context.tt.headlineSmall,
          ),
        ),
        const SizedBox(height: Space.sm),
        Text(
          '“$heard”',
          textAlign: TextAlign.center,
          style: context.tt.bodyLarge?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.lg),
        for (final x in choices) ...[
          _ChoiceTile(x),
          const SizedBox(height: Space.sm),
        ],
        const SizedBox(height: Space.sm),
        if (hearing)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.mic_rounded, size: 20, color: c.accent),
              const SizedBox(width: Space.sm),
              Flexible(
                child: Text(
                  said.isNotEmpty
                      ? said
                      : choices.isEmpty
                      ? 'Say it now'
                      : 'Tap one, or say it',
                  key: const Key('voice_answer_words'),
                  style: context.tt.bodyMedium?.copyWith(
                    color: said.isEmpty ? c.textSecondary : c.textPrimary,
                  ),
                ),
              ),
            ],
          )
        else
          Center(
            child: TextAction(
              'Say it',
              key: const Key('voice_answer_mic'),
              onTap: onMic,
            ),
          ),
        const SizedBox(height: Space.sm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Space.xl,
          children: [
            TextAction(typeLabel, key: const Key('voice_type'), onTap: onType),
            TextAction(
              'Never mind',
              key: const Key('voice_cancel'),
              onTap: onCancel,
            ),
          ],
        ),
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile(this.choice);
  final VoiceChoice choice;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final detail = choice.detail;
    return Semantics(
      button: true,
      child: InkWell(
        key: Key('voice_choice_${choice.id}'),
        onTap: choice.onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(
            horizontal: Space.lg,
            vertical: Space.md,
          ),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(choice.label, style: context.tt.titleMedium),
              if (detail != null)
                Text(
                  detail,
                  style: context.tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// It happened: what, and for a fix the value before and after.
class VoiceDoneView extends StatelessWidget {
  const VoiceDoneView({
    super.key,
    required this.done,
    required this.heard,
    required this.onUndo,
    required this.onAnother,
  });
  final VoiceDone done;
  final String heard;
  final VoidCallback? onUndo;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Column(
      key: const Key('voice_done_stage'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Tick(),
        const SizedBox(height: Space.lg),
        Text(
          done.title,
          textAlign: TextAlign.center,
          style: context.tt.headlineMedium,
        ),
        const SizedBox(height: Space.sm),
        Text(
          done.headline,
          key: const Key('voice_headline'),
          textAlign: TextAlign.center,
          style: context.tt.titleMedium,
        ),
        for (final (i, l) in done.lines.indexed) ...[
          const SizedBox(height: Space.xs),
          Text(
            l,
            key: Key('voice_line_$i'),
            textAlign: TextAlign.center,
            style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ],
        if (done.changes.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          for (final r in done.changes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Text.rich(
                key: Key('voice_change_${r.label}'),
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${r.label}  ',
                      style: TextStyle(color: c.textSecondary),
                    ),
                    TextSpan(
                      text: r.before,
                      style: TextStyle(
                        color: c.textTertiary,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const TextSpan(text: '  →  '),
                    TextSpan(
                      text: r.after,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                semanticsLabel: '${r.label}, was ${r.before}, now ${r.after}',
                textAlign: TextAlign.center,
                style: context.tt.bodyLarge,
              ),
            ),
        ],
        if (heard.trim().isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          _Heard(heard),
        ],
        const SizedBox(height: Space.lg),
        _DoneActions(onUndo: onUndo, onAnother: onAnother),
      ],
    );
  }
}

/// Changes to the app itself, written from the records. Nothing is changed
/// until the button is pressed.
class VoiceConfirmView extends StatelessWidget {
  const VoiceConfirmView({
    super.key,
    required this.confirm,
    required this.onYes,
    required this.onNo,
  });
  final VoiceConfirm confirm;
  final VoidCallback onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final n = confirm.changes.length;
    return Column(
      key: const Key('voice_confirm_stage'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          n == 1 ? 'Make this change?' : 'Make these $n changes?',
          textAlign: TextAlign.center,
          style: context.tt.headlineSmall,
        ),
        const SizedBox(height: Space.md),
        for (final (i, p) in confirm.changes.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Text(
              p.summary,
              key: Key('voice_proposal_$i'),
              textAlign: TextAlign.center,
              style: context.tt.bodyLarge,
            ),
          ),
        const SizedBox(height: Space.md),
        PrimaryButton(
          key: const Key('voice_confirm'),
          label: n == 1 ? 'Do it' : 'Do all $n',
          onPressed: onYes,
        ),
        const SizedBox(height: Space.sm),
        PrimaryButton(
          key: const Key('voice_not_now'),
          label: 'Not now',
          secondary: true,
          onPressed: onNo,
        ),
      ],
    );
  }
}

/// The Ask Pulse answer, in the voice sheet.
class VoiceAnswerView extends StatelessWidget {
  const VoiceAnswerView({
    super.key,
    required this.answer,
    required this.onPick,
    required this.onCorrect,
    required this.onAnother,
  });
  final VoiceAnswer answer;
  final void Function(String question) onPick;
  final VoidCallback onCorrect;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) {
    final card = answer.card;
    return Column(
      key: const Key('voice_answer'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          answer.question,
          style: context.tt.bodyMedium?.copyWith(
            color: context.pc.textSecondary,
          ),
        ),
        const SizedBox(height: Space.md),
        if (card != null)
          AnswerView(
            card: card,
            checks: answer.checks,
            onPick: onPick,
            onCorrect: onCorrect,
          )
        else
          Text(
            answer.say,
            key: const Key('voice_answer_text'),
            style: context.tt.titleMedium,
          ),
        if (answer.connectMail) const ConnectMailCard(),
        const SizedBox(height: Space.lg),
        PrimaryButton(
          key: const Key('voice_again'),
          label: 'Say another',
          icon: Icons.mic_rounded,
          secondary: true,
          onPressed: onAnother,
        ),
      ],
    );
  }
}

/// Nothing was done, and why, or what can be said instead.
class VoiceNoteView extends StatelessWidget {
  const VoiceNoteView({
    super.key,
    required this.title,
    required this.heard,
    this.examples = const [],
    this.offer,
    required this.onRetry,
    required this.onType,
  });
  final String title;
  final String heard;
  final List<String> examples;

  /// Something worth knowing, under the buttons.
  final Widget? offer;
  final VoidCallback onRetry;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Column(
      key: const Key('voice_note_stage'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: context.tt.headlineSmall,
        ),
        if (heard.trim().isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          _Heard(heard),
        ],
        if (examples.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Text(
            'You can say',
            style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
          ),
          for (final e in examples)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(
                e,
                textAlign: TextAlign.center,
                style: context.tt.bodyLarge,
              ),
            ),
        ],
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('voice_retry'),
          label: 'Try again',
          icon: Icons.mic_rounded,
          onPressed: onRetry,
        ),
        const SizedBox(height: Space.sm),
        PrimaryButton(label: 'Type it', secondary: true, onPressed: onType),
        ?offer,
      ],
    );
  }
}
