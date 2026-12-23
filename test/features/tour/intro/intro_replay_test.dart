import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/features/tour/intro/intro_replay.dart';

/// #667: a "Show me" waits for its screen, is taken once, and lapses.
void main() {
  var now = DateTime(2026, 11, 20, 10);
  setUp(() {
    now = DateTime(2026, 11, 20, 10);
    IntroReplayController.now = () => now;
  });
  tearDown(() => IntroReplayController.now = DateTime.now);

  test('taken once by the surface that shows it', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final r = c.read(introReplayProvider.notifier);
    expect(r.pending, isNull);
    r.request('walkthrough_budget');
    expect(r.pending, 'walkthrough_budget');
    expect(r.isPending('tip_budget'), isFalse);
    expect(r.take('tip_budget'), isFalse);
    expect(r.take('walkthrough_budget'), isTrue);
    expect(r.take('walkthrough_budget'), isFalse);
    expect(r.pending, isNull);
  });

  test('a newer request replaces an older one', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final r = c.read(introReplayProvider.notifier)
      ..request('tip_cards')
      ..request('walkthrough_plus');
    expect(r.isPending('tip_cards'), isFalse);
    expect(r.isPending('walkthrough_plus'), isTrue);
  });

  test('lapses when its screen never showed it', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final r = c.read(introReplayProvider.notifier)
      ..request('walkthrough_vault');
    now = now.add(introReplayFor - const Duration(seconds: 1));
    expect(r.isPending('walkthrough_vault'), isTrue);
    now = now.add(const Duration(seconds: 1));
    expect(r.isPending('walkthrough_vault'), isFalse);
    expect(r.pending, isNull);
    expect(r.take('walkthrough_vault'), isFalse);
  });
}
