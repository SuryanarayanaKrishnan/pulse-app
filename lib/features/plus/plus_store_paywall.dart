import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/billing/billing_contracts.dart';
import '../../core/billing/billing_links.dart';
import '../../core/billing/products.dart';
import '../../core/entitlement/entitlement.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../coach/coach.dart';
import 'plus_screens.dart' show plusAlwaysFree, plusPerks;

// ---------------------------------------------------------------------------
// Words and sums the store paywall shows. Public so tests (and Settings) use
// the same ones.

/// "App Store" on Apple devices, "Google Play" everywhere else.
String storeName(TargetPlatform platform) =>
    platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
    ? 'App Store'
    : 'Google Play';

/// [amount] in [currencyCode], formatted by intl from the store's currency.
///
/// Uses `NumberFormat.simpleCurrency`, except where that symbol is a word
/// ("dh" for AED, "Riyal" for SAR) or the store's own label leads with the
/// code ("AED 149.00"): then it is written the store's way, "AED 12.42", so
/// the two lines on one tile read alike.
String formatStoreAmount(double amount, String currencyCode, {String? like}) {
  final code = currencyCode.trim().toUpperCase();
  final simple = NumberFormat.simpleCurrency(name: code);
  final wordy = RegExp('[A-Za-z]').hasMatch(simple.currencySymbol);
  final codeFirst = like != null && like.trimLeft().startsWith(code);
  if (wordy || codeFirst) {
    return NumberFormat.currency(
      name: code,
      symbol: '$code ',
      decimalDigits: simple.decimalDigits,
    ).format(amount);
  }
  return simple.format(amount);
}

/// What a yearly offer works out to each month, from the store's own price:
/// "AED 12.42". Null when the store gave no number or currency.
String? perMonthLabel(PlusOffer yearly) {
  final raw = yearly.rawPrice;
  final code = yearly.currencyCode;
  if (raw == null || raw <= 0 || code == null || code.trim().isEmpty) {
    return null;
  }
  return formatStoreAmount(raw / 12, code, like: yearly.priceLabel);
}

/// The real saving of yearly over twelve months of monthly, in whole
/// percent rounded down so it never claims more than it is. Null unless both
/// store prices exist in the same currency and yearly is at least 1% less.
int? yearlySavingPercent(PlusOffer yearly, PlusOffer monthly) {
  final y = yearly.rawPrice;
  final m = monthly.rawPrice;
  final yc = yearly.currencyCode?.trim().toUpperCase();
  final mc = monthly.currencyCode?.trim().toUpperCase();
  if (y == null || m == null || y <= 0 || m <= 0) return null;
  if (yc == null || yc.isEmpty || yc != mc) return null;
  final pct = ((1 - y / (m * 12)) * 100).floor();
  return pct >= 1 ? pct : null;
}

/// Store offers in paywall order: yearly, monthly, then anything else as the
/// store gave it.
List<PlusOffer> orderedStoreOffers(List<PlusOffer> offers) => [
  for (final id in PlusProducts.ordered) ...offers.where((o) => o.id == id),
  ...offers.where((o) => !PlusProducts.ordered.contains(o.id)),
];

/// One line for Settings > Plan in a store build: "Plus · renews 3 Jan",
/// "Plus · ends 3 Jan" or "Free".
String plusStatusLine(Entitlement e) {
  if (!e.isPlus) return 'Free';
  if (e.inGracePeriod) return 'Plus · payment problem';
  final lead = e.inTrial ? 'Plus trial' : 'Plus';
  final d = e.expiresAt;
  if (d == null) return lead;
  final day = DateFormat('d MMM').format(d.toLocal());
  return '$lead · ${e.willRenew ? 'renews' : 'ends'} $day';
}

String _longDate(DateTime d) => DateFormat('d MMM yyyy').format(d.toLocal());

// ---------------------------------------------------------------------------

enum _Buy { idle, buying, pending, failed }

/// The paywall in a store build (#652): the store's own prices, the purchase
/// in place, and the lines Apple and Google require on any subscription
/// screen (auto-renew terms, Restore purchases, Manage subscription, privacy
/// policy and terms). The beta keeps `PlusPaywallScreen` and its test
/// checkout.
class PlusStorePaywall extends ConsumerStatefulWidget {
  const PlusStorePaywall({super.key, this.feature});
  final String? feature;

