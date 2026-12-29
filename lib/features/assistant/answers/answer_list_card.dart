/// The list body of an answer: title, filter chips with counts, then
/// date | logo | name | amount rows and a total row summed from them.
library;

import 'package:material_ui/material_ui.dart';

import '../../../core/ai/answer_card.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bank_mark.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/models.dart' show SpendCategory;
import 'answer_parts.dart';

const _months = [
  'JAN',
  'FEB',
  'MAR',
  'APR',
  'MAY',
  'JUN',
  'JUL',
  'AUG',
  'SEP',
  'OCT',
  'NOV',
  'DEC',
];

/// Card surface shared by the answer bodies: tone, not a heavy border.
class AnswerSurface extends StatelessWidget {
  const AnswerSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        Space.lg + 2,
        Space.lg + 2,
        Space.lg + 2,
        Space.md,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: c.border, width: 0.5),
        boxShadow: c.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF000000).withValues(alpha: 0.04),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: child,
    );
  }
}

class AnswerListCard extends StatefulWidget {
  const AnswerListCard({super.key, required this.card});
  final AnswerCard card;

  @override
  State<AnswerListCard> createState() => _AnswerListCardState();
}

class _AnswerListCardState extends State<AnswerListCard> {
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final card = widget.card;
    final f = card.filters.isEmpty ? null : card.filters[_filter];
    final rows = card.rowsFor(f);
    final dec = card.needsDecimals;
    final hasDates = card.rows.any((r) => r.date != null);
    return AnswerSurface(
      key: const Key('answer_list_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (card.listTitle != null) ...[
            Text(
              card.listTitle!,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.md),
          ],
          if (card.filters.length > 1) ...[
            // One row that scrolls sideways, so three filters never wrap
            // into a second line of chips.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (var i = 0; i < card.filters.length; i++) ...[
                    if (i > 0) const SizedBox(width: Space.sm),
                    AnswerChip(
                      '${card.filters[i].label} ${card.rowsFor(card.filters[i]).length}',
                      selected: i == _filter,
                      onTap: () => setState(() => _filter = i),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
          ],
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.lg),
              child: Text(
                'Nothing here.',
                style: tt.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ),
          for (final (i, r) in rows.indexed) ...[
            _Row(
              row: r,
              decimals: dec,
              dateColumn: hasDates,
              currency: card.currency,
            ),
            if (i < rows.length - 1 || card.showTotal)
              Divider(height: 1, thickness: 0.5, color: c.border),
          ],
          if (card.showTotal && rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md + 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${card.totalLabel.toUpperCase()} · ${_count(rows, card.rowNoun)}',
                      key: const Key('answer_total_label'),
                      style: tt.labelSmall?.copyWith(
                        color: c.textSecondary,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  // Shrinks to fit rather than overflow (huge totals, large
                  // text on a small phone).
                  AnswerAmountBox(
                    child: AmountText(
                      card.totalMinorFor(f) / 100,
                      key: const Key('answer_total'),
                      currency: card.currency,
                      size: 18,
                      decimals: dec,
                      animate: false,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// "2 PAYMENTS"; a folded "12 more payments" row counts as its 12.
  String _count(List<AnswerRow> rows, String noun) {
    var n = 0;
    for (final r in rows) {
      if (r.kind == AnswerRowKind.more) {
        n += int.tryParse(r.name.split(' ').first) ?? 1;
      } else {
        n += 1;
      }
    }
    final word = n == 1
        ? noun
        : noun.endsWith('y')
        ? '${noun.substring(0, noun.length - 1)}ies'
        : '${noun}s';
    return '$n ${word.toUpperCase()}';
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.row,
    required this.decimals,
    required this.dateColumn,
    this.currency = 'AED',
  });
  final AnswerRow row;
  final bool decimals;
  final bool dateColumn;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final r = row;
    final cat = SpendCategory.byId(r.categoryId ?? '') ?? SpendCategory.other;
    final Widget mark = switch (r.kind) {
      AnswerRowKind.bank => BankMark(
        issuer: r.issuer ?? r.name.replaceAll(RegExp(r' ••\d+$'), ''),
        size: 40,
      ),
      // A category row (spend by category) shows that category's own
      // icon, not a merchant monogram.
      AnswerRowKind.other => CategoryIcon.well(cat, size: 40),
      AnswerRowKind.more => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.more_horiz_rounded, color: c.textSecondary),
      ),
      AnswerRowKind.merchant => MerchantMark(
        merchant: r.name.replaceAll(RegExp(r' ••\d+$'), ''),
        // Neutral when unknown: guessing Bills could also resolve the
        // wrong shop-logo domain.
        category: cat,
        size: 40,
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Row(
        children: [
          if (dateColumn)
            SizedBox(
              width: 44,
              child: r.date == null || r.kind == AnswerRowKind.more
                  ? const SizedBox.shrink()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${r.date!.day}',
                          style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          _months[r.date!.month - 1],
                          style: tt.labelSmall?.copyWith(
                            color: c.textSecondary,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
            ),
          mark,
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                ),
                if (r.detail != null && r.detail!.isNotEmpty)
                  Text(
                    r.detail!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodySmall?.copyWith(
                      color: r.flagged ? c.warning : c.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          if (r.trailingLabel != null)
            Flexible(
              child: Text(
                r.trailingLabel!,
                textAlign: TextAlign.end,
                style: tt.titleSmall?.copyWith(
                  color: r.trailingUrgent ? c.warning : c.accent,
                ),
              ),
            )
          else
            AnswerAmountBox(
              child: AmountText(
                r.amountMinor / 100,
                currency: currency,
                size: 16,
                decimals: decimals,
                animate: false,
              ),
            ),
        ],
      ),
    );
  }
}
