import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;

import '../theme/tokens.dart';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../features/voice/voice_launch.dart';

import '../../capture/capture_source.dart';
import '../../capture/shortcut_links.dart' show SetupTestReturn;
import '../../features/statements/gmail_fill_screen.dart';
import '../../features/auth/session.dart';
import '../../features/auth/auth_link.dart';
import '../../features/backup/backup_screen.dart';
import '../../features/privacy/learning_preview_screen.dart';
import '../../features/plus/plus_screens.dart';
import '../../features/privacy/privacy_screen.dart';
import '../../features/sync/sync_screen.dart';
import '../../features/backup/backup_setup_screen.dart';
import '../../features/backup/restore_screen.dart';
import '../../features/capture/apple_ingest_screen.dart';
import '../../features/capture/apple_pay_setup_screen.dart';
import '../../features/capture/capture_guide_screen.dart';
import '../../features/auth/sign_in_screen.dart';
import '../../features/automations/automations_screen.dart';
import '../../features/budgets/budget_screen.dart';
import '../../features/budgets/budget_import_screen.dart';
import '../../features/budgets/budget_detail_screens.dart';
import '../../features/budgets/budget_setup_screen.dart';
import '../../features/categories/categories_screen.dart';
import '../../features/recurring/recurring_screen.dart';
import '../../features/remittance/remittance_screen.dart';
import '../../features/reports/reports_screen.dart';
import '../../features/review/review_list_screen.dart';
import '../../features/review/review_screen.dart';
import '../../features/splits/group_screen.dart';
import '../../features/splits/person_screen.dart';
import '../../features/statements/statements_screen.dart';
import '../../features/cards/benefits_wallet_screen.dart';
import '../../features/cards/cards_screen.dart';
import '../../features/cards/checkout_view.dart';
import '../../features/cards/ranked_screen.dart';
import '../../features/goals/goal_detail_screen.dart';
import '../../features/goals/goals_screen.dart';
import '../../features/salary/salary_sorter_screen.dart';
import '../../features/household/household_screen.dart';
import '../../features/insurance/insurance_screen.dart';
import '../../features/vault/vault_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/net_worth/wealth_screen.dart';
import '../../features/demo/demo_mode.dart';
import '../../features/demo/make_it_yours_screen.dart';
import '../../features/onboarding/everything_found_screen.dart';
import '../../features/onboarding/setup_cards_screen.dart';
import '../../features/onboarding/setup_money_screen.dart';
import '../../features/onboarding/setup_screen.dart';
import '../../features/onboarding/setup_voice_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/onboarding/welcome_screen.dart';
import '../../features/settings/ai_screen.dart';
import '../../features/settings/connections_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/settings/settings_sections.dart';
import '../../features/splits/splits_screen.dart';
import '../../features/wealth/document_screens.dart';
import '../../features/wealth/fund_screens.dart';
import '../../features/wealth/jewellery_screens.dart';
import '../../features/film/film_routes.dart';
import '../../features/transactions/activity_screen.dart';
import '../analytics/analytics.dart';
import '../env/env.dart';
import 'app_shell.dart';
import '../privacy/secure_screen.dart';

abstract class Routes {
  static const onboarding = '/onboarding';

  /// First launch: what Pulse is and that the demo is sample money (#214).
  static const welcome = '/welcome';
  static const signIn = '/sign-in';
  static const connect = '/connect';

  /// The setup list, from Home's "Finish setting up" card.
  static const setup = '/setup';
  static const setupCards = '/setup/cards';
  static const setupVoice = '/setup/voice';
  static const setupMoney = '/setup/money';
  static const home = '/home';
  static const budget = '/budget';
  static const cards = '/cards';
  static const splits = '/splits';
  static const wealth = '/wealth';
  static const wealthSection = '/wealth-section';
  static const activity = '/activity';
  static const settings = '/settings';
  static const connections = '/settings/connections';
  static const ai = '/settings/ai';
  static String settingsSection(String s) => '/settings/$s';

