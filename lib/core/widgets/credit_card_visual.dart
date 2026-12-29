import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../engine/card_art.dart';
import 'card_face.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../utils/money.dart';

/// A card face that reads as a physical card: issuer colour kept but muted,
/// a faint sheen, a hairline edge, a chip outline and the network mark.
class WalletCardFace extends StatelessWidget {
  const WalletCardFace({
    super.key,
    required this.gradient,
    required this.title,
    this.subtitle,
    this.number,
    this.mark,
    this.figure,
    this.compact = false,
    this.elevated = false,
    this.chip = true,
    this.contactless = true,
  });
  final List<Color> gradient;
  final String title;
  final String? subtitle;
  final String? number;

  /// Network or account kind, bottom right.
  final String? mark;

  /// A large figure in the middle (an account balance).
  final String? figure;
  final bool compact;
  final bool elevated;
  final bool chip;
  final bool contactless;

  @override
  Widget build(BuildContext context) {
    const fg = Colors.white;
    final pad = compact ? Space.sm : Space.lg + Space.xs;
    final radius = BorderRadius.circular(compact ? Radii.sm / 2 : Radii.md + 2);
    final a = gradient.first;
    final b = gradient.length > 1 ? gradient[1] : gradient.first;
    return AspectRatio(
      aspectRatio: 1.586,
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: Color.lerp(a, b, 0.4)),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.09),
                    width: 0.8,
                  ),
                ),
              ),
              if (!compact)
                Padding(
                  padding: EdgeInsets.all(pad),
                  // Large text on a small phone: the face keeps the card's
                  // shape and its contents scale down to fit, rather than
                  // overflowing the card (#620).
                  child: _FitFace(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: context.tt.titleSmall!.copyWith(
                                  color: fg,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (contactless)
                              Icon(
                                Icons.contactless_outlined,
                                size: 18,
                                color: fg.withValues(alpha: 0.6),
                              ),
                          ],
                        ),
                        const SizedBox(height: Space.md),
                        if (chip)
                          Container(
                            width: 34,
                            height: 26,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              color: Colors.white.withValues(alpha: 0.22),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.2),
                                width: 0.6,
                              ),
                            ),
                          ),
                        if (figure != null)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              figure!,
                              style: PulseTheme.amount(
                                fg,
                                size: 24,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ),
                        const Spacer(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (subtitle != null)
                                    Text(
                                      subtitle!,
                                      style: context.tt.bodySmall!.copyWith(
                                        color: fg.withValues(alpha: 0.72),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  if (number != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      number!,
                                      style: PulseTheme.amount(fg, size: 15),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (mark != null)
                              Text(
                                mark!,
                                style: context.tt.labelMedium!.copyWith(
                                  color: fg.withValues(alpha: 0.85),
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays [child] out at the full size it is given (so a Spacer still pushes
/// the bottom row down), or at its natural height when that is taller, then
/// scales it down to fit. Nothing changes when it already fits.
class _FitFace extends StatelessWidget {
  const _FitFace({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: box.maxWidth,
          maxWidth: box.maxWidth,
          minHeight: box.maxHeight,
        ),
        child: IntrinsicHeight(child: child),
      ),
    ),
  );
}

/// A credit card as it looks in the real world: detailed art from the
/// catalog, or a plain face from the card's own colours when the product has
/// no art direction.
class CreditCardVisual extends StatelessWidget {
  const CreditCardVisual({
    super.key,
    required this.card,
    this.compact = false,
    this.elevated = false,
    this.stackedHeader = false,
    this.hideChip = false,
  });
  final CreditCard card;
  final bool compact;
  final bool elevated;
  final bool stackedHeader;

  /// See CardFace.hideChip: the stack's pill band owns the chip's spot.
  final bool hideChip;

  static CardArtSpec artFor(CreditCard card) =>
      card.art ??
      CardArts.resolve(
        id: card.catalogId ?? card.id,
        issuer: card.issuer,
        name: card.name,
      ) ??
      CardArts.resolve(id: card.id) ??
      fallbackArt(
        gradient: card.gradient,
        network: switch (card.network) {
          CardNetwork.visa => CardNetworkMark.visa,
          CardNetwork.mastercard => CardNetworkMark.mastercard,
          CardNetwork.amex => CardNetworkMark.amex,
        },
        bank: card.issuer,
        tier: _tierOf(card.name),
      );

  static String _tierOf(String name) {
    final n = name.toLowerCase();
    for (final t in const [
      'Infinite',
      'Signature',
      'World Elite',
      'Titanium',
      'Platinum',
      'Gold',
    ]) {
      if (n.contains(t.toLowerCase())) return t;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) => CardFace(
    art: artFor(card),
    last4: card.owned ? card.last4 : null,
    name: card.name,
    compact: compact,
    elevated: elevated,
    stackedHeader: stackedHeader,
    hideChip: hideChip,
  );
}

class AccountCardVisual extends StatelessWidget {
  const AccountCardVisual({
    super.key,
    required this.account,
    this.compact = false,
    this.elevated = false,
    this.showBalance = true,
  });
  final BankAccount account;
  final bool compact;
  final bool elevated;
  final bool showBalance;

  @override
  Widget build(BuildContext context) => WalletCardFace(
    gradient: account.gradient,
    title: account.bank,
    subtitle: account.name,
    number: account.last4 == null ? null : '•• ${account.last4}',
    mark: account.kind.label == account.bank
        ? null
        : account.kind.label.toUpperCase(),
    chip: false,
    contactless: false,
    // In the account's own currency (#632).
    figure: showBalance
        ? Money.fmt(account.balance, account.currency, decimals: false)
        : null,
    compact: compact,
    elevated: elevated,
  );
}
