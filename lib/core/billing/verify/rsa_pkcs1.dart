import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// RSA public key (modulus and public exponent).
class RsaPublicKey {
  RsaPublicKey(this.modulus, this.exponent);

  final BigInt modulus;
  final BigInt exponent;

  /// Modulus length in bytes (k in RFC 8017).
  int get byteLength => (modulus.bitLength + 7) >> 3;

  /// Parses a Google Play licence key: base64 of a DER X.509
  /// SubjectPublicKeyInfo holding an rsaEncryption key. PEM armour and
  /// whitespace are tolerated. Returns null for anything else, including
  /// keys shorter than [minBits].
  static RsaPublicKey? fromBase64Spki(String text, {int minBits = 2048}) {
    final body = text
        .replaceAll(RegExp(r'-----(BEGIN|END) PUBLIC KEY-----'), '')
        .replaceAll(RegExp(r'\s'), '');
    if (body.isEmpty) return null;
    final Uint8List der;
    try {
      der = base64.decode(body);
    } on FormatException {
      return null;
    }
    final key = _parseSpki(der);
    if (key == null) return null;
    if (key.modulus.bitLength < minBits) return null;
    // A usable public exponent is odd and at least 3.
    if (key.exponent < BigInt.from(3) || key.exponent.isEven) return null;
    if (key.exponent >= key.modulus) return null;
    return key;
  }
}

/// DER prefix of DigestInfo for SHA-1 (RFC 8017 section 9.2, note 1).
const _sha1DigestInfoPrefix = <int>[
  0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e, //
  0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14,
];

/// rsaEncryption, 1.2.840.113549.1.1.1.
const _rsaEncryptionOid = <int>[
  0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, //
];

/// Verifies an RSASSA-PKCS1-v1_5 signature with SHA-1 over [message]
/// (Google Play's "SHA1withRSA"), per RFC 8017 section 8.2.2.
///
/// The encoded message is rebuilt and compared in full, in constant time,
/// so no padding or DigestInfo parsing can be fooled.
bool verifyPkcs1Sha1(RsaPublicKey key, List<int> message, List<int> signature) {
  final k = key.byteLength;
  // Step 1: the signature must be exactly k bytes.
  if (signature.length != k) return false;
  final s = _os2ip(signature);
  // Step 2.b: s must be smaller than n.
  if (s >= key.modulus) return false;
  final m = s.modPow(key.exponent, key.modulus);
  final em = _i2osp(m, k);
  if (em == null) return false;

  final digest = sha1.convert(message).bytes;
  final tLen = _sha1DigestInfoPrefix.length + digest.length;
  // Needs at least 8 bytes of 0xff padding.
  if (k < tLen + 11) return false;
  final expected = Uint8List(k);
  expected[0] = 0x00;
  expected[1] = 0x01;
  final psEnd = k - tLen - 1;
  for (var i = 2; i < psEnd; i++) {
    expected[i] = 0xff;
  }
  expected[psEnd] = 0x00;
  expected.setAll(psEnd + 1, _sha1DigestInfoPrefix);
  expected.setAll(psEnd + 1 + _sha1DigestInfoPrefix.length, digest);
  return constantTimeEquals(em, expected);
}

/// Compares two byte lists without stopping at the first difference.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= (a[i] ^ b[i]) & 0xff;
  }
  return diff == 0;
}

BigInt _os2ip(List<int> bytes) {
  var r = BigInt.zero;
  for (final b in bytes) {
    r = (r << 8) | BigInt.from(b & 0xff);
  }
  return r;
}

/// Big-endian, exactly [len] bytes; null if [x] doesn't fit.
Uint8List? _i2osp(BigInt x, int len) {
  if (x.isNegative || x.bitLength > len * 8) return null;
  final out = Uint8List(len);
  var v = x;
  final mask = BigInt.from(0xff);
  for (var i = len - 1; i >= 0; i--) {
    out[i] = (v & mask).toInt();
    v = v >> 8;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Minimal strict DER reader: just enough for SubjectPublicKeyInfo.

class _Tlv {
  _Tlv(this.tag, this.start, this.end);
  final int tag;
  final int start; // first content byte
  final int end; // one past the last content byte
}

/// Reads one TLV at [pos]; null on any malformed or non-minimal length.
_Tlv? _readTlv(Uint8List d, int pos, int limit) {
  if (pos + 2 > limit) return null;
  final tag = d[pos];
  var p = pos + 1;
  final first = d[p++];
  int len;
  if (first < 0x80) {
    len = first;
  } else {
    final n = first & 0x7f;
    // Indefinite length (0x80) is not DER; keys never need > 4 length bytes.
    if (n == 0 || n > 4 || p + n > limit) return null;
    if (d[p] == 0) return null; // non-minimal
    len = 0;
    for (var i = 0; i < n; i++) {
      len = (len << 8) | d[p++];
    }
    if (len < 0x80) return null; // should have used the short form
  }
  if (p + len > limit) return null;
  return _Tlv(tag, p, p + len);
}

BigInt? _readPositiveInteger(Uint8List d, _Tlv t) {
  if (t.tag != 0x02 || t.end <= t.start) return null;
  final first = d[t.start];
  if (first & 0x80 != 0) return null; // negative
  if (first == 0 && t.end - t.start > 1 && d[t.start + 1] & 0x80 == 0) {
    return null; // non-minimal
  }
  final v = _os2ip(d.sublist(t.start, t.end));
  return v == BigInt.zero ? null : v;
}

RsaPublicKey? _parseSpki(Uint8List d) {
  // SubjectPublicKeyInfo ::= SEQUENCE { algorithm AlgorithmIdentifier,
  //                                     subjectPublicKey BIT STRING }
  final spki = _readTlv(d, 0, d.length);
  if (spki == null || spki.tag != 0x30 || spki.end != d.length) return null;

  final alg = _readTlv(d, spki.start, spki.end);
  if (alg == null || alg.tag != 0x30) return null;
  final oid = _readTlv(d, alg.start, alg.end);
  if (oid == null || oid.tag != 0x06) return null;
  final oidBytes = d.sublist(oid.start, oid.end);
  if (!constantTimeEquals(oidBytes, _rsaEncryptionOid)) return null;
  // Parameters must be NULL (or absent, which some encoders emit).
  if (oid.end != alg.end) {
    final params = _readTlv(d, oid.end, alg.end);
    if (params == null ||
        params.tag != 0x05 ||
        params.start != params.end ||
        params.end != alg.end) {
      return null;
    }
  }

  final bits = _readTlv(d, alg.end, spki.end);
  if (bits == null || bits.tag != 0x03 || bits.end != spki.end) return null;
  if (bits.end - bits.start < 2 || d[bits.start] != 0)
    return null; // unused bits
  // RSAPublicKey ::= SEQUENCE { modulus INTEGER, publicExponent INTEGER }
  final rsa = _readTlv(d, bits.start + 1, bits.end);
  if (rsa == null || rsa.tag != 0x30 || rsa.end != bits.end) return null;
  final nTlv = _readTlv(d, rsa.start, rsa.end);
  if (nTlv == null) return null;
  final eTlv = _readTlv(d, nTlv.end, rsa.end);
  if (eTlv == null || eTlv.end != rsa.end) return null;
  final n = _readPositiveInteger(d, nTlv);
  final e = _readPositiveInteger(d, eTlv);
  if (n == null || e == null) return null;
  return RsaPublicKey(n, e);
}
