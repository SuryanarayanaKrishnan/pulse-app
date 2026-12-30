import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/mail_trigger.dart';

/// #754: the phone's "an email just arrived" always gets an answer, so the
/// iPhone action never waits on an app that cannot check.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const trigger = MailTriggerPlatform();

  Future<Object?> signal([String method = 'check']) async {
    Object? answer;
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          mailTriggerChannel.name,
          mailTriggerChannel.codec.encodeMethodCall(MethodCall(method)),
          (data) => answer = mailTriggerChannel.codec.decodeEnvelope(data!),
        );
    return answer;
  }

  test('while Pulse is starting the answer is false, at once', () async {
    trigger.start();
    expect(await signal(), isFalse);
  });

  test('once Pulse is up it checks, then answers true', () async {
    var checks = 0;
    Future<void> check() async => checks++;
    trigger.start();
    trigger.listen(check);
    expect(await signal(), isTrue);
    expect(checks, 1);
    expect(await signal('other'), isNull);
    expect(checks, 1);
    trigger.stop(check);
    expect(await signal(), isFalse);
    expect(checks, 1);
  });

  test('an old app going away does not silence the new one', () async {
    Future<void> old() async {}
    Future<void> now() async {}
    trigger
      ..listen(old)
      ..listen(now)
      ..stop(old);
    expect(await signal(), isTrue);
    trigger.stop(now);
  });
}
