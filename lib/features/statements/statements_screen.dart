import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/plural.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/statement_passwords.dart';
import '../../core/router/router.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/cloud_access.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/providers.dart';
import '../../data/statements.dart';
import '../reports/last_month_card.dart';
import 'statement_actions.dart';
import '../../core/privacy/secure_screen.dart';

String _period(Statement s) {
  final a = s.periodStart, b = s.periodEnd;
  if (a == null || b == null) return s.filename ?? 'Statement';
  if (a.month == b.month) {
    return '${a.day}–${DateFormat('d MMM').format(b)}';
  }
  return '${DateFormat('d MMM').format(a)} – ${DateFormat('d MMM').format(b)}';
}

String _via(Statement s) => s.source == 'gmail' ? 'Gmail' : 'Upload';

/// Monthly close: every statement reconciled against what Pulse captured.
class StatementsScreen extends ConsumerStatefulWidget {
  const StatementsScreen({super.key});
  @override
  ConsumerState<StatementsScreen> createState() => _StatementsScreenState();
}

class _StatementsScreenState extends ConsumerState<StatementsScreen> {
  bool _closed = false;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final statements = ref.watch(statementsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Check my statements'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(),
        ),
      ),
      body: AsyncView<List<Statement>>(
        value: statements,
        onRetry: () => ref.invalidate(statementsProvider),
        builder: (all) {
          // The month being closed: the latest statement period.
          final ends = [for (final s in all) ?s.periodEnd]..sort();
          final month = ends.isEmpty ? DateTime.now() : ends.last;
          bool inMonth(Statement s) =>
              s.periodEnd == null ||
              (s.periodEnd!.year == month.year &&
                  s.periodEnd!.month == month.month);
          final current = all.where(inMonth).toList();
          final earlier = all.where((s) => !inMonth(s)).toList();
          final needs = current.where((s) => s.needsAttention).toList();
          final rest = current.where((s) => !s.needsAttention).toList();
          final monthName = DateFormat('MMMM').format(month);
          return ListView(
            padding: const EdgeInsets.only(bottom: Space.xxxl),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$monthName close', style: context.tt.bodySmall),
                    const SizedBox(height: Space.xs),
                    Text(
                      current.isEmpty
                          ? 'No statements yet.'
                          : '${counted(current.length, 'statement')} in. '
                                '${needs.isEmpty ? 'All match.' : '${needs.length} ${needs.length == 1 ? 'thing needs' : 'things need'} you.'}',
                      style: context.tt.headlineMedium,
                    ),
                  ],
                ),
              ),
              const LastMonthOffer(),
              if (needs.isNotEmpty) ...[
                const SizedBox(height: Space.xl),
                for (final s in needs)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.gutter,
                      0,
                      Space.gutter,
                      Space.md,
                    ),
                    child: _NeedsYou(s),
                  ),
              ],
              ..._byCard(current),
              if (rest.isNotEmpty) ...[
                const SectionHeader('This month'),
                RowGroup(children: [for (final s in rest) _StatementRow(s)]),
              ],
              const SectionHeader('Sources'),
              const _Sources(),
              const SectionHeader('Statement passwords'),
              const _Passwords(),
              if (earlier.isNotEmpty) ...[
                const SectionHeader('Earlier'),
                RowGroup(children: [for (final s in earlier) _StatementRow(s)]),
              ],
              const SizedBox(height: Space.xxl),
              if (current.isEmpty)
                Padding(
                  padding: screenPad,
                  child: Text(
                    'Nothing to close yet. Add a statement above and '
                    'Pulse will check every line against what it captured.',
                    key: const Key('statements_empty_close_note'),
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                Padding(
                  padding: screenPad,
                  child: PrimaryButton(
                    label: _closed
                        ? '$monthName closed'
                        : (needs.isEmpty
                              ? 'Close $monthName'
                              : 'Close $monthName · ${needs.length} left'),
                    secondary: needs.isNotEmpty || _closed,
                    onPressed: needs.isEmpty && !_closed
                        ? () {
                            Haptics.success();
                            setState(() => _closed = true);
                          }
                        : null,
                  ),
                ),
              if (current.isNotEmpty && needs.isEmpty && !_closed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.sm,
                    Space.gutter,
                    0,
                  ),
                  child: Text(
                    'Every statement matches what Pulse captured.',
                    style: context.tt.bodySmall!.copyWith(color: c.positive),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One tile per card: how much of its latest statement Pulse had already
/// captured. Tap for the missing and extra lines.
List<Widget> _byCard(List<Statement> current) {
  final latest = <String, Statement>{};
  for (final s in current) {
    if (s.parse != ParseStatus.parsed) continue;
    final key = s.accountId ?? s.accountLabel;
    final seen = latest[key];
    final a = s.periodEnd, b = seen?.periodEnd;
    if (seen == null || (a != null && (b == null || a.isAfter(b)))) {
      latest[key] = s;
    }
  }
  if (latest.isEmpty) return const [];
  return [
    const SectionHeader('Matched by card'),
    const SizedBox(height: Space.sm),
    SummaryGrid(
      key: const Key('matched_by_card'),
      tiles: [for (final s in latest.values) _CardMatchTile(s)],
    ),
  ];
}

class _CardMatchTile extends ConsumerWidget {
  const _CardMatchTile(this.s);
  final Statement s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final r = ref.watch(_reconProvider(s.id)).value;
    final pct = r?.matchedPercent;
    // Nothing captured to compare with (a first statement): its payments
    // filled the past. That is the point, not something missing.
    final filled = r != null && pct == null && r.capturedOnly.isEmpty;
    final parts = r == null
        ? 'Checking'
        : filled
        ? '${r.missing} added from the statement'
        : [
            if (r.missing > 0) '${r.missing} missing',
            if (r.extra > 0) '${r.extra} extra',
          ].join(' · ');
    return SummaryTile(
      key: Key('match_tile_${s.id}'),
      icon: Icons.credit_card_rounded,
      label: s.accountLabel,
      // Two lines: one cut card names to "Emirates NBD Cur…", so two
      // cards from one bank could not be told apart (#440).
      labelMaxLines: 2,
      value: r == null
          ? '–'
          : filled
          ? 'Filled in'
          : (pct == null ? 'No match yet' : '$pct%'),
      caption: r == null ? parts : (parts.isEmpty ? 'Nothing missing' : parts),
      captionColor: r != null && !r.clean && !filled ? c.warning : null,
      onTap: () => showPulseSheet<void>(
        context,
        full: true,
        builder: (_) => ReconciliationSheet(statement: s),
      ),
    );
  }
}

class _StatementRow extends ConsumerWidget {
  const _StatementRow(this.s);
  final Statement s;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final (label, color) = switch (s.state) {
      CloseState.matched => ('Matched', c.positive),
      CloseState.processing => ('Reading', c.textSecondary),
      CloseState.imported => ('Imported', c.textSecondary),
      CloseState.mismatch => ('Mismatch', c.warning),
      CloseState.needsPassword => ('Locked', c.warning),
      CloseState.needsAccount => ('Needs account', c.warning),
      CloseState.failed => ('Unreadable', c.negative),
    };
    return ListRow(
      leading: Dot(color),
      title: s.accountLabel,
      subtitle: '${_period(s)} · ${_via(s)}',
      trailing: s.cardNotSet && s.parse == ParseStatus.parsed
          ? TextButton(
              key: Key('statement_set_card_${s.id}'),
              onPressed: () => setStatementCard(context, ref, s.id),
              child: const Text('Set card'),
            )
          : Text(label, style: context.tt.bodyMedium!.copyWith(color: color)),
      onTap: s.parse == ParseStatus.parsed
          ? () => showPulseSheet<void>(
              context,
              full: true,
              builder: (_) => ReconciliationSheet(statement: s),
            )
          : null,
    );
  }
}

/// A statement that needs the user, styled after the Reconcile artboard.
class _NeedsYou extends ConsumerWidget {
  const _NeedsYou(this.s);
  final Statement s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final bank = institutionName(s.institution);
    final (message, action, onAction) = switch (s.state) {
      CloseState.mismatch => (
        'Off by ${Money.aed(s.diff?.abs() ?? 0)} against what Pulse captured',
        'Review',
        () => showPulseSheet<void>(
          context,
          full: true,
          builder: (_) => ReconciliationSheet(statement: s),
        ),
      ),
      CloseState.needsPassword => (
        'The PDF is locked. Add your $bank statement password once.',
        'Add password',
        () => showPulseSheet<void>(
          context,
          builder: (_) =>
              PasswordSheet(institution: s.institution, statementId: s.id),
        ),
      ),
      CloseState.needsAccount => (
        'Pulse could not tell which account this is.',
        'Try again',
        () => ref
            .read(repositoryProvider)
            .reprocessStatement(s.id)
            .then((_) => ref.invalidate(statementsProvider))
            .catchError((Object _) => ref.invalidate(statementsProvider)),
      ),
      _ => (
        s.parseError ??
            'This file could not be read. Choose it again, or download the '
                'statement as a PDF or CSV.',
        'Upload another',
        () => uploadStatement(context, ref),
      ),
    };
    return SurfaceCard(
      borderColor: c.warning.withValues(alpha: 0.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Dot(c.warning),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.accountLabel, style: context.tt.titleMedium),
                    const SizedBox(height: 2),
                    Text(message, style: context.tt.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          PrimaryButton(label: action, onPressed: onAction),
        ],
      ),
    );
  }
}

