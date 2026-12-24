import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ask_history.dart';
import '../../core/ai/ask_prompts.dart';
import '../../core/ai/assistant_providers.dart';
import '../../core/engine/pay_cycle.dart' show PayCycleSource;
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart' show Money;
import '../../data/home_currency_providers.dart' show homeCurrencyProvider;
import '../../data/models.dart' show CreditCard, Transaction;
import '../../data/providers.dart'
    show
        goalsProvider,
        manualSalaryProvider,
        myCardsProvider,
        payCycleProvider,
        transactionsProvider;
import '../../data/recurring_providers.dart' show subRadarProvider;
import '../../share/split_share_providers.dart' show splitShareServiceProvider;

/// The person's first name, when they have told Pulse (the name they share
/// splits under). Null otherwise: the start screen then just says "Hi".
final askFirstNameProvider = FutureProvider<String?>((ref) async {
  try {
    final name = (await ref.watch(splitShareServiceProvider)?.myName())?.trim();
    if (name == null || name.isEmpty) return null;
    return name.split(RegExp(r'\s+')).first;
  } on Object {
    return null;
  }
});

/// What the start screen knows about the person. Real records only: a
/// source that is not there is never named, and no prompt invents a number.
class AskStartFacts {
  const AskStartFacts({
    required this.now,
    this.firstName,
    this.cards = const [],
    this.transactions = const [],
    this.subscriptions = 0,
    this.goals = 0,
    this.hasPay = false,
    this.currency = 'AED',
  });

  /// The home currency (#584): amounts on the start screen are in it.
  final String currency;

  final DateTime now;
  final String? firstName;

  /// Owned and catalog cards; only owned ones count.
  final List<CreditCard> cards;
  final List<Transaction> transactions;
  final int subscriptions;
  final int goals;

  /// A salary was typed in, or Pulse found the payday in the ledger.
  final bool hasPay;

  List<CreditCard> get owned => [
    for (final c in cards)
      if (c.owned) c,
  ];

  bool _spend(Transaction t) =>
      !t.isIncome &&
      !t.excluded &&
      !t.pendingHold &&
      !t.isOwnTransfer &&
      t.spendAmount > 0;

  List<Transaction> get spends => [
    for (final t in transactions)
      if (_spend(t)) t,
  ];

  bool get hasBills =>
      subscriptions > 0 || owned.any((c) => c.hasDueDate && c.totalDue > 0);
}

/// "Hi Sam. I've read your pay, cards, spends, bills and goals." Only the
/// sources Pulse really has are named (#500).
String askHelloLine(AskStartFacts f) {
  final hi = f.firstName == null ? 'Hi.' : 'Hi ${f.firstName}.';
  final sources = [
    if (f.hasPay) 'pay',
    if (f.owned.isNotEmpty) 'cards',
    if (f.spends.isNotEmpty) 'spends',
    if (f.hasBills) 'bills',
    if (f.goals > 0) 'goals',
  ];
  if (sources.isEmpty) {
    return "$hi Add a card or a spend and I'll answer from your own numbers.";
  }
  final list = sources.length == 1
      ? sources.first
      : '${sources.take(sources.length - 1).join(', ')} and ${sources.last}';
  return "$hi I've read your $list.";
}

/// The example spend on the start screen, in the home currency (#584).
String askSpendExample(String currency) =>
    currency.toUpperCase() == 'INR' ? '₹450 lunch' : 'AED 45 lunch';

/// One "Try asking" row. Tapping it sends [text] as the question.
class AskPrompt {
  const AskPrompt(this.icon, this.text, {this.hint, this.eyebrow});
  final IconData icon;
  final String text;

  /// A quiet second line from the person's own data ("Biggest so far: …").
  final String? hint;

  /// The one personal, time-bound prompt ("Due in 2 days"), shown first.
  final String? eyebrow;
}

