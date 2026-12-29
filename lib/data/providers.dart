import 'dart:math' as math;

import '../core/engine/wealth_readers.dart';
import '../core/engine/unread_message.dart';
import '../core/ai/ai_providers.dart';
import '../core/engine/dates.dart' show CalDate, toDubaiDate;
import '../core/engine/pay_cycle.dart';
import '../core/utils/app_clock.dart';
import '../capture/kv_store.dart';
import '../capture/providers.dart' show kvStoreProvider;
import 'home_currency_providers.dart'
    show HomeCurrencyController, homeCurrencyProvider;
import '../core/packs/content_packs.dart';
import '../core/engine/freshness.dart';
import '../core/packs/card_news.dart';
import '../core/packs/tips.dart';
import '../core/remote_config/remote_config.dart';
import '../core/engine/receipts/receipt_inbox.dart' show HeldReceipt;
import '../core/engine/receipts/receipt_source.dart';
import 'local/gmail_receipt_source.dart';
import '../features/splits/auto_settle.dart';
import 'digit_suggestion.dart';
import 'local/receipt_service.dart';

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../core/env/env.dart';
import '../core/network/api_client.dart';
import 'api/api_pulse_repository.dart';
import '../core/engine/prices.dart';
import 'card_ranking.dart';
import '../core/analytics/analytics.dart';
import '../core/learning/learning_controller.dart';
import 'demo_wealth.dart';
import '../core/engine/budget_moves.dart';
import '../core/engine/flex_budget.dart' show BudgetGroup;
import 'budget_plan_service.dart';
import 'goal_models.dart';
import 'last_month_offer.dart' show lastMonthOfferProvider;
import 'local/budget_plan_store.dart';
import 'local/card_due_reminders.dart';
import 'goal_service.dart';
import 'local/goal_store.dart';
import 'local/attachments.dart';
import 'local/db_key.dart';
import 'local/encrypted_attachments.dart';
import 'local/protected_files.dart' show deleteTemporaryCopies;
import 'local/price_service.dart';
import 'local/live_prices.dart';
import 'local/cas_import_service.dart';
import '../core/engine/live_quote.dart';
import 'local/reminders.dart';
import '../core/engine/investing.dart' show InvestRule, RuleOccurrence;
import 'http_relay.dart';
import 'investing_service.dart';
import 'local/investing_store.dart';
import 'local/ocr_service.dart';
import 'local/wealth_store.dart';
import 'wealth_models.dart';
import 'wealth_service.dart';
import 'insights.dart';
import '../core/engine/month_review.dart' show MonthReview;
import 'local/card_value_report.dart';
import 'local/catalog_service.dart';
import 'local/database.dart';
import 'local/ingest_pipeline.dart';
import 'local/local_repository.dart';
import 'mock_repository.dart';
import 'models.dart';
import 'local/statement_ocr.dart';
import 'local/statement_service.dart';
import 'statement_password_store.dart';
import 'rules.dart';
import 'statements.dart';
import 'recurring_providers.dart'
    show
        netWorthHistoryProvider,
        recurringChoicesProvider,
        recurringSeriesProvider;
import '../core/engine/goals.dart' show GoalKind;
import '../core/engine/recurring.dart' show Series;
import '../core/engine/recurring_plan.dart' show RecChoice;
import '../core/vault/release.dart';
import '../core/vault/suggestions.dart';
import '../core/vault/vault_models.dart';
import 'local/vault_store.dart';
import 'local/insurance_store.dart';
import 'local/holding_store.dart';
import 'vault_service.dart';
import 'repository.dart';
import 'budget_import_service.dart';
import '../core/demo/demo_gate.dart';

/// Shared dio client (Supabase JWT interceptor). Overridden in tests.
/// Feature flags and params from the backend (bundled fallback, offline-safe).
/// `main` overrides this with the loaded instance.
final remoteConfigProvider = Provider<RemoteConfigService>((ref) {
  return RemoteConfigService(
    kv: SharedPrefsKvStore(),
    publicKeyB64: Env.configPublicKey,
  );
});

/// Server-delivered content packs (tips, walkthrough text, parser rules).
/// `main` overrides this with the loaded instance.
final contentPacksProvider = Provider<ContentPackService>((ref) {
  return ContentPackService(
    kv: SharedPrefsKvStore(),
    config: ref.watch(remoteConfigProvider),
  );
});

/// Tips and warnings from the Pulse team (the `tips` pack): the downloaded
/// copy when newer, else the bundled one.
final packTipsProvider = Provider.autoDispose<List<PackTip>>(
  (ref) => tipsFromPack(ref.watch(contentPacksProvider).pack('tips')),
);

/// Card news (the `card_news` pack): reviewed offer changes and bonuses,
/// and welcome offers about to end. Empty until the first download.
final cardNewsProvider = Provider.autoDispose<List<CardNewsItem>>(
  (ref) => cardNewsFromPack(
    ref.watch(contentPacksProvider).pack('card_news'),
    today: AppClock.now(),
  ),
);

/// What the weekly watcher last saw on each card's official pages (the
/// `source_status` pack): bundled copy or newer download.
final sourceStatusProvider = Provider.autoDispose<Map<String, SourceStatus>>(
  (ref) => sourceStatusFromPack(
    ref.watch(contentPacksProvider).pack('source_status'),
  ),
);

/// True when [flag] is on for this phone.
final featureFlagProvider = Provider.family<bool, String>(
  (ref, flag) => ref.watch(remoteConfigProvider).isOn(flag),
);