class _Sources extends ConsumerWidget {
  const _Sources();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cloud = ref.watch(cloudAccessProvider);
    final gmail = ref.watch(emailConnectionsProvider).value ?? const [];
    final active = gmail.where((g) => g.active).firstOrNull;
    final reauth = gmail.where((g) => !g.active).firstOrNull;
    return RowGroup(
      indent: ListRow.leadingInset,
      children: [
        ListRow(
          leading: const IconWell(Icons.mail_outline_rounded),
          title: 'Gmail',
          subtitle: !cloud.isReady
              ? needsSignInTitle
              : active != null
              ? 'Connected · ${active.email}'
              : reauth != null
              ? 'Reconnect ${reauth.email} to keep importing'
              : 'Finds bank statements in your inbox. Read-only.',
          subtitleColor: cloud.isReady && reauth != null && active == null
              ? c.warning
              : null,
          onTap: active != null && cloud.isReady
              ? null
              : () => connectGmail(context, ref),
          trailing: active != null && cloud.isReady
              ? Icon(Icons.check_rounded, color: c.positive, size: 20)
              : TextAction(
                  !cloud.isReady
                      ? 'Details'
                      : reauth != null
                      ? 'Reconnect'
                      : 'Connect',
                  onTap: () => connectGmail(context, ref),
                ),
        ),
        ListRow(
          leading: const IconWell(Icons.upload_file_outlined),
          key: const Key('statements_add_row'),
          title: 'Add a statement',
          subtitle: 'PDF, CSV or Excel, read on this phone',
          // The whole row opens the picker, not only "Choose".
          onTap: () => uploadStatement(context, ref),
          trailing: TextAction(
            'Choose',
            onTap: () => uploadStatement(context, ref),
          ),
        ),
      ],
    );
  }
}