  /// Settings > Tips and walkthroughs (#667).
  static const settingsTips = '/settings/tips';
  static const applePaySetup = '/apple-pay-setup';
  static const captureGuide = '/capture-guide';
  static const appleIngest = '/apple-ingest';
  static const gmailFill = '/gmail-fill';

  /// What Pulse found in the history the person brought in (first run).
  static const everythingFound = '/everything-found';
  static const categories = '/categories';
  static const budgetSetup = '/budget-setup';
  static const budgetImport = '/budget-import';
  static const budgetPlan = '/budget-plan';
  static const automations = '/automations';
  static const statements = '/statements';
  static const family = '/family';
  static const cardsRanked = '/cards-ranked';
  static const benefits = '/benefits';
  static const whichCard = '/which-card';
  static const legacy = '/legacy';
  static const backup = '/backup';
  static const backupSetup = '/backup/setup';
  static const sync = '/sync';
  static const plus = '/plus';
  static const plusBilling = '/plus/billing';
  static const privacy = '/privacy';
  static const learningPreview = '/privacy/learning';
  static const review = '/review';
  static const reviewStack = '/review/stack';
  static const goals = '/goals';
  static const salaryPlan = '/salary-plan';
  static const recurring = '/recurring';
  static const reports = '/reports';
  static const remittances = '/remittances';
  static const household = '/household';
  static const restore = '/restore';

  /// Replay of the first-launch tour (Settings). Plays the intro film.
  static const tour = '/tour';

  /// The intro film, full screen (#676). `?from=<FilmSource>` says where it
  /// was opened, for the end button and opt-in analytics.
  static const filmIntro = '/film/intro';

  /// The Pulse Plus film, full screen (#675, #676). `?from=paywall` ends on
  /// "Back to Plus".
  static const filmPlus = '/film/plus';

  /// In the demo: the step that makes the app the person's own.
  /// `?for=<DemoAction key>` names the feature that was tapped.
  static const makeItYours = '/make-it-yours';

  /// `/group/<id>`
  static const group = '/group';

  /// `/person/<key>`: one person you split with, across all groups.
  static const person = '/person';

  /// `/jewellery/<id>`, `/document/<id>`, `/fund/<id>` (Wealth detail pages)
  static const jewellery = '/jewellery';
  static const document = '/document';
  static const fund = '/fund';

  /// Every insurance policy, grouped by type (#550).
  static const insurance = '/insurance';
}

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// `pulse://` hosts Android opens, exactly the ones its manifest lists
/// (`android/app/src/main/AndroidManifest.xml`; a test keeps the two the
/// same). Capture on Android reads notifications and texts itself, so it
/// has no `ingest`, `voice` or `setup-test` links.
const androidLinkHosts = {'which-card', 'review', 'login-callback', 'gmail'};

/// Whether a `pulse://` link may be acted on, on [platform]. iPhone takes
/// every host the router knows; Android only the hosts on its list, however
/// the link reached the app.
bool linkHostAllowed(Uri u, TargetPlatform platform) =>
    platform != TargetPlatform.android ||
    androidLinkHosts.contains(u.host.toLowerCase());

