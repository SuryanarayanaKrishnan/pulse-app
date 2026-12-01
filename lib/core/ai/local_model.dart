/// The seam between Pulse and whatever small language model runs on the phone.
///
/// Everything above this interface (SMS fallback parsing, the assistant's tool
/// layer) is plain Dart and is tested with [FakeLocalModel]. The real engine
/// (a downloaded model run by a native runtime) implements [LocalModel] and is
/// wired in separately, so a model problem can never break the rules parser.
library;

/// A text-in, text-out model that runs entirely on this phone.
abstract class LocalModel {
  /// True when a model file is downloaded and the runtime can load it. Callers
  /// must check this first and fall back to doing nothing when false.
  Future<bool> get isReady;

  /// Completes [prompt]. Implementations should stop at [maxTokens] and use
  /// low temperature; callers treat the result as untrusted text.
  Future<String> generate(String prompt, {int maxTokens = 256});
}

/// A scripted model for tests: returns queued answers in order.
class FakeLocalModel implements LocalModel {
  FakeLocalModel([Iterable<String> answers = const []])
    : _answers = List.of(answers);

  final List<String> _answers;
  final prompts = <String>[];
  bool ready = true;

  void queue(String answer) => _answers.add(answer);

  @override
  Future<bool> get isReady async => ready;

  @override
  Future<String> generate(String prompt, {int maxTokens = 256}) async {
    prompts.add(prompt);
    if (_answers.isEmpty) throw StateError('FakeLocalModel: no answer queued');
    return _answers.removeAt(0);
  }
}
