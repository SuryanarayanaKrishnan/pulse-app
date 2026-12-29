/// The currency Ask Pulse writes its answers in: dirhams in this build. The
/// home currency work replaces this file.
library;

/// Runs [body] with [code] as the answer's home currency.
Future<T> inAskCurrency<T>(String code, Future<T> Function() body) => body();
