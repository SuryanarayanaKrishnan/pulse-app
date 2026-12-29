import 'dart:async' show TimeoutException;
import 'dart:io' show HandshakeException, SocketException;

/// True when [e] means the phone could not reach the server: no network, a
/// timeout, a failed TLS handshake, or an HTTP client error from
/// `package:http` (which Supabase uses underneath).
///
/// Checks types and messages, never `runtimeType.toString()`: release builds
/// made with `--obfuscate` rename classes, so a type's name cannot be relied
/// on (docs/RELEASE_BUILDS.md).
bool isConnectionProblem(Object e) {
  if (e is SocketException ||
      e is TimeoutException ||
      e is HandshakeException) {
    return true;
  }
  // `package:http`'s ClientException (and its subclasses) is not a direct
  // dependency here; its toString always starts with its own name, written
  // as text in the package, so it survives obfuscation.
  return e.toString().startsWith('ClientException');
}
