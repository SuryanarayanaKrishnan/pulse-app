import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/providers.dart' show kvStoreProvider;
import '../../core/analytics/analytics.dart';
import '../../core/engine/budget_file.dart';
import '../../core/engine/sheet_import.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/budget_import_service.dart';
import '../../data/everything_found_providers.dart'
    show foundOfferOpenProvider, markHistoryFound;
import '../../data/models.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart' show recurringTodayProvider;

/// A Google Sheets link that could not be read, with what to do about it.
class SheetLinkException implements Exception {
  const SheetLinkException(this.message);
  final String message;
}

/// Downloads a Google Sheet as a workbook. Works for sheets shared as
/// "anyone with the link", with no sign-in. A private sheet answers with
/// Google's sign-in page, which is reported as private.
Future<Uint8List> fetchSheetFromGoogle(String id) async {
  try {
    final r =
        await Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)))
            .get<List<int>>(
              'https://docs.google.com/spreadsheets/d/$id/export?format=xlsx',
              options: Options(
                responseType: ResponseType.bytes,
                // A stalled connection says so instead of spinning for ever.
                sendTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 30),
              ),
            );
    final bytes = Uint8List.fromList(r.data ?? const []);
    // A private sheet answers with Google's sign-in page, not a workbook.
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B)
      throw const SheetLinkException(_privateSheet);
    return bytes;
  } on DioException catch (e) {
    final code = e.response?.statusCode;
    if (code == 401 || code == 403 || code == 404)
      throw const SheetLinkException(_privateSheet);
    throw const SheetLinkException(
      'Could not reach Google Sheets. Check your connection, or download the sheet as Excel '
      'and choose the file instead. Files work without a connection.',
    );
  }
}

/// Set only by the simulator journey (integration_test), which has no
/// person to share a real sheet: it hands back a synthetic workbook for one
/// made-up sheet id and calls Google for every other.
@visibleForTesting
Future<Uint8List> Function(String sheetId)? debugSheetFetcher;

final sheetFetcherProvider =
    Provider<Future<Uint8List> Function(String sheetId)>(
      (ref) => debugSheetFetcher ?? fetchSheetFromGoogle,
    );

const _privateSheet =
    'That sheet is private, so Pulse cannot open it from the link. Easiest: in the Google Sheets app tap ⋮, '
    'then Share & export > Send a copy > Excel, save it to Files, and tap Choose a file above. '
    'Or set its sharing to "Anyone with the link can view" and paste the link again.';

String? sheetIdFromLink(String link) =>
    RegExp(r'/spreadsheets/d/([a-zA-Z0-9_-]{20,})').firstMatch(link)?.group(1);

/// Bring a budget kept in Excel, Google Sheets or a CSV into Pulse: pick the
/// file, check how each line maps, import. Free: it is what gets someone
/// from their old sheet to a working Pulse.
class BudgetImportScreen extends ConsumerStatefulWidget {
  const BudgetImportScreen({super.key});
  @override
  ConsumerState<BudgetImportScreen> createState() => _BudgetImportScreenState();
}

class _BudgetImportScreenState extends ConsumerState<BudgetImportScreen> {
  final _link = TextEditingController();
  bool _busy = false, _history = true, _keepNames = false;
  String? _error, _source;
  SheetAnalysis? _analysis;
  List<LabelMapping> _mappings = const [];
  List<SpendCategory> _targets = const [];

  /// Every payment the import would bring in, with Pulse's mark on each.
  List<ImportPreviewRow>? _preview;