/// Sample data is for previews and tests. In a release build reaching any
/// sample fallback is a bug (the app would show made-up money as the person's
/// own), so fail loudly instead of quietly showing it. Guarded by
/// test/guard/release_guard_test.dart.
void requireSampleAllowed(String what) {
  if (!Env.sampleAllowed) {
    throw StateError('$what (sample data) reached in a release build');
  }
}

final dioProvider = Provider<Dio>((ref) => buildApiClient());

/// The encrypted on-device database. Opened in `main`; null in widget tests
/// and previews, which then run on demo data.
final localDatabaseProvider = Provider<PulseDatabase?>(
  (ref) => ref.watch(databaseHolderProvider),
);

/// Holds the open database so a restore can swap in the restored one without
/// restarting the app: everything that watches [localDatabaseProvider]
/// rebuilds on [DatabaseHolder.replace].
class DatabaseHolder extends Notifier<PulseDatabase?> {
  DatabaseHolder([this._initial, PulseDatabase? own]) : _own = own ?? _initial;
  final PulseDatabase? _initial;

  /// The person's own ledger, kept open while sample data is showing.
  PulseDatabase? _own;

  /// The person's own ledger whatever is showing (sample data, the demo
  /// household), or null when this build has none.
  PulseDatabase? get own => _own;
  @override
  PulseDatabase? build() => _initial;
  void replace(PulseDatabase db) {
    _own = db;
    state = db;
  }

  /// Runs the app on the built-in sample data (every store falls back to its
  /// demo version while there is no database). The ledger on disk is untouched.
  void useSample() => state = null;

  /// Runs the app on the demo household's in-memory ledger. The person's own
  /// ledger stays open and untouched underneath.
  void useDemo(PulseDatabase demo) => state = demo;

  /// Back to the person's own ledger. False when there is none to go back to.
  bool useOwn() {
    final own = _own;
    if (own == null) return false;
    state = own;
    return true;
  }
}

final databaseHolderProvider = NotifierProvider<DatabaseHolder, PulseDatabase?>(
  DatabaseHolder.new,
);

/// The card catalog (bundled, refreshed from the backend when configured).
final catalogServiceProvider = Provider<CatalogService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  return db == null
      ? null
      : CatalogService(db: db, dio: Env.useApi ? ref.watch(dioProvider) : null);
});

/// The on-device ingest pipeline every capture channel feeds.
/// True for the person's own ledger: not missing, not the demo household.
/// Anything that leaves the phone, reaches the OS (notifications, files,
/// photos) or takes in real payments needs this, not just a database.
bool _ownLedger(PulseDatabase? db) => db != null && !DemoGate.isDemo(db);

final ingestPipelineProvider = Provider<IngestPipeline?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (db == null) return null;
  final p = IngestPipeline(
    db,
    clock: AppClock.now,
    globalMap: ref.watch(globalMerchantMapProvider),
    memory: ref.read(merchantMemoryProvider),
    // What a capture with no currency of its own books in (#580).
    homeCurrency: () => ref.read(homeCurrencyProvider).code,
    // Only reached when the rules read nothing; a no-op unless the AI is on.
    aiFallback: (input) => ref
        .read(aiSmsFallbackProvider)
        .parse(
          input.rawText ?? '',
          sender: input.sender,
          institution: input.institution,
          receivedAt: input.receivedAt,
        ),
  );
  ref.onDispose(p.dispose);
  return p;
});

// ---- Wealth: prices, jewellery, documents, funds ---------------------------

/// Where jewellery, documents, funds and cached prices live: the encrypted
/// database, or memory (demo data, web, tests).
final wealthStoreProvider = Provider<WealthStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || db == null) {
    requireSampleAllowed('demoWealthStore');
    return demoWealthStore();
  }
  return LocalWealthStore(db);
});

final photoPickerProvider = Provider<PhotoPicker>(
  (ref) => kIsWeb || !_ownLedger(ref.watch(localDatabaseProvider))
      ? const NoPhotoPicker()
      : ImagePickerPhotoPicker(),
);

/// Wealth documents and jewellery photos: encrypted on the phone, in the
/// same private folder as the family vault's papers.
final attachmentStorageProvider = Provider<AttachmentStorage>(
  (ref) => kIsWeb || !_ownLedger(ref.watch(localDatabaseProvider))
      ? MemoryAttachmentStorage()
      : EncryptedAttachmentStorage(keys: SecureStorageKeyStore()),
);

/// The family vault's papers: photos and PDFs, encrypted on the phone.
final vaultAttachmentStorageProvider = Provider<AttachmentStorage>(
  (ref) => kIsWeb || !_ownLedger(ref.watch(localDatabaseProvider))
      ? MemoryAttachmentStorage()
      : EncryptedAttachmentStorage(keys: SecureStorageKeyStore()),
);

/// The content of an attachment as the person added it (decrypted in
/// memory), or null when the storage keeps nothing or the file is gone.
final attachmentBytesProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>(
      (ref, path) => ref.watch(attachmentStorageProvider).read(path),
    );

final remindersProvider = Provider<Reminders>(
  (ref) => kIsWeb || !_ownLedger(ref.watch(localDatabaseProvider))
      ? const NoopReminders()
      : LocalNotificationReminders(),
);

/// Notifications before each card's payment is due, with the amount that
/// avoids interest. Null with no on-device database.
final cardDueRemindersProvider = Provider<CardDueReminderService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (db == null || !_ownLedger(db)) return null;
  return CardDueReminderService(
    db: db,
    reminders: ref.watch(remindersProvider),
  );
});

