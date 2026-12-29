/// India tax summary (#553): a read-only view, per Indian financial year, of
/// what the person entered that may count under 80C, 80D and 80CCD(1B).
/// Offered only to people with something Indian in Pulse; never advice.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/india_tax.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/local/ids.dart';
import '../wealth/wealth_widgets.dart';
import 'tax_providers.dart';

/// Rupees with the rupee sign and lakh grouping, no paise.
String inr(int minor) => Money.fmt(minor / 100, 'INR', decimals: false);

String _day(CalDate d) {
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

/// Opens the tax summary.
Future<void> openIndiaTax(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const TaxSummaryScreen()));

/// The row that opens the tax summary, for the Insurance screen and the
/// Retirement section. Shows nothing for people with nothing Indian in
/// Pulse.
class IndiaTaxEntry extends ConsumerWidget {
  const IndiaTaxEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(indiaTaxRelevantProvider).value ?? false;
    if (!show) return const SizedBox.shrink();
    final fy = IndiaFy.of(ref.watch(indiaTaxTodayProvider));
    return Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: RowGroup(
        children: [
          ListRow(
            key: const Key('india-tax-entry'),
            leading: IconWell(
              Icons.receipt_long_outlined,
              color: context.pc.calm,
              size: 40,
            ),
            title: 'India tax summary',
            subtitle: '80C and 80D for ${fy.label}. Old tax regime only.',
            subtitleMaxLines: 3,
            chevron: true,
            onTap: () => openIndiaTax(context),
          ),
        ],
      ),
    );
  }
}

const _emptyHelp = {
  TaxSection.c80: 'Life policies in rupees, and PPF, Sukanya or EPF accounts with a yearly amount show here. Add others, like school fees, by hand.',
  TaxSection.d80Self:
      'Health policies in rupees show here. Add a health check-up by hand.',
  TaxSection.d80Parents: 'Set a health policy as your parents’ cover, or add their check-up by hand.',
  TaxSection.ccd1b: 'NPS accounts with a yearly amount show here, or add your own contribution by hand.',
};

const _defaultKind = {
  TaxSection.c80: ManualTaxKind.c80,
  TaxSection.d80Self: ManualTaxKind.checkupSelf,
  TaxSection.d80Parents: ManualTaxKind.checkupParents,
  TaxSection.ccd1b: ManualTaxKind.nps,
};

class TaxSummaryScreen extends ConsumerStatefulWidget {
  const TaxSummaryScreen({super.key});

  @override
  ConsumerState<TaxSummaryScreen> createState() => _TaxSummaryScreenState();
}

class _TaxSummaryScreenState extends ConsumerState<TaxSummaryScreen> {
  IndiaFy? _fy;

  IndiaFy get _current => IndiaFy.of(ref.read(indiaTaxTodayProvider));
  IndiaFy get _year => _fy ?? _current;

