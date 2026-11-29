import 'package:pulse/core/privacy/app_lock.dart';

class FakeAuth implements AppLockAuthenticator {
  FakeAuth({this.supported = true, this.accept = true});
  bool supported;
  bool accept;
  int prompts = 0;
  @override
  Future<bool> isSupported() async => supported;
  @override
  Future<bool> authenticate(String reason) async {
    prompts++;
    return accept;
  }
}
