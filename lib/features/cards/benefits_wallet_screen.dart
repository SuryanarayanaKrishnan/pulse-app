import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/benefits_wallet.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/widgets.dart';
import '../../data/benefits_providers.dart';
import 'benefits_wallet_section.dart';

/// Benefits wallet on its own screen, opened from Cards: lounge visits,
/// spend-to-unlock perks and vouchers of every held card, in one place
/// (#393). Built only from the card catalog, this cycle's spend on the
/// device and the user's own vouchers: no network.
class BenefitsWalletScreen extends ConsumerWidget {
  const BenefitsWalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Benefits wallet'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.cards),
        ),
        actions: [
          // An icon keeps the title whole at large text sizes.
          IconButton(
            key: const Key('benefits_add_voucher'),
            tooltip: 'Add voucher',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => showAddBenefitSheet(context, ref),
          ),
        ],
      ),
      body: ListView(
        key: const Key('benefits_wallet_screen'),
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: const [BenefitsWalletSection(fullScreen: true)],
      ),
    );
  }
}

/// One calm row on Cards that opens the wallet: "2 ready to use · 1 close
/// to unlocking". Hidden until a held card has a benefit.
class BenefitsWalletTile extends ConsumerWidget {
  const BenefitsWalletTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(benefitsItemsProvider).value;
    if (items == null || items.isEmpty) return const SizedBox.shrink();
    final wallet = benefitsWallet(items, now: AppClock.now());
    if (wallet.isEmpty) return const SizedBox.shrink();
    final summary = benefitsTileSummary(wallet);
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: RowGroup(
        children: [
          ListRow(
            key: const Key('benefits_wallet_tile'),
            leading: Icon(Icons.redeem_outlined, color: context.pc.positive),
            title: 'Benefits wallet',
            subtitle: summary,
            chevron: true,
            onTap: () => context.pushOnce(Routes.benefits),
          ),
        ],
      ),
    );
  }
}

/// The tile's one line, from the same shelves the screen shows.
String benefitsTileSummary(BenefitsWallet wallet) {
  final parts = <String>[
    if (wallet.expiringSoon.isNotEmpty)
      '${wallet.expiringSoon.length} expiring soon',
    if (wallet.ready.isNotEmpty) '${wallet.ready.length} ready to use',
    if (wallet.close.isNotEmpty) '${wallet.close.length} close to unlocking',
  ];
  return parts.isEmpty ? 'Lounge, vouchers and card perks' : parts.join(' · ');
}
