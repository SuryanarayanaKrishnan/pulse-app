/// The optional "Hindi and Hinglish voice": NVIDIA's Nemotron 3.5 ASR
/// (streaming, 0.6B, int8, exported by sherpa-onnx; OpenMDW-1.1), fetched
/// only when the person taps Download. On spoken Hinglish payments it
/// understands about 9 in 10, against about half for the bundled English
/// model (#720). Without it nothing changes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart' show BZip2DecoderConverter;
import 'package:crypto/crypto.dart' show Digest, sha256;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';

import '../../core/ai/ai_settings.dart' show DeviceProfile;

class VoiceLanguageFile {
  const VoiceLanguageFile(this.name, this.bytes, this.sha256);
  final String name;
  final int bytes;
  final String sha256;
}

/// One published archive (.tar.bz2) and exactly what must come out of it.
class VoiceLanguageSpec {
  const VoiceLanguageSpec({
    required this.id,
    required this.url,
    required this.archiveBytes,
    required this.archiveSha256,
    required this.files,
  });

  /// Names the folder on the phone: change it when the files change.
  final String id;
  final String url;
  final int archiveBytes;
  final String archiveSha256;
  final List<VoiceLanguageFile> files;

  int get installedBytes => files.fold(0, (n, f) => n + f.bytes);
  int get archiveMb => (archiveBytes / 1e6).round();
  int get installedMb => (installedBytes / 1e6).round();
}

const voiceLanguageEncoder = 'encoder.int8.onnx';
const voiceLanguageDecoder = 'decoder.int8.onnx';
const voiceLanguageJoiner = 'joiner.int8.onnx';
const voiceLanguageTokens = 'tokens.txt';

const nemotronVoice = VoiceLanguageSpec(
  id: 'nemotron-3.5-asr-0.6b-1120ms-int8-v1',
  url:
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/'
      'sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-1120ms-int8-2026-06-11'
      '.tar.bz2',
  archiveBytes: 475276334,
  archiveSha256:
      'adbdd5e9fef87300c37cebfcfc4f1ebe56845c860c8a760af0a1dd65ce9beed3',
  files: [
    VoiceLanguageFile(
      voiceLanguageEncoder,
      657601521,
      '2fff2166acaa535bd969fb223c1f0783d71029f143cb298bc54c2afe85abf772',
    ),
    VoiceLanguageFile(
      voiceLanguageDecoder,
      14978075,
      '19f9c98fc6d0a2c33a65a43b36fdb2e914c26c0aa9764be3aebc502a1e982fb0',
    ),
    VoiceLanguageFile(
      voiceLanguageJoiner,
      9504438,
      '4101c7c679a0bc30483794b27a059e34e79232aa2068d78d51231a22c8b0d7ce',
    ),
    VoiceLanguageFile(
      voiceLanguageTokens,
      131440,
      '729cc103155bafa785f9cd45746cd41cabe97eab7182fc04d594129587958f8a',
    ),
  ],
);

/// It needs about 1 GB of memory while listening, so 6 GB phones and up.
/// A phone sold as 6 GB reports 5.3 to 5.8 GB (the system keeps some), which
/// is why this is not [AiTier.standard]'s 6000 MB: that is an 8 GB phone.
bool voiceLanguageFits(DeviceProfile d) =>
    d.is64Bit && !d.lowRamDevice && d.ramMb >= 5200;

enum VoiceLanguageProblem {
  /// The connection failed or stopped; what arrived is kept.
  network,

  /// Not enough free storage.
  space,

  /// The files are not the ones Pulse was tested with; thrown away.
  checksum,

  other,
}

class VoiceLanguageException implements Exception {
  const VoiceLanguageException(this.problem, [this.detail = '']);
  final VoiceLanguageProblem problem;
  final String detail;
  @override
  String toString() => 'VoiceLanguageException(${problem.name}) $detail';
}

/// The person pressed Stop. What arrived is kept, so Download carries on.
class VoiceLanguageCancelled implements Exception {
  const VoiceLanguageCancelled();
}

