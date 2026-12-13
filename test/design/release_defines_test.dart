import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Release builds must carry the publishable Logo.dev key, or shop logos
/// can never show and the Settings switch stays hidden (#388). This runs
/// in CI on every PR; the value itself is never printed.
void main() {
  test('release defines carry a publishable Logo.dev key', () {
    final defines = jsonDecode(
      File('deploy/app.defines.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final key = defines['LOGO_DEV_KEY'] as String? ?? '';
    expect(
      key,
      isNotEmpty,
      reason: 'LOGO_DEV_KEY missing from release defines',
    );
    expect(
      key.startsWith('pk_'),
      isTrue,
      reason: 'only the publishable pk_ key may ship, never a secret key',
    );
  });

  test('iOS and Android release builds use the release defines', () {
    for (final workflow in [
      '.github/workflows/ios-unsigned.yml',
      '.github/workflows/ci.yml',
    ]) {
      expect(
        File(workflow).readAsStringSync(),
        contains('--dart-define-from-file=deploy/app.defines.json'),
        reason: '$workflow must build with deploy/app.defines.json',
      );
    }
  });

  test('Env publishable default mirrors release defines (#388)', () {
    // TestFlight builds without --dart-define-from-file; the Env default
    // is what keeps logos alive there. Parity here means key rotation
    // cannot update one place and silently strand the other.
    final defines = jsonDecode(
      File('deploy/app.defines.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final env = File('lib/core/env/env.dart').readAsStringSync();
    final match = RegExp(
      r"'LOGO_DEV_KEY',\s*defaultValue: '([^']+)'",
    ).firstMatch(env);
    expect(match, isNotNull, reason: 'Env logoDevKey needs a default');
    expect(match!.group(1), defines['LOGO_DEV_KEY']);
  });
}
