import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../capture/shortcut_links.dart' show urlOpenerProvider;

/// Links every subscription screen must carry (#652, #656).
///
/// The privacy policy and terms come from the build:
/// `--dart-define=PULSE_PRIVACY_URL=https://...` and
/// `--dart-define=PULSE_TERMS_URL=https://...`. Until the owner approves the
/// pages they are empty: the rows are hidden, and a debug build shows a
/// "Links not set" warning so a store build is never made without them.
class BillingLinks {
  const BillingLinks({this.privacy = '', this.terms = ''});

  /// The links compiled into this build.
  const BillingLinks.fromEnvironment()
    : privacy = const String.fromEnvironment('PULSE_PRIVACY_URL'),
      terms = const String.fromEnvironment('PULSE_TERMS_URL');

  final String privacy;
  final String terms;

  /// Only an absolute https address counts; anything else hides the row.
  Uri? get privacyUri => _https(privacy);
  Uri? get termsUri => _https(terms);

  /// True when either link is missing (the debug warning shows).
  bool get incomplete => privacyUri == null || termsUri == null;

  static Uri? _https(String raw) {
    final u = Uri.tryParse(raw.trim());
    if (u == null || u.scheme != 'https' || u.host.isEmpty) return null;
    return u;
  }
}

/// Tests override this; the app reads the links compiled into the build.
final billingLinksProvider = Provider<BillingLinks>(
  (ref) => const BillingLinks.fromEnvironment(),
);

/// The App Store's own subscriptions page for this Apple ID.
final appleManageSubscriptionsUri = Uri.parse(
  'https://apps.apple.com/account/subscriptions',
);

/// The store page where the person manages, cancels or fixes payment for
/// Plus. On Google Play it opens Plus itself when the package and product
/// are known, otherwise the account's subscription list.
Uri manageSubscriptionUri({
  required TargetPlatform platform,
  String? packageName,
  String? productId,
}) {
  if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
    return appleManageSubscriptionsUri;
  }
  final pkg = packageName?.trim() ?? '';
  final sku = productId?.trim() ?? '';
  return Uri.https(
    'play.google.com',
    '/store/account/subscriptions',
    pkg.isNotEmpty && sku.isNotEmpty ? {'package': pkg, 'sku': sku} : null,
  );
}

/// This app's package name (Android application id), for the Play link.
/// Null when it can't be read; the link then opens the subscription list.
final appPackageNameProvider = FutureProvider<String?>((ref) async {
  try {
    final p = await PackageInfo.fromPlatform();
    return p.packageName.isEmpty ? null : p.packageName;
  } catch (_) {
    return null;
  }
});

/// Opens a link outside the app (the store, the privacy policy) in the
/// browser or the store app. Returns false when nothing could open it.
/// Goes through the app's one link opener, which the privacy screen's
/// "Links you open" flow already lists. Tests override this.
typedef BillingLinkOpener = Future<bool> Function(Uri uri);

final billingLinkOpenerProvider = Provider<BillingLinkOpener>((ref) {
  final open = ref.watch(urlOpenerProvider);
  return (uri) async {
    try {
      return await open(uri);
    } catch (_) {
      return false;
    }
  };
});