class VoiceLanguageCancel {
  final _done = Completer<void>();
  bool get isCancelled => _done.isCompleted;
  Future<void> get whenCancelled => _done.future;
  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// Downloading (0 to 1), then checking and unpacking (0 to 1).
typedef VoiceLanguageProgress = void Function(bool unpacking, double fraction);

/// Whether loading the files has twice taken the whole app down (too little
/// memory left, say). Counted before each load and cleared after it, in a
/// file beside the model, so removing and downloading again starts afresh.
class VoiceLanguageGuard {
  VoiceLanguageGuard(String dir) : _file = File('$dir/.loading');
  final File _file;

  int get _count {
    try {
      return _file.existsSync()
          ? int.tryParse(_file.readAsStringSync().trim()) ?? 0
          : 0;
    } on FileSystemException {
      return 0;
    }
  }

  bool get gaveUp => _count >= 2;

  void starting() {
    try {
      _file.writeAsStringSync('${_count + 1}', flush: true);
    } on FileSystemException catch (e) {
      debugPrint('Voice load not counted: $e');
    }
  }

  void survived() {
    try {
      if (_file.existsSync()) _file.deleteSync();
    } on FileSystemException catch (e) {
      debugPrint('Voice load count not cleared: $e');
    }
  }
}

/// The files on the phone: downloads, checks, unpacks and removes them.
/// Never does anything by itself.
class VoiceLanguageStore {
  VoiceLanguageStore({
    this.spec = nemotronVoice,
    Future<Directory> Function()? base,
    Future<int?> Function()? freeBytes,
    HttpClient Function()? client,
    this.retryWait = const Duration(seconds: 2),
    this.stallAfter = const Duration(seconds: 30),
  }) : _base = base ?? getApplicationSupportDirectory,
       _free = freeBytes ?? _phoneFreeBytes,
       _client = client ?? HttpClient.new;

  final VoiceLanguageSpec spec;
  final Future<Directory> Function() _base;
  final Future<int?> Function() _free;
  final HttpClient Function() _client;
  final Duration retryWait, stallAfter;

  /// Kept free on top of what the files need, so the phone never fills up.
  static const _spare = 200 * 1000 * 1000;
  static const _tries = 4;

  Future<Directory> _root() async =>
      Directory('${(await _base()).path}/voice_language');
  Future<Directory> _home() async =>
      Directory('${(await _root()).path}/${spec.id}');
  Future<File> _part() async => File('${(await _root()).path}/${spec.id}.part');

  /// The folder with the finished files, or null.
  Future<String?> installedDir() async {
    try {
      final dir = await _home();
      for (final f in spec.files) {
        final file = File('${dir.path}/${f.name}');
        if (!file.existsSync() || file.lengthSync() != f.bytes) return null;
      }
      return dir.path;
    } on Object catch (e) {
      debugPrint('Voice language files not read: $e');
      return null;
    }
  }

  /// How much of the download is already here, 0 to 1.
  Future<double> downloadedFraction() async {
    try {
      final part = await _part();
      if (!part.existsSync()) return 0;
      return (part.lengthSync() / spec.archiveBytes).clamp(0, 1).toDouble();
    } on Object {
      return 0;
    }
  }

  /// Bytes still needed on the phone: the rest of the download plus the
  /// unpacked files, which exist side by side for a moment.
  Future<int> bytesNeeded() async {
    final part = await _part();
    final have = part.existsSync() ? part.lengthSync() : 0;
    return (spec.archiveBytes - have).clamp(0, spec.archiveBytes) +
        spec.installedBytes +
        _spare;
  }

  Future<void> install({
    required VoiceLanguageProgress onProgress,
    required VoiceLanguageCancel cancel,
  }) async {
    if (await installedDir() != null) return;
    try {
      final root = await _root();
      root.createSync(recursive: true);
      await _keepOutOfBackups(root);
      final free = await _free();
      final needed = await bytesNeeded();
      if (free != null && free > 0 && free < needed) {
        throw VoiceLanguageException(
          VoiceLanguageProblem.space,
          'needs $needed, has $free',
        );
      }
      await _download(onProgress, cancel);
      await _unpack(onProgress, cancel);
    } on FileSystemException catch (e) {
      // 28: ENOSPC, the phone filled up on the way.
      throw VoiceLanguageException(
        e.osError?.errorCode == 28
            ? VoiceLanguageProblem.space
            : VoiceLanguageProblem.other,
        e.osError?.message ?? e.message,
      );
    }
  }

