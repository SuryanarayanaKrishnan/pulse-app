import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/packs/card_news.dart';
import 'package:pulse/core/packs/tips.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/card_combos.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/card_news_section.dart';

final _today = DateTime(2026, 12, 12);

Map<String, Object?> _news(String id, {String kind = 'offer_change'}) => {
  'id': id,
  'kind': kind,
  'title': 'Title $id',
  'body': 'Body $id',
  'card_ids': ['a', 7],
  'date': '2026-12-10',
  'confidence': 'corroborated',
  'url': 'https://www.reddit.com/r/x/1',
};

void main() {
  group('card news pack', () {
    test('keeps good items in order and drops bad or finished ones', () {
      final items = cardNewsFromPack({
        'version': 20261212,
        'items': [
          _news('a'),
          'not a map',
          {..._news('no-title'), 'title': ''},
          {..._news('weird'), 'kind': 'gossip'},
          {..._news('over'), 'valid_until': '2026-12-11'},
          {..._news('today'), 'valid_until': '2026-12-12'},
          {..._news('http'), 'url': 'http://evil.example'},
          _news('end', kind: 'offer_ending'),
        ],
      }, today: _today);
      expect(items.map((i) => i.id), ['a', 'today', 'http', 'end']);
      expect(items.first.cardIds, ['a']);
      expect(items.first.confidenceLabel, 'Several members report it');
      expect(items[2].url, isNull);
      expect(items.last.isEnding, isTrue);
    });

    test('missing or malformed packs give an empty list', () {
      expect(cardNewsFromPack(null, today: _today), isEmpty);
      expect(
        cardNewsFromPack({'version': 1, 'items': 'x'}, today: _today),
        isEmpty,
      );
    });
  });

  group('card combos from the backend', () {
    final bundled = <String, Object?>{
      'as_of': '2026-12-03',
      'items': <Object?>[],
    };

    test('a newer well formed pack wins over the bundled copy', () {
      final pack = {'version': 20261212, 'as_of': '2026-12-07', 'items': []};
      expect(pickComboDoc(pack: pack, bundled: bundled), same(pack));
    });

    test('an older, malformed or missing pack falls back to bundled', () {
      expect(
        pickComboDoc(
          pack: {'as_of': '2026-11-01', 'items': []},
          bundled: bundled,
        ),
        same(bundled),
      );
      expect(
        pickComboDoc(pack: {'as_of': '2026-12-09'}, bundled: bundled),
        same(bundled),
      );
      expect(pickComboDoc(pack: null, bundled: bundled), same(bundled));
      expect(pickComboDoc(pack: null, bundled: null), isNull);
    });

    test('one malformed item never empties the list', () {
      final doc = jsonDecode(
        File('assets/catalog/combos.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final good = parseComboDoc(doc, now: _today);
      expect(good, isNotEmpty);
      final broken = {
        ...doc,
        'items': [
          {'id': 1},
          'junk',
          ...(doc['items']! as List),
        ],
      };
      expect(parseComboDoc(broken, now: _today).length, good.length);
    });
  });

  test('tips copied for older builds are skipped in this build', () {
    final tips = tipsFromPack({
      'version': 2026121201,
      'items': [
        {
          'id': 'derived-x',
          'title': 'Card item',
          'body': 'b',
          'audience': 'all',
          'derived': true,
        },
        {'id': 'hand', 'title': 'Hand tip', 'body': 'b', 'audience': 'all'},
      ],
    });
    expect(tips.map((t) => t.id), ['hand']);
  });

  testWidgets('card news lists changes, skips ending offers, opens', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    final items = [
      for (final id in ['a', 'b', 'c', 'd', 'e'])
        CardNewsItem.tryParse(_news(id), _today)!,
      CardNewsItem.tryParse(_news('end', kind: 'offer_ending'), _today)!,
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cardNewsProvider.overrideWith((ref) => items)],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const Scaffold(
            body: SingleChildScrollView(child: CardNewsSection()),
          ),
        ),
      ),
    );
    expect(find.text('Card news'), findsOneWidget);
    expect(find.byKey(const Key('card_news_a')), findsOneWidget);
    expect(find.byKey(const Key('card_news_e')), findsNothing);
    expect(find.byKey(const Key('card_news_end')), findsNothing);
    expect(find.text('See all 5'), findsOneWidget);
    await tester.tap(find.byKey(const Key('card_news_a')));
    await tester.pumpAndSettle();
    expect(find.text('Body a'), findsOneWidget);
    expect(find.text('Open the source'), findsOneWidget);
  });

  testWidgets('no news shows nothing', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cardNewsProvider.overrideWith((ref) => const [])],
        child: const MaterialApp(home: Scaffold(body: CardNewsSection())),
      ),
    );
    expect(find.byKey(const Key('card_news_section')), findsNothing);
  });
}