/// Gold and FX prices: fetched from the shared snapshot when `API_BASE_URL`
/// is set, cached locally, with a bundled fallback.
final priceServiceProvider = Provider<PriceService>(
  (ref) => PriceService(
    store: ref.watch(wealthStoreProvider),
    dio: Env.useApi ? ref.watch(dioProvider) : null,
  ),
);

final fundLookupProvider = Provider<FundLookup>(
  (ref) => FundLookup(Env.useApi ? ref.watch(dioProvider) : null),
);

final wealthServiceProvider = Provider<WealthService>(
  (ref) => WealthService(
    store: ref.watch(wealthStoreProvider),
    prices: ref.watch(priceServiceProvider),
    fundLookup: ref.watch(fundLookupProvider),
    reminders: ref.watch(remindersProvider),
    storage: ref.watch(attachmentStorageProvider),
    investing: ref.watch(investingStoreProvider),
    discardSources: _discardFor(ref.watch(attachmentStorageProvider)),
  ),
);

/// Picker copies are deleted only once a storage really copied them (the
/// demo's storage keeps the picked path itself).
Future<void> Function(Iterable<String>)? _discardFor(AttachmentStorage s) =>
    s is EncryptedAttachmentStorage ? deleteTemporaryCopies : null;

// ---- Investing: scans, stock holdings, recurring rules ----------------------

final investingStoreProvider = Provider<InvestingStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || db == null) {
    requireSampleAllowed('demoInvestingStore');
    return demoInvestingStore();
  }
  return LocalInvestingStore(db);
});

/// A plain client for public sources read straight from the phone (AMFI,
/// Stooq). Deliberately not [dioProvider]: no base URL and no auth header, so
/// nothing about the user can reach those hosts.
final publicDioProvider = Provider<Dio>(
  (ref) => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'User-Agent': 'PulseApp'},
    ),
  ),
);

final amfiServiceProvider = Provider<AmfiService>(
  (ref) => AmfiService(
    dio: kIsWeb ? null : ref.watch(publicDioProvider),
    cache: kIsWeb ? MemoryTextCache() : FileTextCache(),
    kv: SharedPrefsKvStore(prefix: 'pulse.prices.'),
  ),
);

/// Reads a CAMS/KFintech CAS PDF on the phone (text extraction, parsing and
/// saving holdings); nothing from the statement leaves the device.
final casImportServiceProvider = Provider<CasImportService>(
  (ref) => CasImportService(
    extractor: const PdfrxTextExtractor(),
    amfi: ref.watch(amfiServiceProvider),
    wealth: ref.watch(wealthServiceProvider),
    depositoryOn: ref.watch(wealthReadersOnProvider),
  ),
);

/// Whether the wealth readers run in this build (see [kWealthReadersOn]).
final wealthReadersOnProvider = Provider<bool>((ref) => kWealthReadersOn);

final livePriceServiceProvider = Provider<LivePriceService>((ref) {
  final kv = SharedPrefsKvStore(prefix: 'pulse.prices.');
  final dio = kIsWeb ? null : ref.watch(publicDioProvider);
  return LivePriceService(
    wealth: ref.watch(wealthStoreProvider),
    investing: ref.watch(investingStoreProvider),
    amfi: ref.watch(amfiServiceProvider),
    stooq: StooqService(dio),
    kv: kv,
    backendStocks: ref.watch(stockQuoteServiceProvider),
  );
});

/// Stored end-of-day quotes (with the previous close) for the day change.
final liveQuotesProvider = FutureProvider<Map<String, LiveQuote>>(
  (ref) => ref.watch(livePriceServiceProvider).quotes(),
);

final stockQuoteServiceProvider = Provider<StockQuoteService>(
  (ref) => StockQuoteService(Env.useApi ? ref.watch(dioProvider) : null),
);

/// Reads text off a screenshot or bill on the phone (ML Kit); none on web.
final ocrServiceProvider = Provider<OcrService>(
  (ref) => kIsWeb || !_ownLedger(ref.watch(localDatabaseProvider))
      ? const NoOcr()
      : MlKitOcr(),
);

final investingServiceProvider = Provider<InvestingService>(
  (ref) => InvestingService(
    store: ref.watch(investingStoreProvider),
    wealth: ref.watch(wealthServiceProvider),
    quotes: ref.watch(stockQuoteServiceProvider),
  ),
);

final stockViewsProvider = FutureProvider<List<StockView>>(
  (ref) => ref.watch(investingServiceProvider).holdingViews(),
);
final ruleViewsProvider = FutureProvider<List<RuleView>>(
  (ref) => ref.watch(investingServiceProvider).ruleViews(),
);
final pendingBuysProvider =
    FutureProvider<List<({InvestRule rule, RuleOccurrence occurrence})>>(
      (ref) => ref.watch(investingServiceProvider).pendingBuys(),
    );

