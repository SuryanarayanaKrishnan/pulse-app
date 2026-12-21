import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_catalog.dart';
import 'package:pulse/core/ai/assistant_routes.dart';
import 'package:pulse/core/ai/assistant_services.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/engine/benefits_wallet.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/source/payment_source.dart' show SourceBook;
import 'package:pulse/data/mock_repository.dart';

Assistant build(
  FakeLocalModel m,
  MockPulseRepository repo,
  LearnedTemplateStore store,
) => Assistant(
  model: m,
  env: AssistantEnv(
    repo: repo,
    learned: store,
    registry: ParserRegistry(fallback: GenericParser()),
    navigate: (r) => opened.add(r),
    services: fakeServices,
    memory: AiMemory(MemoryKvStore()),
  ),
);
final opened = <String>[];
var fakeServices = FakeServices();

List<String> turnSummaries(AssistantTurn t) => [
  for (final p in t.proposals) p.summary,
];

void main() {
  late MockPulseRepository repo;
  late LearnedTemplateStore store;
  setUp(() {
    fakeServices = FakeServices();
    repo = MockPulseRepository(latency: Duration.zero);
    store = LearnedTemplateStore(MemoryKvStore());
  });

  test('move to a brand new category: proposals only, nothing changes until confirmed', () async {
    final tx = (await repo.transactions()).first;
    final m = FakeLocalModel([
      '{"tool":"create_category","args":{"name":"Pets"}}',
      '{"tool":"move_transaction","args":{"transaction_id":"${tx.id}","category":"Pets"}}',
      '{"say":"ok"}',
    ]);
    final a = build(m, repo, store);
    final turn = await a.ask('move the first one to a new Pets column');
    expect(turn.proposals.length, 2);
    expect(turn.proposals[0].summary, contains('Pets'));
    expect(turn.proposals[1].summary, contains(tx.merchant));
    // Nothing applied yet.
    expect((await repo.categories()).any((c) => c.label == 'Pets'), isFalse);
    expect((await repo.transactions()).first.category.label, tx.category.label);

    expect(await a.apply(turn.proposals), 2);
    expect((await repo.categories()).any((c) => c.label == 'Pets'), isTrue);
    final after = (await repo.transactions()).firstWhere((t) => t.id == tx.id);
    expect(after.category.label, 'Pets');
  });

  test('unknown tool, bad id and missing category are refused', () async {
    final m = FakeLocalModel([
      '{"tool":"delete_everything","args":{}}',
      '{"tool":"move_transaction","args":{"transaction_id":"nope","category":"Food"}}',
      '{"say":"sorry"}',
    ]);
    final turn = await build(m, repo, store).ask('x');
    expect(turn.proposals, isEmpty);
    expect(m.prompts.last, contains('unknown tool'));
    expect(m.prompts.last, contains('no such transaction'));
  });

  test('moving to a category that does not exist and was not proposed is refused', () async {
    final tx = (await repo.transactions()).first;
    final m = FakeLocalModel([
      '{"tool":"move_transaction","args":{"transaction_id":"${tx.id}","category":"Zzz"}}',
      '{"say":"done"}',
    ]);
    final turn = await build(m, repo, store).ask('x');
    expect(turn.proposals, isEmpty);
  });

  test('read tools run immediately and feed the model', () async {
    final m = FakeLocalModel([
      '{"tool":"list_categories","args":{}}',
      '{"say":"You have categories."}',
    ]);
    final turn = await build(m, repo, store).ask('what categories');
    expect(turn.say, 'You have categories.');
    expect(m.prompts.last, contains('list_categories ->'));
  });

  test('teach_sms_format needs the values in the text, then learns on confirm', () async {
    const sms =
        'Dear customer, your Zeta Bank card ending 4821 has been used to settle 1,250.75 QAR with BLUE FALCON CAFE on 12-NOV-2026. Bal 9,000.00 QAR.';
    const good =
        '{"tool":"teach_sms_format","args":{"text":"$sms","amount":"1250.75","currency":"QAR","direction":"debit","merchant":"BLUE FALCON CAFE","last4":"4821"}}';
    final bad = good.replaceFirst('1250.75', '5.00');
    final m = FakeLocalModel([bad, good, '{"say":"ok"}']);
    final a = build(m, repo, store);
    final turn = await a.ask('teach this');
    expect(turn.proposals.length, 1);
    expect(await store.load(), isEmpty); // not until confirmed
    await a.apply(turn.proposals);
    expect((await store.load()).length, 1);
  });

  test('garbage model output never throws', () async {
    final turn = await build(FakeLocalModel(['blah']), repo, store).ask('x');
    expect(turn.proposals, isEmpty);
    final t2 = await build(
      FakeLocalModel(),
      repo,
      store,
    ).ask('x'); // generate throws
    expect(t2.proposals, isEmpty);
  });

  test('every screen the assistant may open has a route', () {
    for (final s in assistantScreens) {
      expect(routeForScreen(s), isNotNull, reason: s);
    }
    expect(routeForScreen('nowhere'), isNull);
  });

  test(
    'coverage spans transactions, categories, budget, cards, splits, assets',
    () {
      final g = toolCoverage();
      for (final k in [
        'transactions',
        'categories',
        'budget',
        'cards',
        'splits',
        'wealth',
      ]) {
        expect(
          g.keys.any((x) => x.toLowerCase().contains(k.substring(0, 4))),
          isTrue,
          reason: k,
        );
      }
      // Every change tool asks first.
      expect(assistantTools.where((t) => t.changes).length, greaterThan(15));
    },
  );

  Future<AssistantTurn> run(List<String> replies) =>
      build(FakeLocalModel([...replies, '{"say":"ok"}']), repo, store).ask('x');

  test('subscriptions, investing, reminders and Home widgets: ask first', () async {
    final t = await run([
      '{"tool":"set_subscription","args":{"name":"netflix","status":"ignored"}}',
      '{"tool":"add_invest_rule","args":{"symbol":"voo","amount":200,"day":5}}',
      '{"tool":"update_invest_rule","args":{"plan":"VOO","amount":250,"active":false}}',
      '{"tool":"confirm_buy","args":{"buy":"VOO","price":500}}',
      '{"tool":"remind_buy_tomorrow","args":{"buy":"o1"}}',
      '{"tool":"add_home_widget","args":{"widget":"Total worth"}}',
    ]);
    expect(turnSummaries(t), hasLength(6));
    expect(fakeServices.log, isEmpty);
    final a = build(FakeLocalModel(), repo, store);
    await a.apply(t.proposals);
    expect(fakeServices.log, [
      'sub netflix ignored',
      'addrule VOO 20000 USD monthly 5',
      'updrule r1 25000 null null false',
      'buy o1 500.0',
      'remind o1',
      'wadd net_worth',
    ]);
  });

  test('bad names and values are refused with a reason', () async {
    final m = FakeLocalModel([
      '{"tool":"set_subscription","args":{"name":"zzz","status":"ignored"}}',
      '{"tool":"set_subscription","args":{"name":"netflix","status":"maybe"}}',
      '{"tool":"add_invest_rule","args":{"symbol":"VOO","amount":-5}}',
      '{"tool":"add_home_widget","args":{"widget":"sparkles"}}',
      '{"tool":"delete_dashboard","args":{}}',
      '{"say":"sorry"}',
    ]);
    final t = await build(m, repo, store).ask('x');
    expect(t.proposals, isEmpty);
    expect(m.prompts.last, contains('no subscription'));
    expect(m.prompts.last, contains('status must be'));
    expect(m.prompts.last, contains('above zero'));
    expect(m.prompts.last, contains('unknown widget'));
    expect(m.prompts.last, contains('keep at least one dashboard'));
  });

  test('read tools list subscriptions, plans, buys and widgets', () async {
    final m = FakeLocalModel([
      '{"tool":"list_subscriptions","args":{}}',
      '{"tool":"list_invest_rules","args":{}}',
      '{"tool":"list_pending_buys","args":{}}',
      '{"tool":"list_home_widgets","args":{}}',
      '{"say":"ok"}',
    ]);
    await build(m, repo, store).ask('x');
    final p = m.prompts.last;
    expect(p, contains('Netflix 55'));
    expect(p, contains('VOO 200 USD monthly on day 5'));
    expect(p, contains('id o1'));
    expect(p, contains('Everyday (showing)'));
  });

  test('change tools never touch data until applied', () async {
    final before = (await repo.transactions()).length;
    final tx = (await repo.transactions()).first;
    final m = FakeLocalModel([
      '{"tool":"delete_transaction","args":{"transaction_id":"${tx.id}"}}',
      '{"say":"ok"}',
    ]);
    final a = build(m, repo, store);
    final turn = await a.ask('delete it');
    expect(turn.proposals.length, 1);
    expect((await repo.transactions()).length, before);
    await a.apply(turn.proposals);
    expect((await repo.transactions()).length, before - 1);
  });
}

