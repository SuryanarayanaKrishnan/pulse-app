import 'package:flutter/widgets.dart';

/// The person's system text size, for layouts that change shape with it.
extension TextScale on BuildContext {
  /// How much the system text size enlarges type: 1.0 is the default size,
  /// 2.0 is Android's largest, about 3.1 is iOS's largest accessibility size.
  double get textScale => MediaQuery.textScalerOf(this).scale(1);

  /// Large accessibility text. Side-by-side layouts (label | value, three
  /// figures in a row) stack instead, so no word breaks mid-way and no amount
  /// is cut off.
  bool get largeText => textScale > 1.3;
}
