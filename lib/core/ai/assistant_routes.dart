import '../router/router.dart';
import 'assistant_catalog.dart';

/// Where each screen name the assistant may use opens in the app.
const assistantRoutes = <String, String>{
  'home': Routes.home,
  'budget': Routes.budget,
  'budget_setup': Routes.budgetSetup,
  'budget_import': Routes.budgetImport,
  'categories': Routes.categories,
  'rules': Routes.automations,
  'activity': Routes.activity,
  'review': Routes.review,
  'cards': Routes.cards,
  'best_cards': Routes.cardsRanked,
  'which_card': Routes.whichCard,
  'splits': Routes.splits,
  'wealth': Routes.wealth,
  'goals': Routes.goals,
  'subscriptions': Routes.recurring,
  'reports': Routes.reports,
  'remittances': Routes.remittances,
  'statements': Routes.statements,
  'household': Routes.household,
  'family': Routes.family,
  'vault': Routes.legacy,
  'connections': Routes.connections,
  'backup': Routes.backup,
  'sync': Routes.sync,
  'privacy': Routes.privacy,
  'ai': Routes.ai,
  'plus': Routes.plus,
  'settings': Routes.settings,
};

/// Route for a screen name, or null when the name is not one the assistant
/// may open.
String? routeForScreen(String screen) =>
    assistantScreens.contains(screen) ? assistantRoutes[screen] : null;
