import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/card_suggestions.dart';
import '../../data/card_upsell_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'quick_pick_sheet.dart';

/// The monthly salary Pulse knows, in fils: the one typed in, else the one
/// seen landing in the account. Null when neither.
final knownSalaryProvider = FutureProvider<int?>((ref) async {
  final txs = ref.watch(transactionsProvider).value ?? const <Transaction>[];
  ManualSalary? typed;
  try {
    typed = await ref.watch(manualSalaryProvider.future);
  } on Object {
    typed = null;
  }
  return typed?.monthlyMinor ?? estimateSalaryMinor(txs, AppClock.now());
});

final cardSuggestionsProvider = FutureProvider<List<CardSuggestion>>((
  ref,
) async {
  final catalog = await ref.watch(catalogProvider.future);
  final owned = await ref.watch(myCardsProvider.future);
  final entries = await ref.watch(upsellCatalogProvider.future);
  final salary = await ref.watch(knownSalaryProvider.future);
  final txs = ref.watch(transactionsProvider).value ?? const [];
  return suggestCards(
    catalog: catalog,
    owned: owned,
    txs: txs,
    now: AppClock.now(),
    entries: entries,
    unavailableIssuers: ref.watch(upsellUnavailableIssuersProvider),
    salaryMinor: salary,
  );
});

String _aed(double v) => Money.aed(v, decimals: false);

/// "Minimum salary AED 5,000", or that it is not known.
String minSalaryLine(CardSuggestion s) => s.minSalary == null
    ? 'Minimum salary unknown'
    : 'Minimum salary ${_aed(s.minSalary!)}';

/// "Cards worth having": shown at once, from your spend when there is enough,
/// otherwise from a typical profile (and says so). No setup needed. Cards
/// that ask for more than the salary Pulse knows go in a group of their own.
class CardSuggestionsSection extends ConsumerWidget {
  const CardSuggestionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(cardSuggestionsProvider).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    final open = [
      for (final s in list)
        if (!s.overSalary) s,
    ];
    final higher = [
      for (final s in list)
        if (s.overSalary) s,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open.isNotEmpty) ...[
          const SectionHeader('Cards worth having'),
          _Note(
            open.first.typical
                ? 'Based on a typical month. Pulse switches to your own spend as it learns it.'
                : 'Based on your last three months of spending.',
          ),
          _SuggestionRows(open),
        ],
        if (higher.isNotEmpty) ...[
          const SectionHeader('Needs a higher salary'),
          const _Note(
            'The bank asks for more than the salary Pulse has for you.',
          ),
          _SuggestionRows(higher, key: const Key('suggestions_higher_salary')),
        ],
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.sm),
    child: Text(
      text,
      style: context.tt.bodySmall!.copyWith(color: context.pc.textSecondary),
    ),
  );
}

class _SuggestionRows extends StatelessWidget {
  const _SuggestionRows(this.list, {super.key});
  final List<CardSuggestion> list;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return RowGroup(
      indent: 56 + Space.md,
      children: [
        for (final s in list)
          ListRow(
            key: Key('suggestion_${s.card.id}'),
            leading: SizedBox(
              width: 56,
              child: CreditCardVisual(card: s.card, compact: true),
            ),
            title: '${s.card.issuer} ${s.card.name}',
            // What the bank asks for first, and never cut short.
            subtitle: '${minSalaryLine(s)}. ${s.reason}',
            subtitleMaxLines: null,
            stackTrailingOnLargeText: true,
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  // "+" is for more than today's cards; with none it is simply
                  // what the card pays.
                  '${s.hasCards ? '+' : '~'}${_aed(s.annualGain)}',
                  style: context.tt.labelLarge!.copyWith(color: c.positive),
                ),
                Text('a year', style: context.tt.labelSmall),
              ],
            ),
            onTap: () => showPulseSheet<void>(
              context,
              builder: (_) => SuggestionSheet(s),
            ),
          ),
      ],
    );
  }
}