  /// Frees everything, a half-finished download too.
  Future<void> remove() async {
    final root = await _root();
    if (root.existsSync()) await root.delete(recursive: true);
  }

  // ---- downloading ----------------------------------------------------------

  Future<void> _download(
    VoiceLanguageProgress onProgress,
    VoiceLanguageCancel cancel,
  ) async {
    final part = await _part();
    Object? last;
    for (var i = 0; i < _tries; i++) {
      if (cancel.isCancelled) throw const VoiceLanguageCancelled();
      if (i > 0) {
        await Future.any([
          Future<void>.delayed(retryWait * i),
          cancel.whenCancelled,
        ]);
      }
      final before = part.existsSync() ? part.lengthSync() : 0;
      if (before == spec.archiveBytes) return;
      try {
        await _fetch(part, onProgress, cancel);
        if (part.lengthSync() == spec.archiveBytes) return;
        last = 'ended early';
      } on VoiceLanguageCancelled {
        rethrow;
      } on VoiceLanguageException {
        rethrow;
      } on FileSystemException {
        rethrow;
      } on Object catch (e) {
        if (cancel.isCancelled) throw const VoiceLanguageCancelled();
        last = e;
        // Getting somewhere: a shaky connection does not use up the tries.
        if (part.existsSync() && part.lengthSync() > before) i = 0;
      }
    }
    throw VoiceLanguageException(VoiceLanguageProblem.network, '$last');
  }

  Future<void> _fetch(
    File part,
    VoiceLanguageProgress onProgress,
    VoiceLanguageCancel cancel,
  ) async {
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > spec.archiveBytes) {
      part.deleteSync();
      have = 0;
    }
    final client = _client()..connectionTimeout = stallAfter;
    // Closing the client ends a read that is waiting.
    unawaited(cancel.whenCancelled.then((_) => client.close(force: true)));
    RandomAccessFile? open;
    try {
      final req = await client.getUrl(Uri.parse(spec.url));
      if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final res = await req.close().timeout(stallAfter);
      if (res.statusCode == HttpStatus.ok) {
        have = 0; // The server sends it all again.
      } else if (res.statusCode == HttpStatus.partialContent) {
        final from = res.headers.value(HttpHeaders.contentRangeHeader);
        if (from == null || !from.startsWith('bytes $have-')) {
          throw HttpException('unexpected range $from');
        }
      } else {
        throw HttpException('status ${res.statusCode}');
      }
      final out = open = await part.open(
        mode: have == 0 ? FileMode.writeOnly : FileMode.writeOnlyAppend,
      );
      await for (final chunk in res.timeout(stallAfter)) {
        if (cancel.isCancelled) throw const VoiceLanguageCancelled();
        have += chunk.length;
        if (have > spec.archiveBytes) {
          await out.close();
          open = null;
          part.deleteSync();
          throw const VoiceLanguageException(
            VoiceLanguageProblem.checksum,
            'longer than expected',
          );
        }
        await out.writeFrom(chunk);
        onProgress(false, have / spec.archiveBytes);
      }
    } finally {
      await open?.close();
      client.close(force: true);
    }
  }

  // ---- unpacking ------------------------------------------------------------

  /// In an isolate of its own: about a minute or two of work on a phone.
  /// The files appear in their final place only when all of them are right.
  Future<void> _unpack(
    VoiceLanguageProgress onProgress,
    VoiceLanguageCancel cancel,
  ) async {
    final part = await _part();
    final home = await _home();
    final tmp = Directory('${home.path}.tmp');
    void clean() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    }