class FakeServices implements AssistantServices {
  @override
  Future<SourceBook> paymentSources() async => SourceBook();

  FakeServices({
    this.goals = const [],
    this.status = const [],
    this.benefitItems = const [],
  });
  final List<BenefitItem> benefitItems;

  @override
  Future<List<BenefitItem>> benefits() async => benefitItems;
  final log = <String>[];
  final List<GoalBrief> goals;
  final List<GoalStatusLine> status;

  @override
  Future<List<GoalStatusLine>> goalStatus() async => status;

  @override
  Future<List<GoalBrief>> savingGoals() async => goals;

  var subs = [
    const SubLine(
      key: 'netflix',
      merchant: 'Netflix',
      cadence: 'monthly',
      amountMinor: 5500,
      nextOn: '2026-12-10',
      flags: ['priceRise'],
    ),
  ];
  var rules = [
    const InvestRuleLine(
      id: 'r1',
      symbol: 'VOO',
      amountMinor: 20000,
      currency: 'USD',
      frequency: 'monthly',
      day: 5,
      active: true,
    ),
  ];
  var buys = [
    const PendingBuyLine(
      id: 'o1',
      symbol: 'VOO',
      amountMinor: 20000,
      currency: 'USD',
      due: '2026-12-05',
    ),
  ];
  var dash = [
    const DashboardLine(
      id: 'everyday',
      name: 'Everyday',
      active: true,
      widgets: ['safe_to_spend:regular'],
    ),
  ];

