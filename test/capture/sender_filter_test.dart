import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/capture_config.dart';
import 'package:pulse/core/engine/institutions.dart';

/// Dart mirror of CaptureConfig.isBankSender in the Android layer
/// (android/.../capture/CaptureConfig.kt). Keep the two in step.
bool isBankSender(String? address, List<String> senders) {
  if (address == null || address.trim().isEmpty) return false;
  final parts = address
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((p) => p.isNotEmpty)
      .map((p) => p.toLowerCase())
      .toList();
  if (parts.isEmpty || parts.every((p) => RegExp(r'^\d+$').hasMatch(p))) {
    return false;
  }
  final joined = parts.join();
  return senders.any((raw) {
    final token = raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    if (token.isEmpty) return false;
    return token.length <= 4
        ? token == joined || parts.contains(token)
        : joined.contains(token);
  });
}

void main() {
  // What the app pushes to the phone's SMS receiver.
  final pushed = [
    ...CaptureConfig.defaultBankSenderIds,
    ...institutions.allSmsSenders,
  ];

  test('every sender ID the parser understands passes the phone filter', () {
    for (final inst in institutions.all) {
      for (final s in inst.smsSenders) {
        for (final address in [s, 'AD-$s', s.toUpperCase()]) {
          expect(
            isBankSender(address, pushed),
            isTrue,
            reason: '${inst.key}: $address would be dropped before parsing',
          );
        }
      }
    }
  });

  test('before the fix these real-looking senders were dropped', () {
    final old = CaptureConfig.defaultBankSenderIds;
    expect(isBankSender('EmiratesIslamic', old), isFalse);
    expect(isBankSender('BankFAB', old), isFalse);
    expect(isBankSender('EmiratesIslamic', pushed), isTrue);
    expect(isBankSender('BankFAB', pushed), isTrue);
  });

  test('telcos, shops and phone numbers never pass', () {
    for (final a in [
      'Etisalat',
      'du',
      'NOON',
      'Careem',
      '+971501234567',
      '971501234567',
    ]) {
      expect(isBankSender(a, pushed), isFalse, reason: a);
    }
  });
}
