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
      '.github/workflows/testflight.yml',
    ]) {
      expect(
        File(workflow).readAsStringSync(),
        contains('--dart-define-from-file=deploy/app.defines.json'),
        reason: '$workflow must build with deploy/app.defines.json',
      );
    }
  });
  test('tester builds keep beta tools; no developer switches ship', () {
    final defines = jsonDecode(
      File('deploy/app.defines.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(
      defines['BETA_BUILD'],
      'true',
      reason:
          'tester builds read BETA_BUILD from this file (RELEASE_BUILDS.md)',
    );
    for (final k in [
      'DEV_SKIP_ONBOARDING',
      'DEV_AUTH',
      'ALLOW_UNSIGNED_CONTENT',
      'STORE_BUILD',
    ]) {
      expect(defines.containsKey(k), isFalse, reason: '$k must not ship');
    }
  });

  test('only the store build script passes STORE_BUILD', () {
    for (final f in Directory('.github/workflows').listSync()) {
      if (f is! File) continue;
      expect(
        f.readAsStringSync(),
        isNot(contains('STORE_BUILD')),
        reason: '${f.path}: tester builds keep beta tools',
      );
    }
    expect(
      File('tool/release/build_store.sh').readAsStringSync(),
      allOf(
        contains('--dart-define=STORE_BUILD=true'),
        contains('--obfuscate'),
        contains('--split-debug-info='),
        contains('ORG_GRADLE_PROJECT_pulseStrictR8=true'),
      ),
    );
  });

  test('extra R8 settings stay off unless pulseStrictR8 is set', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(
      gradle,
      contains(
        'val strictR8 = (findProperty("pulseStrictR8") as String?)?.toBoolean() == true',
      ),
    );
    expect(
      gradle,
      contains('if (strictR8) proguardFiles("proguard-strict.pro")'),
    );
    expect(File('android/app/proguard-strict.pro').existsSync(), isTrue);
  });
}
