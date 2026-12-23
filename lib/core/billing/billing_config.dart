import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which billing this build uses (#648, #649).
///
/// [mock] is the friends-and-family beta: a test checkout that stores a flag
/// on the phone and charges nothing. It is the default, so every build made
/// without the define behaves exactly as before real billing existed.
///
/// [store] sells Plus through the App Store and Google Play. Only a build
/// made with `--dart-define=PULSE_BILLING=store` gets it; it can't be
/// switched on at run time in a release build.
enum BillingMode { mock, store }

const _compiled = String.fromEnvironment('PULSE_BILLING');

/// The mode compiled into this build. Anything but `store` means [mock].
BillingMode get compiledBillingMode => _compiled.trim().toLowerCase() == 'store'
    ? BillingMode.store
    : BillingMode.mock;

/// Tests override this; the app always reads [compiledBillingMode].
final billingModeProvider = Provider<BillingMode>((ref) => compiledBillingMode);
