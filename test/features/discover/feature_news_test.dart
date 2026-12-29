import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/discover/all_features_sheet.dart';
import 'package:pulse/features/discover/feature_catalog.dart';
import 'package:pulse/features/discover/feature_news.dart';
import 'package:pulse/features/tour/tour_progress.dart';

/// #669: "New" in Search means "came in this phone's latest update and not
/// opened yet". Never on a fresh install. An install from before this was
/// kept (the tester build, 4c9b43d) counts as having seen what that build
/// had.

PulseFeature _feature(String id, int addedIn, {String? route}) => PulseFeature(
  id: id,
  title: id,
  subtitle: '',
  icon: Icons.star_outline,
  route: route ?? '/$id',
  group: 'Test',
  addedIn: addedIn,
);

/// What a phone that ran the tester build has stored (no feature keys).
MemoryKvStore _testerBuildInstall() => MemoryKvStore()
  ..data['session.onboarded'] = '1'
  ..data['session.demo'] = '0'
  ..data['session.welcomed'] = '1'
  ..data['tips.seen.home'] = '1';

class _BrokenKv implements KvStore {
  @override
  Future<String?> read(String key) => throw StateError('no storage');
  @override
  Future<void> write(String key, String value) =>
      throw StateError('no storage');
  @override
  Future<void> remove(String key) => throw StateError('no storage');
}

Future<ProviderContainer> _container(KvStore kv) async {
  final c = ProviderContainer(
    overrides: [tourKvProvider.overrideWithValue(kv)],
  );
  addTearDown(c.dispose);
  c.read(featureNewsProvider);
  await c.read(featureNewsProvider.notifier).ready;
  return c;
}

