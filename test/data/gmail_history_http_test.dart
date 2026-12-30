import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/gmail_fill.dart';

/// #753: Gmail's change list, checked against the wire format Google
/// documents for users.history.list and users.getProfile.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);
  final (int, Object?) Function(RequestOptions) answer;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (code, body) = answer(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(HttpGmailReader, _Adapter) _reader(
  (int, Object?) Function(RequestOptions) answer, {
  List<bool>? tokens,
}) {
  final a = _Adapter(answer);
  final dio = Dio(BaseOptions(baseUrl: 'https://gmail.test/users/me'))
    ..httpClientAdapter = a;
  return (
    HttpGmailReader(({bool fresh = false}) async {
      tokens?.add(fresh);
      return fresh ? 'new' : 'old';
    }, dio: dio),
    a,
  );
}

Map<String, Object?> _added(List<String> ids) => {
  'messagesAdded': [
    for (final id in ids)
      {
        'message': {
          'id': id,
          'threadId': 't$id',
          'labelIds': ['INBOX'],
        },
      },
  ],
};

void main() {
  test(
    'asks only for added messages since the mark, over every page',
    () async {
      final (r, a) = _reader((o) {
        expect(o.path, '/history');
        expect(o.queryParameters['startHistoryId'], '100');
        expect(o.queryParameters['historyTypes'], 'messageAdded');
        return o.queryParameters['pageToken'] == null
            ? (
                200,
                {
                  'history': [
                    {
                      'id': '101',
                      ..._added(['m1', 'm2']),
                    },
                    // A label change has no messagesAdded.
                    {'id': '102', 'labelsAdded': <Object?>[]},
                  ],
                  'nextPageToken': 'p2',
                  'historyId': '110',
                },
              )
            : (
                200,
                {
                  'history': [
                    {
                      'id': '109',
                      ..._added(['m2', 'm3']),
                    },
                  ],
                  'historyId': '111',
                },
              );
      });
      final h = (await r.addedSince('100'))!;
      expect(h.added, {'m1', 'm2', 'm3'});
      expect(h.mark, '111');
      expect(a.requests, hasLength(2));
    },
  );

  test('nothing new is one call with no history in the answer', () async {
    final (r, a) = _reader((_) => (200, {'historyId': '100'}));
    final h = (await r.addedSince('100'))!;
    expect(h.added, isEmpty);
    expect(h.mark, '100');
    expect(a.requests, hasLength(1));
  });

  test(
    'a mark Gmail no longer keeps (404) means read the normal way',
    () async {
      final (r, _) = _reader((_) => (404, {'error': <String, Object?>{}}));
      expect(await r.addedSince('1'), isNull);
    },
  );

  test('far too much history is left to the normal read', () async {
    final (r, a) = _reader(
      (_) => (200, {'historyId': '9', 'nextPageToken': 'more'}),
    );
    expect(await r.addedSince('1'), isNull);
    expect(a.requests, hasLength(HttpGmailReader.maxHistoryPages));
  });

  test('an expired token is replaced once', () async {
    final tokens = <bool>[];
    final (r, _) = _reader(
      (o) => o.headers['Authorization'] == 'Bearer new'
          ? (200, {'emailAddress': 'x', 'historyId': '77'})
          : (401, {}),
      tokens: tokens,
    );
    expect(await r.historyId(), '77');
    expect(tokens, [false, true]);
  });

  test('any other error is an error, never "nothing new"', () async {
    final (r, _) = _reader((_) => (503, {}));
    await expectLater(r.addedSince('1'), throwsA(isA<DioException>()));
  });
}
