// Where the films show (#676): the intro film plays by itself on a new
// install's Welcome page, never on an upgrade from the tester build or for
// a returning person, never when a link opened the app; the Welcome choices
// work at any moment of it; the paywall and Settings open the films full
// screen; /tour plays the intro; opt-in analytics follow the schema.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/analytics/event_schema.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/film/film_chapter.dart';
import 'package:pulse/features/film/film_routes.dart';
import 'package:pulse/features/film/intro_chapters.dart';
import 'package:pulse/features/film/plus_film.dart';

import '../qa/harness.dart';

Future<PulseDatabase> _demo() async {
  final db = await openDemoHousehold(
    open: () => PulseDatabase(NativeDatabase.memory()),
    bundledCatalog: () async =>
        File('assets/catalog/cards.json').readAsStringSync(),
  );
  DemoGate.db = db;
  return db;
}

const _pro = Size(393, 852);
const _se = Size(375, 667);

final _welcome = find.byKey(const Key('welcome_title'));
final _film = find.byKey(const Key('welcome_film'));
final _summary = find.byKey(const Key('welcome_summary'));
final _watch = find.byKey(const Key('welcome_watch_intro'));
final _start = find.byKey(const Key('welcome_start'));
final _lookAround = find.byKey(const Key('welcome_demo'));
final _demoBar = find.byKey(const Key('demo_start'));
final _routeFilm = find.byKey(const Key('film_route_player'));

String _title(WidgetTester tester) => tester
    .widgetList<Text>(find.byKey(const Key('film_title')))
    .map((t) => t.data!)
    .last;

/// Launches the app on [store] as it would start on a phone.
Future<QaApp> _launch(
  WidgetTester tester,
  MemoryKvStore store, {
  String location = '/home',
  Size size = _pro,
  bool dark = false,
  double textScale = 1,
}) async {
  final session = await SessionController.load(store);
  return launchApp(
    tester,
    data: QaData.empty,
    location: location,
    session: session,
    demo: session.demo ? _demo : null,
    size: size * 3,
    dark: dark,
    textScale: textScale,
  );
}

/// The keys a phone on build 4c9b43d (the tester build, before the films)
/// holds: in the demo, past the welcome page or not ([welcomed]), or set
/// up ([setUp]).
MemoryKvStore _testerBuild({required bool welcomed, bool setUp = false}) {
  final store = MemoryKvStore();
  if (setUp) {
    store.data
      ..[SessionController.onboardedKey] = '1'
      ..['session.signed_in'] = '1'
      ..['session.connected'] = '1'
      ..[SessionController.demoKey] = '0'
      ..['session.welcomed'] = '1';
  } else {
    store.data
      ..[SessionController.demoKey] = '1'
      ..['session.welcomed'] = welcomed ? '1' : '0';
  }
  return store;
}

/// A price as the paywall writes one, or any amount per period.
final _price = RegExp(
  r'\b(AED|INR|Rs\.?|Dhs?)\s?\d|[₹$€£]\s?\d|\d\s?(AED|INR)\b|'
  r'/\s?(mo|month|yr|year)\b|\b(per|a)\s(month|year)\b|free trial',
  caseSensitive: false,
);

/// An amount per period, or one of the paywall's placeholder prices.
final _pricePerPeriod = RegExp(
  r'/\s?(mo|month|yr|year)\b|\b(per|a)\s(month|year)\b|free trial',
  caseSensitive: false,
);

Iterable<String> _shownText(WidgetTester tester) sync* {
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    final s = w.data ?? w.textSpan?.toPlainText();
    if (s != null) yield s;
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    yield w.text.toPlainText();
  }
}

/// Whether [finder]'s centre is on screen and a tap there reaches it.
void _tappable(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(rect.bottom, lessThanOrEqualTo(screen.height), reason: '$finder');
  expect(rect.top, greaterThanOrEqualTo(0), reason: '$finder');
  expect(rect.height, greaterThanOrEqualTo(44), reason: '$finder');
  final hits = tester.hitTestOnBinding(rect.center).path;
  final target = tester.renderObject(finder);
  expect(
    hits.any((e) => e.target == target) ||
        hits.any(
          (e) =>
              e.target is RenderObject &&
              _isAncestor(target, e.target as RenderObject),
        ),
    isTrue,
    reason: '$finder is covered at its centre',
  );
}

