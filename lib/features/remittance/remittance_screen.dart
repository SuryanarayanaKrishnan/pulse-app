import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/remittance.dart';
import '../../core/engine/types.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/local/remittance_store.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import '../../data/remittance_providers.dart';

String _aed(int minor) => Money.aed(minor / 100, decimals: minor % 100 != 0);

String _pct(double p) => '${p.toStringAsFixed(p.abs() < 10 ? 1 : 0)}%';

String _day(DateTime d) => DateFormat('d MMM').format(d);

/// What a transfer says about itself, in one quiet line.
String entryLine(RemitEntry e) {
  final parts = <String>[_day(e.date)];
  if (e.currency != null && e.destMinor != null) {
    parts.add('${e.currency} ${Money.number(e.destMinor! / 100)} arrived');
    final r = e.effectiveRate;
    if (r != null) parts.add('${r.toStringAsFixed(r < 1 ? 4 : 2)} per AED');
  }
  if (e.feeMinor != null && e.feeMinor! > 0) {
    parts.add('fee ${_aed(e.feeMinor!)}');
  }
  return parts.join(' · ');
}

/// "Cost AED 12 (0.9%)", or why there is no figure.
String costLine(RemitEntry e) {
  final k = e.cost;
  if (k != null) {
    return k.totalMinor <= 0
        ? 'At or better than the mid-market rate'
        : 'Cost about ${_aed(k.totalMinor)} (${_pct(k.pct)}) against the mid-market rate';
  }
  if (e.destMinor == null) return 'Add what arrived to see the cost';
  return 'No mid-market rate was saved that day, so no comparison';
}