/// Four to six questions Pulse can answer, built from the person's own
/// data, so the start screen teaches what Ask Pulse can do (#499). Every
/// question is one the assistant answers from records on this phone.
List<AskPrompt> askTryPrompts(AskStartFacts f) {
  final now = f.now;
  final owned = f.owned;
  final out = <AskPrompt>[];

  // 1. Bills: a personal one when something is due within a week or a cap
  // is nearly hit (#427), else the general "what's due".
  final contextual = contextualAskPrompt(f.cards, now);
  if (contextual != null) {
    out.add(
      AskPrompt(
        Icons.event_note_rounded,
        contextual.prompt,
        eyebrow: contextual.why,
      ),
    );
  } else {
    out.add(
      const AskPrompt(
        Icons.calendar_today_rounded,
        "What's due in the next 14 days?",
      ),
    );
  }

  // 2. Subscriptions, counted when Pulse has found some.
  out.add(
    f.subscriptions > 0
        ? AskPrompt(
            Icons.autorenew_rounded,
            'List all my subscriptions',
            hint: '${f.subscriptions} found so far',
          )
        : const AskPrompt(
            Icons.autorenew_rounded,
            'Which subscriptions should I look at?',
          ),
  );

  // 3. A big spend this month, named, so the question is about their money.
  final monthStart = DateTime(now.year, now.month);
  final thisMonth = [
    for (final t in f.spends)
      if (!t.date.isBefore(monthStart) && !t.date.isAfter(now)) t,
  ];
  if (thisMonth.isNotEmpty) {
    final big = thisMonth.reduce(
      (a, b) => b.spendAmount > a.spendAmount ? b : a,
    );
    out.add(
      AskPrompt(
        Icons.trending_up_rounded,
        'Where did my money go this month?',
        hint:
            'Biggest so far: ${big.merchant}, '
            '${Money.fmt(big.spendAmount, f.currency, decimals: false)}',
      ),
    );
  }

  // 4. This month against last, once there is a last month to compare.
  final lastStart = DateTime(now.year, now.month - 1);
  final hasLast = f.spends.any(
    (t) => !t.date.isBefore(lastStart) && t.date.isBefore(monthStart),
  );
  if (hasLast && thisMonth.isNotEmpty) {
    out.add(
      const AskPrompt(
        Icons.compare_arrows_rounded,
        'How does this month compare to last month?',
      ),
    );
  }

  // 5. Which card to use, with their own card count.
  out.add(
    AskPrompt(Icons.credit_card_rounded, switch (owned.length) {
      0 => 'Which card should I use for dining?',
      1 => 'Is my card best for dining, or should I use another?',
      final n => 'Which of my $n cards is best for dining?',
    }),
  );

  // Then general ones, until there are six.
  for (final p in const [
    AskPrompt(Icons.payments_outlined, 'How much can I spend today?'),
    AskPrompt(
      Icons.savings_outlined,
      'How much cashback did I earn this month?',
    ),
    AskPrompt(
      Icons.flight_takeoff_rounded,
      'Do I have any lounge visits left?',
    ),
  ]) {
    if (out.length >= 6) break;
    out.add(p);
  }
  return out.take(6).toList();
}

/// "13:20" today, "Yesterday", else "12 Dec".
String askChatTime(BuildContext context, DateTime at, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final diff = today.difference(day).inDays;
  if (diff <= 0) {
    return MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }
  if (diff == 1) return 'Yesterday';
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${at.day} ${m[at.month - 1]}';
}

/// The soft green wash behind the Ask Pulse start screen: Pulse's accent,
/// strongest at the top and gone by the middle, so the headline sits in
/// light without a new colour.
BoxDecoration askWash(PulseColors c) => BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: const [0, 0.42, 0.75],
    colors: [
      c.accent.withValues(alpha: c.isDark ? 0.20 : 0.16),
      c.accent.withValues(alpha: c.isDark ? 0.06 : 0.05),
      c.accent.withValues(alpha: 0),
    ],
  ),
);

/// The Ask Pulse start screen (#500, #499): a personal line, a large
/// headline with one highlighted phrase, the last chat to pick up, and
/// questions built from the person's own data.
class AskStartView extends ConsumerWidget {
  const AskStartView({
    super.key,
    required this.chat,
    required this.onPick,
    required this.onResume,
    required this.onAllChats,
  });

  final AssistantChat chat;
  final void Function(String) onPick;
  final void Function(AskChatRecord) onResume;
  final VoidCallback onAllChats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final tt = context.tt;
    final now = AppClock.now();
    final pay = ref.watch(payCycleProvider).value;
    final facts = AskStartFacts(
      now: now,
      firstName: ref.watch(askFirstNameProvider).value,
      cards: ref.watch(myCardsProvider).value ?? const [],
      transactions: ref.watch(transactionsProvider).value ?? const [],
      subscriptions: ref.watch(subRadarProvider).value?.items.length ?? 0,
      goals: ref.watch(goalsProvider).value?.length ?? 0,
      hasPay:
          ref.watch(manualSalaryProvider).value != null ||
          pay?.source == PayCycleSource.detected ||
          pay?.source == PayCycleSource.salary,
      currency: ref.watch(homeCurrencyProvider).code,
    );
    final prompts = askTryPrompts(facts);
    final last = chat.history.isEmpty ? null : chat.history.first;
    var i = 0;
    return ListView(
      key: const Key('ask_start'),
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        Space.xl,
      ),
      children: [
        _RiseIn(
          index: i++,
          child: Text(
            askHelloLine(facts),
            key: const Key('ask_context_strip'),
            style: tt.bodyLarge?.copyWith(color: c.textSecondary),
          ),
        ),
        const SizedBox(height: Space.md),
        _RiseIn(index: i++, child: const _Headline()),
        if (last != null) ...[
          const SizedBox(height: Space.xl + Space.xs),
          _RiseIn(
            index: i++,
            child: _Eyebrow(
              'PICK UP WHERE YOU LEFT OFF',
              action: TextButton(
                key: const Key('ask_all_chats'),
                onPressed: onAllChats,
                style: TextButton.styleFrom(
                  foregroundColor: c.accent,
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                  textStyle: tt.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('All chats'),
              ),
            ),
          ),
          _RiseIn(
            index: i++,
            child: AskChatTile(
              record: last,
              now: now,
              card: true,
              titleKey: const Key('ask_resume_title'),
              onTap: () => onResume(last),
            ),
          ),
        ],
        const SizedBox(height: Space.xl),
        _RiseIn(index: i++, child: const _Eyebrow('TRY ASKING')),
        _RiseIn(
          index: i++,
          child: _TryAsking(prompts: prompts, onPick: onPick),
        ),
        const SizedBox(height: Space.lg),
        _RiseIn(
          index: i++,
          child: Text(
            'Answers come from your own numbers, on this phone. Pulse asks '
            'before changing anything. Type a spend, like '
            '"${askSpendExample(facts.currency)}", to add it.',
            style: tt.bodySmall?.copyWith(color: c.textSecondary, height: 1.45),
          ),
        ),
      ],
    );
  }
}

