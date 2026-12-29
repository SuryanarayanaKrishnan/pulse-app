import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/source/payment_source_provider.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../assistant/assistant_sheet.dart' show showAssistant;
import '../budgets/export_action.dart';
import '../coach/coach.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;
import '../home/dashboard/dashboard_controller.dart' show dashboardProvider;
import '../tour/intro/intro_marks.dart';
import '../transactions/scan_receipt_sheet.dart';
import '../transactions/tx_detail_sheet.dart';
import '../voice/voice_sheet.dart' show showVoiceLog;
import '../wallet/add_sheets.dart' show AddCardSheet;
import 'claims_entry.dart';
import 'feature_catalog.dart';
import 'feature_news.dart';
import 'widget_how_to_sheet.dart';

/// Search: one field for every screen and setting, plus your cards and your
/// spending once you type two letters. With nothing typed it lists every
/// feature, so nothing is hidden three taps deep.
///
/// Opened from a screen that has a walkthrough, it also offers "Show me
/// around", so the help button does not need its own corner of the header.
Future<void> showAllFeaturesSheet(BuildContext context) {
  noteIntroFact(context, IntroFact.openedSearch);
  return showPulseSheet<void>(
    context,
    full: true,
    builder: (_) => AllFeaturesSheet(from: context),
  );
}

class AllFeaturesSheet extends ConsumerStatefulWidget {
  const AllFeaturesSheet({super.key, this.from});

  /// The screen that opened Search; its walkthrough can be replayed.
  final BuildContext? from;
  @override
  ConsumerState<AllFeaturesSheet> createState() => _AllFeaturesSheetState();
}

class _AllFeaturesSheetState extends ConsumerState<AllFeaturesSheet> {
  String _q = '';
  bool _exporting = false;

  Future<void> _open(PulseFeature f) async {
    // Opened: no longer new.
    unawaited(ref.read(featureNewsProvider.notifier).noteUsed(f.id));
    // The sheet sits on the root navigator; close it, then go.
    final router = GoRouter.of(context);
    final nav = Navigator.of(context);
    final action = f.action;
    if (action == FeatureAction.exportExcel ||
        action == FeatureAction.exportCsv) {
      // The share sheet opens over Search; Search closes behind it. One
      // export at a time, however often the row is tapped.
      if (_exporting) return;
      _exporting = true;
      await exportSpreadsheet(
        context,
        ref,
        action == FeatureAction.exportExcel
            ? ExportFormat.xlsx
            : ExportFormat.csv,
      );
      if (mounted) nav.pop();
      return;
    }
    nav.pop();
    if (action != null) {
      _run(nav.context, action, router);
      return;
    }
    // A tab is switched to, not stacked on top of itself.
    if (f.isTab) {
      router.go(f.route);
    } else {
      router.push(f.route);
    }
  }

  /// A sheet feature opens where the + button would open it.
  void _run(BuildContext root, FeatureAction action, GoRouter router) {
    switch (action) {
      case FeatureAction.askPulse:
        showAssistant(root);
      case FeatureAction.quickAdd:
        if (demoTakesOver(root, DemoAction.addPayment)) return;
        showPulseSheet<void>(root, builder: (_) => const AddManualTxSheet());
      case FeatureAction.insuranceClaims:
        openClaimsEntry(root);
      case FeatureAction.scanCard:
        if (demoTakesOver(root, DemoAction.cards)) return;
        showPulseSheet<void>(
          root,
          full: true,
          builder: (_) => const AddCardSheet(),
        );
      case FeatureAction.voice:
        // Asks to "Make it yours" in the demo by itself.
        showVoiceLog(root);
      case FeatureAction.scanReceipt:
        if (demoTakesOver(root, DemoAction.addPayment)) return;
        showPulseSheet<void>(root, builder: (_) => const ScanReceiptSheet());
      case FeatureAction.customiseHome:
        router.go(Routes.home);
        ProviderScope.containerOf(
          root,
          listen: false,
        ).read(dashboardProvider.notifier).setEditing(true);
      case FeatureAction.homeWidget:
        showWidgetHowTo(root);
      case FeatureAction.exportExcel:
      case FeatureAction.exportCsv:
        // Run in [_open], before Search closes.
        break;
    }
  }

  bool get _canTour {
    final f = widget.from;
    return f != null && f.mounted && CoachHost.isAvailable(f);
  }

  void _tour() {
    final f = widget.from!;
    Navigator.of(context).pop();
    CoachHost.replay(f);
  }

