import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/data/models.dart' show AssetKind;
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/discover/feature_catalog.dart';

/// #669: Search covers every feature. Every screen a person can reach is in
/// the catalog, or listed here with the reason it is not; and every catalog
/// entry opens a screen that exists. A new screen without an entry fails
/// here until it gets one (or a reason).

/// Screens that are not catalog entries, and why.
const _exempt = <String, String>{
  // The five tabs are always on screen.
  Routes.home: 'tab',
  Routes.budget: 'tab',
  Routes.cards: 'tab',
  Routes.splits: 'tab',
  Routes.wealth: 'tab',
  // First run: passed once, never looked for.
  Routes.onboarding: 'first run',
  Routes.welcome: 'first run',
  Routes.signIn: 'first run (and when a feature asks for an account)',
  Routes.connect: 'first run (the setup list before the app opens)',
  Routes.makeItYours: 'demo only: what a real action asks first',
  Routes.everythingFound: 'result of filling past months; Home links to it',
  // Steps inside a flow that has its own entry.
  Routes.setupCards: 'a step of Finish setting up',
  Routes.setupMoney: 'a step of Finish setting up',
  Routes.setupVoice: 'a step of Finish setting up',
  Routes.applePaySetup: 'set up from Connections ("apple pay" finds it)',
  '${Routes.captureGuide}/:source': 'set up from Connections',
  Routes.gmailFill: 'set up from Connections ("gmail" finds it)',
  Routes.appleIngest: 'where a Wallet tap or bank text lands, not a screen',
  Routes.reviewStack: 'a mode of Review',
  Routes.backupSetup: 'a step of Backup',
  Routes.restore: 'from Backup ("restore" finds it)',
  Routes.plusBilling: 'a step of Pulse Plus',
  Routes.tour: 'old link, plays the intro film',
  Routes.filmIntro: 'Help and about > Watch the intro ("intro" finds it)',
  Routes.filmPlus: 'Help and about > What Plus adds, and the paywall',
  Routes.family: 'old link, opens Household',
  '/settings/:section': 'Settings menus; each row on them is its own entry',
  // One item's page: reached from its list.
  '${Routes.goals}/:id': 'one goal',
  '${Routes.jewellery}/:id': 'one piece of jewellery',
  '${Routes.document}/:id': 'one document',
  '${Routes.fund}/:id': 'one fund',
  '${Routes.group}/:id': 'one split group',
  '${Routes.person}/:key': 'one person you split with',
  // Checked section by section below.
  '${Routes.wealthSection}/:id': 'Wealth sections, checked one by one',
};

/// Wealth sections (`/wealth-section/<id>`) with no entry of their own.
const _exemptSections = <String, String>{
  'other': 'the catch-all for assets of no other kind',
  'goals': 'the same Goals the Goals entry opens',
  'insuranceValue': 'the same policies the Insurance entry opens',
};

/// Section ids `/wealth-section/<id>` understands (WealthSectionScreen).
final _sectionIds = {
  for (final k in AssetKind.values) k.name,
  'goals',
  'plan',
  'papers',
};

/// Section names `/settings/<section>` understands (SettingsSectionScreen).
const _settingsSections = {'money', 'family', 'data', 'look', 'help', 'tips'};

/// Every path the router knows, nested routes joined to their parents.
List<String> _routerPaths() {
  final router = buildRouter(
    session: SessionController(onboarded: true, connected: true),
    analytics: NoopAnalytics(),
  );
  addTearDown(router.dispose);
  final out = <String>[];
  void walk(List<RouteBase> routes, String parent) {
    for (final r in routes) {
      var base = parent;
      if (r is GoRoute) {
        base = r.path.startsWith('/')
            ? r.path
            : '${parent == '/' ? '' : parent}/${r.path}';
        out.add(base);
      }
      walk(r.routes, base);
    }
  }

  walk(router.configuration.routes, '');
  return out;
}

bool _matches(String pattern, String path) {
  final a = pattern.split('/');
  final b = path.split('/');
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].startsWith(':')) continue;
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _path(PulseFeature f) => Uri.parse(f.route).path;

void main() {
  test('every screen is in Search or has a reason not to be', () {
    final paths = _routerPaths();
    expect(paths, isNotEmpty);
    final covered = {for (final f in pulseFeatures) _path(f)};
    final missing = [
      for (final p in paths.toSet())
        if (!_exempt.containsKey(p) && !covered.contains(p)) p,
    ];
    expect(
      missing,
      isEmpty,
      reason:
          'Add a catalog entry (lib/features/discover/feature_catalog.dart) '
          'or a reason in _exempt',
    );
  });

  test('every Wealth section is in Search or has a reason not to be', () {
    for (final id in _sectionIds) {
      if (_exemptSections.containsKey(id)) continue;
      expect(
        pulseFeatures.where((f) => _path(f) == '${Routes.wealthSection}/$id'),
        isNotEmpty,
        reason: 'Wealth section "$id"',
      );
    }
  });

  test('the exempt list holds no stale screens', () {
    final paths = _routerPaths().toSet();
    for (final p in _exempt.keys) {
      expect(paths, contains(p), reason: '$p is exempt but not a route');
    }
  });

  test('every entry opens a screen that exists', () {
    final paths = _routerPaths();
    for (final f in pulseFeatures) {
      final path = _path(f);
      final hits = paths.where((p) => _matches(p, path)).toList();
      expect(hits, isNotEmpty, reason: '${f.id}: ${f.route}');
      if (path.startsWith('${Routes.wealthSection}/')) {
        expect(
          _sectionIds,
          contains(path.split('/').last),
          reason: '${f.id}: no such Wealth section',
        );
      }
      if (!hits.contains(path) && hits.contains('/settings/:section')) {
        expect(
          _settingsSections,
          contains(path.split('/').last),
          reason: '${f.id}: no such Settings section',
        );
      }
    }
  });

  test('a tab entry is switched to, everything else is pushed', () {
    expect(featureById('cash-flow').isTab, isTrue);
    expect(featureById('credit').isTab, isTrue);
    expect(featureById('offers').isTab, isTrue);
    expect(featureById('app-lock').isTab, isFalse);
    expect(featureById('wealth-gold').isTab, isFalse);
  });
}
