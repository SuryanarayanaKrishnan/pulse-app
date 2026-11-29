import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/capture_health.dart';
import 'package:pulse/data/models.dart';

final _now = DateTime(2026, 11, 29, 12);

Transaction _tx(int daysAgo, TxSource source, {int i = 0}) => Transaction(
  id: '$source-$daysAgo-$i',
  merchant: 'Shop',
  amount: 20,
  category: const SpendCategory('groceries', 'Groceries'),
  date: DateTime(2026, 11, 29).subtract(Duration(days: daysAgo)),
  source: source,
  cardId: 'c1',
  accountLabel: 'ENBD',
);

List<Transaction> _every(int gap, int count, TxSource s, {int start = 0}) => [
  for (var i = 0; i < count; i++) _tx(start + i * gap, s, i: i),
];

CaptureHealth _eval(List<Transaction> t) =>
    evaluateCaptureHealth(txs: t, now: _now, issuer: 'ENBD');

void main() {
  test('a path that keeps delivering is healthy', () {
    final h = _eval(_every(2, 8, TxSource.sms, start: 1));
    expect(h.level, CaptureHealthLevel.healthy);
    expect(h.source, TxSource.sms);
    expect(h.silentDays, 1);
  });

  test('a daily SMS path silent for 9 days warns with the fix hint', () {
    final h = _eval(_every(1, 10, TxSource.sms, start: 9));
    expect(h.level, CaptureHealthLevel.attention);
    expect(h.silentDays, 9);
    expect(h.hint, 'No SMS from ENBD in 9 days, is forwarding still on?');
  });

  test('a card used once a month raises no false alarm', () {
    final h = _eval(_every(30, 3, TxSource.sms, start: 20));
    expect(h.level, CaptureHealthLevel.learning);
    expect(h.hint, isNull);
  });

  test('a slow path is judged by its own rhythm, not a fixed week', () {
    // Every 10 days, five arrivals; 25 quiet days is under 4 gaps (40).
    expect(
      _eval(_every(10, 5, TxSource.sms, start: 25)).level,
      CaptureHealthLevel.healthy,
    );
    // 45 quiet days is past 4 gaps.
    expect(
      _eval(_every(10, 5, TxSource.sms, start: 45)).level,
      CaptureHealthLevel.attention,
    );
  });

  test('never warns before a week of silence', () {
    final h = _eval(_every(1, 10, TxSource.sms, start: 5));
    expect(h.level, CaptureHealthLevel.healthy);
  });

  test('manual and statement lines are not capture paths', () {
    final h = _eval([
      ..._every(1, 10, TxSource.manual, start: 20),
      ..._every(1, 10, TxSource.statement, start: 20),
    ]);
    expect(h.level, CaptureHealthLevel.learning);
  });

  test('no transactions means learning', () {
    expect(_eval(const []).level, CaptureHealthLevel.learning);
  });

  test('warns about the quiet path even when another path is fine', () {
    final h = _eval([
      ..._every(1, 10, TxSource.sms, start: 12),
      ..._every(2, 8, TxSource.applePayShortcut, start: 0),
    ]);
    expect(h.level, CaptureHealthLevel.attention);
    expect(h.source, TxSource.sms);
  });

  test('iPhone Shortcut hint names the automation', () {
    final h = _eval(_every(1, 10, TxSource.applePayShortcut, start: 9));
    expect(h.hint, contains('Shortcut automation'));
  });

  test('future-dated rows are ignored', () {
    final h = _eval([
      ..._every(1, 10, TxSource.sms, start: 9),
      _tx(-3, TxSource.sms, i: 99),
    ]);
    expect(h.level, CaptureHealthLevel.attention);
  });
}
