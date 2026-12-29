import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency/home_currency.dart';
import '../../core/engine/country_support.dart';
import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../settings/home_currency_picker.dart';
import 'setup_steps.dart' show catalogCurrenciesProvider, setupProgressProvider;

/// True while a new person has not picked a country (or a home currency,
/// which is the same answer) on this phone. False until the stored choice is
/// read, so the question never flashes past someone who answered it.
final askCountryProvider = Provider<bool>((ref) {
  final stored = ref.watch(storedHomeCurrencyProvider);
  return stored.hasValue && stored.value == null;
});

/// Setup's first question (#725): whose banks. It picks the home currency,
/// so nobody in India is walked through a budget in dirhams, and it says
/// before any work is done what Pulse can read there today.
class SetupCountryScreen extends ConsumerStatefulWidget {
  const SetupCountryScreen({super.key, required this.onLater});
  final VoidCallback onLater;

  @override
  ConsumerState<SetupCountryScreen> createState() => _SetupCountryScreenState();
}

class _SetupCountryScreenState extends ConsumerState<SetupCountryScreen> {
  /// Starts on what the phone's clock suggests.
  late HomeCurrency _pick = ref.read(homeCurrencySuggestionProvider);
  bool _busy = false;

  Future<void> _next() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (ref.read(homeCurrencyProvider) == _pick) {
        await applyHomeCurrency(ref, _pick);
      } else {
        await confirmHomeCurrencyChange(
          context,
          ref,
          _pick,
          askWhenNothingToConvert: false,
        );
      }
      ref.invalidate(setupProgressProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final support = countrySupport(
      _pick == HomeCurrency.inr ? indiaCode : uaeCode,
      cardCurrencies: ref.watch(catalogCurrenciesProvider).value,
    );
    return Scaffold(
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            Space.md,
          ),
          child: PrimaryButton(
            key: const Key('setup-country-next'),
            label: 'Continue',
            loading: _busy,
            onPressed: _next,
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, Space.sm, Space.md, 0),
                child: TextAction(
                  'Later',
                  key: const Key('setup-later'),
                  color: c.textSecondary,
                  onTap: widget.onLater,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                key: const Key('setup-country-list'),
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  Space.lg,
                ),
                children: [
                  Text(
                    'Where is your main bank?',
                    key: const Key('setup-country-title'),
                    style: context.tt.displayMedium,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    'Your salary, budget and totals are kept in its currency. '
                    'You can change it later in Settings.',
                    style: context.tt.bodyLarge!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  RowGroup(
                    padding: EdgeInsets.zero,
                    children: [
                      _option(
                        HomeCurrency.aed,
                        'United Arab Emirates',
                        'Amounts in AED',
                      ),
                      _option(HomeCurrency.inr, 'India', 'Amounts in ₹'),
                    ],
                  ),
                  const SizedBox(height: Space.xl),
                  _Reads(
                    country: _pick == HomeCurrency.inr ? 'India' : 'the UAE',
                    adjective: _pick == HomeCurrency.inr ? 'Indian' : 'UAE',
                    symbol: _pick.symbol,
                    support: support,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _option(HomeCurrency v, String name, String amounts) {
    final on = v == _pick;
    return Semantics(
      selected: on,
      inMutuallyExclusiveGroup: true,
      child: ListRow(
        key: Key('setup-country-${v == HomeCurrency.inr ? 'IN' : 'AE'}'),
        title: name,
        subtitle: amounts,
        trailing: Icon(
          on
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
          color: on ? context.pc.accent : context.pc.textTertiary,
        ),
        onTap: () => setState(() => _pick = v),
      ),
    );
  }
}

/// "What Pulse reads in India today", from the app's own lists.
class _Reads extends StatelessWidget {
  const _Reads({
    required this.country,
    required this.adjective,
    required this.symbol,
    required this.support,
  });
  final String country, adjective, symbol;
  final CountrySupport support;

  @override
  Widget build(BuildContext context) {
    final banks = support.textBanks;
    final cards = support.cards;
    final shown = banks.take(4).join(', ');
    final more = banks.length - 4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'What ${Env.appName} reads in $country today',
          style: context.tt.titleSmall,
        ),
        const SizedBox(height: Space.md),
        _line(
          context,
          key: 'texts',
          yes: support.readsTexts,
          text: support.readsTexts
              ? 'Texts from $shown${more > 0 ? ' and $more more' : ''}.'
              : "No $adjective bank's texts yet, so payments will not log "
                    'themselves.',
        ),
        if (cards != null)
          _line(
            context,
            key: 'cards',
            yes: support.knowsCards,
            text: support.knowsCards
                ? '$cards $adjective ${cards == 1 ? 'card' : 'cards'} with '
                      'their rewards.'
                : 'No $adjective card yet, so no cashback or best card.',
          ),
        _line(
          context,
          key: 'typed',
          yes: true,
          text: 'Payments you type or say, in $symbol.',
        ),
      ],
    );
  }

  Widget _line(
    BuildContext context, {
    required String key,
    required bool yes,
    required String text,
  }) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            yes ? Icons.check_rounded : Icons.close_rounded,
            size: 20,
            color: yes ? c.positive : c.textTertiary,
            semanticLabel: yes ? 'Works' : 'Not yet',
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              text,
              key: Key('setup-reads-$key'),
              style: context.tt.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