    clean();
    tmp.createSync(recursive: true);
    final port = ReceivePort();
    final done = Completer<void>();
    final sub = port.listen((m) {
      if (m is double) {
        if (!cancel.isCancelled) onProgress(true, m);
      } else if (m is List && m.first == 'problem') {
        if (!done.isCompleted) {
          done.completeError(
            VoiceLanguageException(
              VoiceLanguageProblem.values[m[1] as int],
              '${m[2]}',
            ),
          );
        }
      } else if (m == 'ok') {
        if (!done.isCompleted) done.complete();
      } else if (m == null && !done.isCompleted) {
        // The isolate ended without a word.
        done.completeError(
          const VoiceLanguageException(VoiceLanguageProblem.other, 'stopped'),
        );
      }
    });
    final gone = ReceivePort();
    Isolate? worker;
    try {
      worker = await Isolate.spawn(
        _unpackMain,
        (port.sendPort, part.path, tmp.path, spec),
        onExit: gone.sendPort,
        debugName: 'voice-unpack',
      );
      gone.listen((_) => port.sendPort.send(null));
      await Future.any([done.future, cancel.whenCancelled]);
      if (cancel.isCancelled) {
        worker.kill(priority: Isolate.immediate);
        throw const VoiceLanguageCancelled();
      }
      if (home.existsSync()) home.deleteSync(recursive: true);
      tmp.renameSync(home.path);
      if (part.existsSync()) part.deleteSync();
    } on VoiceLanguageException catch (e) {
      if (e.problem == VoiceLanguageProblem.checksum && part.existsSync()) {
        part.deleteSync();
      }
      clean();
      rethrow;
    } on Object {
      clean();
      rethrow;
    } finally {
      unawaited(done.future.catchError((Object _) {}));
      await sub.cancel();
      port.close();
      gone.close();
    }
  }

  /// iPhone: 0.7 GB that can be fetched again has no place in iCloud
  /// backups. (Android's backup rules already leave it out.)
  static Future<void> _keepOutOfBackups(Directory dir) async {
    if (!Platform.isIOS) return;
    try {
      await const MethodChannel('pulse/files')
          .invokeMethod<Object?>('excludeFromBackup', {'path': dir.path});
    } on Object catch (e) {
      debugPrint('Voice language folder still in backups: $e');
    }
  }

  static Future<int?> _phoneFreeBytes() async {
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) return (await info.androidInfo).freeDiskSize;
      if (Platform.isIOS) return (await info.iosInfo).freeDiskSize;
    } on Object catch (e) {
      debugPrint('Free space unknown: $e');
    }
    return null;
  }
}

void _unpackMain((SendPort, String, String, VoiceLanguageSpec) job) {
  final (port, archive, dir, spec) = job;
  try {
    unpackVoiceLanguage(
      File(archive),
      Directory(dir),
      spec,
      (f) => port.send(f),
    );
    port.send('ok');
  } on VoiceLanguageException catch (e) {
    port.send(['problem', e.problem.index, e.detail]);
  } on FileSystemException catch (e) {
    final full = e.osError?.errorCode == 28;
    port.send([
      'problem',
      (full ? VoiceLanguageProblem.space : VoiceLanguageProblem.other).index,
      e.osError?.message ?? e.message,
    ]);
  } on Object catch (e) {
    // The archive's own fingerprint was right, so this is not the file.
    port.send(['problem', VoiceLanguageProblem.other.index, '$e']);
  }
}

/// Checks [archive] against the pinned fingerprint, then unpacks the wanted
/// files into [dir], checking each one as it is written. A piece at a time:
/// one bzip2 block (0.9 MB) in memory, never the archive.
@visibleForTesting
void unpackVoiceLanguage(
  File archive,
  Directory dir,
  VoiceLanguageSpec spec,
  void Function(double fraction) onProgress,
) {
  const piece = 256 * 1024;
  final total = archive.lengthSync();
  // Checking is about a twentieth of the work.
  const checkShare = 0.05;
  final file = archive.openSync();
  try {
    final sum = _Sum();
    for (var at = 0; at < total;) {
      final b = file.readSync(piece);
      if (b.isEmpty) break;
      sum.add(b);
      at += b.length;
    }
    if (sum.close() != spec.archiveSha256) {
      throw const VoiceLanguageException(
        VoiceLanguageProblem.checksum,
        'archive',
      );
    }
    onProgress(checkShare);
    file.setPositionSync(0);
    final tar = _TarFiles(dir, spec);
    try {
      final unzip = const BZip2DecoderConverter().startChunkedConversion(tar);
      var shown = 0;
      for (var at = 0; at < total;) {
        final b = file.readSync(piece);
        if (b.isEmpty) break;
        unzip.add(b);
        at += b.length;
        final percent = at * 100 ~/ total;
        if (percent > shown) {
          shown = percent;
          onProgress(checkShare + (1 - checkShare) * at / total);
        }
      }
      unzip.close();
      tar.finish();
    } finally {
      tar.dispose();
    }
  } finally {
    file.closeSync();
  }
}