/// The price book the phone values things with (cache over bundled).
final priceBookProvider = FutureProvider<PriceBook>(
  (ref) => ref.watch(wealthServiceProvider).book(),
);
final jewelleryProvider = FutureProvider<List<JewelleryView>>(
  (ref) => ref
      .watch(wealthServiceProvider)
      .jewelleryViews(home: ref.watch(homeCurrencyProvider).code),
);
final documentsProvider = FutureProvider<List<WealthDocument>>(
  (ref) => ref.watch(wealthServiceProvider).documents(),
);
final fundsProvider = FutureProvider<List<FundView>>(
  (ref) => ref
      .watch(wealthServiceProvider)
      .fundViews(home: ref.watch(homeCurrencyProvider).code),
);
final upcomingProvider = FutureProvider<List<UpcomingItem>>(
  (ref) => ref.watch(wealthServiceProvider).upcoming(),
);
final jewelleryHistoryProvider =
    FutureProvider.family<List<ValuationPoint>, String>(
      (ref, id) => ref.watch(wealthServiceProvider).jewelleryHistory(id),
    );

/// Refreshes everything after jewellery, documents, funds or prices changed.
void invalidateWealth(WidgetRef ref) {
  ref.invalidate(priceBookProvider);
  ref.invalidate(liveQuotesProvider);
  ref.invalidate(jewelleryProvider);
  ref.invalidate(documentsProvider);
  ref.invalidate(fundsProvider);
  ref.invalidate(upcomingProvider);
  ref.invalidate(jewelleryHistoryProvider);
  ref.invalidate(stockViewsProvider);
  ref.invalidate(ruleViewsProvider);
  ref.invalidate(pendingBuysProvider);
  ref.invalidate(netWorthProvider);
  ref.invalidate(assetsProvider);
}

// ---- Flex budget -------------------------------------------------------------

final budgetPlanStoreProvider = Provider<BudgetPlanStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || db == null) {
    requireSampleAllowed('demoBudgetPlanStore');
    return demoBudgetPlanStore();
  }
  return LocalBudgetPlanStore(db);
});

final budgetPlanServiceProvider = Provider<BudgetPlanService>(
  (ref) => BudgetPlanService(
    store: ref.watch(budgetPlanStoreProvider),
    transactions: () => ref.read(repositoryProvider).transactions(),
    payday: () async => (await ref.read(repositoryProvider).payCycle()).payday,
    // The same clock the repository runs on, so "this month" cannot differ
    // between the Budget tab and the numbers computed in the repository.
    clock: AppClock.now,
    onModeChanged: (m) => ref
        .read(analyticsProvider)
        .track(AnalyticsEvent.budgetModeChanged(m.key)),
    onMoved: () => ref.read(analyticsProvider).track(AnalyticsEvent.moneyMoved),
  ),
);

/// Today's date in Dubai. Everything that means "this month" or "this cycle"
/// watches it, so a day change (the app left open past midnight or payday,
/// then resumed) moves them on instead of leaving yesterday's cycle showing.
class TodayNotifier extends Notifier<CalDate> {
  @override
  CalDate build() => toDubaiDate(AppClock.now());

  /// Called when the app comes back to the foreground.
  void sync() {
    final t = toDubaiDate(AppClock.now());
    if (t != state) state = t;
  }
}

final todayProvider = NotifierProvider<TodayNotifier, CalDate>(
  TodayNotifier.new,
);

/// The month the Budget tab shows, as the first of that month.
class BudgetMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    // The budget month today is in: with a payday of the 25th, 10 December
    // is still in the cycle that began on 25 November.
    final p = ref.watch(payCycleProvider).value;
    final c = payCycleOn(ref.watch(todayProvider), p?.payday ?? 1);
    return DateTime(c.start.year, c.start.month, 1);
  }

  void set(DateTime m) => state = DateTime(m.year, m.month, 1);
}

final budgetMonthProvider = NotifierProvider<BudgetMonthNotifier, DateTime>(
  BudgetMonthNotifier.new,
);

final budgetPlanProvider = FutureProvider<BudgetPlanView>((ref) async {
  // The payday decides which month is "this one": wait for it, otherwise the
  // first read files the screen under the calendar month and flashes an empty
  // budget before the cycle arrives.
  await ref.watch(payCycleProvider.future);
  return ref
      .watch(budgetPlanServiceProvider)
      .view(ref.watch(budgetMonthProvider));
});

/// Every move not undone, all months and both scopes (the Joint view reads
/// its own from here).
final budgetMovesProvider = FutureProvider<List<BudgetMove>>(
  (ref) => ref.watch(budgetPlanServiceProvider).allMoves(),
);

/// Refreshes the Budget after a budget, a move, a mode or a category's
/// group changed.
void invalidateBudgetPlan(WidgetRef ref) {
  ref.invalidate(budgetPlanProvider);
  ref.invalidate(currentFlexPlanProvider);
  ref.invalidate(budgetProvider);
  ref.invalidate(safeToSpendProvider);
}

// ---- Goals -----------------------------------------------------------------

final goalStoreProvider = Provider<GoalStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || db == null) {
    requireSampleAllowed('demoGoalStore');
    return demoGoalStore();
  }
  return LocalGoalStore(db);
});

final goalServiceProvider = Provider<GoalService>(
  (ref) => GoalService(
    store: ref.watch(goalStoreProvider),
    assets: () => ref.read(repositoryProvider).assets(),
    payday: () async => (await ref.read(repositoryProvider).payCycle()).payday,
    onCompleted: () =>
        ref.read(analyticsProvider).track(AnalyticsEvent.goalCompleted),
  ),
);

final goalsProvider = FutureProvider<List<GoalView>>(
  (ref) => ref.watch(goalServiceProvider).views(),
);

/// Refreshes everything after a goal, a contribution or a pause changed:
/// the goals themselves and the safe-to-spend they feed.
void invalidateGoals(WidgetRef ref) {
  ref.invalidate(goalsProvider);
  ref.invalidate(safeToSpendProvider);
}

