/// Car and vehicle value over time (#544). Pure.
library;

import '../dates.dart';
import 'holding_meta.dart';

/// The car's value on [on] in minor units, or null while the model is not
/// built yet (the caller then shows the typed value). Filled in by #544.
int? vehicleValueMinor(VehicleMeta m, CalDate on) => null;
