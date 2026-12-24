import 'dart:typed_data';

import '../data/local/encrypted_attachments.dart';

export '../data/local/files_to_add_again.dart';

/// Reads a file the ledger refers to and returns its content as the person
/// added it (decrypted when the storage encrypts), or null when it is gone.
/// Usually [EncryptedAttachmentStorage.read], which also returns files that
/// were never encrypted unchanged.
typedef AttachmentReader = Future<Uint8List?> Function(String path);

/// Tables whose files a restore writes back through encrypted storage:
/// family vault papers, Wealth documents and jewellery photos.
const encryptedAttachmentTables = {
  'vault_entries',
  'document_attachments',
  'jewellery_items',
};

/// How a restore writes files back onto this phone.
class RestoreFiles {
  RestoreFiles({
    required this.storage,
    this.earlierKeys = const [],
    this.encryptedTables = encryptedAttachmentTables,
  });

  /// Encrypted storage keyed with the restored database's key.
  final EncryptedAttachmentStorage storage;

  /// Database keys this phone still holds (the current one and the one from
  /// before the last restore). A snapshot from an earlier version carried
  /// vault papers in their sealed form; these keys open the ones that were
  /// sealed on this phone.
  final List<String> earlierKeys;

  /// Tables whose files go back through [storage]; files of other tables
  /// are written as they are.
  final Set<String> encryptedTables;

  bool encrypts(String? table) =>
      table != null && encryptedTables.contains(table);

  /// The content of a file an earlier snapshot carried sealed, or null when
  /// no key this phone holds opens it.
  Future<Uint8List?> openSealed(Uint8List sealed) =>
      EncryptedAttachmentStorage.openWithAny(sealed, earlierKeys);
}
