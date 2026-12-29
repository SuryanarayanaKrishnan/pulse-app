import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/local/ocr_service.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/discover/feature_catalog.dart';
import 'package:pulse/features/discover/feature_news.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/tour_progress.dart';

/// "Hidden features are too hidden" (Dec 18): Search lists what is built
/// now, marks what is new, and finds Household from the words a couple
/// would type.
List<String> _found(String q) =>
    pulseFeatures.where((f) => f.matches(q)).map((f) => f.id).toList();

MemoryKvStore _seenAll() {
  final kv = MemoryKvStore()..data['tour.seen'] = '1';
  for (final t in TipTab.values) {
    kv.data['tips.seen.${t.key}'] = '1';
  }
  for (final s in CoachScreen.values) {
    kv.data['coach.seen.${s.key}'] = '1';
  }
  return kv;
}

void main() {
  test('partner, shared card and cap words find Household', () {
    for (final q in [
      'partner',
      'wife',
      'husband',
      'family',
      'shared card',
      'cap',
      'cashback cap',
      'supplementary',
      'joint budget',
    ]) {
      final hits = _found(q);
      expect(
        hits.contains('household') || hits.contains('household-caps'),
        isTrue,
        reason: '"$q" should find Household',
      );
    }
    expect(_found('shared card'), contains('household-caps'));
    expect(_found('supplementary'), contains('household-caps'));
    expect(featureById('household-caps').route, Routes.household);
  });

  test('every feature built in the last two builds has an entry', () {
    for (final id in [
      'card-scan',
      'quick-add',
      'ask-pulse',
      'shop-logos',
      'benefits',
      'subscriptions',
      'salary-plan',
      'roundups',
      'household-caps',
    ]) {
      expect(pulseFeatures.where((f) => f.id == id), hasLength(1), reason: id);
    }
    expect(_found('scan'), contains('card-scan'));
    expect(_found('logos'), contains('shop-logos'));
    expect(_found('renewal'), contains('subscriptions'));
    expect(_found('perks'), contains('benefits'));
    expect(_found('saved chats'), contains('ask-pulse'));
    expect(featureById('ask-pulse').action, FeatureAction.askPulse);
    expect(featureById('quick-add').action, FeatureAction.quickAdd);
    expect(featureById('card-scan').action, FeatureAction.scanCard);
    expect(featureById('subscriptions').route, '${Routes.recurring}?view=subs');
    expect(featureById('benefits').route, Routes.benefits);
  });

  test('ids are unique and every entry says which release added it', () {
    final ids = [for (final f in pulseFeatures) f.id];
    expect(ids.toSet(), hasLength(ids.length));
    for (final f in pulseFeatures) {
      expect(
        f.addedIn,
        inInclusiveRange(1, currentFeatureRelease),
        reason: f.id,
      );
    }
  });

  testWidgets('Search marks new features and opens them', (tester) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Updated from a release before every entry, and Household was already
    // opened: everything else is New.
    final kv = _seenAll()
      ..data[FeatureNewsKeys.newSince] = '0'
      ..data['${FeatureNewsKeys.usedPrefix}household'] = '1';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tourKvProvider.overrideWithValue(kv),
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
          ocrServiceProvider.overrideWithValue(FakeOcr('')),
          sessionProvider.overrideWith(
            (ref) => SessionController(
              onboarded: true,
              signedIn: true,
              connected: true,
            ),
          ),
        ],
        child: const PulseApp(initialLocation: '/home'),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await settle();
    await tester.tap(find.byKey(const Key('open_search')));
    await settle();
    await tester.enterText(find.byKey(const Key('features-search')), 'scan');
    await settle();
    expect(find.byKey(const Key('feature-card-scan')), findsOneWidget);
    expect(find.byKey(const Key('new-card-scan')), findsOneWidget);
    expect(find.text('New'), findsWidgets);

    // Household was opened already: no marker beside it.
    await tester.enterText(find.byKey(const Key('features-search')), 'wife');
    await settle();
    expect(find.byKey(const Key('feature-household')), findsOneWidget);
    expect(find.byKey(const Key('new-household')), findsNothing);
    expect(find.byKey(const Key('new-household-caps')), findsOneWidget);

    // A sheet feature opens its sheet, not a screen.
    await tester.enterText(find.byKey(const Key('features-search')), 'scan');
    await settle();
    await tester.tap(find.byKey(const Key('feature-card-scan')));
    await settle();
    expect(find.byKey(const Key('features-search')), findsNothing);
    expect(find.byKey(const Key('scan_card')), findsOneWidget);
    expect(
      kv.data['${FeatureNewsKeys.usedPrefix}card-scan'],
      '1',
      reason: 'opened from Search: no longer New',
    );
    expect(tester.takeException(), isNull);
  });
}