  static const pendingText =
      'Waiting for approval. Plus turns on as soon as it goes through.';
  static const graceText =
      "There's a problem with your payment. Plus stays on while the store retries.";
  static const restoredText = 'Plus restored';
  static const nothingToRestoreText = 'Nothing to restore on this account';
  static const failedFallback =
      "That didn't go through. Try again in a moment.";

  static String offersErrorText(TargetPlatform p) =>
      "Couldn't reach ${p == TargetPlatform.iOS || p == TargetPlatform.macOS ? 'the App Store' : 'Google Play'}. Try again.";

  static String offersEmptyText(TargetPlatform p) =>
      "Plus isn't available from ${p == TargetPlatform.iOS || p == TargetPlatform.macOS ? 'the App Store' : 'Google Play'} right now. Try again later.";

  static String renewalText(TargetPlatform p) =>
      'Renews automatically at the price shown until you cancel in your '
      '${storeName(p)} settings at least 24 hours before it renews.';

  @override
  ConsumerState<PlusStorePaywall> createState() => _PlusStorePaywallState();
}

class _PlusStorePaywallState extends ConsumerState<PlusStorePaywall> {
  String? _selectedId;
  _Buy _buy = _Buy.idle;
  String? _error;
  bool _restoring = false;

  /// What the last Restore found (shown until the next action).
  String? _restoreNote;
  bool _restoreFound = false;

  bool get _busy => _buy == _Buy.buying || _restoring;

  PlusOffer? _selected(List<PlusOffer> offers) {
    if (offers.isEmpty) return null;
    for (final id in [?_selectedId, PlusProducts.yearly]) {
      for (final o in offers) {
        if (o.id == id) return o;
      }
    }
    return offers.first;
  }

