/// Fixed deposit interest and maturity (#545). Pure.
library;

import '../dates.dart';
import 'holding_meta.dart';

/// The deposit's value on [on] (principal plus interest earned and kept), or
/// null while the engine is not built yet. Filled in by #545.
int? depositValueMinor(DepositMeta m, CalDate on) => null;
