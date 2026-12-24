import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/backup_providers.dart';
import 'package:pulse/backup/backup_state.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/analytics/event_schema.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/engine/remittance.dart';
import 'package:pulse/core/engine/round_ups.dart';
import 'package:pulse/core/engine/salary_sorter.dart' show SalaryPlan;
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/privacy/app_lock.dart';
import 'package:pulse/core/vault/vault_models.dart';
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/household_service.dart' show JointData;
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/remittance_providers.dart';
import 'package:pulse/data/round_ups.dart';
import 'package:pulse/data/rules.dart';
import 'package:pulse/data/salary_sorter.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/assistant/quick_button.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/home/dashboard/dashboard_controller.dart';
import 'package:pulse/features/home/dashboard/dashboard_layout.dart';
import 'package:pulse/features/onboarding/setup_steps.dart' show setupVoiceKey;
import 'package:pulse/features/tour/intro/intro_marks.dart';
import 'package:pulse/features/tour/intro/intro_registry.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';
import 'package:pulse/household/household_providers.dart';

// Fakes: a fact only asks whether a list is empty, so one stand-in does.
class _Goal extends Fake implements GoalView {}

class _Statement extends Fake implements Statement {}

class _Remit extends Fake implements RemitEntry {}

class _Rule extends Fake implements AutomationRule {}

class _Group extends Fake implements SplitGroup {}

class _VaultEntry extends Fake implements VaultEntry {}

class _Nominee extends Fake implements Nominee {}

class _Mail extends Fake implements EmailConnection {}

class _Joint extends Fake implements JointData {}

class _Chat extends Fake implements AskChatRecord {}

class _Plan extends Fake implements SalaryPlan {}

Asset _asset(String id) =>
    Asset(id: id, name: 'Thing', kind: AssetKind.cash, value: 100);

class _AskChat extends AssistantChatController {
  _AskChat(this.value);
  final AssistantChat value;
  @override
  AssistantChat build() => value;
}

class _RoundUps extends RoundUpPrefsController {
  _RoundUps(this.on);
  final bool on;
  @override
  Future<RoundUpPrefs> build() async => RoundUpPrefs(enabled: on);
}

class _Plans extends SalaryPlansController {
  _Plans(this.value);
  final SalaryPlans value;
  @override
  Future<SalaryPlans> build() async => value;
}

class _Backup extends BackupStateNotifier {
  _Backup(this.value);
  final BackupState value;
  @override
  BackupState build() => value;
}

class _Dash extends DashboardController {
  _Dash(this.layout);
  final DashboardLayout layout;
  @override
  DashboardState build() => DashboardState(layout: layout);
}

class _Plus extends EntitlementController {
  _Plus(this.plan);
  final Plan plan;
  @override
  Entitlement build() => Entitlement(plan);
}

class _Lock extends AppLockController {
  _Lock() : super(MemoryKvStore(), const UnsupportedAuthenticator());
  bool on = false;
  @override
  bool get enabled => on;
  void flip(bool v) {
    on = v;
    notifyListeners();
  }
}

/// The person's data, all empty unless a test fills one in.
class _Data {
  List<GoalView> goals = [];
  bool roundUps = false;
  SalaryPlans plans = const SalaryPlans();
  List<Statement> statements = [];
  List<RemitEntry> remits = [];
  List<AutomationRule> rules = [];
  List<SplitGroup> groups = [];
  JointData? joint;
  List<VaultEntry> vault = [];
  List<Nominee> nominees = [];
  BackupState backup = const BackupState();
  DashboardLayout layout = DashboardLayout.defaults();
  List<EmailConnection> mail = [];
  List<Asset> assets = [];
  Plan plan = Plan.free;
  AssistantChat chat = const AssistantChat();
  final lock = _Lock();
  final marksKv = MemoryKvStore();
  final kv = MemoryKvStore();
  bool ownLedger = true;
}