/// "Your money, in plain words." Two lines; the second is the one
/// highlight, in the bundled display face, slanted, in the accent.
class _Headline extends StatelessWidget {
  const _Headline();

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final base = PulseTheme.display(c.ink, size: 42, height: 1.06);
    return Semantics(
      header: true,
      label: 'Your money, in plain words.',
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          style: base,
          children: [
            const TextSpan(text: 'Your money,\n'),
            TextSpan(
              text: 'in plain words.',
              style: base.copyWith(
                fontFamily: PulseTheme.displayFamily,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w500,
                fontSize: 46,
                letterSpacing: -0.8,
                color: c.accent,
              ),
            ),
          ],
        ),
        key: const Key('ask_headline'),
      ),
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text, {this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: context.tt.labelSmall?.copyWith(
        color: context.pc.textSecondary,
        letterSpacing: 1.6,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: action == null ? Space.sm : 0),
      child: Row(
        children: [
          Expanded(child: Semantics(header: true, child: label)),
          ?action,
        ],
      ),
    );
  }
}

/// A saved chat: icon tile, title, one-line summary, time. Used for the
/// "Pick up where you left off" card and each row of the chats list.
class AskChatTile extends StatelessWidget {
  const AskChatTile({
    super.key,
    required this.record,
    required this.now,
    required this.onTap,
    this.onLongPress,
    this.card = false,
    this.titleKey,
  });

  final AskChatRecord record;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Drawn as a raised card (start screen) rather than a list row.
  final bool card;
  final Key? titleKey;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final row = Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: c.accent.withValues(alpha: c.isDark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Icon(Icons.forum_outlined, size: 22, color: c.accent),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Two lines (three on the card, beside its time), so a
              // question like "What's due in the next 14 days?" reads in
              // full at large text (#509).
              Text(
                record.title,
                key: titleKey,
                maxLines: card ? 3 : 2,
                overflow: TextOverflow.ellipsis,
                style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                record.subtitle,
                maxLines: card ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.sm),
        Text(
          askChatTime(context, record.at, now),
          style: tt.bodySmall?.copyWith(color: c.textTertiary),
        ),
      ],
    );
    final radius = BorderRadius.circular(card ? Radii.lg : Radii.md);
    return Material(
      color: card ? c.surface : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: card ? BorderSide(color: c.border, width: 0.5) : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: card
              ? const EdgeInsets.all(Space.lg)
              : const EdgeInsets.symmetric(vertical: Space.md),
          child: row,
        ),
      ),
    );
  }
}

/// One card of question rows, divided, each with its icon and an arrow.
class _TryAsking extends StatelessWidget {
  const _TryAsking({required this.prompts, required this.onPick});
  final List<AskPrompt> prompts;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    return Container(
      key: const Key('ask_try_asking'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final (n, p) in prompts.indexed) ...[
              if (n > 0)
                Divider(
                  height: 1,
                  thickness: 0.5,
                  indent: 56,
                  endIndent: Space.lg,
                  color: c.border,
                ),
              InkWell(
                key: p.eyebrow == null
                    ? Key('ask_prompt_$n')
                    : const Key('ask_contextual_prompt'),
                onTap: () => onPick(p.text),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  color: p.eyebrow == null
                      ? null
                      : c.accent.withValues(alpha: c.isDark ? 0.10 : 0.06),
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.lg,
                    vertical: Space.md + 2,
                  ),
                  child: Row(
                    children: [
                      Icon(p.icon, size: 22, color: c.accent),
                      const SizedBox(width: Space.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (p.eyebrow != null)
                              Text(
                                p.eyebrow!.toUpperCase(),
                                style: tt.labelSmall?.copyWith(
                                  color: c.accent,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            Text(
                              p.text,
                              style: tt.bodyLarge?.copyWith(
                                fontWeight: p.eyebrow == null
                                    ? null
                                    : FontWeight.w600,
                              ),
                            ),
                            if (p.hint != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  p.hint!,
                                  style: tt.bodySmall?.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Icon(
                        Icons.north_east_rounded,
                        size: 18,
                        color: c.textTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Staggered fade/slide entrance for the start screen. Reduced motion: none.
class _RiseIn extends StatelessWidget {
  const _RiseIn({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + index * 55),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) {
        final start = (index * 55) / (320 + index * 55);
        final t = ((v - start) / (1 - start)).clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
