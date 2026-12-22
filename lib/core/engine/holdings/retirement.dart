/// Retirement and small-savings balances: PPF, EPF, NPS, SSY, gratuity
/// (#547, #548). Pure.
library;

import '../dates.dart';
import 'holding_meta.dart';

/// The account's value on [on], or null while the engine is not built yet.
/// Filled in by #547 and #548.
int? retirementValueMinor(RetirementMeta m, CalDate on) => null;
