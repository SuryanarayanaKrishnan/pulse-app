/// The only file that talks to the native model runtime (`flutter_edge_ai`
/// with its MediaPipe engine). Everything else sees [ModelRuntime], so a plugin problem is contained here: every call is
/// wrapped, a failure means "not ready" and the app carries on with rules.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_mediapipe/flutter_edge_ai_mediapipe.dart';

import '../model_catalog.dart';
import '../runtime.dart';

class EdgeEngine implements ModelRuntime {
  EdgeEngine({this.maxContextTokens = 1280});

  /// Context window. The .task files above are built for 1280.
  final int maxContextTokens;

  /// Which installed model [generate] should use. Null: not ready.
  AiModelOption? active;

  @override
  void use(AiModelOption? m) {
    if (m?.id != active?.id) _failed = false;
    active = m;
  }

  static Future<void>? _init;
  InferenceModel? _model;
  AiModelOption? _loaded;
  bool _failed = false;

  Future<void> _ensureInit() =>
      _init ??= FlutterEdgeAi.initialize(inferenceEngines: [MediaPipeEngine()]);

  @override
  Future<bool> isInstalled(AiModelOption m) async {
    try {
      await _ensureInit();
      return await FlutterEdgeAi.isModelInstalled(m.filename);
    } on Object catch (e) {
      debugPrint('AI isInstalled failed: $e');
      return false;
    }
  }

  @override
  Future<void> install(
    AiModelOption m,
    void Function(int percent) onProgress,
  ) async {
    await _ensureInit();
    await FlutterEdgeAi.installModel(
      modelType: ModelType.qwen,
      fileType: ModelFileType.task,
    ).fromNetwork(m.url).withProgress(onProgress).install();
    _failed = false;
  }

  @override
  Future<void> uninstall(AiModelOption m) async {
    await close();
    try {
      await _ensureInit();
      await FlutterEdgeAi.uninstallModel(m.filename);
    } on Object catch (e) {
      debugPrint('AI uninstall failed: $e');
    }
  }

  /// Frees the model's memory. Safe to call any time.
  Future<void> close() async {
    final m = _model;
    _model = null;
    _loaded = null;
    try {
      await m?.close();
    } on Object catch (e) {
      debugPrint('AI close failed: $e');
    }
  }

  Future<InferenceModel?> _load() async {
    final want = active;
    if (want == null || _failed) return null;
    if (_model != null && _loaded?.id == want.id) return _model;
    await close();
    try {
      await _ensureInit();
      if (!await FlutterEdgeAi.isModelInstalled(want.filename)) return null;
      _model = await FlutterEdgeAi.getActiveModel(
        maxTokens: maxContextTokens,
        preferredBackend: PreferredBackend.cpu,
      );
      _loaded = want;
      return _model;
    } on Object catch (e) {
      // One failed load disables the engine until the app restarts or the
      // person reinstalls; it never retries in a loop.
      debugPrint('AI load failed: $e');
      _failed = true;
      return null;
    }
  }

  @override
  Future<bool> get isReady async =>
      active != null && !_failed && await _load() != null;

  @override
  Future<String> generate(String prompt, {int maxTokens = 256}) async {
    final model = await _load();
    if (model == null) throw StateError('model not ready');
    final session = await model.openSession(
      temperature: 0.1,
      topK: 20,
      randomSeed: 7,
    );
    try {
      await session.addQueryChunk(Message(text: prompt, isUser: true));
      final out = StringBuffer();
      var n = 0;
      await for (final chunk in session.getResponseAsync().timeout(
        const Duration(seconds: 90),
      )) {
        out.write(chunk);
        // MediaPipe has no output cap; stop after about maxTokens pieces.
        if (++n >= maxTokens) {
          await session.stopGeneration();
          break;
        }
      }
      return out.toString();
    } on Object {
      _failed = true;
      rethrow;
    } finally {
      try {
        await session.close();
      } on Object catch (e) {
        debugPrint('AI session close failed: $e');
      }
    }
  }
}
