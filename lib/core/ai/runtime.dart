import 'local_model.dart';
import 'model_catalog.dart';

/// Installing and removing model files, plus choosing which one answers.
/// Pure Dart so the app and tests never touch the native plugin directly.
abstract class ModelRuntime implements LocalModel {
  Future<bool> isInstalled(AiModelOption m);
  Future<void> install(AiModelOption m, void Function(int percent) onProgress);
  Future<void> uninstall(AiModelOption m);

  /// The installed model [generate] should use. Null: none, not ready.
  void use(AiModelOption? m);

  /// Why the model last failed to load or answer, in plain text. Null when
  /// it has not failed since the last [retry].
  String? get lastError;

  /// Forgets a failure so the next call loads the model again.
  void retry();
}

/// A runtime that does nothing, used on web and in tests.
class NoRuntime implements ModelRuntime {
  const NoRuntime();
  @override
  Future<bool> get isReady async => false;
  @override
  Future<String> generate(String prompt, {int maxTokens = 256}) =>
      Future.error(StateError('no model runtime'));
  @override
  Future<bool> isInstalled(AiModelOption m) async => false;
  @override
  Future<void> install(AiModelOption m, void Function(int) onProgress) =>
      Future.error(StateError('no model runtime'));
  @override
  Future<void> uninstall(AiModelOption m) async {}
  @override
  void use(AiModelOption? m) {}
  @override
  String? get lastError => null;
  @override
  void retry() {}
}