/// Same, for callers that outlive their widget (an Undo snackbar).
void invalidateGoalsIn(ProviderContainer container) => container
  ..invalidate(goalsProvider)
  ..invalidate(safeToSpendProvider);

/// What runs where:
///  * on-device (default): [LocalPulseRepository] over the encrypted DB;
///  * `DEMO_DATA=true` (or no database, as in tests): [MockPulseRepository];
///  * with `API_BASE_URL`, [ApiPulseRepository] serves only the shared
///    features (splits, family, statements, Gmail).
final repositoryProvider = Provider<PulseRepository>((ref) {
  final db = ref.watch(localDatabaseProvider);
  final catalog = ref.watch(catalogServiceProvider);
  final pipeline = ref.watch(ingestPipelineProvider);
  final wealth = ref.watch(wealthServiceProvider);
  if (Env.demoData || db == null || catalog == null || pipeline == null) {
    requireSampleAllowed('MockPulseRepository');
    return MockPulseRepository(
      wealth: wealth,
      goals: ref.watch(goalStoreProvider),
      // Sample data on a phone (the "look around" choice) must not show made-up
      // friends: only the DEMO_DATA preview build seeds split groups.
      seedGroups: Env.demoData,
    );
  }
  return LocalPulseRepository(
    clock: AppClock.now,
    db: db,
    catalog: catalog,
    pipeline: pipeline,
    wealth: wealth,
    statementService: ref.watch(localStatementServiceProvider),
    // Every total follows the home currency (#579, #582). The live setting
    // is the one source the repository reads (#599); the stored one is only
    // its fallback when no live setting is given. A switch does not rebuild
    // the repository (that redid every card figure too, which never follows
    // the home currency, #581): the app refreshes the ledger instead, see
    // refreshLedgerOnHomeSwitch.
    homeCurrency: _homeCurrencyReader(ref),
    homeCurrencyNow: () => ref.read(homeCurrencyProvider).code,
    // The demo household never talks to the server.
    shared: Env.useApi && _ownLedger(db)
        ? ApiPulseRepository(ref.watch(dioProvider))
        : null,
  );
});

Future<String?> Function() _homeCurrencyReader(Ref ref) {
  final kv = ref.watch(kvStoreProvider);
  return () => kv.read(HomeCurrencyController.storageKey);
}

/// Every capture that produced a new transaction, as it happens.
final captureOutcomesProvider = StreamProvider<IngestOutcome>(
  (ref) => ref.watch(ingestPipelineProvider)?.results ?? const Stream.empty(),
);

/// Card value report (rankings, rings, hints); empty off-device (demo data).
final cardValueProvider = FutureProvider<CardValueReport>((ref) async {
  final repo = ref.watch(repositoryProvider);
  return repo is LocalPulseRepository
      ? repo.cardValueReport()
      : const CardValueReport();
});

/// Cashback earned and missed in a month; empty off-device (demo data).
final monthReviewProvider = FutureProvider.family<MonthReview, CalDate>((
  ref,
  month,
) async {
  final repo = ref.watch(repositoryProvider);
  return repo is LocalPulseRepository
      ? repo.monthReview(month)
      : MonthReview.empty;
});

final transactionsProvider = FutureProvider<List<Transaction>>(
  (ref) => ref.watch(repositoryProvider).transactions(),
);
final budgetProvider = FutureProvider<BudgetOverview>((ref) {
  ref.watch(todayProvider);
  return ref.watch(repositoryProvider).budgetOverview();
});

/// "Is ••1234 your card?" questions from alerts waiting on card digits.
final digitSuggestionsProvider = FutureProvider<List<DigitSuggestion>>(
  (ref) => ref.watch(repositoryProvider).digitSuggestions(),
);

/// Bank and wallet messages nothing could read, waiting for one tap
/// ("Couldn't read, tap to review"). Empty with no on-device pipeline.
final unreadMessagesProvider = FutureProvider<List<UnreadMessage>>((ref) async {
  final p = ref.watch(ingestPipelineProvider);
  return p == null ? const [] : p.unreadMessages();
});
final myCardsProvider = FutureProvider<List<CreditCard>>(
  (ref) => ref.watch(repositoryProvider).myCards(),
);
final catalogProvider = FutureProvider<List<CreditCard>>(
  (ref) => ref.watch(repositoryProvider).cardCatalog(),
);
// Both follow the home currency (#582): a switch recomputes them in it.
final netWorthProvider = FutureProvider<NetWorth>((ref) {
  ref.watch(homeCurrencyProvider);
  return ref.watch(repositoryProvider).netWorth();
});
final assetsProvider = FutureProvider<List<Asset>>((ref) {
  ref.watch(homeCurrencyProvider);
  return ref.watch(repositoryProvider).assets();
});
final splitGroupsProvider = FutureProvider<List<SplitGroup>>(
  (ref) => ref.watch(repositoryProvider).splitGroups(),
);

/// Everyone on People (the on-device ledger); empty on builds without one,
/// where people come from the groups alone.
final splitFriendsProvider = FutureProvider<List<Friend>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  // Loads after the groups, which link their members to People first.
  await ref.watch(splitGroupsProvider.future);
  return repo is SplitPeopleLedger
      ? (repo as SplitPeopleLedger).splitFriends()
      : const <Friend>[];
});
final categoriesProvider = FutureProvider<List<SpendCategory>>(
  (ref) => ref.watch(repositoryProvider).categories(),
);
final rulesProvider = FutureProvider<List<AutomationRule>>(
  (ref) => ref.watch(repositoryProvider).rules(),
);
final statementsProvider = FutureProvider<List<Statement>>(
  (ref) => ref.watch(repositoryProvider).statements(),
);

