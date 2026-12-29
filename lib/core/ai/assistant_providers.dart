import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/home_currency_providers.dart' show homeMoneyProvider;
import '../../data/investing_service.dart';
import '../../data/benefits_providers.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../../features/auth/session.dart' show sessionProvider;
import '../../features/home/dashboard/dashboard_controller.dart';
import '../../features/home/dashboard/dashboard_layout.dart';
import '../engine/benefits_wallet.dart' show BenefitItem;
import '../engine/investing.dart';
import '../engine/recurring_plan.dart';
import '../engine/sms_parser.dart';
import '../entitlement/entitlement.dart';
import '../utils/app_clock.dart';
import '../source/payment_source_provider.dart';
import 'ai_providers.dart';
import '../../capture/providers.dart' show kvStoreProvider;
import 'answer_card.dart';
import 'assistant_mail.dart';
import '../engine/receipts/mail_renewals.dart' show MailRenewal;
import 'ask_history.dart';
import 'ai_review_providers.dart';
import 'assistant_services.dart';
import 'assistant_tools.dart';
import 'assistant_wealth_providers.dart';
import 'ask_trial.dart';

/// The real [AssistantServices]: reads and writes through the same providers
/// and services the screens use, so a change shows up everywhere at once.
class AppAssistantServices implements AssistantServices {
  AppAssistantServices(this.ref);
  final Ref ref;

  @override
  Future<SourceBook> paymentSources() async {
    final (cards, banks, plans) = await (
      ref.read(myCardsProvider.future),
      ref.read(bankAccountsProvider.future),
      ref.read(instalmentPlansProvider.future),
    ).wait;
    return SourceBook(cards: cards, banks: banks, plans: plans);
  }

  @override
  Future<List<BenefitItem>> benefits() =>
      ref.read(benefitsItemsProvider.future);

  DashboardController get _dash => ref.read(dashboardProvider.notifier);
  InvestingService get _inv => ref.read(investingServiceProvider);

  @override
  Future<List<SubLine>> subscriptions() async {
    final radar = await ref.read(subRadarProvider.future);
    return [
      for (final i in radar.items)
        SubLine(
          key: i.key,
          merchant: i.merchant,
          cadence: i.cadence,
          amountMinor: i.amountMinor,
          nextOn: i.nextOn.toIso(),
          flags: [for (final f in i.flags) f.name],
          confirmed: i.confirmed,
        ),
    ];
  }

  @override
  Future<List<GoalStatusLine>> goalStatus() async => [
    for (final v in await ref.read(goalsProvider.future))
      GoalStatusLine(
        name: v.record.name,
        paydown: v.isPaydown,
        // A pay down goal counts what has been paid off out of the debt
        // there was to clear, so both kinds read "X of Y".
        currentMinor: v.isPaydown
            ? v.record.startMinor - v.state.currentMinor
            : v.state.currentMinor,
        targetMinor: v.isPaydown
            ? v.record.startMinor - v.record.targetMinor
            : v.record.targetMinor,
        pace: v.pace.name,
        targetDate: v.record.targetDate,
        projected: v.projected,
      ),
  ];

  @override
  Future<List<GoalBrief>> savingGoals() async => [
    for (final v in await ref.read(goalsProvider.future))
      if (!v.isPaydown &&
          !v.record.paused &&
          !v.state.done &&
          v.plannedMinor > 0)
        GoalBrief(name: v.record.name, monthlyMinor: v.plannedMinor),
  ];

  @override
  Future<void> setSubscription(String key, String merchant, String? choice) =>
      ref
          .read(recurringChoicesProvider.notifier)
          .chooseKey(key, merchant, RecChoice.tryParse(choice));

  @override
  Future<List<InvestRuleLine>> investRules() async => [
    for (final v in await _inv.ruleViews())
      if (!v.rule.isFund)
        InvestRuleLine(
          id: v.rule.id,
          symbol: v.rule.symbol,
          amountMinor: v.rule.amountMinor,
          currency: v.rule.currency,
          frequency: v.rule.frequency.wire,
          day: v.rule.day,
          active: v.rule.active,
          nextOn: v.next?.toIso(),
        ),
  ];

