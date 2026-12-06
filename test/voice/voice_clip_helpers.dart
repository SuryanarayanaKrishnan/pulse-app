import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

Float32List readWav(File f) {
  final b = f.readAsBytesSync();
  final d = ByteData.sublistView(b);
  var p = 12;
  while (p + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(p, p + 4));
    final size = d.getUint32(p + 4, Endian.little);
    if (id == 'data') {
      final n = size ~/ 2;
      final out = Float32List(n);
      for (var i = 0; i < n; i++) {
        out[i] = d.getInt16(p + 8 + i * 2, Endian.little) / 32768.0;
      }
      return out;
    }
    p += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw StateError('no data in ${f.path}');
}

String clipKey(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// The sherpa_onnx_linux package's native libraries, from the package map.
Future<String> sherpaLibDir() async {
  final cfg = File('.dart_tool/package_config.json');
  final json = jsonDecode(cfg.readAsStringSync()) as Map<String, dynamic>;
  final pkg = (json['packages'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((p) => p['name'] == 'sherpa_onnx_linux');
  var rootUri = pkg['rootUri'] as String;
  if (!rootUri.endsWith('/')) rootUri = '$rootUri/';
  final root = cfg.absolute.uri.resolve(rootUri);
  final arch = Platform.version.contains('arm64') ? 'aarch64' : 'x64';
  return Directory.fromUri(root.resolve('linux/$arch')).path;
}