class _Sum {
  _Sum() {
    _in = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback((d) => _out = d.single),
    );
  }
  late final ByteConversionSink _in;
  late Digest _out;
  void add(List<int> b) => _in.add(b);
  String close() {
    _in.close();
    return '$_out';
  }
}

/// Writes the files [spec] names out of a tar that arrives in pieces, and
/// ignores everything else in it. Files go by their last name into [dir],
/// so nothing in the archive decides where anything is written.
class _TarFiles extends ByteConversionSink {
  _TarFiles(this.dir, this.spec);
  final Directory dir;
  final VoiceLanguageSpec spec;

  final _head = Uint8List(512);
  int _headAt = 0;
  int _left = 0, _pad = 0;
  VoiceLanguageFile? _want;
  RandomAccessFile? _out;
  _Sum? _sum;
  final _got = <String>{};

  @override
  void add(List<int> chunk) {
    final b = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    var i = 0;
    while (i < b.length) {
      if (_left > 0) {
        final n = _left < b.length - i ? _left : b.length - i;
        if (_want != null) {
          _out!.writeFromSync(b, i, i + n);
          _sum!.add(Uint8List.sublistView(b, i, i + n));
        }
        _left -= n;
        i += n;
        if (_left == 0) _endFile();
      } else if (_pad > 0) {
        final n = _pad < b.length - i ? _pad : b.length - i;
        _pad -= n;
        i += n;
      } else {
        final n = 512 - _headAt < b.length - i ? 512 - _headAt : b.length - i;
        _head.setRange(_headAt, _headAt + n, b, i);
        _headAt += n;
        i += n;
        if (_headAt == 512) {
          _headAt = 0;
          _startFile();
        }
      }
    }
  }

  String _text(int from, int length) {
    final s = Uint8List.sublistView(_head, from, from + length);
    final end = s.indexOf(0);
    return latin1.decode(end < 0 ? s : s.sublist(0, end)).trim();
  }

  void _startFile() {
    if (_head.every((v) => v == 0)) return; // The end marker.
    final size = int.tryParse(_text(124, 12), radix: 8);
    if (size == null || size < 0) throw const FormatException('tar size');
    _left = size;
    _pad = (512 - size % 512) % 512;
    final type = _head[156];
    final plain = type == 0 || type == 0x30;
    final name = _text(0, 100).split('/').last;
    final want = !plain
        ? null
        : spec.files.where((f) => f.name == name).firstOrNull;
    if (want == null || _got.contains(name)) return;
    if (size != want.bytes) {
      throw VoiceLanguageException(VoiceLanguageProblem.checksum, name);
    }
    _want = want;
    _out = File('${dir.path}/$name').openSync(mode: FileMode.writeOnly);
    _sum = _Sum();
    if (size == 0) _endFile();
  }

  void _endFile() {
    final want = _want;
    if (want == null) return;
    _want = null;
    _out!
      ..flushSync()
      ..closeSync();
    _out = null;
    if (_sum!.close() != want.sha256) {
      throw VoiceLanguageException(VoiceLanguageProblem.checksum, want.name);
    }
    _got.add(want.name);
  }

  @override
  void close() {}

  void finish() {
    for (final f in spec.files) {
      if (!_got.contains(f.name)) {
        throw VoiceLanguageException(
          VoiceLanguageProblem.checksum,
          '${f.name} missing',
        );
      }
    }
  }

  void dispose() {
    _out?.closeSync();
    _out = null;
  }
}