  @override
  Future<void> addInvestRule({
    required String symbol,
    required int amountMinor,
    required String currency,
    required String frequency,
    required int day,
  }) async {
    final rule = _inv.newRule(
      RuleDraft(
        symbol: symbol,
        amountMinor: amountMinor,
        currency: currency,
        frequency: RuleFrequency.fromWire(frequency),
        day: day,
      ),
    );
    await _inv.saveRule(rule);
  }

  Future<InvestRule> _rule(String id) async {
    for (final v in await _inv.ruleViews()) {
      if (v.rule.id == id) return v.rule;
    }
    throw StateError('no such plan');
  }

  @override
  Future<void> updateInvestRule(
    String id, {
    int? amountMinor,
    int? day,
    String? frequency,
    bool? active,
  }) async {
    final r = await _rule(id);
    await _inv.saveRule(
      r.copyWith(
        amountMinor: amountMinor,
        day: day,
        frequency: frequency == null ? null : RuleFrequency.fromWire(frequency),
        active: active,
      ),
    );
  }

  @override
  Future<void> deleteInvestRule(String id) => _inv.deleteRule(id);

  @override
  Future<List<PendingBuyLine>> pendingBuys() async => [
    for (final b in await _inv.pendingBuys())
      PendingBuyLine(
        id: b.occurrence.id,
        symbol: b.rule.symbol,
        amountMinor: b.occurrence.amountMinor,
        currency: b.rule.currency,
        due: b.occurrence.due.toIso(),
      ),
  ];

  @override
  Future<bool> confirmBuy(String id, {double? price}) =>
      _inv.confirmBuy(id, price: price);

  @override
  Future<void> skipBuy(String id) => _inv.skipBuy(id);

  @override
  Future<void> remindBuyTomorrow(String id) async {
    for (final b in await _inv.pendingBuys()) {
      if (b.occurrence.id == id) {
        await _inv.remindTomorrow(b.occurrence, b.rule);
        return;
      }
    }
  }

  @override
  Future<List<DashboardLine>> dashboards() async {
    final l = ref.read(dashboardProvider).layout;
    return [
      for (final d in l.dashboards)
        DashboardLine(
          id: d.id,
          name: d.name,
          active: d.id == l.activeId,
          widgets: [for (final w in d.widgets) '${w.kind.key}:${w.size.name}'],
        ),
    ];
  }

  DashKind _k(String key) => DashKind.fromKey(key) ?? (throw StateError(key));

  @override
  Future<void> addHomeWidget(String kind) async => _dash.add(_k(kind));
  @override
  Future<void> removeHomeWidget(String kind) async => _dash.remove(_k(kind));
  @override
  Future<void> resizeHomeWidget(String kind, {required bool compact}) async =>
      _dash.resize(_k(kind), compact ? WidgetSize.compact : WidgetSize.regular);

  @override
  Future<void> moveHomeWidget(String kind, int toIndex) async {
    final ws = ref.read(dashboardProvider).layout.active.widgets;
    final from = ws.indexWhere((w) => w.kind.key == kind);
    if (from >= 0) _dash.reorder(from, toIndex);
  }

  @override
  Future<void> createDashboard(String name) async => _dash.addDashboard(name);
  @override
  Future<void> switchDashboard(String id) async => _dash.select(id);
  @override
  Future<void> renameDashboard(String name) async => _dash.renameActive(name);
  @override
  Future<void> deleteDashboard() async => _dash.deleteActive();
}

/// The real [AssistantMail] (#502): statements, renewal emails and waiting
/// receipts the app already keeps, through the providers the screens use.
/// Reads only what is stored; it never fetches mail itself.
class AppAssistantMail implements AssistantMail {
  AppAssistantMail(this.ref);
  final Ref ref;

  Future<T> _or<T>(Future<T> Function() f, T fallback) async {
    try {
      return await f();
    } on Object {
      return fallback;
    }
  }