void main() {
  group('stampFeatureRelease', () {
    test('a fresh install has nothing new', () async {
      final kv = MemoryKvStore();
      await stampFeatureRelease(kv, current: 3);
      expect(kv.data[FeatureNewsKeys.installRelease], '3');
      expect(kv.data[FeatureNewsKeys.lastReleaseSeen], '3');
      expect(kv.data[FeatureNewsKeys.newSince], '3');
    });

    test(
      'an update from the tester build counts what it had as seen',
      () async {
        final kv = _testerBuildInstall();
        await stampFeatureRelease(kv, current: 3);
        expect(kv.data[FeatureNewsKeys.installRelease], '$testerBuildRelease');
        expect(kv.data[FeatureNewsKeys.newSince], '$testerBuildRelease');
        expect(kv.data[FeatureNewsKeys.lastReleaseSeen], '3');
      },
    );

    test('any trace of an earlier run counts as an update', () async {
      for (final key in [
        'session.onboarded',
        'session.demo',
        'session.welcomed',
        'session.signed_in',
        'session.connected',
        'session.sign_in_skipped',
        'tour.seen',
        'start.choice',
        'tips.seen.budget',
      ]) {
        final kv = MemoryKvStore()..data[key] = '1';
        await stampFeatureRelease(kv, current: 3);
        expect(
          kv.data[FeatureNewsKeys.newSince],
          '$testerBuildRelease',
          reason: key,
        );
      }
    });

    test('the next update marks what came after the release it ran', () async {
      final kv = MemoryKvStore();
      await stampFeatureRelease(kv, current: 2);
      await stampFeatureRelease(kv, current: 4);
      expect(kv.data[FeatureNewsKeys.newSince], '2');
      expect(kv.data[FeatureNewsKeys.lastReleaseSeen], '4');
      expect(kv.data[FeatureNewsKeys.installRelease], '2');
    });

    test('launching the same release again changes nothing', () async {
      final kv = MemoryKvStore();
      await stampFeatureRelease(kv, current: 2);
      await stampFeatureRelease(kv, current: 3);
      final before = Map.of(kv.data);
      await stampFeatureRelease(kv, current: 3);
      expect(kv.data, before);
    });

    test('going back to an older build marks nothing new', () async {
      final kv = MemoryKvStore();
      await stampFeatureRelease(kv, current: 3);
      await stampFeatureRelease(kv, current: 2);
      expect(kv.data[FeatureNewsKeys.newSince], '2');
      expect(kv.data[FeatureNewsKeys.lastReleaseSeen], '2');
    });

    test('no storage: no throw', () async {
      await stampFeatureRelease(_BrokenKv());
    });
  });

  group('FeatureNews.isNew', () {
    test('only what is later than the mark, and not yet used', () {
      const news = FeatureNews(loaded: true, newSince: 2, used: {'b'});
      expect(news.isNew(_feature('a', 3)), isTrue);
      expect(news.isNew(_feature('b', 3)), isFalse, reason: 'used');
      expect(news.isNew(_feature('c', 2)), isFalse);
      expect(news.isNew(_feature('d', 1)), isFalse);
    });

    test('nothing before it is read, or when it was never stamped', () {
      expect(const FeatureNews(newSince: 0).isNew(_feature('a', 3)), isFalse);
      expect(const FeatureNews(loaded: true).isNew(_feature('a', 3)), isFalse);
    });
  });

  test('a fresh install of this build marks no catalog feature new', () async {
    final kv = MemoryKvStore();
    await stampFeatureRelease(kv);
    final c = await _container(kv);
    final news = c.read(featureNewsProvider);
    expect(news.loaded, isTrue);
    expect([
      for (final f in pulseFeatures)
        if (news.isNew(f)) f.id,
    ], isEmpty);
  });

  test(
    'an update from the tester build marks nothing it already had',
    () async {
      final kv = _testerBuildInstall();
      await stampFeatureRelease(kv);
      final c = await _container(kv);
      final news = c.read(featureNewsProvider);
      for (final f in pulseFeatures.where(
        (f) => f.addedIn <= testerBuildRelease,
      )) {
        expect(news.isNew(f), isFalse, reason: f.id);
      }
    },
  );

  group('used', () {
    test(
      'opening a new feature clears its mark, and it stays cleared',
      () async {
        final kv = MemoryKvStore()..data[FeatureNewsKeys.newSince] = '0';
        var c = await _container(kv);
        final sync = featureById('sync');
        expect(c.read(featureNewsProvider).isNew(sync), isTrue);
        await c.read(featureNewsProvider.notifier).noteUsed('sync');
        expect(c.read(featureNewsProvider).isNew(sync), isFalse);
        expect(kv.data['${FeatureNewsKeys.usedPrefix}sync'], '1');

        c = await _container(kv);
        expect(c.read(featureNewsProvider).isNew(sync), isFalse);
      },
    );

    test('a feature that is not new writes nothing', () async {
      final kv = MemoryKvStore()
        ..data[FeatureNewsKeys.newSince] = '$currentFeatureRelease';
      final c = await _container(kv);
      await c.read(featureNewsProvider.notifier).noteUsed('sync');
      expect(
        kv.data.keys.where((k) => k.startsWith(FeatureNewsKeys.usedPrefix)),
        isEmpty,
      );
    });

    test(
      'opening its screen by any route counts; tabs and sheets do not',
      () async {
        final kv = MemoryKvStore()..data[FeatureNewsKeys.newSince] = '0';
        final c = await _container(kv);
        final n = c.read(featureNewsProvider.notifier);
        await n.noteOpened(Routes.sync);
        await n.noteOpened(Routes.home);
        await n.noteOpened(Routes.budget);
        final news = c.read(featureNewsProvider);
        expect(news.isNew(featureById('sync')), isFalse);
        // Home is always open: Quick add and Say it live there as sheets.
        expect(news.isNew(featureById('quick-add')), isTrue);
        expect(news.isNew(featureById('say-it')), isTrue);
        // Cash flow sits on the Budget tab, which opens all the time.
        expect(news.isNew(featureById('cash-flow')), isTrue);
      },
    );

    test('a view counts for its own feature only (#662)', () async {
      final kv = MemoryKvStore()..data[FeatureNewsKeys.newSince] = '0';
      final c = await _container(kv);
      final n = c.read(featureNewsProvider.notifier);
      await n.noteOpened(Routes.activity);
      await n.noteOpened(Routes.recurring);
      var news = c.read(featureNewsProvider);
      expect(news.isNew(featureById('calendar')), isTrue);
      expect(news.isNew(featureById('subscriptions')), isTrue);
      await n.noteOpened('${Routes.activity}?view=calendar');
      await n.noteOpened('${Routes.recurring}?view=subs');
      // A tab's own pane counts, though the tab itself does not.
      await n.noteOpened('${Routes.cards}?pane=combos');
      news = c.read(featureNewsProvider);
      expect(news.isNew(featureById('calendar')), isFalse);
      expect(news.isNew(featureById('subscriptions')), isFalse);
      expect(news.isNew(featureById('combos')), isFalse);
      expect(news.isNew(featureById('offers')), isTrue);
    });

    test('unreadable storage: nothing is new', () async {
      final c = await _container(_BrokenKv());
      final news = c.read(featureNewsProvider);
      expect(news.loaded, isTrue);
      expect(pulseFeatures.where(news.isNew), isEmpty);
    });
  });

  testWidgets('Search on a fresh install shows no New mark anywhere', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    for (final t in TipTab.values) {
      kv.data['tips.seen.${t.key}'] = '1';
    }
    for (final s in CoachScreen.values) {
      kv.data['coach.seen.${s.key}'] = '1';
    }
    // The stamp runs before the session's first-run flags, on an empty store.
    final fresh = MemoryKvStore();
    await stampFeatureRelease(fresh);
    kv.data.addAll(fresh.data);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tourKvProvider.overrideWithValue(kv),
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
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
    expect(find.byKey(const Key('features-search')), findsOneWidget);
    // Scroll through the whole list.
    final list = find.byType(Scrollable).last;
    for (var i = 0; i < 30; i++) {
      expect(find.byType(NewMark), findsNothing);
      await tester.drag(list, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.enterText(find.byKey(const Key('features-search')), 'new');
    await settle();
    expect(find.byType(NewMark), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
