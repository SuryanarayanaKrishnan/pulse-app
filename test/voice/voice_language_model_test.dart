// The optional Hindi and Hinglish voice download (#720): a real HTTP server
// on this machine, small stand-in files, the real unpacking.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/ai_settings.dart';
import 'package:pulse/features/voice/voice_language_model.dart';

Uint8List _noise(int n, int seed) {
  final r = Random(seed);
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

class _Server {
  _Server(this._http, this.body);
  final HttpServer _http;
  final Uint8List body;
  final ranges = <String?>[];

  /// Drops the connection after this many bytes, once each.
  final cuts = <int>[];

  /// Waits here after the first piece, so a test can press Stop.
  Completer<void>? hold;
  bool ignoreRange = false;
  int status = 0;

  static Future<_Server> start(Uint8List body) async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final s = _Server(http, body);
    http.listen((r) => unawaited(s._serve(r).catchError((Object _) {})));
    addTearDown(() => http.close(force: true));
    return s;
  }

  String get url => 'http://127.0.0.1:${_http.port}/m.tar.bz2';

  Future<void> _serve(HttpRequest r) async {
    final range = r.headers.value('range');
    ranges.add(range);
    final res = r.response;
    if (status != 0) {
      res.statusCode = status;
      return res.close();
    }
    var from = 0;
    if (range != null && !ignoreRange) {
      from = int.parse(range.substring(6, range.length - 1));
      res
        ..statusCode = 206
        ..headers.set(
          'content-range',
          'bytes $from-${body.length - 1}/${body.length}',
        );
    }
    final rest = Uint8List.sublistView(body, from);
    res.contentLength = rest.length;
    if (cuts.isNotEmpty) {
      final socket = await res.detachSocket();
      socket.add(Uint8List.sublistView(rest, 0, cuts.removeAt(0)));
      await socket.flush();
      return socket.destroy();
    }
    if (hold != null) {
      res.add(Uint8List.sublistView(rest, 0, 40000));
      await res.flush();
      await hold!.future;
      res.add(Uint8List.sublistView(rest, 40000));
      return res.close();
    }
    res.add(rest);
    return res.close();
  }
}