class _Passwords extends ConsumerWidget {
  const _Passwords();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final saved = ref.watch(statementPasswordsProvider).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(
          children: [
            for (final p in saved)
              ListRow(
                dense: true,
                title: institutionName(p.institution),
                trailing: Text(
                  'Saved',
                  style: context.tt.bodyMedium!.copyWith(color: c.positive),
                ),
                onTap: () => showPulseSheet<void>(
                  context,
                  builder: (_) => PasswordSheet(institution: p.institution),
                ),
              ),
            ListRow(
              dense: true,
              title: 'Add a bank',
              titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
              onTap: () => showPulseSheet<void>(
                context,
                builder: (_) => const PasswordSheet(),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            0,
          ),
          child: Text(
            "Kept in this phone's secure storage, one per bank. Never synced or shown again.",
            style: context.tt.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Set a statement password for one bank. Write-only.
class PasswordSheet extends ConsumerStatefulWidget {
  const PasswordSheet({
    super.key,
    this.institution,
    this.statementId,
    this.notice,
  });
  final String? institution;

  /// A locked statement waiting for this password; the sheet says so when the
  /// password did not open it.
  final String? statementId;

  /// Shown above the field (e.g. the saved password did not work).
  final String? notice;
  @override
  ConsumerState<PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends ConsumerState<PasswordSheet> {
  late String? _inst = widget.institution;
  final _pw = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _wrong;
  final _dob = TextEditingController();
  final _mobile = TextEditingController();
  final _first = TextEditingController();
  final _card6 = TextEditingController();
  bool _detailsSaved = false;
  bool _showDetails = false;

  /// Birth date, mobile, name and card digits build bank passwords, so they
  /// are hidden like one until the person asks to see them.
  bool _hideDetails = true;

  @override
  void initState() {
    super.initState();
    ref
        .read(statementPasswordStoreProvider)
        .readDetails()
        .then((d) {
          if (mounted && d != null && !d.isEmpty) {
            setState(() => _detailsSaved = true);
          }
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _pw.dispose();
    _dob.dispose();
    _mobile.dispose();
    _first.dispose();
    _card6.dispose();
    super.dispose();
  }

  /// Birth date typed as ddmmyyyy (or dd/mm/yyyy).
  CalDate? get _dobValue {
    final t = _dob.text.replaceAll(RegExp(r'\D'), '');
    if (t.length != 8) return null;
    return parseDate(
      '${t.substring(0, 2)}/${t.substring(2, 4)}/${t.substring(4)}',
    );
  }

  Future<void> _saveDetails() async {
    final d = StatementDetails(
      birthDate: _dobValue,
      mobile: _mobile.text.replaceAll(RegExp(r'\D'), ''),
      firstName: _first.text.trim(),
      cardLast6: _card6.text.replaceAll(RegExp(r'\D'), ''),
    );
    if (d.isEmpty) return;
    setState(() => _busy = true);
    try {
      await ref.read(statementPasswordStoreProvider).saveDetails(d);
      _dob.clear();
      _mobile.clear();
      _first.clear();
      _card6.clear();
      await ref.read(localStatementServiceProvider)?.retryLocked();
      ref.invalidate(statementsProvider);
      Haptics.success();
      if (mounted) {
        setState(() {
          _detailsSaved = true;
          _showDetails = false;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save your details on this device.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearDetails() async {
    await ref.read(statementPasswordStoreProvider).clearDetails();
    if (mounted) setState(() => _detailsSaved = false);
  }

  Future<void> _save() async {
    if (_inst == null || _pw.text.isEmpty) return;
    setState(() => _busy = true);
    final store = ref.read(statementPasswordStoreProvider);
    // A mistyped new password must not cost the one that already works.
    final previous = await store.read(_inst!);
    try {
      await store.save(_inst!, _pw.text);
      _pw.clear();
      // Locked statements waiting for this password open now.
      await ref.read(localStatementServiceProvider)?.retryLocked();
      ref.invalidate(statementPasswordsProvider);
      ref.invalidate(statementsProvider);
      final id = widget.statementId;
      if (id != null) {
        final list =
            await ref.read(localStatementServiceProvider)?.statements() ??
            const <Statement>[];
        final still = list.any(
          (x) => x.id == id && x.state == CloseState.needsPassword,
        );
        if (still) {
          // Wrong password: keep the sheet open and say so, no scary error.
          if (previous != null && previous.isNotEmpty) {
            await store.save(_inst!, previous);
          } else {
            await store.remove(_inst!);
          }
          ref.invalidate(statementPasswordsProvider);
          if (mounted) {
            setState(
              () => _wrong = 'That password did not open this statement. Check it and try again.',
            );
          }
          return;
        }
      }
      Haptics.success();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the password on this device.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // No screenshots of a password being typed (Android).
  @override
  Widget build(BuildContext context) => SecureScreen(child: _sheet(context));

  Widget _sheet(BuildContext context) {
    final c = context.pc;
    return SheetScaffold(
      title: _inst == null
          ? 'Statement password'
          : '${institutionName(_inst)} password',
      subtitle:
          'Banks lock statement PDFs. Enter it once; it stays on this phone '
          'and locked statements are read again automatically.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.institution == null) ...[
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final e in institutions.entries)
                  Pill(
                    e.value,
                    selected: e.key == _inst,
                    onTap: () => setState(() => _inst = e.key),
                  ),
              ],
            ),
            const SizedBox(height: Space.lg),
          ],
          if (_wrong ?? widget.notice case final msg?) ...[
            Text(
              msg,
              key: const Key('password_notice'),
              style: context.tt.bodyMedium!.copyWith(color: c.warning),
            ),
            const SizedBox(height: Space.md),
          ],
          if (_inst != null) ...[
            Text(statementPasswordHint(_inst), style: context.tt.bodyMedium),
            const SizedBox(height: Space.md),
            if (derivableBanks.contains(_inst)) ...[
              if (_detailsSaved)
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: c.positive,
                    ),
                    const SizedBox(width: Space.xs),
                    Expanded(
                      child: Text(
                        'Pulse can work this password out from your details.',
                        key: const Key('details_saved'),
                        style: context.tt.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: _clearDetails,
                      child: const Text('Remove'),
                    ),
                  ],
                )
              else if (!_showDetails)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const Key('use_my_details'),
                    onPressed: () => setState(() => _showDetails = true),
                    child: const Text(
                      'Or let Pulse work it out from my details',
                    ),
                  ),
                )
              else ...[
                TextField(
                  key: const Key('details_dob'),
                  obscureText: _hideDetails,
                  enableSuggestions: false,
                  autocorrect: false,
                  controller: _dob,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Date of birth',
                    hintText: 'ddmmyyyy, for example 05031980',
                  ),
                ),
                const SizedBox(height: Space.sm),
                TextField(
                  key: const Key('details_mobile'),
                  obscureText: _hideDetails,
                  enableSuggestions: false,
                  autocorrect: false,
                  controller: _mobile,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    hintText: 'The number your bank has on file',
                  ),
                ),
                const SizedBox(height: Space.sm),
                TextField(
                  key: const Key('details_name'),
                  obscureText: _hideDetails,
                  enableSuggestions: false,
                  autocorrect: false,
                  controller: _first,
                  decoration: const InputDecoration(
                    labelText: 'First name',
                    hintText: 'As printed on the card',
                  ),
                ),
                const SizedBox(height: Space.sm),
                TextField(
                  key: const Key('details_card6'),
                  obscureText: _hideDetails,
                  enableSuggestions: false,
                  autocorrect: false,
                  controller: _card6,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'HSBC digits (HSBC only)',
                    hintText: 'Card: last 6. Account: middle 6 of the number',
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('details_show'),
                    onPressed: () =>
                        setState(() => _hideDetails = !_hideDetails),
                    icon: Icon(
                      _hideDetails
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    label: Text(_hideDetails ? 'Show details' : 'Hide details'),
                  ),
                ),
                Text(
                  'All optional. Fill in only what your bank uses for the password.',
                  style: context.tt.bodySmall,
                ),
                const SizedBox(height: Space.sm),
                OutlinedButton(
                  key: const Key('save_details'),
                  onPressed: _busy ? null : _saveDetails,
                  child: const Text('Save my details'),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  'Kept only in this phone\'s secure storage, used to open '
                  'statements, never uploaded or shown again.',
                  style: context.tt.bodySmall,
                ),
              ],
              const SizedBox(height: Space.md),
            ],
          ],
          TextField(
            controller: _pw,
            obscureText: _obscure,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'PDF password',
              hintText: 'The password your bank set on this PDF',
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show' : 'Hide',
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: c.textTertiary,
                  size: 20,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Icon(Icons.lock_outline_rounded, size: 14, color: c.textTertiary),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(
                  "Kept in this phone's secure storage. Never synced, backed "
                  'up or shown again.',
                  style: context.tt.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            label: 'Save password',
            loading: _busy,
            onPressed: _inst != null && _pw.text.isNotEmpty ? _save : null,
          ),
          const SizedBox(height: Space.sm),
          Center(
            child: TextAction(
              'Skip for now',
              key: const Key('password_skip'),
              color: c.textSecondary,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// "98% matched" with the counts that explain it.
class _MatchHeadline extends StatelessWidget {
  const _MatchHeadline(this.r);
  final Reconciliation r;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final pct = r.matchedPercent;
    final tt = context.tt;
    final String title;
    final String detail;
    if (pct == null) {
      title = r.missing == 0
          ? 'Nothing to compare'
          : '${r.missing} on this statement';
      detail = r.linked == 0
          ? 'Nothing else captured this account in the period, so the '
                'statement is your record for it.'
          : '';
    } else {
      title = '$pct% matched';
      final total = r.linked + r.missing;
      detail =
          '${r.linked} of ${counted(total, 'purchase')} on the statement already captured.';
    }
    final parts = [
      if (r.missing > 0) '${r.missing} missing',
      if (r.extra > 0) '${r.extra} extra',
    ];
    final color = r.clean
        ? c.positive
        : (pct != null && pct < 90 ? c.warning : c.textPrimary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          key: const Key('recon_headline'),
          style: tt.headlineSmall!.copyWith(color: color),
        ),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          Text(detail, style: tt.bodyMedium),
        ],
        const SizedBox(height: Space.sm),
        Row(
          children: [
            Dot(r.clean ? c.positive : c.warning),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(
                parts.isEmpty
                    ? 'Nothing missing, nothing extra'
                    : parts.join(' · '),
                key: const Key('recon_counts'),
                style: tt.titleSmall,
              ),
            ),
          ],
        ),
        if (r.status == ReconStatus.mismatch) ...[
          const SizedBox(height: Space.xs),
          Text(
            'Balances are off by ${Money.aed(r.diff?.abs() ?? 0)}',
            style: tt.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _FixButton extends StatelessWidget {
  const _FixButton(this.label, {required this.onTap, this.quiet = false});
  final String label;
  final VoidCallback onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.sm,
        ),
        decoration: BoxDecoration(
          color: quiet ? Colors.transparent : c.surfaceElevated,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Text(
          label,
          style: context.tt.labelMedium!.copyWith(
            color: c.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Balances and differences for one statement.
class ReconciliationSheet extends ConsumerWidget {
  const ReconciliationSheet({super.key, required this.statement});
  final Statement statement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final recon = ref.watch(_reconProvider(statement.id));
    TextStyle num([Color? col]) => PulseTheme.amount(col ?? c.textPrimary);
    Widget money(double? v, [Color? col]) =>
        Text(v == null ? '–' : Money.aed(v), style: num(col));
    return SheetScaffold(
      title: statement.accountLabel,
      subtitle: '${_period(statement)} · ${_via(statement)}',
      child: recon.when(
        loading: () => const SkeletonList(rows: 4, height: 44),
        error: (e, _) => Text(
          'Could not load the reconciliation.',
          style: context.tt.bodyMedium,
        ),
        data: (r) {
          final mismatch = r.status == ReconStatus.mismatch;
          Future<void> fix(Future<void> Function() action) async {
            try {
              await action();
              invalidateLedger(ref);
              ref.invalidate(_reconProvider(statement.id));
              Haptics.success();
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Could not change that. Try again.'),
                  ),
                );
              }
            }
          }

          final repo = ref.read(repositoryProvider);
          final mergedIds = {
            for (final m in r.merges) m.captured.transactionId,
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MatchHeadline(r),
              if (r.merges.isNotEmpty) ...[
                const SizedBox(height: Space.xl),
                Text('Probably the same purchase', style: context.tt.bodySmall),
                RowGroup(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final m in r.merges)
                      ListRow(
                        key: Key('recon_merge_${m.captured.transactionId}'),
                        title: m.statementLine.description,
                        subtitle:
                            'Bank: ${DateFormat('d MMM').format(m.statementLine.date)} · '
                            '${Money.aed(m.statementLine.amount)}\n'
                            'Captured: ${DateFormat('d MMM').format(m.captured.date)} · '
                            '${Money.aed(m.captured.amount)}\n${m.why}',
                        trailing: _FixButton(
                          'Same purchase',
                          onTap: () => fix(
                            () => repo.mergeStatementDuplicate(
                              capturedId: m.captured.transactionId!,
                              statementRowId: m.statementLine.transactionId!,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (r.capturedOnly.any(
                (l) => !mergedIds.contains(l.transactionId),
              )) ...[
                const SizedBox(height: Space.xl),
                Text(
                  'Captured, not on the statement',
                  style: context.tt.bodySmall,
                ),
                RowGroup(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final l in r.capturedOnly)
                      if (!mergedIds.contains(l.transactionId))
                        ListRow(
                          key: Key('recon_extra_${l.transactionId}'),
                          title: l.description,
                          subtitle:
                              '${DateFormat('d MMM').format(l.date)} · ${Money.aed(l.credit ? l.amount : -l.amount)}',
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _FixButton(
                                'Keep',
                                quiet: true,
                                onTap: () => fix(
                                  () => repo.keepCapturedTransaction(
                                    l.transactionId!,
                                  ),
                                ),
                              ),
                              const SizedBox(width: Space.sm),
                              _FixButton(
                                'Remove',
                                onTap: () async {
                                  await fix(
                                    () => repo.deleteTransaction(
                                      l.transactionId!,
                                    ),
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      // An action would keep it up for good (and queue every later
                                      // note behind it): let it go like any other.
                                      persist: false,
                                      content: Text(
                                        'Removed ${l.description}.',
                                      ),
                                      action: SnackBarAction(
                                        label: 'Undo',
                                        onPressed: () => fix(
                                          () => repo.restoreTransaction(
                                            l.transactionId!,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ],
              if (r.added.isNotEmpty) ...[
                const SizedBox(height: Space.xl),
                Text(
                  'Missed by capture, added from the statement',
                  style: context.tt.bodySmall,
                ),
                RowGroup(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final l in r.added)
                      ListRow(
                        title: l.description,
                        subtitle: DateFormat('d MMM').format(l.date),
                        trailing: money(l.credit ? l.amount : -l.amount),
                      ),
                  ],
                ),
              ],
              if (r.statementOnly.isNotEmpty) ...[
                const SizedBox(height: Space.xl),
                Text(
                  'On the statement, not captured',
                  style: context.tt.bodySmall,
                ),
                RowGroup(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final l in r.statementOnly)
                      ListRow(
                        title: l.description,
                        subtitle: DateFormat('d MMM').format(l.date),
                        trailing: money(l.credit ? l.amount : -l.amount),
                      ),
                  ],
                ),
              ],
              if (r.late.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                Text(
                  '${r.late.length} captured in the last days of this period '
                  'may appear on the next statement.',
                  style: context.tt.bodySmall,
                ),
              ],
              if (r.ownTransfers.isNotEmpty) ...[
                const SizedBox(height: Space.xl),
                Text(
                  'Your own transfers and card payments, not counted as spending',
                  style: context.tt.bodySmall,
                ),
                RowGroup(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final l in r.ownTransfers)
                      ListRow(
                        title: l.description,
                        subtitle:
                            '${DateFormat('d MMM').format(l.date)}${l.reason == null ? '' : ' · ${l.reason}'}',
                        trailing: money(l.credit ? l.amount : -l.amount),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: Space.xl),
              Text('Balances', style: context.tt.bodySmall),
              RowGroup(
                padding: EdgeInsets.zero,
                children: [
                  ListRow(
                    dense: true,
                    title: 'Opening balance',
                    trailing: money(r.opening),
                  ),
                  ListRow(
                    dense: true,
                    title: 'Closing on statement',
                    trailing: money(r.closing),
                  ),
                  ListRow(
                    dense: true,
                    title: 'Closing from transactions',
                    trailing: money(r.computedClosing),
                  ),
                ],
              ),
              for (final w in r.warnings)
                Padding(
                  padding: const EdgeInsets.only(top: Space.md),
                  child: Text(w, style: context.tt.bodySmall),
                ),
              const SizedBox(height: Space.xl),
              if (mismatch)
                PrimaryButton(
                  label: 'Read statement again',
                  onPressed: () async {
                    try {
                      await ref
                          .read(repositoryProvider)
                          .reprocessStatement(statement.id);
                      ref.invalidate(statementsProvider);
                      ref.invalidate(_reconProvider(statement.id));
                      if (context.mounted) Navigator.of(context).pop();
                    } on ApiException catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not read the statement again. Choose the file again.',
                            ),
                          ),
                        );
                      }
                    }
                  },
                )
              else
                PrimaryButton(
                  label: 'Done',
                  secondary: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
            ],
          );
        },
      ),
    );
  }
}

final _reconProvider = FutureProvider.family<Reconciliation, String>(
  (ref, id) => ref.watch(repositoryProvider).reconciliation(id),
);
