import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/recovery_secret_store.dart';

/// A refresh must install as an UPDATE of the same app, never as a new app:
/// that is what keeps the app's data (and its Keychain items) across the
/// 7-day Sideloadly re-signs and every new tester build.
void main() {
  test('iOS: every build carries the same bundle id', () {
    final pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final ids = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);')
        .allMatches(pbx)
        .map((m) => m.group(1)!)
        .where((id) => !id.endsWith('RunnerTests'))
        .toSet();
    // The app, and its Home Screen widget nested under the same id.
    expect(ids, {'com.pulse.pulse', 'com.pulse.pulse.PulseWidget'});
    final sideload = File('.github/workflows/ios-unsigned.yml')
        .readAsStringSync();
    expect(
      sideload.contains('PRODUCT_BUNDLE_IDENTIFIER'),
      isFalse,
      reason: 'the sideload build must not rewrite the bundle id',
    );
  });

  test('Android: same application id; Auto Backup carries only the recovery phrase file', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('applicationId = "com.pulse.pulse"'));
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
    for (final f in ['backup_rules.xml', 'data_extraction_rules.xml']) {
      final xml = File('android/app/src/main/res/xml/$f').readAsStringSync();
      final paths = RegExp(r'<include[^>]*path="([^"]+)"')
          .allMatches(xml)
          .map((m) => m.group(1))
          .toSet();
      expect(paths, {androidRecoveryFileName}, reason: '$f: nothing else');
      expect(
        RegExp(r'<include[^>]*domain="file"').allMatches(xml).length,
        RegExp(r'<include').allMatches(xml).length,
      );
    }
    final dx = File('android/app/src/main/res/xml/data_extraction_rules.xml')
        .readAsStringSync();
    expect(dx, contains('disableIfNoEncryptionCapabilities="true"'));
    // Phone-to-phone transfer is not encrypted end to end: it carries
    // nothing, the recovery phrase included. An empty section would mean
    // "everything", so each storage area is listed as left out.
    final transfer = RegExp(
      r'<device-transfer>(.*?)</device-transfer>',
      dotAll: true,
    ).firstMatch(dx)!.group(1)!;
    expect(transfer, isNot(contains('<include')));
    for (final domain in [
      'root',
      'file',
      'database',
      'sharedpref',
      'external',
      'device_root',
      'device_file',
      'device_database',
      'device_sharedpref',
    ]) {
      expect(
        transfer,
        contains('<exclude domain="$domain" path="." />'),
        reason: domain,
      );
    }
    final legacy = File('android/app/src/main/res/xml/backup_rules.xml')
        .readAsStringSync();
    expect(legacy, contains('requireFlags="clientSideEncryption"'));
  });
}
