import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/packs/content_packs.dart';
import 'package:pulse/core/packs/parser_rules.dart';
import 'package:pulse/core/remote_config/remote_config.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.routes);
  final Map<String, Object> routes;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<List<int>>? s,
    Future<void>? c,
  ) async {
    final body = routes[o.path];
    if (body == null) return ResponseBody.fromString('{}', 404);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Passes the static limits (no repeat inside a repeat) but backtracks
/// exponentially on a long run of "a".
const slowButShort = r'(?:a|aa)*b';

void main() {
  group('static limits on pack expressions', () {
    test('ordinary wordings pass', () {
      for (final p in [
        'you spent {AMT} at {M} on card {L4}',
        r'purchase of {AMT} at {M}(?: on {DATE})?',
        r'(?:debit|credit)ed {AMT}(?:\s+\w+)?',
        r'\bOTP\b',
        r'^[A-Z]{2,6}-?\d{0,4}$',
        r'promo(?:tion)?s? (?:code|offer)',
        r'(?<pre>a)b(?=c)(?!d)(?<=b)(?<!x)',
        r'[\]\\(]+x',
      ]) {
        expect(packPatternProblem(p), isNull, reason: p);
      }
    });

    test('a repeat inside a repeat is refused', () {
      for (final p in [
        r'(a+)+$',
        r'(?:\w*)*x',
        r'(?:x{AMT})+',
        r'(?:(?:ab)+c)*',
        r'(?:a{2,5}){3}',
      ]) {
        expect(packPatternProblem(p), isNotNull, reason: p);
      }
    });

    test('deep nesting, long patterns, back references and huge counts', () {
      expect(packPatternProblem('((((((a))))))'), contains('nested'));
      expect(packPatternProblem('a' * 601, maxLength: 600), contains('longer'));
      expect(packPatternProblem(r'(a)\1'), 'back reference');
      expect(packPatternProblem(r'(?<x>a)\k<x>'), 'back reference');
      expect(packPatternProblem('a{1,5000}'), contains('repeat count'));
      expect(packPatternProblem('a{3000}'), contains('repeat count'));
      expect(
        packPatternProblem(r'.*a.*b.*c.*d.*e.*f.*g.*h.*i'),
        contains('open-ended'),
      );
      expect(packPatternProblem('(a'), 'unbalanced parenthesis');
      expect(packPatternProblem('a)'), 'unbalanced parenthesis');
      expect(packPatternProblem('[abc'), 'unclosed character class');
      expect(packPatternProblem('*a'), isNotNull);
    });

    test('refused patterns are skipped when compiling a pack', () {
      final pack = <String, Object?>{
        'sms': [
          {'institution': 'enbd', 'pattern': 'you spent {AMT} at {M}'},
          {'institution': 'enbd', 'pattern': r'(?:x{AMT})+ at {M}'},
        ],
        'ignore': [
          {'pattern': r'promo code'},
          {'pattern': r'(a+)+$'},
          {'pattern': 'fine', 'sender': r'(\w+)*'},
        ],
      };
      expect(compileSmsRules(pack), hasLength(1));
      expect(compileIgnoreRules(pack), hasLength(1));
    });

    test('lists longer than the cap are cut', () {
      final pack = <String, Object?>{
        'ignore': [
          for (var i = 0; i < maxIgnoreRules + 50; i++) {'pattern': 'w$i'},
        ],
      };
      expect(compileIgnoreRules(pack), hasLength(maxIgnoreRules));
    });
  });

  group('time guard', () {
    test('an ordinary pack finishes in time', () async {
      final ok = await parserRulesRunInTime({
        'version': 2,
        'sms': [
          {
            'institution': 'enbd',
            'pattern': 'you spent {AMT} at {M} on card {L4}',
          },
        ],
        'ignore': [
          {'pattern': r'\bpromo\b', 'sender': r'^AD-'},
        ],
      });
      expect(ok, isTrue);
    });

    test('a slow expression is refused within the budget', () async {
      expect(packPatternProblem(slowButShort), isNull); // static check passes
      final watch = Stopwatch()..start();
      final ok = await parserRulesRunInTime({
        'version': 2,
        'ignore': [
          {'pattern': slowButShort},
        ],
      }, budget: const Duration(seconds: 1));
      expect(ok, isFalse);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('a parser_rules download that fails the guard is not used', () async {
      final kv = MemoryKvStore();
      final cfg = RemoteConfigService(
        kv: kv,
        mode: SignedContentMode.development,
        bundled: () async => '{"version":1}',
        randomId: () => 'x',
      );
      final packs = ContentPackService(
        kv: kv,
        config: cfg,
        dio: Dio()
          ..httpClientAdapter = _Fake({
            '/v1/packs': {
              'payload': {
                'packs': {
                  'parser_rules': {'version': 3},
                },
              },
            },
            '/v1/packs/parser_rules': {
              'payload': {
                'version': 3,
                'ignore': [
                  {'pattern': slowButShort},
                ],
              },
            },
          }),
        bundled: (n) async => '{"version":1,"sms":[]}',
        checks: {
          'parser_rules': (p) =>
              parserRulesRunInTime(p, budget: const Duration(seconds: 1)),
        },
      );
      await packs.load(['parser_rules']);
      expect(await packs.refresh(), isEmpty);
      expect(packs.pack('parser_rules')!['version'], 1);
      expect(kv.data.containsKey('pack.parser_rules'), isFalse);
    });

    test('parser_rules is checked by default', () {
      final packs = ContentPackService(
        kv: MemoryKvStore(),
        config: RemoteConfigService(kv: MemoryKvStore()),
      );
      expect(packs.checks.keys, contains('parser_rules'));
    });
  });
}