  @override
  Future<MailBook> read() async {
    // Kept open while it is read: with no screen listening, renewals pause
    // when the count of waiting receipts lands, and the answer never came
    // (a question asked straight after opening the app, #718).
    final open = ref.container.listen(mailRenewalsProvider, (_, _) {});
    try {
      return await _read();
    } finally {
      open.close();
    }
  }

  Future<MailBook> _read() async {
    final (conns, statements, renewals, waiting) = await (
      _or(() => ref.read(emailConnectionsProvider.future), const []),
      _or(() => ref.read(statementsProvider.future), const []),
      _or(() => ref.read(mailRenewalsProvider.future), const <MailRenewal>[]),
      _or(() => ref.read(receiptsWaitingProvider.future), 0),
    ).wait;
    return MailBook(
      mailboxConnected: conns.any((c) => c.status == 'active'),
      statements: [for (final s in statements) ?statementFactOf(s)],
      renewals: renewals,
      receiptsWaiting: waiting,
    );
  }
}

final assistantMailProvider = Provider<AssistantMail>(
  (ref) => AppAssistantMail(ref),
);

final assistantServicesProvider = Provider<AssistantServices>(
  (ref) => AppAssistantServices(ref),
);

/// Builds what the tools and the rules can reach, as things are now. Asked
/// for by Ask Pulse and by the voice sheet, so both answer from the same
/// records. The argument opens a screen by its assistant name.
final assistantEnvProvider =
    Provider<AssistantEnv Function(void Function(String screen) navigate)>(
      (ref) =>
          (navigate) => AssistantEnv(
            repo: ref.read(repositoryProvider),
            learned: ref.read(learnedTemplatesProvider),
            registry: defaultParserRegistry,
            navigate: navigate,
            services: ref.read(assistantServicesProvider),
            memory: ref.read(aiMemoryProvider),
            mail: ref.read(assistantMailProvider),
            // Totals in the home currency; cars, deposits, bonds and policies
            // for "when does my FD mature?" (#584).
            money: ref.read(homeMoneyProvider),
            wealth: ref.read(assistantWealthProvider),
            // The very number Home and Budget show (#724).
            safe: () => ref.read(safeToSpendProvider.future),
          ),
    );

/// Who may use the assistant, and why not when they cannot.
enum AssistantAccess {
  ready,

  /// No paid plan: [freeAskQuestions] answers from the rules, then the paid
  /// page (#730).
  needsPlus,

  /// Off by the switch, a weak phone, or the model is not downloaded yet.
  /// Everyday questions are answered by the rules meanwhile.
  needsModel,
}

final assistantAccessProvider = Provider<AssistantAccess>((ref) {
  if (!ref.watch(canUseProvider(PlusFeature.assistant))) {
    return AssistantAccess.needsPlus;
  }
  if (!ref.watch(aiAllowedProvider)) return AssistantAccess.needsModel;
  return AssistantAccess.ready;
});

/// One line in the conversation.
@immutable
class ChatLine {
  const ChatLine.me(this.text)
    : mine = true,
      proposals = const [],
      card = null,
      checks = const [],
      elapsed = null,
      connectMail = false;
  const ChatLine.bot(
    this.text, [
    this.proposals = const [],
    this.card,
    this.checks = const [],
    this.elapsed,
  ]) : mine = false,
       connectMail = false;

  /// A bot line that also offers "Add your email to check statements"
  /// (#502).
  const ChatLine.botWithMail(
    this.text, {
    this.proposals = const [],
    this.card,
    this.checks = const [],
    this.elapsed,
    this.connectMail = false,
  }) : mine = false;
  final bool mine;
  final String text;
  final List<ProposedChange> proposals;

  /// Structured table/card answer, when rules built one.
  final AnswerCard? card;

  /// Real steps that ran for this answer, in order (never invented).
  final List<String> checks;
  final Duration? elapsed;

  /// Show the connect-email card under this answer.
  final bool connectMail;
}

@immutable
class AssistantChat {
  const AssistantChat({
    this.lines = const [],
    this.busy = false,
    this.pending = const [],
    this.step,
    this.stepsDone = const [],
    this.history = const [],
  });
  final List<ChatLine> lines;
  final bool busy;