  /// Rows the person unticked, and duplicates they ticked back in.
  final Set<int> _skip = {}, _force = {};

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'xls', 'csv', 'tsv', 'txt'],
      );
    } on Object {
      if (mounted)
        setState(
          () => _error = 'Could not open Files. Check that Pulse is allowed to see it, then try again.',
        );
      return;
    }
    final f = files.firstOrNull;
    if (f == null) return;
    Uint8List bytes;
    try {
      bytes = await f.readAsBytes();
    } on Object {
      final path = f.path;
      try {
        bytes = await File(path!).readAsBytes();
      } on Object {
        if (mounted) {
          setState(
            () => _error =
                'Could not open that file from Files. If it is in iCloud Drive, open it in Files '
                'first so it downloads to this phone, then choose it again.',
          );
        }
        return;
      }
    }
    await _read(bytes, f.name, 'file');
  }

  Future<void> _fromLink() async {
    final id = sheetIdFromLink(_link.text);
    if (id == null) {
      setState(() => _error = 'That does not look like a Google Sheets link.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await ref.read(sheetFetcherProvider)(id);
      await _read(bytes, 'sheet.xlsx', 'link');
    } on SheetLinkException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'We could not open that sheet. Download it as Excel and choose the file instead.';
        });
      }
    }
  }

  Future<void> _read(Uint8List bytes, String name, String source) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final a = analyzeSheets(readBudgetFile(bytes, name));
      if (a.isEmpty) {
        setState(() {
          _busy = false;
          _error = a.warnings.isEmpty
              ? 'We could not find a budget in that file. It needs a category column and an amount or month columns.'
              : a.warnings.first;
        });
        return;
      }
      final svc = ref.read(budgetImportServiceProvider);
      final maps = await svc.proposeMappings(a, keepOwnNames: _keepNames);
      final custom = await ref.read(repositoryProvider).categories();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _analysis = a;
        _mappings = maps;
        _source = source;
        _targets = [
          ...SpendCategory.defaults,
          const SpendCategory(
            'other_income',
            'Other Income',
            kind: CategoryKind.income,
          ),
          ...custom,
        ];
      });
      await _refreshPreview();
    } on FormatException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } on Object {
      setState(() {
        _busy = false;
        _error = 'We could not read that file. Export it as .xlsx or CSV and try again.';
      });
    }
  }

  Future<void> _remap() async {
    final a = _analysis;
    if (a == null) return;
    final maps = await ref
        .read(budgetImportServiceProvider)
        .proposeMappings(a, keepOwnNames: _keepNames);
    if (mounted) setState(() => _mappings = maps);
    await _refreshPreview();
  }

  /// Re-reads what each payment would do; the marks follow the mapping.
  Future<void> _refreshPreview() async {
    final a = _analysis;
    if (a == null) return;
    try {
      final rows = await ref
          .read(budgetImportServiceProvider)
          .previewHistory(a, _mappings);
      if (!mounted) return;
      setState(() {
        _preview = rows;
        _skip.clear();
        _force.clear();
      });
    } on Object {
      // The preview is a help, not a gate: without it the import still
      // skips what Pulse already has.
      if (mounted) setState(() => _preview = null);
    }
  }

  bool _included(ImportPreviewRow r) => r.check.verdict == ImportVerdict.add
      ? !_skip.contains(r.index)
      : _force.contains(r.index);

  void _toggle(ImportPreviewRow r) {
    final set = r.check.verdict == ImportVerdict.add ? _skip : _force;
    set.contains(r.index) ? set.remove(r.index) : set.add(r.index);
  }

  Future<void> _import() async {
    final a = _analysis!;
    setState(() => _busy = true);
    try {
      final r = await ref
          .read(budgetImportServiceProvider)
          .apply(
            a,
            _mappings,
            importHistory: _history,
            skip: {..._skip},
            force: {..._force},
          );
      final n = _mappings.length;
      ref
          .read(analyticsProvider)
          .track(
            AnalyticsEvent.budgetImported(
              source: _source ?? 'file',
              history: _history && r.transactionsAdded > 0,
              items: n < 8 ? 'few' : (n < 25 ? 'some' : 'many'),
            ),
          );
      invalidateBudgetPlan(ref);
      ref.invalidate(categoriesProvider);
      ref.invalidate(transactionsProvider);
      if (!mounted) return;
      final parts = [
        if (r.limitsSet > 0)
          '${r.limitsSet} budget ${r.limitsSet == 1 ? 'amount' : 'amounts'}',
        if (r.transactionsAdded > 0)
          '${r.transactionsAdded} ${r.transactionsAdded == 1 ? 'payment' : 'payments'}',
        if (r.categoriesCreated > 0)
          '${r.categoriesCreated} new ${r.categoriesCreated == 1 ? 'category' : 'categories'}',
      ];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            parts.isEmpty
                ? 'Nothing new to import.'
                : 'Imported ${parts.join(', ')}.',
          ),
        ),
      );
      if (r.transactionsAdded > 0) {
        // History was brought in: Home/setup offer "Everything found" for
        // the next 30 days, as after a Gmail fill or a statement.
        await markHistoryFound(
          ref.read(kvStoreProvider),
          ref.read(recurringTodayProvider),
        );
        ref.invalidate(foundOfferOpenProvider);
      }
      if (!mounted) return;
      // True when payments came in, so onboarding can show what was found.
      context.pop(r.transactionsAdded > 0);
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'The import did not finish. Nothing was lost; try again.';
      });
    }
  }

  String _targetLabel(ImportTarget t) => switch (t) {
    ExistingTarget(:final category) => category.label,
    NewTarget(:final name) => 'New: $name',
    SkipTarget() => 'Skip',
  };

  Future<void> _choose(LabelMapping m) async {
    final picked = await showPulseSheet<ImportTarget>(
      context,
      full: true,
      builder: (ctx) => SheetScaffold(
        title: m.label.label,
        subtitle: 'Where should this go?',
        child: Column(
          children: [
            ListRow(
              leading: const IconWell(Icons.add_circle_outline_rounded),
              title: 'Keep as its own category',
              subtitle: m.label.label,
              onTap: () => Navigator.pop(ctx, NewTarget(m.label.label)),
            ),
            ListRow(
              leading: const IconWell(Icons.block_rounded),
              title: 'Skip it',
              onTap: () => Navigator.pop(ctx, const SkipTarget()),
            ),
            for (final c in _targets)
              ListRow(
                leading: CategoryIcon.well(c),
                title: c.label,
                onTap: () => Navigator.pop(ctx, ExistingTarget(c)),
              ),
          ],
        ),
      ),
    );
    if (picked != null) {
      setState(() => m.target = picked);
      await _refreshPreview();
    }
  }

  Future<void> _showPayments() async {
    final rows = _preview;
    if (rows == null || rows.isEmpty) return;
    await showPulseSheet<void>(
      context,
      full: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final c = ctx.pc;
          return SheetScaffold(
            title: 'Payments to bring in',
            subtitle:
                'Ticked ones come in. Pulse leaves out payments it already has, '
                'so nothing is counted twice; tick one if it really is new.',
            child: Column(
              children: [
                for (final r in rows)
                  ListRow(
                    key: Key('import_row_${r.index}'),
                    leading: Checkbox.adaptive(
                      value: _included(r),
                      onChanged: (_) {
                        setSheet(() => _toggle(r));
                        setState(() {});
                      },
                    ),
                    title: r.tx.merchant,
                    subtitle: _rowSub(r),
                    trailing: Text(
                      '${r.tx.isIncome ? '+' : ''}${_rowAmount(r.tx)}',
                      style: ctx.tt.bodyMedium!.copyWith(
                        color: r.tx.isIncome ? c.positive : c.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    onTap: () {
                      setSheet(() => _toggle(r));
                      setState(() {});
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  // Each row in its own currency; AED reads exactly as before.
  static String _rowAmount(ImportedTransaction t) =>
      Money.fmt(t.amountMinor / 100, t.currency);

  String _rowSub(ImportPreviewRow r) {
    final d = r.tx.date;
    final day = '${d.day} ${_months[d.month - 1]} ${d.year}';
    final mark = switch (r.check.verdict) {
      ImportVerdict.add => r.tx.category.label,
      ImportVerdict.alreadyInPulse =>
        'Already in Pulse${r.check.matchMerchant == null ? '' : ': ${r.check.matchMerchant}'}',
      ImportVerdict.alreadyImported => 'Imported before',
    };
    return '$day · $mark';
  }

  static const _months = [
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

  String? _paymentsSummary() {
    final rows = _preview;
    if (rows == null || rows.isEmpty) return null;
    final coming = rows.where(_included).length;
    final have = rows
        .where((r) => r.check.verdict == ImportVerdict.alreadyInPulse)
        .length;
    final before = rows
        .where((r) => r.check.verdict == ImportVerdict.alreadyImported)
        .length;
    return [
      '$coming coming in',
      if (have > 0) '$have already in Pulse',
      if (before > 0) '$before imported before',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final a = _analysis;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import my sheet'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.pop(),
        ),
      ),
      body: a == null ? _picker(c) : _review(c, a),
      bottomNavigationBar: a == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  Space.md,
                ),
                child: PrimaryButton(
                  key: const Key('import_apply'),
                  label: 'Import',
                  loading: _busy,
                  onPressed: _import,
                ),
              ),
            ),
    );
  }

  Widget _picker(PulseColors c) => ListView(
    padding: const EdgeInsets.fromLTRB(
      Space.gutter,
      Space.sm,
      Space.gutter,
      Space.xxxl,
    ),
    children: [
      Text(
        'Keep your progress. Bring in the budget or spending you already track in Excel, Google Sheets, '
        'a CSV, or an export from another budget app, with its categories and past months. '
        'Pulse shows every payment first and leaves out ones it already has.',
        style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
      ),
      const SizedBox(height: Space.xl),
      PrimaryButton(
        key: const Key('import_pick'),
        label: 'Choose a file',
        icon: Icons.upload_file_outlined,
        loading: _busy,
        onPressed: _pickFile,
      ),
      const SizedBox(height: Space.xl),
      Text('Or paste a Google Sheets link', style: context.tt.titleSmall),
      const SizedBox(height: Space.sm),
      TextField(
        key: const Key('import_link'),
        controller: _link,
        keyboardType: TextInputType.url,
        // The keyboard's Go reads the sheet, and while typing the page keeps
        // "Read the sheet" in view above the keyboard.
        textInputAction: TextInputAction.go,
        scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 140),
        decoration: const InputDecoration(
          hintText: 'https://docs.google.com/spreadsheets/d/…',
        ),
        onSubmitted: (_) => _fromLink(),
      ),
      const SizedBox(height: Space.sm),
      PrimaryButton(
        label: 'Read the sheet',
        secondary: true,
        onPressed: _busy ? null : _fromLink,
      ),
      // Right under the button that caused it, where the eye already is.
      if (_error != null) ...[
        const SizedBox(height: Space.md),
        Text(
          _error!,
          key: const Key('import_error'),
          style: context.tt.bodyMedium!.copyWith(color: c.negative),
        ),
      ],
      const SizedBox(height: Space.sm),
      Text(
        'Excel and CSV files from Files work on this phone with no sign-in. A link needs a connection and the sheet shared as '
        '"Anyone with the link can view"; Pulse reads it once and keeps no connection to it.',
        style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
      ),
    ],
  );

  Widget _review(PulseColors c, SheetAnalysis a) {
    final months = a.historyMonths;
    final bits = [
      '${_mappings.length} ${_mappings.length == 1 ? 'line' : 'lines'}',
      if (a.transactions.isNotEmpty)
        '${a.transactions.length} ${a.transactions.length == 1 ? 'payment' : 'payments'}',
      if (months > 0) '$months ${months == 1 ? 'month' : 'months'} of history',
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            Space.md,
          ),
          child: Text(
            'We found ${bits.join(' · ')}. Check where each line goes.',
            style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
          ),
        ),
        for (final w in a.warnings)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.sm,
            ),
            child: Text(
              w,
              style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
            ),
          ),
        SwitchListTile.adaptive(
          key: const Key('import_keep_names'),
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          title: const Text('Keep my own category names'),
          subtitle: const Text('Only exact matches join Pulse categories.'),
          value: _keepNames,
          onChanged: (v) {
            setState(() => _keepNames = v);
            _remap();
          },
        ),
        if (a.transactions.isNotEmpty ||
            a.labels.values.any((l) => l.actual.isNotEmpty))
          SwitchListTile.adaptive(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: Space.gutter,
            ),
            title: const Text('Bring in my history'),
            subtitle: const Text(
              'Past payments, so charts and rollovers carry on.',
            ),
            value: _history,
            onChanged: (v) => setState(() => _history = v),
          ),
        if (_history && _paymentsSummary() != null)
          RowGroup(
            indent: 0,
            children: [
              ListRow(
                key: const Key('import_payments'),
                leading: const IconWell(Icons.receipt_long_outlined),
                title: 'See the payments',
                subtitle: _paymentsSummary(),
                chevron: true,
                onTap: _showPayments,
              ),
            ],
          ),
        const SizedBox(height: Space.sm),
        RowGroup(
          indent: 0,
          children: [
            for (final m in _mappings)
              ListRow(
                key: Key('map_${m.label.label}'),
                title: m.label.label,
                subtitle: _sub(m),
                trailing: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(
                    _targetLabel(m.target),
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.bodyMedium!.copyWith(
                      color: m.target is SkipTarget ? c.textTertiary : c.accent,
                    ),
                  ),
                ),
                chevron: true,
                onTap: () => _choose(m),
              ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(Space.gutter),
            child: Text(
              _error!,
              style: context.tt.bodyMedium!.copyWith(color: c.negative),
            ),
          ),
      ],
    );
  }

  String? _sub(LabelMapping m) {
    final l = m.label;
    final amounts = l.budget.values.where((v) => v > 0).toList();
    final parts = [
      if (l.group.isNotEmpty)
        l.group[0].toUpperCase() + l.group.substring(1).toLowerCase(),
      if (amounts.isNotEmpty)
        // A budget amount, in the home currency (#583).
        '${Money.fmt(amounts.last / 100, ref.watch(homeCurrencyProvider).code, decimals: false)} a month',
      if (l.txCount > 0)
        '${l.txCount} ${l.txCount == 1 ? 'payment' : 'payments'}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}
