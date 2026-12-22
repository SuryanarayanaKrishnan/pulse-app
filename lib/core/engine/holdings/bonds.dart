/// Bond coupons, accrued interest and value (#546). Pure.
library;

import '../dates.dart';
import 'holding_meta.dart';

/// The holding's value on [on], or null while the engine is not built yet.
/// [gold24PerGram] values gold-linked bonds. Filled in by #546.
int? bondValueMinor(BondMeta m, CalDate on, {double? gold24PerGram}) => null;