  /// What it is doing right now ("Looking at your payments"), while busy.
  final String? step;

  /// Steps already finished this turn, for the live checklist.
  final List<String> stepsDone;

  /// Past chats on this phone, newest first.
  final List<AskChatRecord> history;

  /// Changes proposed and not yet confirmed or dropped.
  final List<ProposedChange> pending;
}

class AssistantChatController extends Notifier<AssistantChat> {
  /// Set by the sheet: opens a screen by route.
  void Function(String route)? navigator;

  AskHistory get _history => AskHistory(ref.read(kvStoreProvider));

  @override
  AssistantChat build() {
    // The demo's sample money must not stay on screen as the person's own.
    final session = ref.read(sessionProvider);
    var demo = session.demo;
    void onSession() {
      if (demo && !session.demo) {
        _turn++;
        _chatId = null;
        state = AssistantChat(history: state.history);
      }
      demo = session.demo;
    }

    session.addListener(onSession);
    ref.onDispose(() => session.removeListener(onSession));
    Future.microtask(() async {
      final history = await _history.all();
      if (ref.mounted && history.isNotEmpty) {
        state = AssistantChat(
          lines: state.lines,
          busy: state.busy,
          pending: state.pending,
          history: history,
        );
      }
    });
    return const AssistantChat();
  }

  Assistant _assistant() => Assistant(
    model: ref.read(aiLocalModelProvider),
    rulesOnly: ref.read(assistantAccessProvider) != AssistantAccess.ready,
    env: ref.read(assistantEnvProvider)((r) => navigator?.call(r)),
  );

  int _turn = 0;

  /// Stop waiting for the current answer. The local work may finish in the
  /// background, but its result is dropped, never shown late.
  void cancelAsk() {
    if (!state.busy) return;
    _turn++;
    state = AssistantChat(
      lines: [...state.lines, const ChatLine.bot('Stopped. Nothing changed.')],
      history: state.history,
    );
  }

  Future<void> send(String text) async {
    final t = text.trim();
    if (t.isEmpty || state.busy) return;
    // A free question, unless it is about the demo's sample money.
    final free =
        ref.read(assistantAccessProvider) == AssistantAccess.needsPlus &&
        !ref.read(sessionProvider).demo;
    if (free && ref.read(freeAsksLeftProvider) == 0) return;
    final turnId = ++_turn;
    final sw = Stopwatch()..start();
    final done = <String>[];
    String? current;
    state = AssistantChat(
      lines: [...state.lines, ChatLine.me(t)],
      busy: true,
      pending: const [],
      history: state.history,
    );
    AssistantTurn turn;
    try {
      turn = await _assistant().ask(
        t,
        // The app's clock, so answers count days from the same "today" the
        // screens use (Wealth, Upcoming, the start screen) (#584).
        now: AppClock.now(),
        onStep: (s) {
          if (!ref.mounted || !state.busy || turnId != _turn) return;
          if (current != null && current != s && !done.contains(current)) {
            done.add(current!);
          }
          current = s;
          state = AssistantChat(
            lines: state.lines,
            busy: true,
            pending: state.pending,
            history: state.history,
            step: s,
            stepsDone: List.of(done),
          );
        },
      );
    } on Object catch (e) {
      debugPrint('assistant failed: $e');
      turn = const AssistantTurn(
        'Something went wrong. Try again.',
        [],
        useful: false,
      );
    }
    sw.stop();
    if (!ref.mounted || turnId != _turn) return;
    if (current != null && !done.contains(current)) done.add(current!);
    if (free && turn.useful) {
      await ref.read(askTrialProvider.notifier).count();
      if (!ref.mounted || turnId != _turn) return;
    }
    state = AssistantChat(
      lines: [
        ...state.lines,
        ChatLine.botWithMail(
          turn.say,
          proposals: turn.proposals,
          card: turn.card,
          checks: done,
          elapsed: sw.elapsed,
          connectMail: turn.connectMail,
        ),
      ],
      pending: turn.proposals,
      history: state.history,
    );
    await _persist();
  }

