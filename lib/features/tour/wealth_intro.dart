/// The one card that introduces cars, deposits, bonds, retirement and
/// insurance on Wealth (#556).
///
/// New things hidden behind a menu go unused, and cards everywhere are
/// clutter. So this shows once Wealth's own tip and walkthrough are done,
/// and comes back once more after 30 days only if the person still has none
/// of these (see `intro/areas/wealth.dart`). It goes away for good once any
/// of these is added, or once Add is tapped.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../insurance/insurance_providers.dart' show policiesProvider;
import '../wallet/add_sheets.dart' show AddAssetSheet;
import '../wealth/bond_providers.dart' show bondsProvider;
import '../wealth/deposit_providers.dart' show depositsProvider;
import '../wealth/gratuity_providers.dart' show gratuityHoldingProvider;
import '../wealth/retirement_providers.dart' show retirementHoldingsProvider;
import '../wealth/vehicle_providers.dart' show vehiclesProvider;
import '../wealth/wealth_sections.dart' show showWealthAddMenu;
import 'intro/areas/wealth.dart';
import 'intro/intro_scheduler.dart';
import 'intro/intro_signals.dart' show introOwnLedgerProvider;

/// The card's words, in one place for the screen and its tests.
abstract final class WealthIntroCopy {
  static const title =
      'Track your car, deposits, bonds, retirement and insurance';
  static const body =
      'They count in your total worth, and Pulse reminds you before a '
      'renewal or a maturity.';
  static const add = 'Add';
  static const dismiss = 'Not now';
}

/// Whether the person has any car, deposit, bond, retirement account,
/// gratuity or insurance policy. Built on the lists the screens use, so it
/// follows every add and delete. A list that cannot be read counts as
/// "has one": better no card than a card about something they have.
final hasNewWealthKindsProvider = FutureProvider<bool>((ref) async {
  Future<bool> some(Future<List<Object?>> list) =>
      list.then((l) => l.isNotEmpty, onError: (Object _) => true);
  final found = await Future.wait([
    some(ref.watch(vehiclesProvider.future)),
    some(ref.watch(depositsProvider.future)),
    some(ref.watch(bondsProvider.future)),
    some(ref.watch(retirementHoldingsProvider.future)),
    some(ref.watch(policiesProvider.future)),
    ref
        .watch(gratuityHoldingProvider.future)
        .then((g) => g != null, onError: (Object _) => true),
  ]);
  return found.any((f) => f);
});

/// The card itself, ready to sit near the top of Wealth. It takes no space
/// when it is not due. The intro scheduler decides when: one intro a day
/// across the app, never on sample data, back once after 30 days.
class WealthIntroMoment extends ConsumerStatefulWidget {
  const WealthIntroMoment({super.key});
  @override
  ConsumerState<WealthIntroMoment> createState() => _WealthIntroMomentState();
}

class _WealthIntroMomentState extends ConsumerState<WealthIntroMoment> {
  IntroController? _intros;

  /// On screen now (until answered, or one of the kinds is added).
  bool _visible = false;

  /// This visit has had its answer, so the card never pops in halfway.
  bool _decided = false;

  @override
  void dispose() {
    if (_visible) {
      try {
        _intros?.release(wealthKindsIntroId);
      } on Object {
        // The app is closing: nothing holds the slot anyway.
      }
    }
    super.dispose();
  }

  void _decide() {
    if (!mounted || _decided || introCovered(context)) return;
    final intros = ref.read(introProvider.notifier);
    _intros = intros;
    final hasNew = ref.read(hasNewWealthKindsProvider);
    if (!ref.read(introProvider).loaded || !hasNew.hasValue) return;
    if (hasNew.requireValue) {
      // In use: never introduce it. Only their own records say so.
      if (ref.read(introOwnLedgerProvider)) {
        intros.markUsed(wealthKindsIntroId);
      }
      _decided = true;
      return;
    }
    // One teaching thing at a time: the Wealth tip and walkthrough go
    // first. A visit that still owes either shows no card.
    _decided = true;
    if (!intros.record('tip_wealth').seen ||
        !intros.record('walkthrough_wealth').seen) {
      return;
    }
    final pick = intros.requestSlot(
      const IntroRequest(
        surface: IntroSurface.screenCard,
        screen: wealthCardScreen,
      ),
    );
    if (pick == null) return;
    intros.markShown(pick.id);
    setState(() => _visible = true);
  }

  void _answer(void Function(IntroController i) f) {
    f(ref.read(introProvider.notifier));
    setState(() => _visible = false);
  }

  @override
  Widget build(BuildContext context) {
    final hasNew = ref.watch(hasNewWealthKindsProvider);
    if (_visible) {
      if (hasNew.value ?? false) {
        // Added one (from the card or anywhere else): it has done its job.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _visible) {
            _answer((i) => i.markUsed(wealthKindsIntroId));
          }
        });
        return const SizedBox.shrink();
      }
      return _IntroCard(
        onAdd: () {
          _answer((i) => i.markTapped(wealthKindsIntroId));
          showWealthAddMenu(context, assetSheet: (_) => const AddAssetSheet());
        },
        onDismiss: () => _answer((i) => i.markDismissed(wealthKindsIntroId)),
      );
    }
    if (!_decided) {
      ref.watch(introProvider);
      // Providers must not change while the tree is building.
      WidgetsBinding.instance.addPostFrameCallback((_) => _decide());
    }
    return const SizedBox.shrink();
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.onAdd, required this.onDismiss});
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    // Lined up with the Total worth card below it (same side margin) and
    // kept off it by the same gap as above it (#695).
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ForestCard.sideMargin,
        Space.md,
        ForestCard.sideMargin,
        Space.md,
      ),
      child: Semantics(
        container: true,
        child: SurfaceCard(
          key: const Key('wealth_intro'),
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.lg,
            Space.sm,
            Space.lg,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconWell(Icons.directions_car_outlined, color: c.accent),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      WealthIntroCopy.title,
                      key: const Key('wealth_intro_title'),
                      style: context.tt.titleSmall,
                    ),
                    const SizedBox(height: Space.xs),
                    Text(WealthIntroCopy.body, style: context.tt.bodySmall),
                    const SizedBox(height: Space.md),
                    PrimaryButton(
                      key: const Key('wealth_intro_add'),
                      label: WealthIntroCopy.add,
                      icon: Icons.add_rounded,
                      expand: false,
                      onPressed: onAdd,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('wealth_intro_dismiss'),
                tooltip: WealthIntroCopy.dismiss,
                onPressed: onDismiss,
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
