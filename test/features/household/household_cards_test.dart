import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/household/household_keys.dart';
import 'package:pulse/core/household/household_store.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/demo_household.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/wallet/wallet_sections.dart'
    show partnerSwitchTitle;
import 'package:pulse/household/household_providers.dart';

/// The owner shares one card with his partner and could not tell whether
/// both people's spend counts toward one cashback cap, or what the
/// supplementary switch is for. Household now says so, per setup.
CreditCard _card(String id, String catalogId, String name) => CreditCard(
  id: id,
  issuer: 'SIB',
  name: name,
  last4: '1234',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF14213D), Color(0xFF26395F)],
  limit: 20000,
  balance: 0,
  dueDate: DateTime(2026, 12, 28),
  minDue: 0,
  rewardsLabel: 'Cashback',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: const {},
  catalogId: catalogId,
);

Future<void> _pump(
  WidgetTester tester, {
  required bool joined,
  List<CreditCard>? cards,
  Set<String> partner = const {},
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final MemoryHouseholdStore store;
  final keys = MemoryHouseholdKeyStore();
  if (joined) {
    store = await demoJoinedHousehold(() async => []);
    keys.key = Uint8List.fromList(List.filled(32, 7));
  } else {
    store = MemoryHouseholdStore(own: const []);
  }
  final overrides = <Override>[
    householdStoreProvider.overrideWithValue(store),
    householdKeyStoreProvider.overrideWithValue(keys),
    analyticsProvider.overrideWithValue(NoopAnalytics()),
    repositoryProvider.overrideWithValue(
      MockPulseRepository(latency: Duration.zero),
    ),
    kvStoreProvider.overrideWithValue(MemoryKvStore()),
    sessionProvider.overrideWith(
      (ref) =>
          SessionController(onboarded: true, signedIn: true, connected: true),
    ),
    if (cards != null) myCardsProvider.overrideWith((ref) async => cards),
    partnerCapCatalogsProvider.overrideWith((ref) async => partner),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: const PulseApp(initialLocation: '/household'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 3));
}

Future<void> _reveal(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200);
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.4);
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  testWidgets('intro says a shared card counts toward one cap, and what each '
      'button is for', (tester) async {
    await _pump(tester, joined: false);
    expect(find.text('One card, two people'), findsOneWidget);
    expect(
      find.text(
        'Spending on a card you both use counts toward one cashback cap.',
      ),
      findsOneWidget,
    );
    await _reveal(tester, find.byKey(const Key('household_needs')));
    expect(find.text('Start a household'), findsOneWidget);
    expect(find.text('Join with a code'), findsOneWidget);
    expect(
      find.text('You set it up, then invite them with a code.'),
      findsOneWidget,
    );
    expect(
      find.text('Someone invited you? Type or scan their code here.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'The other person needs Pulse on their own phone and the code you share with them.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('household home explains caps per setup', (tester) async {
    await _pump(
      tester,
      joined: true,
      cards: [_card('sib', 'sib-cashback', 'Cashback')],
    );
    await _reveal(tester, find.byKey(const Key('household_card_separate')));
    expect(find.text('Cards you share'), findsOneWidget);
    expect(find.text('One card, both of you use it'), findsOneWidget);
    expect(
      find.textContaining('Nothing to do. Every payment on it counts'),
      findsOneWidget,
    );
    expect(find.text('They hold a supplementary'), findsOneWidget);
    expect(
      find.text(
        'On their own phone: turn on "$partnerSwitchTitle" on that card. '
        'Both of you do.',
      ),
      findsOneWidget,
    );
    expect(find.text('Separate cards'), findsOneWidget);
    expect(
      find.text('Each card keeps its own cap. Nothing to do.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the supplementary row opens the card with the switch', (
    tester,
  ) async {
    await _pump(
      tester,
      joined: true,
      cards: [_card('sib', 'sib-cashback', 'Cashback')],
    );
    final row = find.byKey(const Key('household_card_supplementary'));
    await _reveal(tester, row);
    await tester.tap(row);
    await _settle(tester);
    final sw = find.byKey(const Key('partner_cap_switch'));
    await tester.scrollUntilVisible(
      sw,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(sw, findsOneWidget);
    expect(find.text(partnerSwitchTitle), findsOneWidget);
    expect(
      find.textContaining('If you both use this same card, leave this off.'),
      findsOneWidget,
    );
  });

  testWidgets('with two cards it asks which one first, and says where the '
      'switch is on', (tester) async {
    await _pump(
      tester,
      joined: true,
      cards: [
        _card('a', 'sib-cashback', 'Cashback'),
        _card('b', 'sib-smiles', 'Smiles'),
      ],
      partner: {'sib-smiles'},
    );
    final row = find.byKey(const Key('household_card_supplementary'));
    await _reveal(tester, row);
    expect(
      find.text('On for SIB Smiles. Their spend counts toward that cap.'),
      findsOneWidget,
    );
    await tester.tap(row);
    await _settle(tester);
    expect(find.text('Which card?'), findsOneWidget);
    expect(find.byKey(const Key('household_card_pick_a')), findsOneWidget);
    expect(find.byKey(const Key('household_card_pick_b')), findsOneWidget);
    expect(find.text('Switch is on'), findsOneWidget);
  });

  testWidgets('no household yet: the intro, not the cards section', (
    tester,
  ) async {
    await _pump(tester, joined: false);
    expect(find.byKey(const Key('household_cards')), findsNothing);
  });
}