GoRouter buildRouter({
  required SessionController session,
  required Analytics analytics,
  String? initialLocation,
  NavigatorObserver? modalObserver,
  TargetPlatform? linkPlatform,
}) {
  CustomTransitionPage<void> fade(GoRouterState s, Widget child) =>
      CustomTransitionPage<void>(
        key: s.pageKey,
        name: s.uri.path,
        child: child,
        transitionDuration: const Duration(milliseconds: 380),
        transitionsBuilder: (_, a, _, c) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.03),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: c,
          ),
        ),
      );

  final observer = AnalyticsRouteObserver(analytics);
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation ?? Routes.home,
    refreshListenable: session,
    observers: [observer, ?modalObserver],
    redirect: (context, state) {
      // A link in any other scheme (the app opens none) goes Home.
      if (state.uri.hasScheme && state.uri.scheme != Env.urlScheme) {
        return Routes.home;
      }
      // Custom-scheme deep link: pulse://ingest?amount=..&merchant=..&card=..
      if (state.uri.scheme == Env.urlScheme) {
        // A link opened the app: the Welcome page leaves the film to the
        // person instead of starting it (#676).
        session.noteOpenedByLink();
        final u = state.uri;
        // Android opens only the hosts on its list; anything else goes
        // Home and does nothing.
        if (!linkHostAllowed(u, linkPlatform ?? defaultTargetPlatform)) {
          return Routes.home;
        }
        if (u.host == 'which-card' || u.path == '/which-card') {
          // pulse://which-card?merchant=Carrefour&amount=120&channel=card
          return Uri(
            path: Routes.whichCard,
            queryParameters: u.queryParameters.isEmpty
                ? null
                : u.queryParameters,
          ).toString();
        }
        if (u.host == 'review' || u.path == '/review') return Routes.review;
        if (isAuthCallbackLink(u)) {
          // pulse://login-callback?code=..: a sign-in email's link. The
          // session comes from the link; the sign-in screen finishes the rest.
          unawaited(completeAuthLink(u));
          return session.signedIn ? Routes.home : Routes.signIn;
        }
        if (u.host == 'voice' || u.path == '/voice') {
          // pulse://voice (a Shortcut, Back Tap, any link): opens the voice
          // sheet over Home, ready, and the microphone starts on the
          // person's tap. The app icon's menu and the iPhone "Log by voice"
          // action start listening at once (see VoiceLaunch).
          VoiceLaunch.request(listen: false);
          return Routes.home;
        }
        // Shortcuts coming back from the capture guide's test run.
        final tested = SetupTestReturn.record(u);
        if (tested != null) {
          return Uri(
            path: '${Routes.captureGuide}/${tested.name}',
            queryParameters: {'step': 'test'},
          ).toString();
        }
        if (u.host == 'gmail' || u.path == '/gmail') {
          // pulse://gmail?status=connected: back from Google's consent page.
          return Uri(
            path: Routes.gmailFill,
            queryParameters: u.queryParameters.isEmpty
                ? null
                : u.queryParameters,
          ).toString();
        }
        return (u.host == 'ingest' || u.path == '/ingest')
            ? Uri(
                path: Routes.appleIngest,
                queryParameters: u.queryParameters,
              ).toString()
            : Routes.home;
      }
      final loc = state.uri.path;
      // The demo household: the real screens on sample money, nothing asked.
      // Screens that would make something real go to "Make it yours".
      if (session.demo) {
        // A new install meets the welcome page first, then the demo.
        if (!session.welcomed) {
          // The films open from the Welcome page and come back to it.
          return loc == Routes.welcome || isFilmRoute(loc)
              ? null
              : Routes.welcome;
        }
        if ({
          Routes.welcome,
          Routes.onboarding,
          Routes.signIn,
          Routes.connect,
        }.contains(loc)) {
          return Routes.home;
        }
        final blocked = demoBlockedRoute(loc);
        return blocked == null ? null : makeItYoursLocation(blocked);
      }
      // Restore happens before the app is set up, whatever the session says.
      if (loc == Routes.restore && !session.connected) return null;
      if (!session.onboarded)
        return loc == Routes.onboarding ? null : Routes.onboarding;
      if (session.mustSignIn) {
        return loc == Routes.signIn ? null : Routes.signIn;
      }
      if (!session.connected) {
        // Every screen a setup step opens is part of the connect step.
        return {
                  Routes.connect,
                  Routes.applePaySetup,
                  Routes.gmailFill,
                  Routes.everythingFound,
                  Routes.setupCards,
                  Routes.setupVoice,
                  Routes.setupMoney,
                  Routes.budgetSetup,
                  // "Move from a sheet or another app" in Fill past months.
                  Routes.budgetImport,
                }.contains(loc) ||
                loc.startsWith('${Routes.captureGuide}/')
            ? null
            : Routes.connect;
      }
      if ({
        Routes.welcome,
        Routes.onboarding,
        Routes.signIn,
        Routes.connect,
        Routes.makeItYours,
      }.contains(loc)) {
        // Set up: open the feature that was tapped in the demo, if any.
        return session.takeNext() ?? Routes.home;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.onboarding,
        pageBuilder: (c, s) => fade(s, const OnboardingScreen()),
      ),
      GoRoute(
        path: Routes.welcome,
        pageBuilder: (c, s) => fade(s, const WelcomeScreen()),
      ),
      GoRoute(
        path: Routes.restore,
        pageBuilder: (c, s) => fade(
          s,
          SecureScreen(
            child: RestoreScreen(
              startAt: s.uri.queryParameters['step'] == 'secret'
                  ? 'secret'
                  : null,
            ),
          ),
        ),
      ),
      GoRoute(
        path: Routes.backup,
        pageBuilder: (c, s) => fade(s, const BackupScreen()),
      ),
      GoRoute(
        path: Routes.plus,
        pageBuilder: (c, s) => fade(
          s,
          PlusPaywallScreen(feature: s.uri.queryParameters['feature']),
        ),
      ),
      GoRoute(
        path: Routes.plusBilling,
        pageBuilder: (c, s) =>
            fade(s, MockBillingScreen(offerId: s.uri.queryParameters['offer'])),
      ),
      GoRoute(
        path: Routes.sync,
        pageBuilder: (c, s) => fade(s, const SyncScreen()),
      ),
      GoRoute(
        path: Routes.backupSetup,
        pageBuilder: (c, s) => fade(
          s,
          SecureScreen(
            child: BackupSetupScreen(
              change: s.uri.queryParameters['change'] == '1',
            ),
          ),
        ),
      ),
      GoRoute(
        path: Routes.makeItYours,
        pageBuilder: (c, s) => fade(
          s,
          MakeItYoursScreen(
            action: DemoAction.parse(s.uri.queryParameters['for']),
          ),
        ),
      ),
      GoRoute(
        path: Routes.signIn,
        pageBuilder: (c, s) => fade(s, const SignInScreen()),
      ),
      GoRoute(
        path: Routes.connect,
        pageBuilder: (c, s) => fade(s, const SetupScreen()),
      ),
      GoRoute(
        path: Routes.setup,
        name: 'setup',
        builder: (c, s) => const SetupScreen(),
      ),
      GoRoute(
        path: Routes.setupCards,
        name: 'setup_cards',
        builder: (c, s) => const SetupCardsScreen(),
      ),
      GoRoute(
        path: Routes.setupMoney,
        name: 'setup_money',
        builder: (c, s) => const SetupMoneyScreen(),
      ),
      GoRoute(
        path: Routes.setupVoice,
        name: 'setup_voice',
        builder: (c, s) => const SetupVoiceScreen(),
      ),
      GoRoute(
        path: Routes.activity,
        name: 'activity',
        builder: (c, s) => ActivityScreen(
          initialCategory: s.uri.queryParameters['category'],
          initialKind: s.uri.queryParameters['kind'],
          initialQuery: s.uri.queryParameters['q'],
          calendar: s.uri.queryParameters['view'] == 'calendar',
        ),
      ),
      GoRoute(
        path: Routes.applePaySetup,
        name: 'apple_pay_setup',
        builder: (c, s) => const ApplePaySetupScreen(),
      ),
      GoRoute(
        path: '${Routes.captureGuide}/:source',
        name: 'capture_guide',
        builder: (c, s) => CaptureGuideScreen(
          source: CaptureSource.values.firstWhere(
            (e) => e.name == s.pathParameters['source'],
            orElse: () => CaptureSource.wallet,
          ),
          atTest: s.uri.queryParameters['step'] == 'test',
        ),
      ),
      GoRoute(
        path: Routes.appleIngest,
        name: 'apple_ingest',
        // Keyed by the whole link, so a second link while this screen is up
        // starts afresh instead of showing the first one's payment. A short
        // fade, so "Don't add" right away lands cleanly back Home.
        pageBuilder: (c, s) => fade(
          s,
          AppleIngestScreen(
            key: ValueKey(s.uri.toString()),
            params: s.uri.queryParameters,
          ),
        ),
      ),
      GoRoute(
        path: Routes.gmailFill,
        pageBuilder: (c, s) => fade(
          s,
          GmailFillScreen(
            status: s.uri.queryParameters['status'],
            error: s.uri.queryParameters['error'],
          ),
        ),
      ),
      GoRoute(
        path: Routes.everythingFound,
        name: 'everything-found',
        pageBuilder: (c, s) => fade(s, const EverythingFoundScreen()),
      ),
      GoRoute(
        path: Routes.review,
        name: 'review',
        pageBuilder: (c, s) => fade(s, const ReviewListScreen()),
      ),
      GoRoute(
        path: Routes.reviewStack,
        name: 'review_stack',
        pageBuilder: (c, s) => fade(s, const ReviewScreen()),
      ),
      GoRoute(
        path: Routes.recurring,
        name: 'recurring',
        builder: (c, s) => RecurringScreen(
          subscriptions: s.uri.queryParameters['view'] == 'subs',
        ),
      ),
      GoRoute(
        path: Routes.remittances,
        name: 'remittances',
        builder: (c, s) => const RemittanceScreen(),
      ),
      GoRoute(
        path: Routes.reports,
        name: 'reports',
        builder: (c, s) => const ReportsScreen(),
      ),
      GoRoute(
        path: Routes.goals,
        name: 'goals',
        builder: (c, s) => const GoalsScreen(),
      ),
      GoRoute(
        path: Routes.salaryPlan,
        name: 'salary-plan',
        builder: (c, s) => const SalarySorterScreen(),
      ),
      GoRoute(
        path: '${Routes.goals}/:id',
        name: 'goal',
        builder: (c, s) => GoalDetailScreen(goalId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.privacy,
        name: 'privacy',
        builder: (c, s) => const PrivacyScreen(),
      ),
      GoRoute(
        path: Routes.learningPreview,
        name: 'learning-preview',
        builder: (c, s) => const LearningPreviewScreen(),
      ),
      GoRoute(
        path: Routes.settings,
        name: 'settings',
        builder: (c, s) => const SettingsScreen(),
      ),
      GoRoute(path: Routes.ai, name: 'ai', builder: (c, s) => const AiScreen()),
      GoRoute(
        path: Routes.connections,
        name: 'connections',
        builder: (c, s) => const ConnectionsScreen(),
      ),
      GoRoute(
        path: '/settings/:section',
        name: 'settings-section',
        builder: (c, s) => SettingsSectionScreen(s.pathParameters['section']!),
      ),
      GoRoute(
        path: Routes.tour,
        name: 'tour',
        // The tour is the intro film now (#676); the old address still works.
        pageBuilder: (c, s) => fade(
          s,
          const FilmRouteScreen(film: FilmKind.intro, source: FilmSource.tour),
        ),
      ),
      GoRoute(
        path: Routes.filmIntro,
        name: 'film-intro',
        pageBuilder: (c, s) => fade(
          s,
          FilmRouteScreen(
            film: FilmKind.intro,
            source: FilmSource.parse(s.uri.queryParameters['from']),
          ),
        ),
      ),
      GoRoute(
        path: Routes.filmPlus,
        name: 'film-plus',
        pageBuilder: (c, s) => fade(
          s,
          FilmRouteScreen(
            film: FilmKind.plus,
            source: FilmSource.parse(s.uri.queryParameters['from']),
          ),
        ),
      ),
      GoRoute(
        path: Routes.budgetSetup,
        name: 'budget-setup',
        builder: (c, s) => const BudgetSetupScreen(),
      ),
      GoRoute(
        path: Routes.budgetImport,
        name: 'budget-import',
        builder: (c, s) => const BudgetImportScreen(),
      ),
      GoRoute(
        path: Routes.budgetPlan,
        name: 'budget-plan',
        builder: (c, s) => const BudgetPlanScreen(),
      ),
      GoRoute(
        path: Routes.categories,
        name: 'categories',
        builder: (c, s) => const CategoriesScreen(),
      ),
      GoRoute(
        path: Routes.automations,
        name: 'automations',
        builder: (c, s) => const AutomationsScreen(),
      ),
      GoRoute(
        path: Routes.whichCard,
        name: 'which-card',
        builder: (c, s) => WhichCardScreen(params: s.uri.queryParameters),
      ),
      GoRoute(
        path: Routes.cardsRanked,
        name: 'cards-ranked',
        builder: (c, s) => const RankedCardsScreen(),
      ),
      GoRoute(
        path: Routes.benefits,
        name: 'benefits',
        builder: (c, s) => const BenefitsWalletScreen(),
      ),
      GoRoute(
        path: Routes.household,
        name: 'household',
        builder: (c, s) => const HouseholdScreen(),
      ),
      GoRoute(
        path: Routes.family,
        name: 'family',
        // Family is part of Household now (members, invites); old links
        // land there.
        builder: (c, s) => const HouseholdScreen(),
      ),
      GoRoute(
        path: Routes.legacy,
        name: 'legacy',
        builder: (c, s) => const SecureScreen(child: VaultScreen()),
      ),
      GoRoute(
        path: Routes.statements,
        name: 'statements',
        builder: (c, s) => const StatementsScreen(),
      ),
      GoRoute(
        path: '${Routes.wealthSection}/:id',
        name: 'wealth-section',
        builder: (c, s) => WealthSectionScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '${Routes.jewellery}/:id',
        name: 'jewellery',
        builder: (c, s) =>
            JewelleryDetailScreen(itemId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '${Routes.document}/:id',
        name: 'document',
        builder: (c, s) => SecureScreen(
          child: DocumentDetailScreen(docId: s.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '${Routes.fund}/:id',
        name: 'fund',
        builder: (c, s) => FundDetailScreen(fundId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.insurance,
        name: 'insurance',
        builder: (c, s) => const InsuranceScreen(),
      ),
      GoRoute(
        path: '${Routes.group}/:id',
        name: 'group',
        builder: (c, s) => GroupScreen(groupId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '${Routes.person}/:key',
        name: 'person',
        builder: (c, s) => PersonScreen(personKey: s.pathParameters['key']!),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                name: 'home',
                builder: (c, s) =>
                    const TabBackdrop(tab: PulseTab.home, child: HomeScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.budget,
                name: 'budget',
                builder: (c, s) => const TabBackdrop(
                  tab: PulseTab.budget,
                  child: BudgetScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.cards,
                name: 'cards',
                builder: (c, s) => TabBackdrop(
                  tab: PulseTab.cards,
                  child: CardsScreen(pane: s.uri.queryParameters['pane']),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.splits,
                name: 'splits',
                builder: (c, s) => const TabBackdrop(
                  tab: PulseTab.splits,
                  child: SplitsScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.wealth,
                name: 'wealth',
                builder: (c, s) => const TabBackdrop(
                  tab: PulseTab.wealth,
                  child: WealthScreen(),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  return router;
}

final _pushing = <String>{};

/// Back that never throws: screens opened by a deep link, a notification or
/// `go()` have nothing to pop, so they return to [fallback] instead.
extension PulseNav on BuildContext {
  void popOrHome([String fallback = Routes.home]) =>
      canPop() ? pop() : go(fallback);

  /// Push [location] unless it is already open or opening, so a double tap
  /// (or a tap during the open animation) cannot stack the same screen twice,
  /// which needs one Back per copy.
  void pushOnce(String location) {
    if (!_pushing.add(location)) return;
    GoRouter.of(this)
        .push<void>(location)
        .whenComplete(() => _pushing.remove(location));
  }
}
