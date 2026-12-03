import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../backup/backup_crypto.dart';
import '../core/sync/sync_transport.dart';

/// HKDF purpose of the access token a phone shows the relay. Derived from
/// the channel key, so only someone holding the invite can read or write the
/// log, and the relay (which keeps a hash of the token) never learns the key.
const shareTokenPurpose = 'share.relay.token';

/// The relay's access token for a channel key, as 64 hex characters.
Future<String> shareToken(List<int> key) async {
  final k = await BackupCrypto.subKey(key, shareTokenPurpose);
  return BackupCrypto.hex(await k.extractBytes());
}

/// A shared log (couple mode, or a split group shared with friends) kept on
/// our backend's share relay (`/v1/share/<channel>`). Everything it carries
/// is already encrypted by the sync engine; the relay stores opaque bytes.
///
/// [dio] must carry the signed-in user's token (the app's API client does).
class RelayTransport implements SyncTransport {
  RelayTransport(
    this._dio, {
    required this.channel,
    required List<int> key,
    this.signedIn,
  }) : _key = List.unmodifiable(key);

  final Dio _dio;

  /// 32 hex characters, random, made by the phone that started the log.
  final String channel;
  final List<int> _key;

  /// Whether a user is signed in (the relay needs an account). Null: assume
  /// yes and let the server answer.
  final bool Function()? signedIn;

  String? _token;
  Future<Options> _opts({ResponseType? type, String? contentType}) async =>
      Options(
        headers: {'X-Share-Token': _token ??= await shareToken(_key)},
        responseType: type,
        contentType: contentType,
      );

  String _path(String name) =>
      '/v1/share/$channel/objects/${name.split('/').map(Uri.encodeComponent).join('/')}';

  @override
  Future<void> ensureReady() async {
    if (signedIn != null && !signedIn!()) {
      throw const SyncUnavailable('Sign in to share.');
    }
  }

  Never _fail(DioException e) {
    final code = e.response?.statusCode;
    if (code == 401) throw const SyncUnavailable('Sign in to share.');
    throw e;
  }

  @override
  Future<List<String>> list(String prefix) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>(
        '/v1/share/$channel/objects',
        queryParameters: {'prefix': prefix},
        options: await _opts(),
      );
      return [for (final n in (r.data?['names'] as List? ?? const [])) '$n'];
    } on DioException catch (e) {
      _fail(e);
    }
  }

  @override
  Future<Uint8List?> read(String name) async {
    try {
      final r = await _dio.get<List<int>>(
        _path(name),
        options: await _opts(type: ResponseType.bytes),
      );
      final d = r.data;
      return d == null ? null : Uint8List.fromList(d);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      _fail(e);
    }
  }

  @override
  Future<void> write(String name, Uint8List bytes) async {
    try {
      await _dio.put<void>(
        _path(name),
        data: Stream.fromIterable([bytes]),
        options: (await _opts(contentType: 'application/octet-stream'))
          ..headers!['Content-Length'] = bytes.length,
      );
    } on DioException catch (e) {
      _fail(e);
    }
  }

  /// Drops the whole log on the relay (after a household changed its code).
  Future<void> deleteAll() async {
    try {
      await _dio.delete<void>('/v1/share/$channel', options: await _opts());
    } on DioException catch (e) {
      _fail(e);
    }
  }
}