void main() {
  late Directory base;
  final files = {
    voiceLanguageEncoder: _noise(150001, 1),
    voiceLanguageTokens: _noise(700, 2),
  };
  late Uint8List archive;

  setUpAll(() {
    final tar = Archive()
      ..addFile(ArchiveFile.bytes('m/README.md', _noise(900, 3)))
      ..addFile(ArchiveFile.bytes('m/test_wavs/a.wav', _noise(5000, 4)));
    for (final e in files.entries) {
      tar.addFile(ArchiveFile.bytes('m/${e.key}', e.value));
    }
    archive = Uint8List.fromList(
      BZip2Encoder().encodeBytes(TarEncoder().encodeBytes(tar)),
    );
  });
  setUp(() {
    base = Directory.systemTemp.createTempSync('voice_language');
    addTearDown(() => base.deleteSync(recursive: true));
  });

  VoiceLanguageSpec spec(String url, {String? archiveSum, String? fileSum}) =>
      VoiceLanguageSpec(
        id: 'small-v1',
        url: url,
        archiveBytes: archive.length,
        archiveSha256: archiveSum ?? '${sha256.convert(archive)}',
        files: [
          for (final e in files.entries)
            VoiceLanguageFile(
              e.key,
              e.value.length,
              fileSum ?? '${sha256.convert(e.value)}',
            ),
        ],
      );

  VoiceLanguageStore store(VoiceLanguageSpec s, {int? free}) =>
      VoiceLanguageStore(
        spec: s,
        base: () async => base,
        freeBytes: () async => free,
        retryWait: Duration.zero,
        stallAfter: const Duration(seconds: 5),
      );

  File part() => File('${base.path}/voice_language/small-v1.part');

  Future<List<(bool, double)>> install(
    VoiceLanguageStore s, [
    VoiceLanguageCancel? cancel,
  ]) async {
    final seen = <(bool, double)>[];
    await s.install(
      onProgress: (u, f) => seen.add((u, f)),
      cancel: cancel ?? VoiceLanguageCancel(),
    );
    return seen;
  }

  Matcher problem(VoiceLanguageProblem p) => throwsA(
    isA<VoiceLanguageException>().having((e) => e.problem, 'problem', p),
  );

  test('nothing is fetched until asked; then every file is right', () async {
    final server = await _Server.start(archive);
    final s = store(spec(server.url), free: 1 << 40);
    expect(await s.installedDir(), isNull);
    expect(await s.downloadedFraction(), 0);
    expect(server.ranges, isEmpty);

    final seen = await install(s);
    final dir = (await s.installedDir())!;
    for (final e in files.entries) {
      expect(File('$dir/${e.key}').readAsBytesSync(), e.value);
    }
    expect(
      Directory(dir).listSync(),
      hasLength(files.length),
      reason: 'the read-me and test recordings are left out',
    );
    expect(part().existsSync(), isFalse, reason: 'the archive is not kept');
    expect(seen.first.$1, isFalse);
    expect(seen.last.$1, isTrue);
    for (final phase in [false, true]) {
      final f = [
        for (final p in seen)
          if (p.$1 == phase) p.$2,
      ];
      expect(f, [...f]..sort());
      expect(f.last, closeTo(1, 0.001));
    }

    // A second tap does nothing; Remove leaves nothing.
    await install(s);
    expect(server.ranges, hasLength(1));
    await s.remove();
    expect(await s.installedDir(), isNull);
    expect(Directory('${base.path}/voice_language').existsSync(), isFalse);
  });

  test('a dropped connection carries on where it stopped', () async {
    final server = await _Server.start(archive);
    server.cuts.addAll([50000, 30000]);
    final s = store(spec(server.url));
    await install(s);
    expect(server.ranges, [null, 'bytes=50000-', 'bytes=80000-']);
    expect(await s.installedDir(), isNotNull);
  });

  test('a server that cannot resume sends it all again', () async {
    final server = await _Server.start(archive)
      ..cuts.add(50000)
      ..ignoreRange = true;
    final s = store(spec(server.url));
    await install(s);
    expect(await s.installedDir(), isNotNull);
  });

  test('no connection: what arrived is kept for the next time', () async {
    final server = await _Server.start(archive);
    final s = store(spec(server.url));
    part()
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List.sublistView(archive, 0, 60000));
    server.status = 503;
    await expectLater(install(s), problem(VoiceLanguageProblem.network));
    expect(part().lengthSync(), 60000);
    expect(await s.downloadedFraction(), closeTo(60000 / archive.length, 1e-6));
    server.status = 0;
    server.ranges.clear();
    await install(s);
    expect(server.ranges, ['bytes=60000-']);
    expect(await s.installedDir(), isNotNull);
  });

  test('Stop keeps what arrived; Download carries on from there', () async {
    final server = await _Server.start(archive)
      ..hold = Completer<void>();
    final s = store(spec(server.url));
    final cancel = VoiceLanguageCancel();
    await expectLater(
      s.install(onProgress: (_, _) => cancel.cancel(), cancel: cancel),
      throwsA(isA<VoiceLanguageCancelled>()),
    );
    expect(await s.installedDir(), isNull);
    final kept = part().lengthSync();
    expect(kept, inInclusiveRange(1, 40000));
    server.hold!.complete();
    server.hold = null;
    await install(s);
    expect(server.ranges.last, 'bytes=$kept-');
    expect(await s.installedDir(), isNotNull);
  });

  test('Stop while unpacking leaves nothing half done', () async {
    final server = await _Server.start(archive);
    final s = store(spec(server.url));
    final cancel = VoiceLanguageCancel();
    await expectLater(
      s.install(
        onProgress: (unpacking, _) {
          if (unpacking) cancel.cancel();
        },
        cancel: cancel,
      ),
      throwsA(isA<VoiceLanguageCancelled>()),
    );
    expect(await s.installedDir(), isNull);
    expect(part().existsSync(), isTrue, reason: 'no second download');
    await install(s);
    expect(server.ranges, hasLength(1));
    expect(await s.installedDir(), isNotNull);
  });

  test('a wrong archive or a wrong file is thrown away', () async {
    final server = await _Server.start(archive);
    for (final bad in [
      spec(server.url, archiveSum: '0' * 64),
      spec(server.url, fileSum: '0' * 64),
    ]) {
      final s = store(bad);
      await expectLater(install(s), problem(VoiceLanguageProblem.checksum));
      expect(await s.installedDir(), isNull);
      expect(part().existsSync(), isFalse);
      expect(
        Directory('${base.path}/voice_language').listSync(),
        isEmpty,
        reason: 'no half-unpacked folder',
      );
    }
  });

  test('too little space: nothing is downloaded', () async {
    final server = await _Server.start(archive);
    final s = store(spec(server.url), free: 200 * 1000 * 1000);
    await expectLater(install(s), problem(VoiceLanguageProblem.space));
    expect(server.ranges, isEmpty);
  });

  test('which phones it is offered on', () {
    bool fits(int mb, {bool wide = true, bool low = false}) =>
        voiceLanguageFits(
          DeviceProfile(ramMb: mb, is64Bit: wide, lowRamDevice: low),
        );
    expect(fits(0), isFalse, reason: 'unknown');
    expect(fits(4096), isFalse);
    expect(fits(5500), isTrue, reason: 'what a 6 GB phone reports');
    expect(fits(8000), isTrue);
    expect(fits(8000, wide: false), isFalse);
    expect(fits(8000, low: true), isFalse);
  });

  test('two loads that took the app down: not tried a third time', () {
    final g = VoiceLanguageGuard(base.path);
    g.starting();
    expect(g.gaveUp, isFalse);
    g.survived();
    g
      ..starting()
      ..starting();
    expect(VoiceLanguageGuard(base.path).gaveUp, isTrue);
  });
}
