import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/assistant_catalog.dart';
import 'package:pulse/core/ai/assistant_routes.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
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
  ),
);
final opened = <String>[];

void main() {
  late MockPulseRepository repo;
  late LearnedTemplateStore store;
  setUp(() {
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
