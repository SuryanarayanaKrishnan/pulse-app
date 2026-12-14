import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/onboarding/setup_screen.dart';
import 'package:pulse/features/onboarding/setup_steps.dart';

Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
  theme: PulseTheme.light,
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(
      body: Padding(padding: const EdgeInsets.all(20), child: child),
    ),
  ),
);

void main() {
  group('onboarding setup progress accessibility', () {
    const progress = SetupProgress([
      SetupItem(SetupStep.salary, SetupState.done),
      SetupItem(SetupStep.budget, SetupState.done),
      SetupItem(SetupStep.cards, SetupState.todo),
    ]);

    testWidgets('speaks one summary, count still visible', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(const SetupProgressBar(progress)));
      expect(
        find.bySemanticsLabel('Setup progress: 2 of 3 done'),
        findsOneWidget,
      );
      expect(find.text('2 of 3 done'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('segments do not animate under reduced motion', (tester) async {
      await tester.pumpWidget(
        _host(const SetupProgressBar(progress), reduceMotion: true),
      );
      final containers = tester.widgetList<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      expect(containers, isNotEmpty);
      expect(containers.every((c) => c.duration == Duration.zero), isTrue);
    });
  });
}