  /// The id of the chat on screen in history, once it has been saved.
  String? _chatId;

  /// The chat on screen was deleted from history: "New chat" must not
  /// quietly save it back.
  bool _dropped = false;

  /// Saves the chat on screen to on-device history after each answer, so
  /// it survives the app closing and "Pick up where you left off" always
  /// has the latest (#500). Kept 12 months after it was last used.
  Future<void> _persist() async {
    if (!state.lines.any((l) => l.mine)) return;
    // Sample money does not belong in the person's saved chats.
    if (ref.read(sessionProvider).demo) return;
    _dropped = false;
    final now = DateTime.now();
    final id = _chatId ??= '${now.microsecondsSinceEpoch}';
    final history = await _history.put(
      AskChatRecord(
        id: id,
        at: now,
        lines: [for (final l in state.lines) (l.mine, l.text)],
      ),
    );
    if (!ref.mounted) return;
    state = AssistantChat(
      lines: state.lines,
      busy: state.busy,
      pending: state.pending,
      step: state.step,
      stepsDone: state.stepsDone,
      history: history,
    );
  }

  /// The person said yes: apply what was proposed, in order.
  Future<void> confirm() async {
    final todo = state.pending;
    if (todo.isEmpty || state.busy) return;
    state = AssistantChat(
      lines: state.lines,
      busy: true,
      pending: todo,
      history: state.history,
    );
    String msg;
    try {
      final n = await _assistant().apply(todo);
      msg = n == 1 ? 'Done.' : 'Done, $n changes made.';
    } on ToolError catch (e) {
      msg = 'Stopped: ${e.message}';
    } on Object catch (e) {
      debugPrint('assistant apply failed: $e');
      msg = 'That did not work, so I stopped. Nothing after it was changed.';
    }
    if (!ref.mounted) return;
    _refreshScreens();
    state = AssistantChat(
      lines: [...state.lines, ChatLine.bot(msg)],
      history: state.history,
    );
    await _persist();
  }

  void cancel() {
    if (state.pending.isEmpty) return;
    state = AssistantChat(
      lines: [...state.lines, const ChatLine.bot('Okay, nothing changed.')],
      history: state.history,
    );
  }

  /// Start a new chat, keeping the current one in on-device history.
  Future<void> clear() async {
    var history = state.history;
    if (state.lines.any((l) => l.mine) &&
        !_dropped &&
        !ref.read(sessionProvider).demo) {
      history = await _history.put(
        AskChatRecord(
          id: _chatId ?? '${DateTime.now().microsecondsSinceEpoch}',
          at: DateTime.now(),
          lines: [for (final l in state.lines) (l.mine, l.text)],
        ),
      );
    }
    _chatId = null;
    _dropped = false;
    if (ref.mounted) state = AssistantChat(history: history);
  }

  void restore(AskChatRecord chat) {
    if (state.busy) return;
    _chatId = chat.id;
    _dropped = false;
    state = AssistantChat(
      lines: [
        for (final (mine, text) in chat.lines)
          mine ? ChatLine.me(text) : ChatLine.bot(text),
      ],
      history: state.history,
    );
  }

  Future<void> deleteHistory(String id) async {
    // Deleting the chat on screen: it is not saved again unless it goes on.
    if (id == _chatId) {
      _chatId = null;
      _dropped = true;
    }
    final history = await _history.delete(id);
    if (ref.mounted) {
      state = AssistantChat(
        lines: state.lines,
        busy: state.busy,
        pending: state.pending,
        history: history,
      );
    }
  }

  void _refreshScreens() {
    ref
      ..invalidate(netWorthProvider)
      ..invalidate(myCardsProvider)
      ..invalidate(statementsProvider)
      ..invalidate(splitGroupsProvider)
      ..invalidate(subRadarProvider);
    invalidateLedgerIn(ref.container);
  }
}

final assistantChatProvider =
    NotifierProvider<AssistantChatController, AssistantChat>(
      AssistantChatController.new,
    );
