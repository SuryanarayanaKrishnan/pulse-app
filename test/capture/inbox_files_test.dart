import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/inbox_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pulse/files');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory root;
  late List<MethodCall> calls;
  setUp(() {
    root = Directory.systemTemp.createTempSync('pulse_inbox');
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test(
    'iPhone: the inbox folder is made and kept out of device backup',
    () async {
      await keepAppleInboxOutOfDeviceBackup(
        supportDir: () async => root,
        ios: true,
      );
      final dir = Directory('${root.path}/$appleInboxFolder');
      expect(dir.existsSync(), isTrue);
      expect(calls.single.method, 'excludeFromBackup');
      expect((calls.single.arguments as Map)['path'], dir.path);
    },
  );

  test('elsewhere nothing is done', () async {
    await keepAppleInboxOutOfDeviceBackup(
      supportDir: () async => root,
      ios: false,
    );
    expect(calls, isEmpty);
    expect(root.listSync(), isEmpty);
  });

  test('a failure is reported, never thrown', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'exclude_failed'),
    );
    await keepAppleInboxOutOfDeviceBackup(
      supportDir: () async => root,
      ios: true,
    );
  });

  test('the folder name matches the iPhone side, which marks it too', () {
    final swift = File('ios/Runner/ShortcutCapture.swift').readAsStringSync();
    expect(swift, contains('"$appleInboxFolder"'));
    expect(swift, contains('noBackup.isExcludedFromBackup = true'));
  });
}
