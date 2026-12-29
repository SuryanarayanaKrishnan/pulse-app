import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The folder, inside Application Support, where the iPhone capture actions
/// leave each payment until the app reads it (`ShortcutInbox` in
/// `ios/Runner/ShortcutCapture.swift`). Must match the Swift side.
const appleInboxFolder = 'PulseInbox';

const _files = MethodChannel('pulse/files');

/// Keeps the iPhone capture inbox out of iCloud and computer backups. The
/// inbox only holds payments for the few moments until Pulse opens; they
/// then live in the encrypted ledger, which travels in Pulse's own backup.
///
/// Creates the folder first so it is marked before the first payment lands.
/// Does nothing off iOS. Never throws.
Future<void> keepAppleInboxOutOfDeviceBackup({
  Future<Directory> Function()? supportDir,
  MethodChannel channel = _files,
  bool? ios,
}) async {
  if (!(ios ?? (!kIsWeb && Platform.isIOS))) return;
  try {
    final base = await (supportDir ?? getApplicationSupportDirectory)();
    final dir = Directory(p.join(base.path, appleInboxFolder));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    await channel.invokeMethod<bool>('excludeFromBackup', {'path': dir.path});
  } on Object catch (e) {
    debugPrint('Could not keep the capture inbox out of device backup: $e');
  }
}