ProviderContainer _container(_Data d) {
  final c = ProviderContainer(
    overrides: [
      introOwnLedgerProvider.overrideWithValue(d.ownLedger),
      introMarksKvProvider.overrideWithValue(d.marksKv),
      kvStoreProvider.overrideWithValue(d.kv),
      assistantChatProvider.overrideWith(() => _AskChat(d.chat)),
      goalsProvider.overrideWithValue(AsyncValue.data(d.goals)),
      roundUpPrefsProvider.overrideWith(() => _RoundUps(d.roundUps)),
      salaryPlansProvider.overrideWith(() => _Plans(d.plans)),
      statementsProvider.overrideWithValue(AsyncValue.data(d.statements)),
      remittancesProvider.overrideWithValue(AsyncValue.data(d.remits)),
      rulesProvider.overrideWithValue(AsyncValue.data(d.rules)),
      splitGroupsProvider.overrideWithValue(AsyncValue.data(d.groups)),
      jointDataProvider.overrideWithValue(AsyncValue.data(d.joint)),
      vaultEntriesProvider.overrideWithValue(AsyncValue.data(d.vault)),
      vaultNomineesProvider.overrideWithValue(AsyncValue.data(d.nominees)),
      backupStateProvider.overrideWith(() => _Backup(d.backup)),
      appLockProvider.overrideWithValue(d.lock),
      dashboardProvider.overrideWith(() => _Dash(d.layout)),
      emailConnectionsProvider.overrideWithValue(AsyncValue.data(d.mail)),
      assetsProvider.overrideWithValue(AsyncValue.data(d.assets)),
      entitlementProvider.overrideWith(() => _Plus(d.plan)),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// The facts once async providers have answered.
Future<Set<IntroFact>> _facts(_Data d) async {
  final c = _container(d);
  c.listen(introFactsProvider, (_, _) {});
  await Future<void>.delayed(const Duration(milliseconds: 20));
  return c.read(introFactsProvider);
}

void main() {
  setUp(() {
    quickButtonPersist = false;
    quickButtonState.value = const QuickButtonState();
  });
  tearDown(() => quickButtonState.value = const QuickButtonState());

  group('nothing known: nothing used', () {
    test('empty data gives no facts and no used intros', () async {
      final f = await _facts(_Data());
      expect(f, isEmpty);
      final c = _container(_Data());
      expect(c.read(introSignalsProvider).used, isEmpty);
    });
  });

  group('each fact from its own data', () {
    Future<void> only(IntroFact fact, void Function(_Data d) fill) async {
      final d = _Data();
      fill(d);
      expect(await _facts(d), {fact});
    }

    test('Ask: a saved chat', () async {
      await only(
        IntroFact.askedPulse,
        (d) => d.chat = AssistantChat(history: [_Chat()]),
      );
    });
    test('Ask: a question asked now, before it is saved', () async {
      await only(
        IntroFact.askedPulse,
        (d) => d.chat = const AssistantChat(lines: [ChatLine.me('hi')]),
      );
    });
    test('Ask: only Pulse\'s greeting is not a question', () async {
      final d = _Data()
        ..chat = const AssistantChat(lines: [ChatLine.bot('Hello')]);
      expect(await _facts(d), isEmpty);
    });
    test('goals', () async {
      await only(IntroFact.hasGoals, (d) => d.goals = [_Goal()]);
    });
    test('round-ups on (off is not)', () async {
      await only(IntroFact.roundUpsOn, (d) => d.roundUps = true);
    });
    test('a salary-day plan', () async {
      await only(
        IntroFact.hasSalaryPlan,
        (d) => d.plans = SalaryPlans(plans: {'2027-01': _Plan()}),
      );
    });
    test('a dismissed plan alone is not one', () async {
      final d = _Data()..plans = const SalaryPlans(dismissed: {'2027-01'});
      expect(await _facts(d), isEmpty);
    });
    test('statements', () async {
      await only(IntroFact.hasStatements, (d) => d.statements = [_Statement()]);
    });
    test('remittances', () async {
      await only(IntroFact.hasRemittances, (d) => d.remits = [_Remit()]);
    });
    test('auto-sort rules', () async {
      await only(IntroFact.hasRules, (d) => d.rules = [_Rule()]);
    });
    test('split groups', () async {
      await only(IntroFact.hasSplitGroups, (d) => d.groups = [_Group()]);
    });
    test('a household', () async {
      await only(IntroFact.inHousehold, (d) => d.joint = _Joint());
    });
    test('vault: an entry, or someone trusted', () async {
      await only(IntroFact.vaultSetUp, (d) => d.vault = [_VaultEntry()]);
      await only(IntroFact.vaultSetUp, (d) => d.nominees = [_Nominee()]);
    });
    test('a finished backup (set up but never run is not)', () async {
      await only(
        IntroFact.backedUp,
        (d) => d.backup = BackupState(lastSuccess: DateTime.utc(2027)),
      );
    });
    test('app lock, and turning it on later', () async {
      final d = _Data();
      final c = _container(d);
      c.listen(introFactsProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(introFactsProvider), isEmpty);
      d.lock.flip(true);
      expect(c.read(introFactsProvider), {IntroFact.appLockOn});
    });
    test('Home tiles of their own', () async {
      final own = DashboardLayout.defaults().removeWidget(
        DashboardLayout.defaults().active.widgets.last.kind,
      );
      await only(IntroFact.homeTilesChanged, (d) => d.layout = own);
    });
    test('the default Home, and the earlier calm one, are not their own', () {
      expect(homeTilesAreOwn(DashboardLayout.defaults()), isFalse);
      expect(
        homeTilesAreOwn(DashboardLayout.defaults().calmed()),
        isFalse,
        reason: 'the calm Home came from Pulse, not from an edit',
      );
      expect(
        homeTilesAreOwn(
          DashboardLayout.defaults().addDashboard('Trip', id: 'd1'),
        ),
        isTrue,
      );
    });
    test('a shortcut picked by hand, followed as it changes', () async {
      final d = _Data();
      final c = _container(d);
      c.listen(introFactsProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(introFactsProvider), isEmpty);
      quickButtonState.value = const QuickButtonState(
        shortcut: QuickShortcut.ask,
        explicit: true,
      );
      expect(c.read(introFactsProvider), {IntroFact.shortcutChosen});
    });
    test('the default shortcut is not a choice', () async {
      quickButtonState.value = const QuickButtonState(
        shortcut: QuickShortcut.scan,
      );
      expect(await _facts(_Data()), isEmpty);
    });
    test('an email connection', () async {
      await only(IntroFact.emailConnected, (d) => d.mail = [_Mail()]);
    });
    test(
      'assets they added; account, card and pay-later ones are not',
      () async {
        final d = _Data()
          ..assets = [
            _asset('account:a1'),
            _asset('card:c1'),
            _asset('bnpl:p1'),
          ];
        expect(await _facts(d), isEmpty);
        await only(
          IntroFact.hasAssets,
          (d) => d.assets = [_asset('account:a1'), _asset('jewel:j1')],
        );
      },
    );
    test('Pulse Plus', () async {
      await only(IntroFact.plus, (d) => d.plan = Plan.plus);
    });
  });

  group('marks', () {
    test('a mark is kept and read back on the next start', () async {
      final d = _Data();
      var c = _container(d);
      await c.read(introMarksProvider.notifier).ready;
      await c.read(introMarksProvider.notifier).mark(IntroFact.openedCombos);
      expect(c.read(introMarksProvider), {IntroFact.openedCombos});
      expect(
        d.marksKv.data[IntroMarksController.keyOf(IntroFact.openedCombos)],
        isNotNull,
      );
      c.dispose();

      c = _container(d);
      await c.read(introMarksProvider.notifier).ready;
      expect(c.read(introMarksProvider), {IntroFact.openedCombos});
    });

    test('every marked fact reaches the facts', () async {
      for (final f in IntroFact.values.where((f) => f.marked)) {
        final d = _Data();
        d.marksKv.data[IntroMarksController.keyOf(f)] = '1';
        expect(await _facts(d), {f}, reason: f.name);
      }
    });

    test('a voice payment from an older build counts', () async {
      final d = _Data();
      d.kv.data[setupVoiceKey] = '1';
      expect(await _facts(d), {IntroFact.savedByVoice});
    });

    test('marking twice writes once', () async {
      final d = _Data();
      final c = _container(d);
      final m = c.read(introMarksProvider.notifier);
      await m.ready;
      await m.mark(IntroFact.openedWhy);
      final first =
          d.marksKv.data[IntroMarksController.keyOf(IntroFact.openedWhy)];
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await m.mark(IntroFact.openedWhy);
      expect(
        d.marksKv.data[IntroMarksController.keyOf(IntroFact.openedWhy)],
        first,
      );
    });

    test('unreadable storage: no marks, no error', () async {
      final c = ProviderContainer(
        overrides: [
          introMarksKvProvider.overrideWithValue(_BrokenKv()),
          kvStoreProvider.overrideWithValue(_BrokenKv()),
        ],
      );
      addTearDown(c.dispose);
      final m = c.read(introMarksProvider.notifier);
      await m.ready;
      expect(c.read(introMarksProvider), isEmpty);
      await m.mark(IntroFact.openedSearch);
      expect(c.read(introMarksProvider), {IntroFact.openedSearch});
    });

    test('only facts that leave no data are marked', () {
      expect(
        {for (final f in IntroFact.values.where((f) => f.marked)) f},
        {
          IntroFact.askedPulse,
          IntroFact.savedByVoice,
          IntroFact.scannedReceipt,
          IntroFact.openedCombos,
          IntroFact.openedOffers,
          IntroFact.openedCredit,
          IntroFact.openedSearch,
          IntroFact.openedWhy,
        },
      );
      final keys = [for (final f in IntroFact.values) f.key];
      expect(keys.toSet().length, keys.length, reason: 'keys are unique');
    });
  });

  group('used intros', () {
    test('each rule: its fact marks its intro used, and nothing else', () {
      for (final e in introUsedWhen.entries) {
        for (final f in e.value) {
          final used = introsUsedBy({f});
          expect(used, contains(e.key), reason: '${f.name} -> ${e.key}');
          for (final other in used) {
            expect(introUsedWhen[other], contains(f));
          }
        }
      }
    });

    test('the Ask card stops once Ask is used, from the sheet too', () {
      expect(introsUsedBy({IntroFact.askedPulse}), {'card_ask_pulse'});
    });

    test('goals do not count as round-ups', () {
      expect(introsUsedBy({IntroFact.hasGoals}), {'card_goals'});
      expect(introsUsedBy({IntroFact.roundUpsOn}), {'card_roundups'});
    });

    test('the Combos pane counts for the combos card', () {
      expect(introsUsedBy({IntroFact.openedCombos}), {'card_combos'});
    });

    test('every rule names a known intro id', () {
      for (final id in introUsedWhen.keys) {
        expect(AnalyticsSchema.introIds, contains(id), reason: id);
      }
      // Registered intros, when there are any, are a subset of those ids.
      for (final i in introRegistry) {
        expect(AnalyticsSchema.introIds, contains(i.id));
      }
    });

    test('the provider passes used intros to the scheduler', () async {
      final d = _Data()
        ..goals = [_Goal()]
        ..backup = BackupState(lastSuccess: DateTime.utc(2027));
      final c = _container(d);
      c.listen(introSignalsProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final s = c.read(introSignalsProvider);
      expect(s.used, {'card_goals', 'card_backup'});
      // The Home cards' own rules come along (#663): someone with a goal
      // is not offered the Goals card.
      expect(s.isRelevant('card_goals'), isFalse);
      expect(s.isRelevant('card_reports'), isTrue);
      expect(s.moments, isEmpty);
    });
  });

  group('own ledger only', () {
    test('demo or sample data: no facts, even with data and marks', () async {
      final d = _Data()
        ..ownLedger = false
        ..goals = [_Goal()];
      d.marksKv.data[IntroMarksController.keyOf(IntroFact.openedWhy)] = '1';
      expect(await _facts(d), isEmpty);
    });

    test('no database: not the person\'s ledger', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(introOwnLedgerProvider), isFalse);
    });

    test('a database: theirs once they leave the demo, not when back', () {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final session = SessionController(demo: true);
      final c = ProviderContainer(
        overrides: [
          localDatabaseProvider.overrideWithValue(db),
          sessionProvider.overrideWithValue(session),
        ],
      );
      addTearDown(c.dispose);
      c.listen(introOwnLedgerProvider, (_, _) {});
      expect(c.read(introOwnLedgerProvider), isFalse);
      session.leaveDemo();
      expect(c.read(introOwnLedgerProvider), isTrue);
      session.backToDemo();
      expect(c.read(introOwnLedgerProvider), isFalse);
    });

    test('the demo household\'s database is not theirs', () {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      DemoGate.db = db;
      addTearDown(() => DemoGate.db = null);
      final c = ProviderContainer(
        overrides: [localDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
      expect(c.read(introOwnLedgerProvider), isFalse);
    });
  });
}

class _BrokenKv implements KvStore {
  @override
  Future<String?> read(String key) => Future.error(StateError('no storage'));
  @override
  Future<void> write(String key, String value) =>
      Future.error(StateError('no storage'));
  @override
  Future<void> remove(String key) => Future.error(StateError('no storage'));
}
