export '../../core/demo/demo_gate.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../capture/providers.dart';
import '../../core/analytics/analytics.dart';
import '../../core/demo/demo_gate.dart';
import '../../core/router/router.dart';
import '../auth/session.dart';
import '../../data/demo_seed.dart';
import '../../data/local/database.dart';
import '../../data/providers.dart';
import '../onboarding/start_choice.dart';
import '../tour/tour_progress.dart';

/// What the person tapped in the demo. Each names the screen to open once
/// the app is theirs (null: the usual setup, cards first) and the words on
/// the "Make it yours" page.
enum DemoAction {
  start(
    'start',
    'Make it yours',
    'Start with your own money. Pulse fills itself from your bank texts, Wallet taps and statements.',
  ),
  addPayment(
    'add_payment',
    'Log your own payments',
    'Pulse logs your payments from bank texts and Wallet taps. You can add any it misses by hand.',
  ),
  cards(
    'cards',
    'Add your own cards',
    'Tap the cards you hold and Pulse tells you which one to use for every buy.',
  ),
  budget(
    'budget',
    'Build your own budget',
    'Pulse builds it from your salary and your real spending. You can change any number.',
    Routes.budgetSetup,
  ),
  splits(
    'splits',
    'Split with your real friends',
    'Start a group or join a friend\'s with their code. Only your share counts in your budget.',
    Routes.splits,
  ),
  wealth(
    'wealth',
    'Track your own savings',
    'Add gold, funds, property and loans. It all adds up into one number.',
    Routes.wealth,
  ),
  capture(
    'capture',
    'Fill Pulse from your bank',
    'Set up bank texts, Wallet taps or Gmail once, and payments log themselves.',
  ),
  account(
    'account',
    'Make it yours',
    'Backup, family and syncing need your own account.',
  );

  const DemoAction(this.key, this.title, this.line, [this.next]);

  /// Analytics value for `demo_exit_tapped`.
  final String key;
  final String title;
  final String line;

  /// Screen to open after sign-in. Null: cards, then payments setup.
  final String? next;

  static DemoAction parse(String? v) =>
      DemoAction.values.where((a) => a.key == v).firstOrNull ??
      DemoAction.start;
}

/// Screens that would create something real. In the demo the router sends
/// them to the "Make it yours" page instead.
DemoAction? demoBlockedRoute(String path) {
  bool under(String r) => path == r || path.startsWith('$r/');
  if (under(Routes.budgetSetup) || under(Routes.budgetImport)) {
    return DemoAction.budget;
  }
  if (under(Routes.applePaySetup) ||
      under(Routes.captureGuide) ||
      under(Routes.gmailFill) ||
      under(Routes.statements) ||
      under(Routes.connections)) {
    return DemoAction.capture;
  }
  if (under(Routes.backup) ||
      under(Routes.sync) ||
      under(Routes.restore) ||
      under(Routes.family) ||
      under(Routes.household) ||
      under(Routes.legacy) ||
      // The paywall comes after the person has their own Pulse set up and
      // has seen what it found, never in the demo (#339).
      under(Routes.plus) ||
      under(Routes.ai)) {
    return DemoAction.account;
  }
  return null;
}

String makeItYoursLocation(DemoAction a) =>
    Uri(path: Routes.makeItYours, queryParameters: {'for': a.key}).toString();

/// In the demo, a real action opens "Make it yours" instead and returns true;
/// the caller then does nothing else. Outside the demo it returns false.
bool demoTakesOver(BuildContext context, DemoAction action) {
  final session = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(sessionProvider);
  if (!session.demo) return false;
  final router = GoRouter.maybeOf(rootNavigatorKey.currentContext ?? context);
  router?.push(makeItYoursLocation(action));
  return true;
}

/// Leaves the demo for the person's own ledger: the demo household is
/// dropped (its in-memory ledger is left for the next launch to forget, as
/// screens may still be finishing a read of it), anything captured meanwhile is handed to the real pipeline, and
/// the router moves on to sign-in (or straight to setup without a backend).
Future<void> leaveDemo(WidgetRef ref, DemoAction action) async {
  final session = ref.read(sessionProvider);
  if (!session.demo) return;
  ref.read(analyticsProvider).track(AnalyticsEvent.demoExitTapped(action.key));
  ref.read(databaseHolderProvider.notifier).useOwn();
  DemoGate.db = null;
  try {
    await ref
        .read(tourKvProvider)
        .write(startChoiceKey, StartChoice.fresh.name);
  } catch (_) {}
  session.leaveDemo(next: action.next);
  // The demo stands in for the first-run tour, so walkthroughs and Home
  // cards start on the person's own money (#660). Set in the same turn as
  // leaving: no frame (so no Home visit) comes in between.
  await ref.read(tourProgressProvider.notifier).markTourSeen();
  // Anything a shortcut or bank text sent while the demo showed was kept.
  try {
    await ref.read(captureServiceProvider).flush();
  } catch (_) {}
}

/// From the sign-in screen, back to looking around (nothing of the person's
/// own exists yet). The household is made fresh.
Future<void> returnToDemo(WidgetRef ref) async {
  final session = ref.read(sessionProvider);
  if (session.demo || session.signedIn) return;
  final PulseDatabase demo;
  try {
    demo = await openDemoHousehold();
  } catch (_) {
    return;
  }
  DemoGate.db = demo;
  ref.read(databaseHolderProvider.notifier).useDemo(demo);
  session.backToDemo();
}
