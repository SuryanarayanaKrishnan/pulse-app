import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/wealth_readers.dart';
import 'package:pulse/data/providers.dart';

void main() {
  test('a build that asks for nothing has the wealth readers off', () {
    // They stay off until they pass the 95% gate on unseen mail (#554, #555).
    expect(kWealthReadersOn, isFalse);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(wealthReadersOnProvider), isFalse);
  });
}
