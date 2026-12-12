import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/engine/ocr_statement.dart';

/// Reads the text off a statement photo or a scanned PDF page, on the phone.
/// The image never leaves the device. Behind an interface so tests (and web,
/// which has no recogniser) use a fake.
abstract class StatementPageReader {
  bool get available;

  /// The lines on one photo or screenshot (JPEG, PNG, HEIC).
  Future<List<OcrPage>> readImage(Uint8List bytes, String filename);

  /// The lines on every page of a PDF that holds pictures, not text. The
  /// passwords are tried in turn, like the text reader does.
  Future<List<OcrPage>> readScannedPdf(Uint8List bytes, List<String> passwords);
}

class NoStatementPageReader implements StatementPageReader {
  const NoStatementPageReader();
  @override
  bool get available => false;
  @override
  Future<List<OcrPage>> readImage(Uint8List bytes, String filename) async =>
      const [];
  @override
  Future<List<OcrPage>> readScannedPdf(
    Uint8List bytes,
    List<String> passwords,
  ) async => const [];
}

/// Returns canned pages; for tests.
class FakeStatementPageReader implements StatementPageReader {
  FakeStatementPageReader(this.pages);
  final List<OcrPage> pages;
  int reads = 0;
  @override
  bool get available => true;
  @override
  Future<List<OcrPage>> readImage(Uint8List bytes, String filename) async {
    reads++;
    return pages;
  }

  @override
  Future<List<OcrPage>> readScannedPdf(
    Uint8List bytes,
    List<String> passwords,
  ) async {
    reads++;
    return pages;
  }
}

/// Google ML Kit text recognition (bundled Latin model, on-device) for the
/// text, pdfrx for turning scanned PDF pages into pictures.
class MlKitStatementPageReader implements StatementPageReader {
  const MlKitStatementPageReader();

  /// Pages are drawn about 2000 pixels wide: enough for 8-point statement
  /// print, small enough to stay quick on older phones.
  static const _renderWidth = 2000;
  static const _maxPages = 12;

  @override
  bool get available => true;

  @override
  Future<List<OcrPage>> readImage(Uint8List bytes, String filename) async {
    final file = await _temp(
      p.extension(filename).isEmpty ? '.jpg' : p.extension(filename),
    );
    try {
      await file.writeAsBytes(bytes, flush: true);
      return [await _recognise(file.path)];
    } finally {
      await _delete(file);
    }
  }

  @override
  Future<List<OcrPage>> readScannedPdf(
    Uint8List bytes,
    List<String> passwords,
  ) async {
    await pdfrxFlutterInitialize();
    for (final pw in <String?>[null, ...passwords]) {
      PdfDocument? doc;
      try {
        var offered = false;
        doc = await PdfDocument.openData(
          bytes,
          passwordProvider: () {
            if (pw == null || offered) return null;
            offered = true;
            return pw;
          },
        );
        final out = <OcrPage>[];
        for (final page in doc.pages.take(_maxPages)) {
          final scale = _renderWidth / page.width;
          final w = _renderWidth;
          final h = (page.height * scale).round();
          final img = await page.render(
            fullWidth: w.toDouble(),
            fullHeight: h.toDouble(),
            width: w,
            height: h,
            backgroundColor: 0xffffffff,
          );
          if (img == null) continue;
          final file = await _temp('.png');
          try {
            final ui.Image image = await img.createImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            img.dispose();
            if (png == null) continue;
            await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
            out.add(await _recognise(file.path));
          } finally {
            await _delete(file);
          }
        }
        return out;
      } on PdfPasswordException {
        continue;
      } finally {
        await doc?.dispose();
      }
    }
    return const [];
  }

  Future<OcrPage> _recognise(String path) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(
        InputImage.fromFilePath(path),
      );
      return OcrPage([
        for (final block in result.blocks)
          for (final line in block.lines)
            OcrLine(
              line.text,
              left: line.boundingBox.left,
              top: line.boundingBox.top,
              right: line.boundingBox.right,
              bottom: line.boundingBox.bottom,
              angle: _angle(line.cornerPoints),
            ),
      ]);
    } finally {
      await recognizer.close();
    }
  }

  /// Tilt from the line's top-left and top-right corners (positive: rising).
  static double? _angle(List<math.Point<int>> c) {
    if (c.length < 2) return null;
    final dx = (c[1].x - c[0].x).toDouble();
    final dy = (c[1].y - c[0].y).toDouble();
    if (dx <= 0) return null;
    return -math.atan2(dy, dx) * 180 / math.pi;
  }

  Future<File> _temp(String ext) async {
    final dir = await getTemporaryDirectory();
    final name = 'stmt_${DateTime.now().microsecondsSinceEpoch}$ext';
    return File(p.join(dir.path, name));
  }

  Future<void> _delete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException catch (e) {
      debugPrint('Statement picture not removed: $e');
    }
  }
}