/// One suggestion with its working: what the bank asks for, what it costs,
/// where it stops paying, and how the yearly figure is made.
class SuggestionSheet extends StatelessWidget {
  const SuggestionSheet(this.s, {super.key});
  final CardSuggestion s;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    const unknown = 'Unknown. Ask the bank';
    final fee = s.card.annualFee;
    final monthly = s.lines.fold(0.0, (a, l) => a + l.gain);
    Widget fact(String key, String label, String value) => Padding(
      key: Key('suggestion_$key'),
      padding: const EdgeInsets.symmetric(vertical: Space.xs + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
          Text(value, style: context.tt.bodyLarge),
        ],
      ),
    );
    return SheetScaffold(
      title: '${s.card.issuer} ${s.card.name}',
      subtitle: s.hasCards
          ? 'About ${_aed(s.annualGain)} a year more than your current cards.'
          : 'About ${_aed(s.annualGain)} a year back, after its yearly fee.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          fact(
            'min_salary',
            'Minimum salary',
            s.minSalary == null
                ? unknown
                : '${_aed(s.minSalary!)} a month'
                      '${s.overSalary ? ', more than the salary Pulse has for you' : ''}',
          ),
          fact(
            'fee',
            'Yearly fee',
            [
              fee > 0 ? _aed(fee.toDouble()) : 'None',
              if (s.joiningFee > 0)
                'plus ${_aed(s.joiningFee)} once to join, not counted here',
            ].join(', '),
          ),
          fact(
            'cap',
            'Most it pays in a month',
            s.caps.isEmpty
                ? 'No cap in our data'
                : [
                    for (final k in s.caps)
                      '${k.on ?? 'Whole card'} ${_aed(k.aed)}',
                  ].join(', '),
          ),
          if (s.minMonthlySpend > 0)
            fact(
              'min_spend',
              'Spend needed each month',
              '${_aed(s.minMonthlySpend)}, or it pays nothing',
            ),
          fact(
            'spend',
            s.typical ? 'A typical month, not yours' : 'Your usual month',
            [
              for (final e in s.spend.entries)
                if (e.value >= 0.5) '${e.key.label} ${_aed(e.value)}',
            ].join(', '),
          ),
          if (s.lines.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Text('How it adds up', style: context.tt.titleSmall),
            const SizedBox(height: Space.xs),
            RowGroup(
              key: const Key('suggestion_working'),
              padding: EdgeInsets.zero,
              children: [
                for (final l in s.lines)
                  ListRow(
                    dense: true,
                    title: l.category.label,
                    subtitle:
                        'Pays ${Money.aed(l.earns)} on ${_aed(l.spend)}'
                        '${s.hasCards ? '. Your best card pays ${Money.aed(l.have)}' : ''}',
                    stackTrailingOnLargeText: true,
                    trailing: Text(
                      Money.aed(l.gain, sign: s.hasCards),
                      style: context.tt.titleSmall,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(
              '${Money.aed(monthly)} a month x 12'
              '${fee > 0 ? ', less the ${Money.aed(fee)} fee' : ''}'
              ' = ${_aed(s.annualGain)} a year.',
              key: const Key('suggestion_sum'),
              style: context.tt.bodyMedium,
            ),
          ],
          const SizedBox(height: Space.sm),
          Text(
            [
              'An estimate. Rates are from the built-in catalog and can change.',
              if (s.pointValue != null)
                'Each point is counted at AED ${_point(s.pointValue!)}; what '
                    'it is worth depends on how you use it.',
              if (s.shopRatesLeftOut)
                'It pays more at some named shops, which is not counted.',
              if (!s.verified)
                'These figures are not checked with the bank yet.',
            ].join(' '),
            style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
          ),
          const SizedBox(height: Space.lg),
          if (s.bankPage case final page?) ...[
            PrimaryButton(
              key: const Key('suggestion_bank_page'),
              label: 'Open the bank\'s page',
              onPressed: () => launchUrl(
                Uri.parse(page),
                mode: LaunchMode.externalApplication,
              ),
            ),
            const SizedBox(height: Space.sm),
          ] else ...[
            Text(
              'We have no page from the bank for this card.',
              key: const Key('suggestion_no_bank_page'),
              style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: Space.sm),
          ],
          PrimaryButton(
            label: 'I already hold this card',
            secondary: true,
            onPressed: () {
              Navigator.of(context).pop();
              showQuickPickCards(context, preselect: {s.card.id});
            },
          ),
        ],
      ),
    );
  }

  static String _point(double v) =>
      v.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Where "I have no card yet" in setup leads: the suggestions on a page of
/// their own, then back to setup.
class FirstCardScreen extends ConsumerWidget {
  const FirstCardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(cardSuggestionsProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                key: const Key('first_card_list'),
                padding: const EdgeInsets.only(bottom: Space.lg),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.gutter,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Your first card',
                          style: context.tt.displayMedium,
                        ),
                        const SizedBox(height: Space.sm),
                        Text(
                          'No rush. Pulse works without a card, and these stay '
                          'in the Cards tab.',
                          style: context.tt.bodyLarge!.copyWith(
                            color: context.pc.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (list.value?.isEmpty ?? list.hasError)
                    const Padding(
                      padding: EdgeInsets.all(Space.gutter),
                      child: Text('No suggestions right now.'),
                    )
                  else
                    const CardSuggestionsSection(),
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
              child: PrimaryButton(
                key: const Key('first_card_done'),
                label: 'Back to setup',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
