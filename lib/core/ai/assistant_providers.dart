import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/investing_service.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../../features/home/dashboard/dashboard_controller.dart';
import '../../features/home/dashboard/dashboard_layout.dart';
import '../engine/investing.dart';
import '../engine/recurring_plan.dart';
import '../engine/sms_parser.dart';
import '../entitlement/entitlement.dart';
import 'ai_providers.dart';
import 'ai_review_providers.dart';
import 'assistant_services.dart';
import 'assistant_tools.dart';

/// The real [AssistantServices]: reads and writes through the same providers
/// and services the screens use, so a change shows up everywhere at once.
class AppAssistantServices implements AssistantServices {
  AppAssistantServices(this.ref);
  final Ref ref;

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

final assistantServicesProvider = Provider<AssistantServices>(
  (ref) => AppAssistantServices(ref),
);

/// Who may use the assistant, and why not when they cannot.
enum AssistantAccess {
  ready,

  /// Plus feature; billing is the beta stand-in for now.
  needsPlus,

  /// Off by the switch, a weak phone, or the model is not downloaded yet.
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
  const ChatLine.me(this.text) : mine = true, proposals = const [];
  const ChatLine.bot(this.text, [this.proposals = const []]) : mine = false;
  final bool mine;
  final String text;
  final List<ProposedChange> proposals;
}

@immutable
class AssistantChat {
  const AssistantChat({
    this.lines = const [],
    this.busy = false,
    this.pending = const [],
    this.step,
  });
  final List<ChatLine> lines;
  final bool busy;

  /// What it is doing right now ("Looking at your payments"), while busy.
  final String? step;

  /// Changes proposed and not yet confirmed or dropped.
  final List<ProposedChange> pending;
}

class AssistantChatController extends Notifier<AssistantChat> {
  /// Set by the sheet: opens a screen by route.
  void Function(String route)? navigator;

  @override
  AssistantChat build() => const AssistantChat();

  Assistant _assistant() => Assistant(
    model: ref.read(aiLocalModelProvider),
    env: AssistantEnv(
      repo: ref.read(repositoryProvider),
      learned: ref.read(learnedTemplatesProvider),
      registry: defaultParserRegistry,
      navigate: (r) => navigator?.call(r),
      services: ref.read(assistantServicesProvider),
      memory: ref.read(aiMemoryProvider),
    ),
  );

  Future<void> send(String text) async {
    final t = text.trim();
    if (t.isEmpty || state.busy) return;
    state = AssistantChat(
      lines: [...state.lines, ChatLine.me(t)],
      busy: true,
      pending: const [],
    );
    AssistantTurn turn;
    try {
      turn = await _assistant().ask(
        t,
        onStep: (s) {
          if (!ref.mounted || !state.busy) return;
          state = AssistantChat(
            lines: state.lines,
            busy: true,
            pending: state.pending,
            step: s,
          );
        },
      );
    } on Object catch (e) {
      debugPrint('assistant failed: $e');
      turn = const AssistantTurn('Something went wrong. Try again.', []);
    }
    if (!ref.mounted) return;
    state = AssistantChat(
      lines: [...state.lines, ChatLine.bot(turn.say, turn.proposals)],
      pending: turn.proposals,
    );
  }

  /// The person said yes: apply what was proposed, in order.
  Future<void> confirm() async {
    final todo = state.pending;
    if (todo.isEmpty || state.busy) return;
    state = AssistantChat(lines: state.lines, busy: true, pending: todo);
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
    state = AssistantChat(lines: [...state.lines, ChatLine.bot(msg)]);
  }

  void cancel() {
    if (state.pending.isEmpty) return;
    state = AssistantChat(
      lines: [...state.lines, const ChatLine.bot('Okay, nothing changed.')],
    );
  }

  void clear() => state = const AssistantChat();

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