  Future<void> _purchase(PlusOffer offer) async {
    if (_busy) return; // one purchase at a time, however fast the taps
    setState(() {
      _buy = _Buy.buying;
      _error = null;
      _restoreNote = null;
    });
    try {
      await ref.read(entitlementProvider.notifier).purchase(offer);
      // Plus shows itself: the screen watches the plan.
      if (mounted) setState(() => _buy = _Buy.idle);
    } on PurchaseCancelled {
      if (mounted) setState(() => _buy = _Buy.idle);
    } on PurchasePending {
      if (mounted) setState(() => _buy = _Buy.pending);
    } on PurchaseFailed catch (e) {
      if (mounted) {
        setState(() {
          _buy = _Buy.failed;
          _error = e.message.trim().isEmpty
              ? PlusStorePaywall.failedFallback
              : e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _buy = _Buy.failed;
          _error = PlusStorePaywall.failedFallback;
        });
      }
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    final platform = Theme.of(context).platform;
    setState(() {
      _restoring = true;
      _restoreNote = null;
      _error = null;
      if (_buy == _Buy.failed) _buy = _Buy.idle;
    });
    String note;
    var found = false;
    try {
      await ref.read(entitlementProvider.notifier).restore();
      found = ref.read(entitlementProvider).isPlus;
      note = found
          ? PlusStorePaywall.restoredText
          : PlusStorePaywall.nothingToRestoreText;
    } catch (_) {
      note = PlusStorePaywall.offersErrorText(platform);
    }
    if (!mounted) return;
    setState(() {
      _restoring = false;
      _restoreNote = note;
      _restoreFound = found;
    });
  }

  Future<void> _open(Uri uri) async {
    final platform = Theme.of(context).platform;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await ref.read(billingLinkOpenerProvider)(uri);
    if (!ok && mounted) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            uri.host.contains('apple.com') || uri.host.contains('google.com')
                ? "Couldn't open ${storeName(platform)}. Open it and go to Subscriptions."
                : "Couldn't open the link.",
          ),
        ),
      );
    }
  }

  Future<void> _manage(Entitlement e) async {
    final platform = Theme.of(context).platform;
    String? pkg;
    if (platform != TargetPlatform.iOS && platform != TargetPlatform.macOS) {
      pkg = await ref.read(appPackageNameProvider.future);
    }
    if (!mounted) return;
    await _open(
      manageSubscriptionUri(
        platform: platform,
        packageName: pkg,
        productId: e.offerId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final e = ref.watch(entitlementProvider);
    final platform = Theme.of(context).platform;
    final offersAsync = e.isPlus ? null : ref.watch(plusOffersProvider);
    final offers = orderedStoreOffers(offersAsync?.value ?? const []);
    final selected = offersAsync?.hasValue == true ? _selected(offers) : null;

    return CoachHost(
      screen: CoachScreen.plus,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close',
            onPressed: () => context.pop(),
          ),
        ),
        body: ListView(
          key: const Key('store_paywall'),
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.xxxl,
          ),
          children: [
            _Pitch(isPlus: e.isPlus, feature: widget.feature),
            if (e.isPlus) ...[
              const SizedBox(height: Space.xl),
              if (_restoreNote != null && _restoreFound) ...[
                _Notice(
                  key: const Key('store_restore_note'),
                  icon: Icons.check_circle_outline_rounded,
                  tone: c.positive,
                  text: _restoreNote!,
                ),
                const SizedBox(height: Space.md),
              ],
              _PlanDetails(e, onUpdatePayment: () => _manage(e)),
            ],
            const SizedBox(height: Space.xl),
            Text('Plus adds', style: context.tt.titleMedium),
            const SizedBox(height: Space.sm),
            CoachTarget(
              id: 'perks',
              child: RowGroup(
                indent: ListRow.leadingInset,
                children: [
                  for (final p in plusPerks)
                    ListRow(
                      leading: IconWell(p.$1, color: c.calm),
                      title: p.$2,
                      subtitle: p.$3,
                      subtitleMaxLines: null,
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.xl),
            Text(
              'Free for everyone, always',
              key: const Key('plus_always_free'),
              style: context.tt.titleMedium,
            ),
            const SizedBox(height: Space.sm),
            for (final f in plusAlwaysFree)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: c.positive),
                    const SizedBox(width: Space.sm),
                    Expanded(child: Text(f, style: context.tt.bodyMedium)),
                  ],
                ),
              ),
            if (!e.isPlus) ...[
              const SizedBox(height: Space.xl),
              Text('Choose a plan', style: context.tt.titleMedium),
              const SizedBox(height: Space.sm),
              if (offersAsync == null || offersAsync.isLoading)
                _OffersLoading(store: storeName(platform))
              else if (offersAsync.hasError)
                _OffersProblem(
                  key: const Key('store_offers_error'),
                  text: PlusStorePaywall.offersErrorText(platform),
                  onRetry: () => ref.invalidate(plusOffersProvider),
                )
              else if (offers.isEmpty)
                _OffersProblem(
                  key: const Key('store_offers_empty'),
                  text: PlusStorePaywall.offersEmptyText(platform),
                  onRetry: () => ref.invalidate(plusOffersProvider),
                )
              else
                for (final o in offers) ...[
                  _StoreOfferTile(
                    o,
                    all: offers,
                    selected: o.id == selected?.id,
                    onTap: _busy
                        ? null
                        : () => setState(() => _selectedId = o.id),
                  ),
                  const SizedBox(height: Space.sm),
                ],
              const SizedBox(height: Space.md),
              Center(
                child: TextAction(
                  _restoring ? 'Restoring…' : 'Restore purchases',
                  key: const Key('store_restore'),
                  onTap: _busy ? null : _restore,
                ),
              ),
              if (_restoreNote != null && !_restoreFound)
                Text(
                  _restoreNote!,
                  key: const Key('store_restore_note'),
                  textAlign: TextAlign.center,
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
            ],
            const SizedBox(height: Space.md),
            _LegalLinks(onOpen: _open),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              Space.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: e.isPlus
                  ? [
                      PrimaryButton(
                        key: const Key('store_manage'),
                        label: 'Manage subscription',
                        secondary: true,
                        onPressed: () => _manage(e),
                      ),
                      const SizedBox(height: Space.sm),
                      PrimaryButton(
                        label: 'Done',
                        onPressed: () => context.pop(),
                      ),
                    ]
                  : [
                      if (_buy == _Buy.pending) ...[
                        _Notice(
                          key: const Key('store_pending'),
                          icon: Icons.hourglass_empty_rounded,
                          tone: c.calm,
                          text: PlusStorePaywall.pendingText,
                        ),
                        const SizedBox(height: Space.sm),
                      ],
                      if (_buy == _Buy.failed && _error != null) ...[
                        _Notice(
                          key: const Key('store_failed'),
                          icon: Icons.error_outline_rounded,
                          tone: c.negative,
                          text: _error!,
                        ),
                        const SizedBox(height: Space.sm),
                      ],
                      PrimaryButton(
                        key: const Key('store_continue'),
                        label: _buy == _Buy.failed ? 'Try again' : 'Continue',
                        loading: _buy == _Buy.buying,
                        onPressed: selected == null || _busy
                            ? null
                            : () => _purchase(selected),
                      ),
                      const SizedBox(height: Space.sm),
                      Text(
                        PlusStorePaywall.renewalText(platform),
                        key: const Key('store_renewal_terms'),
                        textAlign: TextAlign.center,
                        style: context.tt.bodySmall!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The header: what Plus is, and that the basics stay free. Same words as
/// the beta paywall.
class _Pitch extends StatelessWidget {
  const _Pitch({required this.isPlus, this.feature});
  final bool isPlus;
  final String? feature;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final from = PlusFeature.values.where((f) => f.name == feature).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PULSE PLUS',
          style: context.tt.labelMedium!.copyWith(
            color: c.accent,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.9,
          ),
        ),
        const SizedBox(height: Space.sm),
        Semantics(
          header: true,
          child: Text(
            isPlus ? 'You have Plus' : 'The detail that saves you money',
            style: context.tt.headlineMedium,
          ),
        ),
        const SizedBox(height: Space.sm),
        Text(
          from == null
              ? 'Budgeting, card tracking and the everyday card advice stay free.'
              : '${from.label} is part of Plus. Budgeting, card tracking and everyday card advice stay free.',
          style: context.tt.bodyLarge!.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

/// Plan, renewal or end date, trial and payment problems, for a person who
/// has Plus from the store.
class _PlanDetails extends StatelessWidget {
  const _PlanDetails(this.e, {required this.onUpdatePayment});
  final Entitlement e;
  final VoidCallback onUpdatePayment;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final end = e.expiresAt;
    final offerId = e.offerId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (e.inGracePeriod) ...[
          _Notice(
            key: const Key('store_grace'),
            icon: Icons.warning_amber_rounded,
            tone: c.warning,
            text: PlusStorePaywall.graceText,
            action: OutlineAction(
              'Update payment',
              key: const Key('store_update_payment'),
              onTap: onUpdatePayment,
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        RowGroup(
          key: const Key('store_plan'),
          children: [
            if (offerId != null)
              ListRow(
                title: 'Plan',
                stackTrailingOnLargeText: true,
                trailing: Text(
                  PlusProducts.title(offerId),
                  style: context.tt.bodyMedium,
                ),
              ),
            if (e.inTrial)
              ListRow(
                key: const Key('store_trial'),
                title: 'Free trial',
                subtitleMaxLines: null,
                subtitle: end == null
                    ? 'You are on the free trial.'
                    : e.willRenew
                    ? 'Free until ${_longDate(end)}. The first payment is '
                          'taken then, at the price you chose.'
                    : 'Free until ${_longDate(end)}. It won\'t renew, so '
                          'nothing is charged.',
              ),
            if (end != null)
              ListRow(
                key: const Key('store_renewal'),
                title: e.willRenew ? 'Renews on' : 'Ends on',
                stackTrailingOnLargeText: true,
                trailing: Text(_longDate(end), style: context.tt.bodyMedium),
              ),
            if (end != null && !e.willRenew && !e.inTrial)
              ListRow(
                key: const Key('store_cancelled'),
                title: 'Plus stays on until then',
                subtitle:
                    'It won\'t renew. You can turn renewal back on in '
                    'Manage subscription.',
                subtitleMaxLines: null,
              ),
          ],
        ),
      ],
    );
  }
}

/// A calm note in a tinted box. Text is the primary ink on a light tint of
/// [tone] over the page, so it keeps AA contrast in light and dark.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.tone,
    required this.text,
    this.action,
  });
  final IconData icon;
  final Color tone;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.sm,
        ),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: c.isDark ? 0.18 : 0.12),
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: ExcludeSemantics(
                    child: Icon(icon, size: 18, color: tone),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    text,
                    style: context.tt.bodySmall!.copyWith(color: c.textPrimary),
                  ),
                ),
              ],
            ),
            if (action != null)
              Align(alignment: Alignment.centerRight, child: action),
          ],
        ),
      ),
    );
  }
}