  void _openCard() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(Routes.cards);
  }

  void _openTx(Transaction t) {
    final nav = Navigator.of(context);
    nav.pop();
    showPulseSheet<void>(nav.context, builder: (_) => TxDetailSheet(tx: t));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final news = ref.watch(featureNewsProvider);
    final hits = [
      for (final f in pulseFeatures)
        if (f.matches(_q, isNew: news.isNew(f))) f,
    ];
    final q = _q.trim().toLowerCase();
    final cards = q.length < 2
        ? const <CreditCard>[]
        : [
            for (final k
                in ref.watch(myCardsProvider).value ?? const <CreditCard>[])
              if ('${k.issuer} ${k.name} ${k.last4}'.toLowerCase().contains(q))
                k,
          ];
    final spend = q.length < 2
        ? const <Transaction>[]
        : [
            for (final t
                in ref.watch(transactionsProvider).value ??
                    const <Transaction>[])
              if (t.merchant.toLowerCase().contains(q)) t,
          ].take(6).toList();
    final groups = <String>[];
    for (final f in hits) {
      if (!groups.contains(f.group)) groups.add(f.group);
    }
    return SheetScaffold(
      title: 'Search',
      subtitle: 'Settings, screens, cards and spending. Try "gmail" or "dark".',
      // SheetScaffold already scrolls; a nested ListView here fought it and
      // made the sheet bounce back up.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('features-search'),
            onChanged: (v) => setState(() => _q = v),
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Search Pulse',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: Space.md),
          if (_q.trim().isEmpty && _canTour)
            RowGroup(
              padding: EdgeInsets.zero,
              indent: ListRow.leadingInset,
              children: [
                ListRow(
                  key: const Key('search-tour'),
                  leading: IconWell(Icons.explore_outlined, color: c.accent),
                  title: 'Show me around this screen',
                  subtitle: 'A quick walkthrough of what is here',
                  chevron: true,
                  onTap: _tour,
                ),
              ],
            ),
          if (hits.isEmpty && cards.isEmpty && spend.isEmpty)
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Text(
                'Nothing matches "$_q".',
                textAlign: TextAlign.center,
                style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
              ),
            ),
          for (final g in groups) ...[
            Padding(
              padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xs),
              child: Text(
                g.toUpperCase(),
                style: context.tt.labelSmall!.copyWith(
                  color: c.textTertiary,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            RowGroup(
              padding: EdgeInsets.zero,
              indent: ListRow.leadingInset,
              children: [
                for (final f in hits.where((f) => f.group == g))
                  ListRow(
                    key: Key('feature-${f.id}'),
                    leading: IconWell(f.icon, color: c.calm),
                    title: f.title,
                    subtitle: f.subtitle,
                    trailing: news.isNew(f)
                        ? NewMark(key: Key('new-${f.id}'))
                        : null,
                    chevron: true,
                    onTap: () => _open(f),
                  ),
              ],
            ),
          ],
          if (cards.isNotEmpty) ...[
            _groupLabel(context, 'Cards'),
            RowGroup(
              padding: EdgeInsets.zero,
              indent: ListRow.leadingInset,
              children: [
                for (final k in cards)
                  ListRow(
                    key: Key('search-card-${k.id}'),
                    leading: IconWell(
                      Icons.credit_card_outlined,
                      color: c.calm,
                    ),
                    title: '${k.issuer} ${k.name}',
                    subtitle: '••${k.last4}',
                    chevron: true,
                    onTap: _openCard,
                  ),
              ],
            ),
          ],
          if (spend.isNotEmpty) ...[
            _groupLabel(context, 'Spending'),
            RowGroup(
              padding: EdgeInsets.zero,
              indent: ListRow.leadingInset,
              children: [
                for (final t in spend)
                  ListRow(
                    key: Key('search-tx-${t.id}'),
                    leading: MerchantMark.forTx(t),
                    title: t.merchant,
                    subtitle: sourceOfTx(ref, t).label,
                    chevron: true,
                    onTap: () => _openTx(t),
                  ),
              ],
            ),
          ],
          const SizedBox(height: Space.lg),
        ],
      ),
    );
  }
}

Widget _groupLabel(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xs),
  child: Text(
    text.toUpperCase(),
    style: context.tt.labelSmall!.copyWith(
      color: context.pc.textTertiary,
      letterSpacing: 0.8,
    ),
  ),
);

/// The small "New" beside a feature that came in this phone's latest update
/// and has not been opened yet ([FeatureNews]).
class NewMark extends StatelessWidget {
  const NewMark({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      label: 'New',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Text(
          'New',
          style: context.tt.labelSmall!.copyWith(
            color: c.accent,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
