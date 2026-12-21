import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/features/discover/feature_catalog.dart';
import 'package:pulse/features/onboarding/setup_steps.dart';
import 'package:pulse/features/tour/nudges.dart';

/// Issue #172: the tester could not find Family mode, the AI features or an
/// "AI overview", and did not know email was handled. Search must answer the
/// words people actually type, and the hints must match today's screens.
List<String> _found(String q) =>
    pulseFeatures.where((f) => f.matches(q)).map((f) => f.id).toList();

void main() {
  test('search finds what the tester typed', () {
    expect(_found('family mode'), contains('household'));
    expect(_found('couple mode'), contains('household'));
    expect(_found('ai features'), contains('ai'));
    expect(_found('ask pulse'), contains('ai'));
    expect(_found('overview'), contains('reports'));
    expect(_found('ai overview'), contains('reports'));
    expect(_found('summary'), contains('reports'));
    expect(_found('monthly review'), contains('reports'));
  });

  test('the history setup step says Gmail can fill it', () {
    expect(SetupStep.history.why, contains('Gmail'));
  });

  test('the Ask Pulse hint points at where it opens today', () {
    final n = nudges.firstWhere((n) => n.id == 'ask_pulse');
    expect(n.body, isNot(contains('sparkle')));
    // Its own row on Home, and a choice behind the bottom button's arrow.
    expect(n.body, contains('Ask Pulse on Home'));
    expect(n.body, contains('arrow'));
  });
}