  Future<void> _share(IndiaTaxSummary s) async {
    try {
      await ref.read(indiaTaxShareProvider)(indiaTaxShareText(s, inr));
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t open sharing. Try again.')),
      );
    }
  }

  Future<void> _update(IndiaTaxPrefs Function(IndiaTaxPrefs) change) async {
    try {
      await ref.read(indiaTaxPrefsProvider.notifier).change(change);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t save that. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fy = _year;
    final async = ref.watch(indiaTaxSummaryProvider(fy.startYear));
    final s = async.value;
    final canNext = fy.startYear < _current.next.startYear;
    final canPrev = fy.startYear > _current.startYear - 5;
    return Scaffold(
      appBar: AppBar(
        title: const Text('India tax summary'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          IconButton(
            key: const Key('tax-share'),
            tooltip: 'Share as a list',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: s == null ? null : () => _share(s),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 80),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.sm, Space.sm, Space.sm, 0),
            child: Row(
              children: [
                IconButton(
                  key: const Key('tax-fy-prev'),
                  tooltip: 'Previous year',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: canPrev
                      ? () => setState(() => _fy = fy.previous)
                      : null,
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        fy.label,
                        key: const Key('tax-fy-label'),
                        style: context.tt.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        '${_day(fy.start)} to ${_day(fy.end)}',
                        style: context.tt.bodySmall!.copyWith(
                          color: context.pc.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('tax-fy-next'),
                  tooltip: 'Next year',
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: canNext
                      ? () => setState(() => _fy = fy.next)
                      : null,
                ),
              ],
            ),
          ),
          const _Notice(),
          if (s == null)
            async.hasError
                ? const Padding(
                    padding: EdgeInsets.all(Space.gutter),
                    child: Text('Couldn’t load the summary. Try again.'),
                  )
                : const SkeletonList(rows: 3)
          else ...[
            for (final sec in TaxSection.values)
              if (sec != TaxSection.ccd1b || s.section(sec).lines.isNotEmpty)
                _SectionBlock(
                  summary: s,
                  section: sec,
                  onAdd: () => _addItem(_defaultKind[sec]!),
                  onLine: (l) => _openLine(s, l),
                  onSenior: sec.isHealth
                      ? (v) => _update(
                          (p) => sec == TaxSection.d80Self
                              ? p.copyWith(selfSenior: v)
                              : p.copyWith(parentsSenior: v),
                        )
                      : null,
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.xl,
                Space.gutter,
                0,
              ),
              child: PrimaryButton(
                key: const Key('tax-add'),
                label: 'Add an item',
                icon: Icons.add_rounded,
                secondary: true,
                onPressed: () => _addItem(ManualTaxKind.c80),
              ),
            ),
            if (s.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.lg,
                  Space.gutter,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final n in s.notes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.sm),
                        child: Text(
                          n,
                          key: const Key('tax-note-line'),
                          style: context.tt.bodySmall!.copyWith(
                            color: context.pc.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            _LimitsFooter(summary: s),
          ],
        ],
      ),
    );
  }

  Future<void> _addItem(ManualTaxKind kind) => showPulseSheet<void>(
    context,
    full: true,
    builder: (_) => TaxItemSheet(fy: _year, kind: kind),
  );

  Future<void> _openLine(IndiaTaxSummary s, TaxLine l) =>
      showPulseSheet<void>(context, builder: (_) => _LineSheet(line: l));
}

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: Container(
        key: const Key('tax-notice'),
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: c.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: c.warning, size: 20),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(indiaTaxOldRegimeNote, style: context.tt.titleSmall),
                  const SizedBox(height: Space.xs),
                  Text(
                    '$indiaTaxNotAdviceNote Check with a tax adviser before you file.',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionBlock extends StatelessWidget {
  const _SectionBlock({
    required this.summary,
    required this.section,
    required this.onAdd,
    required this.onLine,
    this.onSenior,
  });

  final IndiaTaxSummary summary;
  final TaxSection section;
  final VoidCallback onAdd;
  final void Function(TaxLine) onLine;
  final ValueChanged<bool>? onSenior;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final x = summary.section(section);
    final cap = x.capMinor;
    final senior = section == TaxSection.d80Self
        ? summary.selfSenior
        : summary.parentsSenior;
    final head = cap == null
        ? '${inr(x.countedMinor)} entered'
        : '${inr(x.countedMinor)} of ${inr(cap)} may count';
    final extra = <String>[
      if (x.overCap) '${inr(x.totalMinor)} entered, above the limit',
      if (section.isHealth &&
          x.checkupCountedMinor <
              x.lines
                  .where((l) => l.checkup && !l.leftOut)
                  .fold(0, (a, l) => a + l.amountMinor) &&
          summary.limits != null)
        'Check-ups count up to ${inr(summary.limits!.checkupMinor)} in all',
    ];
    return Column(
      key: Key('tax-section-${section.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          taxSectionTitle(section, summary.limits),
          action: 'Add',
          onAction: onAdd,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                head,
                key: Key('tax-total-${section.name}'),
                style: context.tt.titleMedium,
              ),
              if (cap != null && cap > 0) ...[
                const SizedBox(height: Space.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  child: LinearProgressIndicator(
                    value: (x.countedMinor / cap).clamp(0, 1).toDouble(),
                    minHeight: 6,
                    color: c.accent,
                    backgroundColor: c.border,
                  ),
                ),
              ],
              for (final e in extra)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    e,
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        if (x.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              _emptyHelp[section]!,
              style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
            ),
          )
        else
          RowGroup(
            children: [
              for (final l in x.lines)
                ListRow(
                  key: Key('tax-line-${l.key}'),
                  title: l.title,
                  subtitle: [
                    if (l.detail.isNotEmpty) l.detail,
                    l.leftOut ? 'Left out' : l.source.label,
                  ].join(' · '),
                  subtitleMaxLines: 3,
                  stackTrailingOnLargeText: true,
                  trailing: Text(
                    inr(l.amountMinor),
                    style: context.tt.labelLarge!.copyWith(
                      color: l.leftOut ? c.textTertiary : null,
                      decoration: l.leftOut ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  chevron: true,
                  onTap: () => onLine(l),
                ),
            ],
          ),
        if (onSenior != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      section == TaxSection.d80Self
                          ? 'Someone in this cover is 60 or older'
                          : 'A parent covered is 60 or older',
                      style: context.tt.bodyMedium,
                    ),
                  ),
                  Switch.adaptive(
                    key: Key('tax-senior-${section.name}'),
                    value: senior,
                    onChanged: onSenior,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _LimitsFooter extends StatelessWidget {
  const _LimitsFooter({required this.summary});
  final IndiaTaxSummary summary;

  @override
  Widget build(BuildContext context) {
    final l = summary.limits;
    final style = context.tt.bodySmall!.copyWith(
      color: context.pc.textTertiary,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.xl,
        Space.gutter,
        0,
      ),
      child: l == null
          ? Text('Pulse has no limits for this year.', style: style)
          : SelectableText(
              'Limits from the ${l.act}, checked ${_day(l.checkedOn)}. Source: ${l.sources.first}',
              key: const Key('tax-limits-source'),
              style: style,
            ),
    );
  }
}

/// What a line is, who a health policy is for, and leave out or delete.
class _LineSheet extends ConsumerStatefulWidget {
  const _LineSheet({required this.line});
  final TaxLine line;

  @override
  ConsumerState<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends ConsumerState<_LineSheet> {
  bool _busy = false;

  Future<void> _apply(IndiaTaxPrefs Function(IndiaTaxPrefs) change) async {
    setState(() => _busy = true);
    try {
      await ref.read(indiaTaxPrefsProvider.notifier).change(change);
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t save that. Try again.')),
      );
    }
  }

  String get _explain {
    final l = widget.line;
    return switch (l.source) {
      TaxSource.paid => '${inr(l.paidMinor)} from payments linked to it.',
      TaxSource.expected =>
        '${inr(l.expectedMinor)} from its premium schedule in this year. No payment is linked yet.',
      TaxSource.paidAndExpected =>
        '${inr(l.paidMinor)} from linked payments and ${inr(l.expectedMinor)} still expected from its premium schedule.',
      TaxSource.yearly => 'The yearly amount you entered on the account. Change it there if it is off.',
      TaxSource.entered => 'You added this by hand.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final health = l.policyId != null && l.section.isHealth;
    final current = l.section == TaxSection.d80Parents
        ? HealthFor.parents
        : HealthFor.selfFamily;
    return SheetScaffold(
      title: l.title,
      subtitle: inr(l.amountMinor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_explain, style: context.tt.bodyMedium),
          if (l.enteredMinor != null) ...[
            const SizedBox(height: Space.sm),
            Text(
              '${inr(l.enteredMinor!)} in all. ${l.detail}.',
              style: context.tt.bodySmall!.copyWith(
                color: context.pc.textSecondary,
              ),
            ),
          ],
          if (health) ...[
            const FieldLabel('Who is this cover for?'),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final f in HealthFor.values)
                  Pill(
                    f.label,
                    key: Key('tax-for-${f.wire}'),
                    selected: current == f,
                    onTap: _busy || current == f
                        ? null
                        : () => _apply(
                            (p) => p.copyWith(
                              healthFor: {...p.healthFor, l.policyId!: f},
                            ),
                          ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: Space.xl),
          if (l.manualId != null)
            PrimaryButton(
              key: const Key('tax-item-delete'),
              label: 'Delete',
              icon: Icons.delete_outline_rounded,
              secondary: true,
              onPressed: _busy
                  ? null
                  : () => _apply(
                      (p) => p.copyWith(
                        manual: [
                          for (final m in p.manual)
                            if (m.id != l.manualId) m,
                        ],
                      ),
                    ),
            )
          else
            PrimaryButton(
              key: const Key('tax-leave-out'),
              label: l.leftOut ? 'Count it again' : 'Leave out of this summary',
              secondary: true,
              onPressed: _busy
                  ? null
                  : () => _apply(
                      (p) => p.copyWith(
                        leftOut: l.leftOut
                            ? ({...p.leftOut}..remove(l.key))
                            : {...p.leftOut, l.key},
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

/// Adds an item by hand to one financial year: an 80C item like school
/// fees, a health check-up, a health premium paid elsewhere, or an own NPS
/// contribution.
class TaxItemSheet extends ConsumerStatefulWidget {
  const TaxItemSheet({super.key, required this.fy, required this.kind});
  final IndiaFy fy;
  final ManualTaxKind kind;

  @override
  ConsumerState<TaxItemSheet> createState() => _TaxItemSheetState();
}

class _TaxItemSheetState extends ConsumerState<TaxItemSheet> {
  late ManualTaxKind _kind = widget.kind;
  final _label = TextEditingController();
  final _amount = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  int? get _minor => parseMinor(_amount.text);

  String? get _amountError {
    if (_amount.text.trim().isEmpty) return null;
    final v = _minor;
    if (v == null || v <= 0) return 'Enter an amount above zero';
    return null;
  }

  bool get _valid => !_busy && (_minor ?? 0) > 0;

  Future<void> _save() async {
    final amount = _minor;
    if (amount == null || amount <= 0) return;
    setState(() => _busy = true);
    final item = ManualTaxItem(
      id: newId('tax'),
      fyStartYear: widget.fy.startYear,
      kind: _kind,
      label: _label.text.trim(),
      amountMinor: amount,
    );
    try {
      await ref
          .read(indiaTaxPrefsProvider.notifier)
          .change((p) => p.copyWith(manual: [...p.manual, item]));
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t save that. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetScaffold(
      title: 'Add an item',
      subtitle: widget.fy.label,
      footer: PrimaryButton(
        key: const Key('tax-item-save'),
        label: 'Save item',
        loading: _busy,
        onPressed: _valid ? _save : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('What is it?'),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final k in ManualTaxKind.values)
                Pill(
                  k.label,
                  key: Key('tax-kind-${k.wire}'),
                  selected: _kind == k,
                  onTap: () => setState(() => _kind = k),
                ),
            ],
          ),
          const FieldLabel('Amount paid in this year'),
          TextField(
            key: const Key('tax-item-amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Amount',
              prefixIcon: const CurrencyPrefix('INR'),
              prefixIconConstraints: kCurrencyPrefixConstraints,
              errorText: _amountError,
              errorMaxLines: 2,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('tax-item-label'),
            controller: _label,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: _kind == ManualTaxKind.c80
                  ? 'Name (optional), like "School fees"'
                  : 'Name (optional)',
            ),
          ),
        ],
      ),
    );
  }
}