  @override
  Future<List<SubLine>> subscriptions() async => subs;
  @override
  Future<void> setSubscription(String key, String merchant, String? c) async =>
      log.add('sub $key $c');
  @override
  Future<List<InvestRuleLine>> investRules() async => rules;
  @override
  Future<void> addInvestRule({
    required String symbol,
    required int amountMinor,
    required String currency,
    required String frequency,
    required int day,
  }) async => log.add('addrule $symbol $amountMinor $currency $frequency $day');
  @override
  Future<void> updateInvestRule(
    String id, {
    int? amountMinor,
    int? day,
    String? frequency,
    bool? active,
  }) async => log.add('updrule $id $amountMinor $day $frequency $active');
  @override
  Future<void> deleteInvestRule(String id) async => log.add('delrule $id');
  @override
  Future<List<PendingBuyLine>> pendingBuys() async => buys;
  @override
  Future<bool> confirmBuy(String id, {double? price}) async {
    log.add('buy $id $price');
    return true;
  }

  @override
  Future<void> skipBuy(String id) async => log.add('skip $id');
  @override
  Future<void> remindBuyTomorrow(String id) async => log.add('remind $id');
  @override
  Future<List<DashboardLine>> dashboards() async => dash;
  @override
  Future<void> addHomeWidget(String k) async => log.add('wadd $k');
  @override
  Future<void> removeHomeWidget(String k) async => log.add('wrem $k');
  @override
  Future<void> resizeHomeWidget(String k, {required bool compact}) async =>
      log.add('wsize $k $compact');
  @override
  Future<void> moveHomeWidget(String k, int i) async => log.add('wmove $k $i');
  @override
  Future<void> createDashboard(String n) async => log.add('dnew $n');
  @override
  Future<void> switchDashboard(String id) async => log.add('dsw $id');
  @override
  Future<void> renameDashboard(String n) async => log.add('dren $n');
  @override
  Future<void> deleteDashboard() async => log.add('ddel');
}
