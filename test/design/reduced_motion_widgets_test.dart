import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/core/widgets/amount_text.dart';
import 'package:pulse/core/widgets/progress_ring.dart';
import 'package:pulse/core/widgets/skeleton.dart';
import 'package:pulse/data/card_util.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/rewards/reward_moment.dart';

// One theme for every pump: a fresh ThemeData would make the app's own
// AnimatedTheme run, which is not what these tests look at.
final _theme = PulseTheme.light;

/// Hosts [child] with the system reduced-motion setting on or off. The
/// setting wraps the navigator, so overlays (the reward banner) see it too.
Widget _host(Widget child, {required bool reduce}) => MaterialApp(
  theme: _theme,
  builder: (context, nav) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
    child: nav!,
  ),
  home: Scaffold(body: Center(child: child)),
);

final _card = CreditCard(
  id: 'test',
  issuer: 'TEST',
  name: 'Card',
  last4: '0000',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF000000), Color(0xFF111111)],
  limit: 10000,
  balance: 2500,
  dueDate: DateTime(2026, 12, 1),
  minDue: 100,
  rewardsLabel: 'Cashback',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: const {},
);

void main() {
  group('AmountText', () {
    Future<void> change(WidgetTester tester, {required bool reduce}) async {
      await tester.pumpWidget(_host(const AmountText(100), reduce: reduce));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_host(const AmountText(500), reduce: reduce));
    }

    testWidgets('eases to a new value normally', (tester) async {
      await change(tester, reduce: false);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(find.text(Money.aed(500, decimals: false)), findsOneWidget);
    });

    testWidgets('shows the new value at once under reduced motion', (
      tester,
    ) async {
      await change(tester, reduce: true);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text(Money.aed(500, decimals: false)), findsOneWidget);
    });
  });

  group('ProgressRing', () {
    Future<void> change(WidgetTester tester, {required bool reduce}) async {
      await tester.pumpWidget(
        _host(const ProgressRing(progress: 0.2), reduce: reduce),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _host(const ProgressRing(progress: 0.8), reduce: reduce),
      );
    }

    testWidgets('eases to a new value normally', (tester) async {
      await change(tester, reduce: false);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('shows its final value at once under reduced motion', (
      tester,
    ) async {
      await change(tester, reduce: true);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(
        find.descendant(
          of: find.byType(ProgressRing),
          matching: find.byType(TweenAnimationBuilder<double>),
        ),
        findsNothing,
      );
      final handle = tester.ensureSemantics();
      expect(tester.getSemantics(find.byType(ProgressRing)).value, '80%');
      handle.dispose();
    });
  });

  group('Skeleton', () {
    testWidgets('shimmers normally', (tester) async {
      await tester.pumpWidget(_host(const Skeleton(width: 80), reduce: false));
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('is a still block under reduced motion', (tester) async {
      await tester.pumpWidget(_host(const SkeletonList(), reduce: true));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(
        find.descendant(
          of: find.byType(Skeleton),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
      );
    });

    testWidgets('starts shimmering when reduced motion is turned off', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const Skeleton(width: 80), reduce: true));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(_host(const Skeleton(width: 80), reduce: false));
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
    });
  });

  group('reward banner', () {
    final moment = RewardMoment(
      merchant: 'Test Cafe',
      amount: 42,
      card: _card,
      category: SpendCategory.dining,
      earned: 2.1,
      rate: 5,
    );

    Future<void> show(WidgetTester tester, {required bool reduce}) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
          reduce: reduce,
        ),
      );
      showRewardBanner(ctx, moment);
      await tester.pump();
    }

    testWidgets('drops in with motion normally', (tester) async {
      await show(tester, reduce: false);
      expect(tester.hasRunningAnimations, isTrue);
      // Let it leave on its own so no timer is left behind.
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.byType(RewardBanner), findsNothing);
    });

    testWidgets('appears in place, without motion, under reduced motion', (
      tester,
    ) async {
      await show(tester, reduce: true);
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('${Money.aed(42)} at Test Cafe'), findsOneWidget);
      final slide = tester.widget<SlideTransition>(
        find.ancestor(
          of: find.byType(RewardBanner),
          matching: find.byType(SlideTransition),
        ),
      );
      expect(slide.position.value, Offset.zero);
      // It still leaves on its own, again without motion.
      await tester.pump(const Duration(seconds: 9));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump();
      expect(find.byType(RewardBanner), findsNothing);
    });
  });
}
