import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/features/auth/sign_in_screen.dart';

void main() {
  test('a sign-in request that times out says to check the connection', () {
    final text = signInErrorText(TimeoutException('no answer'));
    expect(text, contains('connection'));
    expect(text, isNot(contains('TimeoutException')));
  });
}