/// Statement passwords stay on this device (Keychain/Keystore), never synced.
final statementPasswordStoreProvider = Provider<StatementPasswordStore>(
  (ref) => SecureStatementPasswordStore(),
);

/// Reads statement PDFs on this device; null with demo data or no database.
final Provider<LocalStatementService?> localStatementServiceProvider =
    Provider<LocalStatementService?>((ref) {
      final db = ref.watch(localDatabaseProvider);
      if (Env.demoData || db == null) return null;
      return LocalStatementService(
        db: db,
        passwords: ref.watch(statementPasswordStoreProvider),
        locked: kIsWeb ? MemoryLockedFileStore() : PrivateLockedFileStore(),
        // Photos and scanned PDFs: read on the phone, never uploaded.
        pageReader: kIsWeb
            ? const NoStatementPageReader()
            : const MlKitStatementPageReader(),
        // Rows the rules cannot read on a photo go to the on-device model,
        // only when it is downloaded and AI is allowed (Pro).
        model: ref.watch(aiLocalModelProvider),
        pipeline: ref.watch(ingestPipelineProvider),
        onDuesChanged: () async {
          await ref.read(cardDueRemindersProvider)?.reschedule();
        },
        onTransfer: (c, minor) =>
            ref.read(autoSettleServiceProvider).handle(c, minor),
      );
    });
final statementPasswordsProvider = FutureProvider<List<StatementPassword>>(
  (ref) => ref.watch(statementPasswordStoreProvider).saved(),
);

/// The payday the budget runs on, and where Pulse got it.
final payCycleProvider = FutureProvider<PayCycleInfo>((ref) async {
  // New salary credits and a changed salary can move the payday. Awaited, not
  // just watched: a watched provider that finishes loading rebuilds this one
  // mid-flight, and a caller awaiting `.future` then never got an answer.
  await ref.watch(manualSalaryProvider.future);
  return ref.watch(repositoryProvider).payCycle();
});

/// Changes the payday (null: let Pulse work it out) and refreshes everything
/// that is counted from it.
Future<void> setPayCycleDay(WidgetRef ref, int? day) async {
  await ref.read(repositoryProvider).setPayCycleDay(day);
  ref.invalidate(payCycleProvider);
  invalidateBudgetPlan(ref);
  ref.invalidate(budgetMonthProvider);
  ref.invalidate(cashflowProvider);
}

/// The salary typed in by hand (amount + payday), if any.
final manualSalaryProvider = FutureProvider<ManualSalary?>(
  (ref) => ref.watch(repositoryProvider).manualSalary(),
);
final emailConnectionsProvider = FutureProvider<List<EmailConnection>>(
  (ref) => ref.watch(repositoryProvider).emailConnections(),
);

final cashflowProvider = FutureProvider<Cashflow>((ref) {
  ref.watch(todayProvider);
  return ref.watch(repositoryProvider).cashflow();
});
final categoryTrendsProvider = FutureProvider<CategoryTrends>(
  (ref) => ref.watch(repositoryProvider).categoryTrends(),
);

/// This month's Flex plan (not the month the Budget tab happens to show).
final currentFlexPlanProvider = FutureProvider<BudgetPlanView>((ref) async {
  ref.watch(todayProvider);
  final plan = ref.watch(budgetPlanServiceProvider);
  // The budget month today falls in. With a payday it is not always the
  // calendar month (on 2 Dec with payday 25 it is November's): reading the
  // calendar month here made Home's safe-to-spend see an empty budget while
  // the Budget tab showed the plan.
  return plan.view(await plan.currentMonth());
});

/// How much of the bills to come the fixed and once-in-a-while lines of the
/// plan already hold (what those lines have left, at most). The flexible
/// budget never had that money, so it must not come off it again (#724).
double billsKeptInPlan(List<BillLine> bills, BudgetPlanView plan) {
  final due = <String, double>{};
  for (final b in bills) {
    final id = b.categoryId;
    if (id != null) due[id] = (due[id] ?? 0) + b.amount;
  }
  var kept = 0.0;
  due.forEach((id, amount) {
    final row = plan.row(id);
    if (row == null || row.group == BudgetGroup.flexible) return;
    kept += math.min(amount, math.max(0, row.remainingMinor) / 100);
  });
  return kept;
}

/// Safe to spend. In Flex mode the budget limb is the Budget tab's
/// "Flexible left", so the two numbers share one source; otherwise the
/// repository's category budget is used.
final safeToSpendProvider = FutureProvider<SafeToSpend>((ref) async {
  final base = await ref.watch(repositoryProvider).safeToSpend();
  try {
    final plan = await ref.watch(currentFlexPlanProvider.future);
    // Spending with no budget at all is not a budget that is used up.
    if (plan.mode == BudgetMode.flex &&
        plan.flex.categories > 0 &&
        plan.plannedMinor > 0) {
      return base.withBudget(
        plan.flex.remainingMinor / 100,
        SafeBasis.flex,
        billsInPlan: billsKeptInPlan(base.billLines, plan),
        planShift: paidBillShift(
          base.paidBills,
          leftIn: (id) => switch (plan.row(id)) {
            final row? when row.plannedMinor > 0 => row.remainingMinor / 100,
            _ => null,
          },
          // A payment in a category with no line still comes off the
          // flexible budget, unless that category is a fixed one.
          inBudget: (id) =>
              (plan.row(id)?.group ?? BudgetGroup.flexible) ==
              BudgetGroup.flexible,
        ),
      );
    }
  } catch (_) {}
  return base;
});
final healthScoreProvider = FutureProvider<HealthScore>(
  (ref) => ref.watch(repositoryProvider).healthScore(),
);
final bankAccountsProvider = FutureProvider<List<BankAccount>>(
  (ref) => ref.watch(repositoryProvider).bankAccounts(),
);