class _OffersLoading extends StatelessWidget {
  const _OffersLoading({required this.store});
  final String store;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      key: const Key('store_offers_loading'),
      liveRegion: true,
      label: 'Getting prices from $store',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.lg),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                'Getting prices from $store',
                style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OffersProblem extends StatelessWidget {
  const _OffersProblem({super.key, required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return _Notice(
      icon: Icons.cloud_off_rounded,
      tone: c.warning,
      text: text,
      action: OutlineAction(
        'Try again',
        key: const Key('store_offers_retry'),
        onTap: onRetry,
      ),
    );
  }
}

/// One store offer: the store's price exactly as it formats it, and for
/// yearly what that works out to a month and the real saving.
class _StoreOfferTile extends StatelessWidget {
  const _StoreOfferTile(
    this.offer, {
    required this.all,
    required this.selected,
    required this.onTap,
  });
  final PlusOffer offer;
  final List<PlusOffer> all;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final price = offer.priceLabel ?? '';
    final per = 'a ${offer.period}';
    final yearly = offer.id == PlusProducts.yearly;
    final monthly = all.where((o) => o.id == PlusProducts.monthly).firstOrNull;
    final perMonth = yearly ? perMonthLabel(offer) : null;
    final saving = yearly && monthly != null
        ? yearlySavingPercent(offer, monthly)
        : null;
    final extra = [
      if (perMonth != null) '$perMonth a month',
      if (saving != null) 'save $saving%',
    ].join(', ');
    final stacked = context.largeText;

    final priceBlock = Column(
      crossAxisAlignment: stacked
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(price, style: context.tt.titleMedium),
        Text(
          per,
          style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
        ),
      ],
    );

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      label: [
        offer.title,
        '$price $per',
        ?offer.note,
        if (extra.isNotEmpty) extra,
      ].join(', '),
      excludeSemantics: true,
      child: Pressable(
        key: Key('store_offer_${offer.id}'),
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.base,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.all(Space.lg),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(
              color: selected ? c.accent : c.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? c.accent : c.textTertiary,
                  size: 22,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(offer.title, style: context.tt.titleMedium),
                    // Large text: the billed price comes straight under the
                    // name, ahead of the per-month line, so it stays the
                    // most prominent amount (App Store guideline 3.1.2).
                    if (stacked) priceBlock,
                    if (offer.note != null)
                      Text(
                        offer.note!,
                        key: Key('store_offer_note_${offer.id}'),
                        style: context.tt.bodySmall!.copyWith(color: c.accent),
                      ),
                    if (perMonth != null)
                      Text(
                        '$perMonth a month',
                        key: const Key('store_per_month'),
                        style: context.tt.bodySmall!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    if (saving != null)
                      Text(
                        'Save $saving% on monthly',
                        key: const Key('store_saving'),
                        style: context.tt.bodySmall!.copyWith(color: c.accent),
                      ),
                  ],
                ),
              ),
              if (!stacked) ...[const SizedBox(width: Space.md), priceBlock],
            ],
          ),
        ),
      ),
    );
  }
}

/// Privacy policy and Terms, from the build's config. Missing links hide
/// their row; a debug build says so out loud so a store build isn't made
/// without them.
class _LegalLinks extends ConsumerWidget {
  const _LegalLinks({required this.onOpen});
  final Future<void> Function(Uri) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final links = ref.watch(billingLinksProvider);
    final privacy = links.privacyUri;
    final terms = links.termsUri;
    return Column(
      children: [
        if (privacy != null || terms != null)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: Space.xl,
            children: [
              if (privacy != null)
                TextAction(
                  'Privacy policy',
                  key: const Key('store_privacy'),
                  onTap: () => onOpen(privacy),
                ),
              if (terms != null)
                TextAction(
                  'Terms of use',
                  key: const Key('store_terms'),
                  onTap: () => onOpen(terms),
                ),
            ],
          ),
        if (kDebugMode && links.incomplete)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: _Notice(
              key: const Key('store_links_warning'),
              icon: Icons.link_off_rounded,
              tone: c.warning,
              text:
                  'Links not set. Build with PULSE_PRIVACY_URL and '
                  'PULSE_TERMS_URL before a store release (debug only).',
            ),
          ),
      ],
    );
  }
}
