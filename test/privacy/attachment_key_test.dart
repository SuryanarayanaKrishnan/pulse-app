import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/encrypted_attachments.dart';

/// Android's HMAC throws on an empty key (`SecretKeySpec: Empty key`), which
/// the other platforms and the tests' own HMAC accept.
class _LikeAndroid extends DartCryptography {
  @override
  Hmac hmac(HashAlgorithm hashAlgorithm) => const _StrictHmac(DartSha256());
}

class _StrictHmac extends DartHmac {
  const _StrictHmac(super.hashAlgorithm);
  @override
  Future<Mac> calculateMac(
    List<int> bytes, {
    required SecretKey secretKey,
    List<int> nonce = const <int>[],
    List<int> aad = const <int>[],
  }) async {
    if ((await secretKey.extractBytes()).isEmpty) {
      throw ArgumentError('Empty key');
    }
    return super.calculateMac(
      bytes,
      secretKey: secretKey,
      nonce: nonce,
      aad: aad,
    );
  }
}

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('att_key'));
  tearDown(() => dir.delete(recursive: true));

  EncryptedAttachmentStorage storage() => EncryptedAttachmentStorage(
    keys: MemoryKeyStore('test-key'),
    root: () async => dir,
  );

  test('a file sealed by build 4c9b43d (no salt given) still opens', () async {
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(utf8.encode('test-key')),
      info: utf8.encode('pulse.attachments.v1'),
      nonce: const <int>[],
    );
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode('an old paper'),
      secretKey: key,
    );
    final f = File('${dir.path}/old.pdf.enc');
    await f.writeAsBytes([
      0x50, 0x41, 0x54, 0x31, //
      ...box.nonce, ...box.cipherText, ...box.mac.bytes,
    ]);
    final Uint8List? back = await storage().read(f.path);
    expect(utf8.decode(back!), 'an old paper');
  });

  test(
    'files seal and open where HMAC refuses an empty key (Android)',
    () async {
      final prev = Cryptography.instance;
      Cryptography.instance = _LikeAndroid();
      addTearDown(() => Cryptography.instance = prev);
      final src = File('${dir.path}/paper.pdf');
      await src.writeAsString('a new paper');
      final path = await storage().import(src.path);
      expect(utf8.decode((await storage().read(path))!), 'a new paper');
    },
  );
}