/// Cards and accounts Pulse made up from alerts ("Card ending 1234").
final spottedAccountsProvider = FutureProvider<List<SpottedAccount>>(
  (ref) => ref.watch(repositoryProvider).spottedAccounts(),
);

/// Best card for each everyday category, for a nominal AED 100 purchase.
final bestByCategoryProvider =
    FutureProvider<List<(SpendCategory, String, BestCardPick?)>>((ref) async {
      ref.watch(myCardsProvider);
      final repo = ref.watch(repositoryProvider);
      return [
        for (final (cat, label) in bestCardCategories)
          (cat, label, (await repo.bestCard(cat, 100)).firstOrNull),
      ];
    });

final householdProvider = FutureProvider<Household>(
  (ref) => ref.watch(repositoryProvider).household(),
);

final List<ProviderOrFamily> _ledgerProviders = [
  transactionsProvider,
  // A split changes what counts as your spending, and the Budget tab reads
  // its own view: both refresh with the ledger.
  splitGroupsProvider,
  splitFriendsProvider,
  budgetPlanProvider,
  digitSuggestionsProvider,
  unreadMessagesProvider,
  budgetProvider,
  currentFlexPlanProvider,
  cashflowProvider,
  categoryTrendsProvider,
  safeToSpendProvider,
  lastMonthOfferProvider,
  healthScoreProvider,
  bankAccountsProvider,
  spottedAccountsProvider,
  bestByCategoryProvider,
  netWorthProvider,
  netWorthHistoryProvider,
  assetsProvider,
];

/// Refreshes everything derived from transactions.
void invalidateLedger(WidgetRef ref) {
  _ledgerProviders.forEach(ref.invalidate);
}

/// Same, from inside a provider (auto-settle after a capture).
void invalidateLedgerFrom(Ref ref) => _ledgerProviders.forEach(ref.invalidate);

/// Same, for callers that outlive their widget (an Undo snackbar).
void invalidateLedgerIn(ProviderContainer container) {
  _ledgerProviders.forEach(container.invalidate);
}

/// Refreshes everything derived from transactions when the home currency
/// changes (a switch in Settings, or the stored choice loading at start), so
/// budgets, cash flow and the ledger total in it again (#579, #599). Call
/// from the app's root widget: a provider may not invalidate the providers
/// that depend on it, and every ledger provider depends on the repository.
void refreshLedgerOnHomeSwitch(WidgetRef ref) {
  ref.listen(homeCurrencyProvider, (prev, next) {
    if (prev != next) invalidateLedger(ref);
  });
}

/// The ledger and the cards, from a provider (a background job such as the
/// Gmail fill, which may also have found cards).
void invalidateWalletFrom(Ref ref) {
  _ledgerProviders.forEach(ref.invalidate);
  ref.invalidate(myCardsProvider);
  ref.invalidate(digitSuggestionsProvider);
}

/// Refreshes everything after the wallet itself changed (a card, an account
/// or an asset was added or removed).
void invalidateWallet(WidgetRef ref) {
  ref.invalidate(myCardsProvider);
  ref.invalidate(digitSuggestionsProvider);
  ref.invalidate(cardValueProvider);
  ref.invalidate(catalogProvider);
  invalidateLedger(ref);
}

/// Same, for callers that outlive their widget (an Undo snackbar).
void invalidateWalletIn(ProviderContainer container) {
  container
    ..invalidate(myCardsProvider)
    ..invalidate(digitSuggestionsProvider)
    ..invalidate(cardValueProvider)
    ..invalidate(catalogProvider);
  invalidateLedgerIn(container);
}

/// Where receipt emails come from: every connected Gmail, reusing the
/// bank-fill token (#404) — no second OAuth. With no Gmail connected the
/// fetch returns nothing.
final receiptSourceProvider = Provider<ReceiptSource>((ref) {
  final repo = ref.watch(repositoryProvider);
  return GmailBackedReceiptSource(
    connections: repo.emailConnections,
    access: repo.gmailAccess,
  );
});

/// Links receipt emails to card charges on this device; null with demo data
/// or no database.
final receiptServiceProvider = Provider<ReceiptService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || db == null || !_ownLedger(db)) return null;
  return ReceiptService(
    db: db,
    source: ref.watch(receiptSourceProvider),
    analytics: ref.watch(analyticsProvider),
    // A receipt whose card charge never comes is booked as a payment.
    pipeline: ref.watch(ingestPipelineProvider),
  );
});

/// Held receipts still waiting for their card charge.
final receiptsWaitingProvider = FutureProvider<int>(
  (ref) async => await ref.watch(receiptServiceProvider)?.waitingCount() ?? 0,
);