/// Money sent home: totals per year and country, and what each transfer cost
/// against the free mid-market rate. Tags on the ledger drive it; nothing
/// leaves the phone.
class RemittanceScreen extends ConsumerWidget {
  const RemittanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(remittancesProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.home),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 80),
        children: [
          const ScreenHeader('Sent home', subtitle: 'Money you send abroad'),
          AsyncView<List<RemitEntry>>(
            value: all,
            loading: const SkeletonList(rows: 4),
            onRetry: () => ref.invalidate(remittancesProvider),
            builder: (list) => list.isEmpty
                ? EmptyState(
                    icon: Icons.flight_takeoff_rounded,
                    title: 'Nothing sent home yet',
                    message:
                        'Transfers through Al Ansari, Wise, Lulu, Western Union and other '
                        'remittance services, or a bank overseas transfer, show up here on '
                        'their own once they are captured. It happens on your phone.',
                    action: PrimaryButton(
                      key: const Key('remit_empty_connections'),
                      label: 'Check capture is on',
                      expand: false,
                      onPressed: () => context.push(Routes.connections),
                    ),
                  )
                : _Body(list),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.list);
  final List<RemitEntry> list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final years = remitYears(list);
    final picked = ref.watch(remitYearProvider);
    final year = picked != null && years.contains(picked)
        ? picked
        : years.first;
    final summary = summarise(list, year);
    final country = ref.watch(remitCountryProvider);
    // Each transfer is in AED, as it was sent; the totals read in the home
    // currency (#583). Exactly the AED figures for AED.
    final hm = ref.watch(homeMoneyProvider);
    String total(int minor) =>
        hm.fmtAed(minor / 100, decimals: minor % 100 != 0);
    final shown = [
      for (final e in list)
        if (e.date.year == year && (country == null || e.currency == country))
          e,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (years.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.md,
            ),
            child: Segmented<int>(
              segments: {for (final y in years.take(4)) y: '$y'},
              value: year,
              onChanged: (y) {
                ref.read(remitYearProvider.notifier).set(y);
                ref.read(remitCountryProvider.notifier).set(null);
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                total(summary.totalMinor),
                key: const Key('remit_total'),
                style: context.tt.headlineLarge,
              ),
              const SizedBox(height: 2),
              Text(
                'sent in $year · ${summary.count} '
                '${summary.count == 1 ? 'transfer' : 'transfers'}',
                style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
              ),
              if (summary.avgCostPct != null) ...[
                const SizedBox(height: Space.sm),
                Text(
                  'Fees and rate margin took about ${total(summary.lostMinor)} '
                  '(${_pct(summary.avgCostPct!)}) of the transfers that could be compared.',
                  key: const Key('remit_cost_summary'),
                  style: context.tt.bodyMedium,
                ),
              ],
            ],
          ),
        ),
        const SectionHeader('By country'),
        SummaryGrid(
          key: const Key('remit_countries'),
          tiles: [
            for (final g in summary.byCountry)
              SummaryTile(
                key: Key('remit_country_${g.key}'),
                icon: Icons.flight_takeoff_rounded,
                label: g.key == '?' ? 'Not sure where' : countryName(g.key),
                value: hm.fmtAed(g.aedMinor / 100, compact: true),
                caption: country == g.key
                    ? 'Showing these'
                    : '${g.count} ${g.count == 1 ? 'transfer' : 'transfers'}',
                onTap: g.key == '?'
                    ? null
                    : () => ref
                          .read(remitCountryProvider.notifier)
                          .set(country == g.key ? null : g.key),
              ),
          ],
        ),
        if (summary.providerCost.isNotEmpty) ...[
          const SectionHeader('Cheapest for you'),
          _ProviderCost(summary),
        ],
        const SectionHeader('Transfers'),
        RowGroup(
          children: [
            for (final e in shown)
              ListRow(
                key: Key('remit_${e.id}'),
                leading: const IconWell(Icons.flight_takeoff_rounded),
                title: e.provider.name,
                subtitle: '${entryLine(e)}\n${costLine(e)}',
                trailing: Text(_aed(e.aedMinor), style: context.tt.titleSmall),
                onTap: () => showPulseSheet<void>(
                  context,
                  builder: (_) => _DetailsSheet(e),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ProviderCost extends StatelessWidget {
  const _ProviderCost(this.s);
  final RemitSummary s;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    String name(String id) => RemitEntry(
      id: '',
      date: DateTime.utc(2000),
      aedMinor: 0,
      providerId: id,
    ).provider.name;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        key: const Key('remit_provider_cost'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in s.providerCost)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name(p.providerId),
                      style: context.tt.bodyLarge,
                    ),
                  ),
                  Text('about ${_pct(p.pct)}', style: context.tt.titleSmall),
                  const SizedBox(width: Space.sm),
                  Text(
                    '${p.count} ${p.count == 1 ? 'transfer' : 'transfers'}',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: Space.xs),
          Text(
            'Cost is fees plus the margin in the rate, against the free mid-market rate saved when the transfer was captured.',
            style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _DetailsSheet extends ConsumerStatefulWidget {
  const _DetailsSheet(this.e);
  final RemitEntry e;

  @override
  ConsumerState<_DetailsSheet> createState() => _DetailsSheetState();
}

class _DetailsSheetState extends ConsumerState<_DetailsSheet> {
  late final _ccy = TextEditingController(text: widget.e.currency ?? '');
  late final _dest = TextEditingController(
    text: widget.e.destMinor == null
        ? ''
        : (widget.e.destMinor! / 100).toString(),
  );
  late final _fee = TextEditingController(
    text: widget.e.feeMinor == null
        ? ''
        : (widget.e.feeMinor! / 100).toString(),
  );
  bool _busy = false;

  @override
  void dispose() {
    _ccy.dispose();
    _dest.dispose();
    _fee.dispose();
    super.dispose();
  }

  String get _code => _ccy.text.trim().toUpperCase();
  int? get _destMinor => parseMinorUnits(_dest.text);
  bool get _valid =>
      RegExp(r'^[A-Z]{3}$').hasMatch(_code) && (_destMinor ?? 0) > 0;

  void _refresh() {
    ref.invalidate(remittancesProvider);
  }

  Future<void> _save() async {
    final db = ref.read(localDatabaseProvider);
    if (db == null) return;
    setState(() => _busy = true);
    await setRemittanceDetails(
      db,
      widget.e.id,
      currency: _code,
      destMinor: _destMinor!,
      feeMinor: _fee.text.trim().isEmpty ? null : parseMinorUnits(_fee.text),
    );
    _refresh();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _notRemittance() async {
    final db = ref.read(localDatabaseProvider);
    if (db == null) return;
    setState(() => _busy = true);
    await unflagRemittance(db, widget.e.id);
    _refresh();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    return SheetScaffold(
      title: e.provider.name,
      subtitle: '${_aed(e.aedMinor)} · ${_day(e.date)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(costLine(e), style: context.tt.bodyMedium),
          const SizedBox(height: Space.lg),
          Row(
            children: [
              SizedBox(
                width: 96,
                child: TextField(
                  key: const Key('remit_ccy'),
                  controller: _ccy,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 3,
                  decoration: const InputDecoration(
                    hintText: 'INR',
                    counterText: '',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: TextField(
                  key: const Key('remit_dest'),
                  controller: _dest,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(hintText: 'What arrived'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('remit_fee'),
            controller: _fee,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              hintText: 'Fee, if you know it',
              prefixIcon: CurrencyPrefix('AED'),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('remit_save'),
            label: 'Save',
            loading: _busy,
            onPressed: _valid ? _save : null,
          ),
          const SizedBox(height: Space.sm),
          PrimaryButton(
            key: const Key('remit_unflag'),
            label: 'Not money sent home',
            secondary: true,
            destructive: true,
            onPressed: _busy ? null : _notRemittance,
          ),
        ],
      ),
    );
  }
}
