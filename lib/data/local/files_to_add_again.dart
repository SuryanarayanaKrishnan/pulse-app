import 'dart:convert';

import 'database.dart';

/// Settings key that lists, as JSON, the rows whose files a restore could
/// not bring across and that need adding again from the originals.
const filesToAddAgainSetting = 'restore.files_to_add_again';

/// A row that lost a file in a restore: the snapshot carried it sealed under
/// a key this phone does not hold, so it needs adding again from the
/// original paper or photo.
class FileToAddAgain {
  const FileToAddAgain({required this.table, required this.id});

  /// The table the row is in, such as `vault_entries`.
  final String table;
  final String id;

  Map<String, String> toJson() => {'table': table, 'id': id};

  static FileToAddAgain? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = j['table'], id = j['id'];
    return t is String && id is String
        ? FileToAddAgain(table: t, id: id)
        : null;
  }

  @override
  bool operator ==(Object other) =>
      other is FileToAddAgain && other.table == table && other.id == id;

  @override
  int get hashCode => Object.hash(table, id);
}

/// Rows whose files a restore could not bring across, as recorded in [db].
/// Empty when there are none (or the note was dismissed).
Future<List<FileToAddAgain>> filesToAddAgain(PulseDatabase db) async =>
    decodeFilesToAddAgain(await db.setting(filesToAddAgainSetting));

/// The rows listed in the setting's value [raw].
List<FileToAddAgain> decodeFilesToAddAgain(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw);
    if (list is! List) return const [];
    return list
        .map(FileToAddAgain.fromJson)
        .whereType<FileToAddAgain>()
        .toList();
  } on FormatException {
    return const [];
  }
}

/// Adds [rows] to the note in [db] (a note the snapshot itself carried is
/// kept).
Future<void> noteFilesToAddAgain(
  PulseDatabase db,
  Iterable<FileToAddAgain> rows,
) async {
  final all = {...await filesToAddAgain(db), ...rows};
  await db.putSetting(filesToAddAgainSetting, encodeFilesToAddAgain(all));
}

/// Takes rows off the note: [ids] in [table] that have their files again,
/// or every row when [ids] is null (the person dismissed the note).
Future<void> clearFilesToAddAgain(
  PulseDatabase db, {
  String? table,
  Iterable<String>? ids,
}) async {
  if (ids == null) {
    await db.putSetting(filesToAddAgainSetting, '');
    return;
  }
  final drop = ids.toSet();
  final left = [
    for (final r in await filesToAddAgain(db))
      if (r.table != table || !drop.contains(r.id)) r,
  ];
  await db.putSetting(filesToAddAgainSetting, encodeFilesToAddAgain(left));
}

/// The setting's value for [rows] (empty text when there are none).
String encodeFilesToAddAgain(Iterable<FileToAddAgain> rows) =>
    rows.isEmpty ? '' : jsonEncode([for (final r in rows) r.toJson()]);