bool _isAncestor(RenderObject ancestor, RenderObject node) {
  RenderObject? n = node;
  while (n != null) {
    if (n == ancestor) return true;
    n = n.parent;
  }
  return false;
}

class _RecordingAnalytics extends NoopAnalytics {
  final events = <AnalyticsEvent>[];
  @override
  void track(AnalyticsEvent e) => events.add(e);

  List<String> get names => [for (final e in events) e.name];
  List<String> named(String name, String prop) => [
    for (final e in events)
      if (e.name == name) '${e.properties[prop]}',
  ];
}

void main() {
  tearDown(() => DemoGate.db = null);

  group('Welcome', () {
    testWidgets('a new install sees the intro film play by itself', (
      tester,
    ) async {
      final store = MemoryKvStore();
      final app = await _launch(tester, store);
      await qaGuard(app, () async {
        expect(_welcome, findsOneWidget);
        expect(_film, findsOneWidget);
        expect(_summary, findsNothing);
        expect(_title(tester), 'Payments fill themselves in');
        expect(store.data[SessionController.introFilmKey], '0');
        // It moves on by itself.
        await tester.pump(const Duration(seconds: 8));
        expect(_title(tester), 'All your cards, one place');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('watched to the end: done for good, never forced again', (
      tester,
    ) async {
      final store = MemoryKvStore();
      var app = await _launch(tester, store);
      await qaGuard(app, () async {
        // Every chapter, one second at a time so each one comes up.
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(_title(tester), 'More with Pulse Plus');
        expect(store.data[SessionController.introFilmKey], '1');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
      // Closed on the welcome page after the film: it shows again, without
      // the film, with a way to watch it.
      app = await _launch(tester, store);
      await qaGuard(app, () async {
        expect(_welcome, findsOneWidget);
        expect(_film, findsNothing);
        expect(_summary, findsOneWidget);
        expect(_watch, findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets(
      'closed mid-film on a new install: it plays again next launch',
      (tester) async {
        final store = MemoryKvStore();
        var app = await _launch(tester, store);
        await qaGuard(app, () async {
          await tester.pump(const Duration(seconds: 3));
        });
        await shutDown(tester);
        expect(store.data[SessionController.introFilmKey], '0');
        app = await _launch(tester, store);
        await qaGuard(app, () async => expect(_film, findsOneWidget));
        await shutDown(tester);
      },
    );

    testWidgets('Skip swaps the film for the words; Watch the intro brings '
        'it back', (tester) async {
      final store = MemoryKvStore();
      final app = await _launch(tester, store);
      await qaGuard(app, () async {
        await tester.pump(const Duration(seconds: 2));
        await tester.tap(find.byKey(const Key('film_skip')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(_film, findsNothing);
        expect(_summary, findsOneWidget);
        expect(store.data[SessionController.introFilmKey], '1');

        await tester.ensureVisible(_watch);
        await tester.tap(_watch);
        await tester.pump(const Duration(milliseconds: 300));
        expect(_film, findsOneWidget);
        expect(_title(tester), 'Payments fill themselves in');
        await tester.pump(const Duration(seconds: 8));
        expect(_title(tester), 'All your cards, one place');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('upgrade from the tester build, closed on the welcome page: '
        'no film plays by itself', (tester) async {
      final store = _testerBuild(welcomed: false);
      final app = await _launch(tester, store);
      await qaGuard(app, () async {
        expect(_welcome, findsOneWidget);
        expect(_film, findsNothing);
        expect(_summary, findsOneWidget);
        expect(_watch, findsOneWidget, reason: 'theirs to start');
        expect(store.data.containsKey(SessionController.introFilmKey), isFalse);
      });
      await shutDown(tester);
    });

    testWidgets('upgrade from the tester build in the demo, or set up: no '
        'Welcome and no film', (tester) async {
      for (final store in [
        _testerBuild(welcomed: true),
        _testerBuild(welcomed: true, setUp: true),
      ]) {
        final app = await _launch(tester, store);
        await qaGuard(app, () async {
          expect(_welcome, findsNothing);
          expect(_film, findsNothing);
          expect(_routeFilm, findsNothing);
          expect(
            store.data.containsKey(SessionController.introFilmKey),
            isFalse,
          );
        });
        await shutDown(tester);
      }
    });

    testWidgets('a returning person on this build never has it replayed', (
      tester,
    ) async {
      final store = MemoryKvStore();
      var app = await _launch(tester, store);
      await qaGuard(app, () async {
        await tester.pump(const Duration(seconds: 2));
        await tester.tap(_lookAround);
        await app.settle(8);
        expect(_demoBar, findsOneWidget);
      });
      await shutDown(tester);
      app = await _launch(tester, store);
      await qaGuard(app, () async {
        expect(_welcome, findsNothing);
        expect(_film, findsNothing);
        expect(_routeFilm, findsNothing);
        expect(_demoBar, findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('a link that opens a new install skips the film', (
      tester,
    ) async {
      final store = MemoryKvStore();
      final app = await _launch(
        tester,
        store,
        location: 'pulse://which-card?merchant=Cafe&amount=20',
      );
      await qaGuard(app, () async {
        expect(_welcome, findsOneWidget);
        expect(_film, findsNothing, reason: 'the link came first');
        expect(_summary, findsOneWidget);
        expect(_watch, findsOneWidget);
        expect(
          store.data[SessionController.introFilmKey],
          '0',
          reason: 'a later plain launch may still play it',
        );
      });
      await shutDown(tester);
    });

    testWidgets('Start with my money works mid-film', (tester) async {
      final store = MemoryKvStore();
      final app = await _launch(tester, store);
      await qaGuard(app, () async {
        await tester.pump(const Duration(milliseconds: 9500));
        expect(_title(tester), 'All your cards, one place');
        _tappable(tester, _start);
        await tester.tap(_start);
        await app.settle(10);
        expect(_welcome, findsNothing);
        expect(find.text('Set up Pulse'), findsOneWidget);
        expect(store.data['session.welcomed'], '1');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('Look around the demo works mid-film', (tester) async {
      final store = MemoryKvStore();
      final app = await _launch(tester, store);
      await qaGuard(app, () async {
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(_title(tester), 'Your number for today');
        _tappable(tester, _lookAround);
        await tester.tap(_lookAround);
        await app.settle(8);
        expect(_welcome, findsNothing);
        expect(_demoBar, findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('See what Plus adds opens the Plus film and comes back to '
        'Welcome', (tester) async {
      final store = MemoryKvStore();
      final app = await _launch(tester, store);
      await qaGuard(app, () async {
        for (var i = 0; i < 34; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(_title(tester), 'More with Pulse Plus');
        final link = find.byKey(const Key('film_see_plus'));
        await tester.ensureVisible(link);
        await tester.tap(link);
        await app.settle(4);
        expect(_routeFilm, findsOneWidget);
        expect(_title(tester), isNot('More with Pulse Plus'));
        await tester.tap(find.byKey(const Key('film_skip')).last);
        await app.settle(4);
        expect(_routeFilm, findsNothing);
        expect(_welcome, findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    for (final (name, size) in [('iPhone 14 Pro', _pro), ('iPhone SE', _se)]) {
      for (final dark in [false, true]) {
        testWidgets('$name, text 2.0x, ${dark ? 'dark' : 'light'}: the film '
            'plays, nothing overflows, the choices stay in reach', (
          tester,
        ) async {
          final store = MemoryKvStore();
          final app = await _launch(
            tester,
            store,
            size: size,
            dark: dark,
            textScale: 2.0,
          );
          await qaGuard(app, () async {
            expect(_film, findsOneWidget);
            for (var s = 0; s < 4; s++) {
              await tester.pump(const Duration(seconds: 3));
              _tappable(tester, _start);
              _tappable(tester, _lookAround);
            }
            expect(app.errors.drain(), isEmpty);
            await tester.tap(_start);
            await app.settle(10);
            expect(find.text('Set up Pulse'), findsOneWidget);
          });
          await shutDown(tester);
        });
      }
    }

    testWidgets('on a small phone at normal text every picture fits', (
      tester,
    ) async {
      final store = MemoryKvStore();
      final app = await _launch(tester, store, size: _se);
      await qaGuard(app, () async {
        expect(find.byKey(const Key('film_captions_only')), findsNothing);
        _tappable(tester, _start);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  });

  group('full-screen films', () {
    testWidgets('the paywall row opens the Plus film, which ends on Back to '
        'Plus', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/plus',
        size: _pro * 3,
      );
      await qaGuard(app, () async {
        final row = find.byKey(const Key('plus_see_film'));
        await tester.ensureVisible(row);
        expect(find.text('See what Plus does'), findsOneWidget);
        await tester.tap(row);
        await app.settle(4);
        expect(_routeFilm, findsOneWidget);
        final chapters = plusFilmEntriesFor();
        expect(_title(tester), chapters.first.title);
        for (var i = 0; i < chapters.length * 6 + 3; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(_title(tester), chapters.last.title);
        final done = find.byKey(const Key('film_route_done'));
        expect(done, findsOneWidget);
        expect(find.text('Back to Plus'), findsWidgets);
        await tester.tap(done);
        await app.settle(4);
        expect(_routeFilm, findsNothing);
        expect(find.byKey(const Key('plus_see_film')), findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('no price on the film routes', (tester) async {
      final offers = [
        for (final o in plusOffers) RegExp('\\b${o.priceAed}\\b'),
      ];
      for (final (route, strict) in [
        ('/film/plus?from=paywall', true),
        ('/film/intro?from=settings', false),
      ]) {
        final app = await launchApp(
          tester,
          data: QaData.empty,
          location: route,
          size: _pro * 3,
        );
        await qaGuard(app, () async {
          expect(_routeFilm, findsOneWidget);
          for (var s = 0; s < 45; s++) {
            final shown = _shownText(tester).toList();
            for (final t in shown) {
              expect(
                (strict ? _price : _pricePerPeriod).hasMatch(t),
                isFalse,
                reason: '$route shows "$t"',
              );
              if (strict) {
                for (final o in offers) {
                  expect(o.hasMatch(t), isFalse, reason: '$route: "$t"');
                }
              }
            }
            await tester.pump(const Duration(seconds: 1));
          }
          expect(app.errors.drain(), isEmpty);
        });
        await shutDown(tester);
      }
    });

    testWidgets('Settings > Help > Tour and tips opens both films', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/settings/help',
        size: _pro * 3,
      );
      await qaGuard(app, () async {
        final section = find.byKey(const Key('settings_tour_disclosure'));
        await tester.ensureVisible(section);
        final header = find
            .descendant(
              of: section,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.button == true,
              ),
            )
            .first;
        await tester.tap(header);
        await app.settle(4);

        final intro = find.byKey(const Key('settings_watch_intro'));
        await tester.ensureVisible(intro);
        await app.settle(2);
        expect(find.text('Watch the intro'), findsOneWidget);
        await tester.tap(intro);
        await app.settle(4);
        expect(_routeFilm, findsOneWidget);
        expect(_title(tester), 'Payments fill themselves in');
        expect(find.byType(AssistantButton), findsNothing);
        await tester.tap(find.byKey(const Key('film_skip')));
        await app.settle(4);
        expect(_routeFilm, findsNothing);

        final plus = find.byKey(const Key('settings_what_plus_adds'));
        await tester.ensureVisible(plus);
        await app.settle(2);
        expect(find.text('What Plus adds'), findsOneWidget);
        await tester.tap(plus);
        await app.settle(4);
        expect(_routeFilm, findsOneWidget);
        expect(_title(tester), plusFilmEntriesFor().first.title);
        await tester.tap(find.byKey(const Key('film_skip')));
        await app.settle(4);
        expect(_routeFilm, findsNothing);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('/tour plays the intro film', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/tour',
        size: _pro * 3,
      );
      await qaGuard(app, () async {
        expect(_routeFilm, findsOneWidget);
        expect(_title(tester), 'Payments fill themselves in');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('no Ask Pulse button over a film', (tester) async {
      for (final route in ['/film/intro', '/film/plus']) {
        final app = await launchApp(
          tester,
          data: QaData.empty,
          location: route,
          size: _pro * 3,
        );
        await qaGuard(app, () async {
          expect(_routeFilm, findsOneWidget);
          expect(find.byType(AssistantButton), findsNothing);
        });
        await shutDown(tester);
      }
    });
  });

  group('analytics', () {
    testWidgets('every film id, source and chapter is in the schema', (
      tester,
    ) async {
      late List<FilmChapter> intro;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            intro = introFilm(context, FilmSource.welcome);
            return const SizedBox();
          },
        ),
      );
      expect([for (final f in FilmKind.values) f.key], AnalyticsSchema.films);
      expect([
        for (final s in FilmSource.values) s.name,
      ], AnalyticsSchema.filmSources);
      final ids = {
        for (final c in intro) c.id,
        for (final e in plusFilmEntries) e.id,
      };
      expect(ids, containsAll(IntroChapterIds.all));
      expect(ids.toSet(), AnalyticsSchema.filmChapterIds.toSet());
      expect(
        AnalyticsSchema.filmChapterIds.toSet(),
        hasLength(AnalyticsSchema.filmChapterIds.length),
      );
    });

    testWidgets('a film reports started, each chapter, skipped at, '
        'completed, and the Plus tap', (tester) async {
      final session = SessionController(demo: true, welcomed: false);

      /// [screen] at '/', with Home and the Plus film to go to.
      Future<void> host(_RecordingAnalytics analytics, Widget screen) async {
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (c, s) => screen),
            GoRoute(path: Routes.home, builder: (c, s) => const Text('home')),
            GoRoute(
              path: Routes.filmPlus,
              builder: (c, s) => Text('plus ${s.uri.queryParameters['from']}'),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              analyticsProvider.overrideWithValue(analytics),
              sessionProvider.overrideWith((ref) => session),
            ],
            child: MaterialApp.router(
              theme: PulseTheme.light,
              routerConfig: router,
            ),
          ),
        );
        await tester.pump();
      }

      // Played to the end.
      final played = _RecordingAnalytics();
      await host(
        played,
        const FilmRouteScreen(film: FilmKind.plus, source: FilmSource.paywall),
      );
      expect(played.names.first, 'film_started');
      expect(played.named('film_started', 'source'), ['paywall']);
      expect(played.named('film_started', 'film'), ['plus']);
      final chapters = plusFilmEntriesFor();
      // Each chapter takes its five seconds plus a frame to start.
      for (var i = 0; i < chapters.length * 6 + 2; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(played.named('film_chapter_viewed', 'chapter'), [
        for (final e in chapters) e.id,
      ]);
      expect(played.named('film_completed', 'film'), ['plus']);
      expect(played.names, isNot(contains('film_skipped')));
      await tester.pumpWidget(const SizedBox());

      // Skipped on the second chapter of the intro.
      final skipped = _RecordingAnalytics();
      await host(
        skipped,
        const FilmRouteScreen(
          film: FilmKind.intro,
          source: FilmSource.settings,
        ),
      );
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.tap(find.byKey(const Key('film_skip')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(skipped.named('film_skipped', 'chapter'), [IntroChapterIds.cards]);
      expect(skipped.named('film_skipped', 'film'), ['intro']);
      expect(skipped.names, isNot(contains('film_completed')));
      expect(find.text('home'), findsOneWidget, reason: 'Skip closes it');
      await tester.pumpWidget(const SizedBox());

      // "See what Plus adds" at the end of the intro, opened from Settings.
      final tapped = _RecordingAnalytics();
      await host(
        tapped,
        const FilmRouteScreen(
          film: FilmKind.intro,
          source: FilmSource.settings,
        ),
      );
      for (var i = 0; i < 45; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      final link = find.byKey(const Key('film_see_plus'));
      expect(link, findsOneWidget);
      await tester.tap(link);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tapped.named('film_plus_tapped', 'source'), ['settings']);
      expect(find.text('plus intro'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    test('the film events pass the schema and carry only fixed values', () {
      final events = [
        AnalyticsEvent.filmStarted(film: 'intro', source: 'welcome'),
        AnalyticsEvent.filmChapterViewed(film: 'plus', chapter: 'plus_ask'),
        AnalyticsEvent.filmSkipped(film: 'intro', chapter: 'cards'),
        AnalyticsEvent.filmCompleted('plus'),
        AnalyticsEvent.filmPlusTapped('welcome'),
      ];
      for (final e in events) {
        final spec = AnalyticsSchema.events.firstWhere((s) => s.name == e.name);
        expect(spec.props.keys.toSet(), e.properties.keys.toSet());
      }
    });
  });
}