/// Held receipts that waited long enough and still have no matching charge:
/// these surface in Review (#404): "Did you pay this?" (Add / Not mine) for
/// one Pulse was unsure of, a pick for one that fits two charges. A held
/// receipt counts as no spend until it is added or linked.
final heldReceiptsDueProvider = FutureProvider<List<HeldReceipt>>(
  (ref) async =>
      await ref.watch(receiptServiceProvider)?.dueForReview() ?? const [],
);

// ---- Insurance and rule-valued holdings (#542) ------------------------------

final insuranceStoreProvider = Provider<InsuranceStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (db == null) {
    // The preview/web build with demo data shows the demo policies (#556);
    // tests (no database, no demo) start empty.
    return Env.demoData
        ? demoInsuranceStore(toDubaiDate(AppClock.now()))
        : MemoryInsuranceStore();
  }
  return LocalInsuranceStore(db);
});

final holdingStoreProvider = Provider<HoldingStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (db == null) {
    return Env.demoData
        ? demoHoldingStore(toDubaiDate(AppClock.now()))
        : MemoryHoldingStore();
  }
  return LocalHoldingStore(db);
});

// ---- Family vault ----------------------------------------------------------

final vaultStoreProvider = Provider<VaultStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (db == null) return MemoryVaultStore();
  return LocalVaultStore(db);
});

/// Automatic release goes through the Pulse backend when `API_BASE_URL` is set;
/// otherwise nothing is released automatically (docs/VAULT.md).
final inactivityRelayProvider = Provider<InactivityRelay>(
  (ref) => Env.useApi
      ? HttpInactivityRelay(ref.watch(dioProvider))
      : const UnavailableInactivityRelay(),
);

final vaultServiceProvider = Provider<VaultService>(
  (ref) => VaultService(
    store: ref.watch(vaultStoreProvider),
    storage: ref.watch(vaultAttachmentStorageProvider),
    discardSources: _discardFor(ref.watch(vaultAttachmentStorageProvider)),
    relay: ref.watch(inactivityRelayProvider),
    reminders: ref.watch(remindersProvider),
    analytics: ref.watch(analyticsProvider),
    sources: () async {
      final repo = ref.read(repositoryProvider);
      final series = await ref
          .read(recurringSeriesProvider.future)
          .catchError((_) => <Series>[]);
      final choices = await ref
          .read(recurringChoicesProvider.future)
          .catchError((_) => <String, RecChoice>{});
      final goals = await ref
          .read(goalsProvider.future)
          .catchError((_) => <GoalView>[]);
      final funds = await ref
          .read(fundsProvider.future)
          .catchError((_) => <FundView>[]);
      return VaultSourceData(
        accounts: await repo.bankAccounts().catchError((_) => <BankAccount>[]),
        cards: await repo.myCards().catchError((_) => <CreditCard>[]),
        assets: await repo.assets().catchError((_) => <Asset>[]),
        funds: [for (final f in funds) f.holding],
        documents: await ref
            .read(documentsProvider.future)
            .catchError((_) => <WealthDocument>[]),
        rules: await ref
            .read(investingStoreProvider)
            .rules()
            .catchError((_) => <InvestRule>[]),
        recurring: [
          for (final s in series)
            if (choices[s.key] != RecChoice.ignored && s.status != 'lapsed')
              (
                key: s.key,
                merchant: s.merchant,
                isSubscription: s.isSubscription,
              ),
        ],
        paydownGoals: [
          for (final g in goals)
            if (g.record.kind == GoalKind.paydown)
              (id: g.record.id, name: g.record.name),
        ],
      );
    },
  ),
);

final vaultEntriesProvider = FutureProvider<List<VaultEntry>>(
  (ref) => ref.watch(vaultServiceProvider).entries(),
);

/// Entries a restore brought back without some of their papers.
final vaultPapersToAddAgainProvider = FutureProvider<List<VaultEntry>>((
  ref,
) async {
  ref.watch(vaultEntriesProvider);
  return ref.watch(vaultServiceProvider).papersToAddAgain();
});
final vaultNomineesProvider = FutureProvider<List<Nominee>>(
  (ref) => ref.watch(vaultServiceProvider).nominees(),
);
final vaultScoreProvider = FutureProvider<Completeness>((ref) async {
  ref.watch(vaultEntriesProvider);
  return ref.watch(vaultServiceProvider).score();
});
final vaultSuggestionsProvider = FutureProvider<List<VaultSource>>((ref) async {
  ref.watch(vaultEntriesProvider);
  return ref.watch(vaultServiceProvider).suggestions();
});
final vaultStatusProvider = FutureProvider<CheckInStatus>((ref) async {
  ref.watch(vaultCheckInTickProvider);
  return ref.watch(vaultServiceProvider).status();
});

/// Bumped after the interval changes or the app records a check-in.
class VaultTick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final vaultCheckInTickProvider = NotifierProvider<VaultTick, int>(
  VaultTick.new,
);

void invalidateVault(WidgetRef ref) {
  ref.invalidate(vaultEntriesProvider);
  ref.invalidate(vaultNomineesProvider);
  ref.invalidate(vaultScoreProvider);
  ref.invalidate(vaultSuggestionsProvider);
  ref.read(vaultCheckInTickProvider.notifier).bump();
}

// ---- Budget setup: suggestion and import -------------------------------------

final budgetImportServiceProvider = Provider<BudgetImportService>(
  (ref) => BudgetImportService(
    repo: ref.watch(repositoryProvider),
    plan: ref.watch(budgetPlanServiceProvider),
  ),
);
