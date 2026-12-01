import 'local_model.dart';

/// Wraps a [LocalModel] so every use asks the off switch first. When the AI is
/// off (or the phone cannot run it) the model reports "not ready" and the app
/// falls back to rules only, with no other code having to know.
class GatedLocalModel implements LocalModel {
  GatedLocalModel(this._inner, this._allowed);

  final LocalModel _inner;

  /// Evaluated on every call so flipping the switch takes effect at once.
  final Future<bool> Function() _allowed;

  @override
  Future<bool> get isReady async => await _allowed() && await _inner.isReady;

  @override
  Future<String> generate(String prompt, {int maxTokens = 256}) async {
    if (!await _allowed()) throw StateError('AI is switched off');
    return _inner.generate(prompt, maxTokens: maxTokens);
  }
}
