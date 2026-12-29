import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Name of the folder, inside the app's support directory, that holds the
/// encrypted files the ledger refers to: Wealth documents, jewellery photos
/// and family vault papers.
const protectedFilesFolder = 'private_files';

/// Name of the folder, inside the app's documents directory, where earlier
/// versions kept those files (see `ProtectedFilesMigration`).
const legacyAttachmentsFolder = 'attachments';

const _files = MethodChannel('pulse/files');
String? _excluded;

/// The folder for encrypted files. It lives in Application Support (not
/// Documents, which the Files app shows) and on iOS is kept out of iCloud
/// and computer backups, as the locked statements folder is: the app's own
/// encrypted backup is the way these files travel.
Future<Directory> protectedFilesDir() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory(p.join(base.path, protectedFilesFolder));
  if (!dir.existsSync()) dir.createSync(recursive: true);
  if (_excluded != dir.path && !kIsWeb && Platform.isIOS) {
    try {
      await _files.invokeMethod<bool>('excludeFromBackup', {'path': dir.path});
      _excluded = dir.path;
    } on Object catch (e) {
      debugPrint('Could not keep private files out of device backup: $e');
    }
  }
  return dir;
}

/// Where earlier versions kept attachments (`Documents/attachments`).
Future<Directory> legacyAttachmentsDir() async {
  final base = await getApplicationDocumentsDirectory();
  return Directory(p.join(base.path, legacyAttachmentsFolder));
}

/// Folders that hold only short-lived copies the app made itself: what the
/// photo and file pickers hand over. A picked file outside them (on desktop
/// a picker returns the original) is never touched.
Future<List<Directory>> temporaryCopyDirs() async {
  final out = <Directory>[Directory.systemTemp];
  try {
    out.add(await getTemporaryDirectory());
  } on Object {
    // No platform folder in this environment.
  }
  try {
    out.add(await getApplicationCacheDirectory());
  } on Object {
    // No platform folder in this environment.
  }
  return out;
}

/// Deletes [paths] that lie inside one of [roots] (by default
/// [temporaryCopyDirs]); anything else is left alone.
Future<void> deleteTemporaryCopies(
  Iterable<String> paths, {
  List<Directory>? roots,
}) async {
  final list = paths.where((x) => x.isNotEmpty && !x.startsWith('demo:'));
  if (list.isEmpty) return;
  final dirs = [
    for (final d in roots ?? await temporaryCopyDirs())
      p.normalize(d.absolute.path),
  ];
  for (final path in list) {
    final full = p.normalize(File(path).absolute.path);
    if (!dirs.any((d) => p.isWithin(d, full))) continue;
    try {
      final f = File(full);
      if (f.existsSync()) await f.delete();
    } on Object catch (e) {
      debugPrint('Could not delete a temporary copy: $e');
    }
  }
}
