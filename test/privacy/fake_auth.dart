import 'package:pulse/core/privacy/app_lock.dart';

class FakeAuth implements AppLockAuthenticator {
  FakeAuth({this.supported = true, this.accept = true});
  bool supported;
  bool accept;
  String? failWith;
  int prompts = 0;
  @override
  String? lastError;
  @override
  Future<bool> isSupported() async => supported;
  @override
  Future<bool> authenticate(String reason) async {
    prompts++;
    if (!accept && failWith != null) lastError = failWith;
    return accept;
  }
}
