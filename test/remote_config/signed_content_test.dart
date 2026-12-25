import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/learning/global_merchant_map.dart';
import 'package:pulse/core/learning/global_merchant_map_loader.dart';
import 'package:pulse/core/learning/http_learning.dart';
import 'package:pulse/core/packs/content_packs.dart';
import 'package:pulse/core/remote_config/remote_config.dart';

/// Answers every request from a map of path -> JSON body, and counts calls.
class _Fake implements HttpClientAdapter {
  _Fake(this.routes);
  final Map<String, Object> routes;
  int calls = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<List<int>>? s,
    Future<void>? c,
  ) async {
    calls++;
    final body = routes[o.path];
    if (body == null) return ResponseBody.fromString('{}', 404);
    return ResponseBody.fromString(
      body is String ? body : jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// A test signing key (fixed seed, so runs are repeatable).
class _Key {
  _Key._(this.pair, this.publicB64);
  final SimpleKeyPair pair;
  final String publicB64;

  static Future<_Key> fromSeed(int seed) async {
    final pair = await Ed25519().newKeyPairFromSeed(List.filled(32, seed));
    final pub = await pair.extractPublicKey();
    return _Key._(pair, base64.encode(pub.bytes));
  }

  Future<String> sign(Map<String, Object?> payload) async {
    final sig = await Ed25519().sign(
      utf8.encode(canonicalJson(payload)),
      keyPair: pair,
    );
    return base64.encode(sig.bytes);
  }

  Future<Map<String, Object?>> envelope(
    Map<String, Object?> payload, {
    bool offerKey = false,
  }) async => {
    'payload': payload,
    'signature': await sign(payload),
    if (offerKey) 'public_key': publicB64,
  };
}

Map<String, Object?> cfgDoc(int v, {List<String> kill = const []}) => {
  'version': v,
  'flags': {
    'a': {'enabled': true},
  },
  'kill_switches': kill,
};

void main() {
  late _Key builtIn;
  late _Key other;

  setUpAll(() async {
    builtIn = await _Key.fromSeed(7);
    other = await _Key.fromSeed(9);
  });

  group('mode for the build', () {
    test('release builds always check with the built-in key only', () {
      expect(
        SignedContentMode.forBuild(release: true, allowUnsigned: false),
        SignedContentMode.builtInKeyOnly,
      );
      expect(
        SignedContentMode.forBuild(release: true, allowUnsigned: true),
        SignedContentMode.builtInKeyOnly,
      );
    });

    test('debug builds need the explicit flag for unsigned content', () {
      expect(
        SignedContentMode.forBuild(release: false, allowUnsigned: false),
        SignedContentMode.builtInKeyOnly,
      );
      expect(
        SignedContentMode.forBuild(release: false, allowUnsigned: true),
        SignedContentMode.development,
      );
    });

    test('the default in tests is the release behaviour', () {
      expect(SignedContentMode.forBuild(), SignedContentMode.builtInKeyOnly);
    });
  });

  group('release verifier', () {
    SignedContentVerifier release(String key) => SignedContentVerifier(
      publicKeyB64: key,
      mode: SignedContentMode.builtInKeyOnly,
      pinStore: MemoryKvStore(),
    );

    test('an unsigned payload is rejected', () async {
      final v = release(builtIn.publicB64);
      expect(await v.open({'payload': cfgDoc(2)}), isNull);
      expect(await v.open({'payload': cfgDoc(2), 'signature': null}), isNull);
      expect(await v.open({'payload': cfgDoc(2), 'signature': ''}), isNull);
    });

    test('an unsigned payload is rejected with no key built in', () async {
      final v = release('');
      expect(v.canAcceptDownloads, isFalse);
      expect(await v.open({'payload': cfgDoc(2)}), isNull);
    });

    test('a payload signed by a key the server sends is rejected', () async {
      final env = await other.envelope(cfgDoc(2), offerKey: true);
      // With a different key built in.
      expect(await release(builtIn.publicB64).open(env), isNull);
      // And with no key built in: the offered key is never trusted or pinned.
      final pins = MemoryKvStore();
      final v = SignedContentVerifier(
        publicKeyB64: '',
        mode: SignedContentMode.builtInKeyOnly,
        pinStore: pins,
      );
      expect(await v.open(env), isNull);
      expect(pins.data, isEmpty);
    });

    test('a pinned key from an earlier build is not used', () async {
      final pins = MemoryKvStore()
        ..data['remote_config.pinned_key'] = other.publicB64;
      final v = SignedContentVerifier(
        publicKeyB64: '',
        mode: SignedContentMode.builtInKeyOnly,
        pinStore: pins,
      );
      expect(await v.open(await other.envelope(cfgDoc(2))), isNull);
    });

    test('a valid signature by the built-in key is accepted', () async {
      final env = await builtIn.envelope(cfgDoc(2));
      final opened = await release(builtIn.publicB64).open(env);
      expect(opened, isNotNull);
      expect(opened!.payload['version'], 2);
      expect(opened.signature, env['signature']);
    });

    test('a changed payload fails', () async {
      final env = await builtIn.envelope(cfgDoc(2));
      env['payload'] = cfgDoc(3);
      expect(await release(builtIn.publicB64).open(env), isNull);
    });

    test('a malformed built-in key accepts nothing', () async {
      final env = await builtIn.envelope(cfgDoc(2));
      expect(await release('not-a-key').open(env), isNull);
      expect(isEd25519PublicKey('not-a-key'), isFalse);
      expect(isEd25519PublicKey(base64.encode(List.filled(31, 1))), isFalse);
      expect(isEd25519PublicKey(builtIn.publicB64), isTrue);
    });
  });

  group('development verifier keeps the earlier behaviour', () {
    test('unsigned is accepted and a first-contact key is pinned', () async {
      final pins = MemoryKvStore();
      final v = SignedContentVerifier(
        publicKeyB64: '',
        mode: SignedContentMode.development,
        pinStore: pins,
      );
      expect(await v.open({'payload': cfgDoc(2)}), isNotNull);
      expect(
        await v.open(await other.envelope(cfgDoc(3), offerKey: true)),
        isNotNull,
      );
      expect(pins.data['remote_config.pinned_key'], other.publicB64);
      // Once pinned, another key's signature fails.
      expect(await v.open(await builtIn.envelope(cfgDoc(4))), isNull);
    });
  });

  group('remote config in release mode', () {
    RemoteConfigService svc(KvStore kv, {String key = '', Dio? dio}) =>
        RemoteConfigService(
          kv: kv,
          dio: dio,
          publicKeyB64: key,
          mode: SignedContentMode.builtInKeyOnly,
          bundled: () async => jsonEncode(cfgDoc(1)),
          randomId: () => 'phone-1',
        );

    test(
      'a signed download applies and is trusted on the next start',
      () async {
        final kv = MemoryKvStore();
        final fake = _Fake({
          '/v1/config': await builtIn.envelope(cfgDoc(5, kill: ['a'])),
        });
        final s = svc(
          kv,
          key: builtIn.publicB64,
          dio: Dio()..httpClientAdapter = fake,
        );
        await s.load();
        expect(await s.refresh(), isTrue);
        expect(s.config.version, 5);

        final next = svc(kv, key: builtIn.publicB64);
        await next.load();
        expect(next.config.version, 5);
        expect(next.isOn('a'), isFalse);
      },
    );

    test('an unsigned download is not applied', () async {
      final fake = _Fake({
        '/v1/config': {'payload': cfgDoc(5), 'signature': null},
      });
      final s = svc(
        MemoryKvStore(),
        key: builtIn.publicB64,
        dio: Dio()..httpClientAdapter = fake,
      );
      await s.load();
      expect(await s.refresh(), isFalse);
      expect(s.config.version, 1);
    });

    test(
      'with no key built in nothing is fetched and bundled is used',
      () async {
        final fake = _Fake({
          '/v1/config': await other.envelope(cfgDoc(5), offerKey: true),
        });
        final s = svc(MemoryKvStore(), dio: Dio()..httpClientAdapter = fake);
        await s.load();
        expect(await s.refresh(), isFalse);
        expect(fake.calls, 0);
        expect(s.config.version, 1);
      },
    );

    test(
      'a copy saved by an earlier build without a signature is ignored',
      () async {
        final kv = MemoryKvStore()
          ..data['remote_config.cached'] = jsonEncode(cfgDoc(9, kill: ['a']));
        final s = svc(kv, key: builtIn.publicB64);
        await s.load();
        expect(s.config.version, 1);
        expect(s.isOn('a'), isTrue);
      },
    );

    test('a saved copy signed by another key is ignored', () async {
      final payload = cfgDoc(9);
      final kv = MemoryKvStore()
        ..data['remote_config.cached'] = jsonEncode(payload)
        ..data['remote_config.cached_sig'] = await other.sign(payload);
      final s = svc(kv, key: builtIn.publicB64);
      await s.load();
      expect(s.config.version, 1);
    });
  });

  group('content packs in release mode', () {
    late MemoryKvStore kv;
    RemoteConfigService cfg({String key = ''}) => RemoteConfigService(
      kv: kv,
      publicKeyB64: key,
      mode: SignedContentMode.builtInKeyOnly,
      bundled: () async => '{"version":1}',
      randomId: () => 'x',
    );
    ContentPackService packs(RemoteConfigService c, [_Fake? fake]) =>
        ContentPackService(
          kv: kv,
          config: c,
          dio: fake == null ? null : (Dio()..httpClientAdapter = fake),
          bundled: (n) async => n == 'tips' ? '{"version":1,"items":[]}' : null,
        );

    setUp(() => kv = MemoryKvStore());

    test('with no signed pack the app runs on the bundled packs', () async {
      final fake = _Fake({
        '/v1/packs': {
          'payload': {
            'packs': {
              'tips': {'version': 2},
            },
          },
          'signature': null,
        },
        '/v1/packs/tips': {
          'payload': {
            'version': 2,
            'items': ['changed'],
          },
          'signature': null,
        },
      });
      final s = packs(cfg(key: builtIn.publicB64), fake);
      await s.load(['tips']);
      expect(await s.refresh(), isEmpty);
      expect(s.pack('tips')!['version'], 1);
      expect(kv.data.keys.where((k) => k.startsWith('pack.')), isEmpty);
    });

    test(
      'with no key built in the bundled packs are used, nothing fetched',
      () async {
        final fake = _Fake({});
        final s = packs(cfg(), fake);
        await s.load(['tips']);
        expect(await s.refresh(), isEmpty);
        expect(fake.calls, 0);
        expect(s.pack('tips')!['version'], 1);
      },
    );

    test('a pack signed by the built-in key is used and kept', () async {
      final fake = _Fake({
        '/v1/packs': await builtIn.envelope({
          'packs': {
            'tips': {'version': 2},
          },
        }),
        '/v1/packs/tips': await builtIn.envelope({
          'version': 2,
          'items': ['new'],
        }),
      });
      final s = packs(cfg(key: builtIn.publicB64), fake);
      await s.load(['tips']);
      expect(await s.refresh(), ['tips']);
      expect(s.pack('tips')!['items'], ['new']);

      final next = packs(cfg(key: builtIn.publicB64));
      await next.load(['tips']);
      expect(next.pack('tips')!['version'], 2);
    });

    test(
      'a pack whose manifest is signed by a server key is not used',
      () async {
        final fake = _Fake({
          '/v1/packs': await other.envelope({
            'packs': {
              'tips': {'version': 2},
            },
          }, offerKey: true),
          '/v1/packs/tips': await other.envelope({
            'version': 2,
          }, offerKey: true),
        });
        final s = packs(cfg(key: builtIn.publicB64), fake);
        await s.load(['tips']);
        expect(await s.refresh(), isEmpty);
        expect(s.pack('tips')!['version'], 1);
      },
    );

    test(
      'a pack saved by an earlier build without a signature is ignored',
      () async {
        kv.data['pack.tips'] = jsonEncode({
          'version': 7,
          'items': ['old download'],
        });
        final s = packs(cfg(key: builtIn.publicB64));
        await s.load(['tips']);
        expect(s.pack('tips')!['version'], 1);
      },
    );
  });

  group('shared merchant map in release mode', () {
    final current = GlobalMerchantMap(
      version: 2,
      entries: const {'spinneys': 'groceries'},
    );
    Map<String, Object?> mapDoc(int v) => {
      'version': v,
      'entries': {'spinneys': 'groceries', 'lulu': 'groceries'},
    };
    SignedContentVerifier release([String? key]) => SignedContentVerifier(
      publicKeyB64: key ?? builtIn.publicB64,
      mode: SignedContentMode.builtInKeyOnly,
    );

    test('a bare unsigned map is refused', () async {
      final kv = MemoryKvStore();
      final loader = GlobalMerchantMapLoader(kv: kv, verifier: release());
      expect(
        await loader.offerRefreshed(jsonEncode(mapDoc(3)), current),
        isFalse,
      );
      expect(kv.data, isEmpty);
    });

    test('a map signed by a key the server sends is refused', () async {
      final kv = MemoryKvStore();
      final loader = GlobalMerchantMapLoader(kv: kv, verifier: release());
      final env = await other.envelope(mapDoc(3), offerKey: true);
      expect(await loader.offerRefreshed(jsonEncode(env), current), isFalse);
      expect(kv.data, isEmpty);
    });

    test('a signed map is kept and checked again when loaded', () async {
      final kv = MemoryKvStore();
      final dio = anonymousClient('https://x.test')
        ..httpClientAdapter = _Fake({
          '/v1/merchant-map': jsonEncode(await builtIn.envelope(mapDoc(999))),
        });
      expect(
        await refreshMerchantMap(
          dio,
          kv: kv,
          current: current,
          verifier: release(),
        ),
        isTrue,
      );
      final loaded = await GlobalMerchantMapLoader(
        kv: kv,
        verifier: release(),
      ).load();
      expect(loaded.version, 999);

      // A build with another key built in ignores the saved copy.
      final otherBuild = await GlobalMerchantMapLoader(
        kv: kv,
        verifier: release(other.publicB64),
      ).load();
      expect(otherBuild.version, isNot(999));
    });

    test('with no key built in nothing is fetched', () async {
      final fake = _Fake({});
      final dio = anonymousClient('https://x.test')..httpClientAdapter = fake;
      expect(
        await refreshMerchantMap(
          dio,
          kv: MemoryKvStore(),
          current: current,
          verifier: release(''),
        ),
        isFalse,
      );
      expect(fake.calls, 0);
    });
  });
}
