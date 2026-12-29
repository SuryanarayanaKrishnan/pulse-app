import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../cards/card_pick_parts.dart';
import '../cards/due_days_sheet.dart';
import '../cards/quick_pick_sheet.dart' show addCatalogCards;
import '../cards/suggestion_widgets.dart' show FirstCardScreen;
import 'reminder_lead_in.dart';
import 'setup_steps.dart';

/// Setup's card step: every card drawn like the real one, tap the ones you
/// hold, add them in one go. Last digits and limits can wait.
class SetupCardsScreen extends ConsumerStatefulWidget {
  const SetupCardsScreen({super.key});
  @override
  ConsumerState<SetupCardsScreen> createState() => _SetupCardsScreenState();
}

class _SetupCardsScreenState extends ConsumerState<SetupCardsScreen> {
  final _picked = <String>{};
  String _query = '';
  String? _issuer;
  bool _busy = false;

  Future<void> _saveCards() async {
    if (_picked.isEmpty) {
      context.pop(false);
      return;
    }
    setState(() => _busy = true);
    try {
      final added = await addCatalogCards(ref, _picked);
      ref
          .read(analyticsProvider)
          .track(AnalyticsEvent.onboardingStepCompleted('setup_cards'));
      if (!mounted) return;
      // Cards have due dates: ask for them, and offer bill reminders.
      await showDueDays(context, added);
      if (!mounted) return;
      await askForBillRemindersOnce(context, ref);
      if (mounted) context.pop(true);
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not add every card. Try again.')),
      );
    }
  }

  /// Nothing to add: the step is handled (it can still be done any time), and
  /// what could be a first card is shown instead of a dead end.
  Future<void> _noCardYet() async {
    await skipSetupStep(ref, SetupStep.cards);
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const FirstCardScreen()));
    if (mounted) context.pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final catalog = ref.watch(catalogProvider).value ?? const <CreditCard>[];
    final held = {
      for (final k in ref.watch(myCardsProvider).value ?? const <CreditCard>[])
        k.catalogId,
    };
    final open = [
      for (final k in catalog)
        if (!held.contains(k.id)) k,
    ];
    final issuers = issuersByCount(open);
    final shown = filterCatalog(open, query: _query, issuer: _issuer);
    final n = _picked.length;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('setup-cards-back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.pop(false),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.gutter,
                      0,
                      Space.gutter,
                      Space.lg,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Which cards do you hold?',
                            style: context.tt.displayMedium,
                          ),
                          const SizedBox(height: Space.sm),
                          Text(
                            'Tap each one. Last digits and limits can wait.',
                            style: context.tt.bodyLarge!.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.gutter,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: TextField(
                        key: const Key('setup-card-search'),
                        decoration: const InputDecoration(
                          hintText: 'Search by bank or card',
                        ),
                        onChanged: (v) =>
                            setState(() => _query = v.trim().toLowerCase()),
                      ),
                    ),
                  ),
                  if (issuers.length > 1)
                    SliverPadding(
                      padding: const EdgeInsets.only(top: Space.md),
                      sliver: SliverToBoxAdapter(
                        child: IssuerChips(
                          issuers: issuers,
                          selected: _issuer,
                          onSelected: (b) => setState(() => _issuer = b),
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.all(Space.gutter),
                    sliver: SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 220,
                            mainAxisSpacing: Space.lg,
                            crossAxisSpacing: Space.md,
                            childAspectRatio: 0.92,
                          ),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final k = shown[i];
                        return _CardTile(
                          key: Key('setup-card-${k.id}'),
                          card: k,
                          selected: _picked.contains(k.id),
                          onTap: () => setState(
                            () => _picked.contains(k.id)
                                ? _picked.remove(k.id)
                                : _picked.add(k.id),
                          ),
                        );
                      },
                    ),
                  ),
                  if (shown.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.gutter,
                          vertical: Space.lg,
                        ),
                        child: Text(
                          catalog.isEmpty ? 'Loading cards…' : 'No match. You can add any card from the Cards tab.',
                          style: context.tt.bodyMedium!.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                Space.md,
              ),
              child: Column(
                children: [
                  PrimaryButton(
                    key: const Key('setup-cards-next'),
                    label: n == 0
                        ? 'Back to setup'
                        : (n == 1 ? 'Add 1 card' : 'Add $n cards'),
                    secondary: n == 0,
                    loading: _busy,
                    onPressed: _saveCards,
                  ),
                  if (n == 0 && held.isEmpty) ...[
                    const SizedBox(height: Space.xs),
                    TextAction(
                      'I have no card yet',
                      key: const Key('setup-no-card'),
                      onTap: _noCardYet,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One card, drawn like the real one, with a tick when picked.
class _CardTile extends StatelessWidget {
  const _CardTile({
    super.key,
    required this.card,
    required this.selected,
    required this.onTap,
  });
  final CreditCard card;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      selected: selected,
      label: '${card.issuer} ${card.name}',
      child: Pressable(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedContainer(
              duration: Motion.fast,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.md + 3),
                border: Border.all(
                  color: selected ? c.accent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 1.586,
                        child: CreditCardVisual(card: card, compact: true),
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    '${card.issuer} ${card.name}',
                    key: Key('setup-name-${card.id}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.tt.bodySmall!.copyWith(color: c.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cardPickLine(card),
                    key: Key('setup-line-${card.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.tt.labelSmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: AnimatedOpacity(
                duration: Motion.fast,
                opacity: selected ? 1 : 0,
                // On a page-coloured disc: the tick sits over the card art,
                // and accent on a dark or brand-coloured card can drop below
                // 3:1. Against the page colour it always passes.
                child: DecoratedBox(
                  key: Key('setup-tick-${card.id}'),
                  decoration: BoxDecoration(
                    color: c.bg,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1),
                    child: Icon(Icons.check_circle_rounded, color: c.accent),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
