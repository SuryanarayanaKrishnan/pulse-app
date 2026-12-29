import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;

import 'attachments.dart';
import 'db_key.dart';
import 'ids.dart';
import 'protected_files.dart';

/// Files the ledger refers to (family vault papers, Wealth documents and
/// jewellery photos), encrypted on the phone with AES-256-GCM. They live in
/// [protectedFilesDir], which device backups leave out. The key is derived (HKDF-SHA256) from the database
/// key in the platform keystore, so nothing readable is ever on disk.
///
/// The key belongs to this phone. A backup therefore carries each file's
/// content (inside the backup's own end-to-end encryption), and a restore
/// writes it back through [store] under the key of the restored database.
/// A file sealed under the key the database had before the last restore is
/// opened with that key and sealed again under the current one when read.
///
/// File layout: `PAT1` magic, 12-byte nonce, ciphertext, 16-byte tag.
class EncryptedAttachmentStorage implements AttachmentStorage {
  EncryptedAttachmentStorage({
    required this.keys,
    Future<Directory> Function()? root,
    this.maxBytes = 25 * 1024 * 1024,
  }) : _root = root ?? _defaultRoot;

  final DatabaseKeyStore keys;
  final Future<Directory> Function() _root;

  /// Largest file accepted (the whole file is encrypted in memory).
  final int maxBytes;

  static const _magic = [0x50, 0x41, 0x54, 0x31];
  static final _aes = AesGcm.with256bits();

  static Future<Directory> _defaultRoot() => protectedFilesDir();

  /// The folder new files go into.
  Future<Directory> root() => _root();

  /// HKDF with no salt, which the standard (RFC 5869) defines as one of 32
  /// zero bytes. Written out because Android's HMAC refuses an empty key; the
  /// derived key is the same, so files sealed before still open.
  static final _noSalt = Uint8List(32);

  static Future<SecretKey> _keyFrom(String dbKey) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(utf8.encode(dbKey)),
        info: utf8.encode('pulse.attachments.v1'),
        nonce: _noSalt,
      );

  Future<SecretKey> _key() async => _keyFrom(await keys.loadOrCreate());

  static bool isEncrypted(List<int> b) =>
      b.length > _magic.length + 28 &&
      _magic.indexed.every((e) => b[e.$1] == e.$2);

  /// The extension a stored file's content had (`.pdf`, `.jpg`), from either
  /// its original name or its stored name (`<id>.pdf.enc`).
  static String extensionOf(String name) {
    final base = name.toLowerCase().endsWith('.enc')
        ? name.substring(0, name.length - 4)
        : name;
    return p.extension(base).toLowerCase();
  }

  static Future<Uint8List> _seal(List<int> plain, SecretKey key) async {
    final box = await _aes.encrypt(plain, secretKey: key);
    return (BytesBuilder(copy: false)
          ..add(_magic)
          ..add(box.nonce)
          ..add(box.cipherText)
          ..add(box.mac.bytes))
        .toBytes();
  }

  static Future<Uint8List> _open(Uint8List b, SecretKey key) async {
    final plain = await _aes.decrypt(
      SecretBox(
        b.sublist(16, b.length - 16),
        nonce: b.sublist(4, 16),
        mac: Mac(b.sublist(b.length - 16)),
      ),
      secretKey: key,
    );
    return Uint8List.fromList(plain);
  }

  /// Opens a sealed file with whichever of [dbKeys] it was sealed under, or
  /// returns null when none of them opens it. Used by restore for files a
  /// backup carried in their sealed form.
  static Future<Uint8List?> openWithAny(
    Uint8List sealed,
    Iterable<String> dbKeys,
  ) async {
    if (!isEncrypted(sealed)) return null;
    for (final k in dbKeys) {
      try {
        return await _open(sealed, await _keyFrom(k));
      } on SecretBoxAuthenticationError {
        continue;
      }
    }
    return null;
  }

  @override
  Future<String> import(String sourcePath) async {
    final src = File(sourcePath);
    if (await src.length() > maxBytes) {
      throw const FileTooLarge();
    }
    return store(await src.readAsBytes(), extension: extensionOf(sourcePath));
  }

  /// Seals [content] into a new file in this storage and returns its path.
  /// [extension] (such as `.pdf`) is kept in the name so viewers can tell
  /// photos from PDFs. [baseName] names the file (a new id when not given);
  /// a file of that name is replaced.
  Future<String> store(
    List<int> content, {
    String extension = '',
    String? baseName,
  }) async {
    final sealed = await _seal(content, await _key());
    final dir = await _root();
    await dir.create(recursive: true);
    final dest = p.join(dir.path, '${baseName ?? newId()}$extension.enc');
    await _writeAtomically(File(dest), sealed);
    return dest;
  }

  static Future<void> _writeAtomically(File dest, List<int> bytes) async {
    final tmp = File('${dest.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(dest.path);
  }

  /// Copies a file that is already sealed into this storage under its own
  /// name, and returns the new path.
  Future<String> adopt(List<int> sealed, String fileName) async {
    final dir = await _root();
    await dir.create(recursive: true);
    final dest = p.join(dir.path, p.basename(fileName));
    await _writeAtomically(File(dest), sealed);
    return dest;
  }

  /// The file [path] refers to. When it is not there (a file moved into this
  /// storage by `ProtectedFilesMigration`, or an app folder that moved with
  /// an update), the file of the same name in this storage is used.
  Future<File?> locate(String path) async {
    if (path.isEmpty || path.startsWith('demo:')) return null;
    final f = File(path);
    if (await f.exists()) return f;
    final name = p.basename(path);
    if (name.isEmpty || name == '.' || name == '..') return null;
    final dir = await _root();
    for (final candidate in [name, '$name.enc']) {
      final g = File(p.join(dir.path, candidate));
      if (await g.exists()) return g;
    }
    return null;
  }

  @override
  Future<Uint8List?> read(String path) async {
    final f = await locate(path);
    if (f == null) return null;
    final b = await f.readAsBytes();
    // Photos saved before encryption was added are still readable.
    if (!isEncrypted(b)) return b;
    final current = await _key();
    try {
      return await _open(b, current);
    } on SecretBoxAuthenticationError {
      // Sealed under the key the database had before the last restore: open
      // it with that key and seal it again under the current one, so the
      // next read (and the next backup) needs nothing special.
      final previous = await keys.previousKey();
      if (previous == null || previous.isEmpty) rethrow;
      final plain = await _open(b, await _keyFrom(previous));
      try {
        await _writeAtomically(f, await _seal(plain, current));
      } catch (e) {
        debugPrint('Could not reseal a vault file: $e');
      }
      return plain;
    }
  }

  @override
  Future<void> delete(Iterable<String> paths) async {
    for (final path in paths) {
      try {
        final f = await locate(path);
        if (f != null) await f.delete();
      } catch (e) {
        debugPrint('Could not delete attachment: $e');
      }
    }
  }
}

class FileTooLarge implements Exception {
  const FileTooLarge();
  @override
  String toString() => 'That file is over 25 MB. Try a smaller photo or PDF.';
}
