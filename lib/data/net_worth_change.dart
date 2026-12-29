import '../core/utils/money.dart';
import 'models.dart';

/// The line under Total worth, on Wealth and on Home: what moved this month
/// and what was only added (#734). [tone] is 1 for up, -1 for down and 0 when
/// it is neither, so adding an account is never shown as a gain.
({String text, int tone}) netWorthChangeLine(NetWorth nw) {
  final added = nw.addedAed.round();
  final pct = nw.changePct;
  final moved = pct.abs() >= 0.05;
  final by = '${pct > 0 ? '+' : ''}${pct.toStringAsFixed(1)}%';
  final tone = !moved ? 0 : (pct > 0 ? 1 : -1);
  if (added != 0) {
    final sum = Money.fmt(added.abs().toDouble(), nw.currency, decimals: false);
    final what = added > 0
        ? '$sum added this month'
        : '$sum of debt added this month';
    return (text: moved ? '$what · the rest $by' : what, tone: tone);
  }
  if (!nw.hasEarlier) {
    return (text: 'Nothing to compare with yet', tone: 0);
  }
  if (moved) return (text: '$by this month', tone: tone);
  // From nothing to something has no percentage.
  if (nw.changeAed.abs() >= 1) {
    final up = nw.changeAed > 0;
    return (
      text:
          '${up ? '+' : '-'}'
          '${Money.fmt(nw.changeAed.abs(), nw.currency, decimals: false)} this month',
      tone: up ? 1 : -1,
    );
  }
  return (text: 'No change this month', tone: 0);
}
