import '../core/engine/sms_parser.dart';
import '../core/engine/types.dart';

/// What Pulse understood from one bank text, shown back before the bank is
/// added so the person can see it reads correctly.
class SampleReading {
  const SampleReading({
    required this.amountMinor,
    required this.currency,
    required this.direction,
    this.merchant,
    this.last4,
  });
  final int amountMinor;
  final String currency;
  final Direction direction;
  final String? merchant;
  final String? last4;

  String get amount => '$currency ${(amountMinor / 100).toStringAsFixed(2)}';
  bool get isIncome => direction == Direction.credit;
}

/// Reads one bank text. Null when it is a one-time code, or does not read
/// like a payment.
SampleReading? readBankSample(String sender, String body) {
  final text = body.trim();
  if (text.isEmpty || isOtpMessage(text)) return null;
  final p = defaultParserRegistry.parse(
    text,
  ); // the sender is the one being added
  if (p == null) return null;
  final m = p.merchantRaw?.trim();
  return SampleReading(
    amountMinor: p.amountMinor,
    currency: p.currency,
    direction: p.direction,
    merchant: (m == null || m.isEmpty) ? null : m,
    last4: p.last4,
  );
}
