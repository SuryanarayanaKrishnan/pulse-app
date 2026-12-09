import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../capture/capture_platform.dart';
import '../../core/analytics/analytics.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import '../capture/capture_setup_sheet.dart';
import '../cards/quick_pick_sheet.dart' show addCatalogCards;
import '../statements/statement_actions.dart';

/// The three-minute setup after the intro: your cards, how Pulse sees your
/// payments, and (optionally) a statement to fill the first month. One idea
/// per page, one obvious button, and every page can be skipped. Nothing here
/// is required, so nobody is ever stuck; Home keeps reminding about what is
/// left.
class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key});
  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

enum _Step { cards, capture, statement }

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  _Step _step = _Step.cards;
  final _picked = <String>{};
  final _connected = <String>{};
  String _query = '';
  bool _busy = false;

  bool get _isIos => !kIsWeb && Platform.isIOS;
  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  void _track(String step) => ref
      .read(analyticsProvider)
      .track(AnalyticsEvent.onboardingStepCompleted(step));

  void _go(_Step s) => setState(() => _step = s);

  void _finish() {
    _track('connect_sources');
    ref.read(sessionProvider).finishConnect();
  }

  void _connect(String type) {
    if (_connected.contains(type)) return;
    Haptics.success();
    setState(() => _connected.add(type));
    // Gmail and uploads report their own events.
    if (type != 'gmail' && type != 'statement_upload') {
      ref.read(analyticsProvider).track(AnalyticsEvent.sourceConnected(type));
    }
  }

  Future<void> _saveCards() async {
    if (_picked.isEmpty) return _next();
    setState(() => _busy = true);
    try {
      await addCatalogCards(ref, _picked);
      _track('setup_cards');
      if (mounted) {
        setState(() => _busy = false);
        _next();
      }
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not add every card. Try again.')),
      );
    }
  }

  void _next() {
    switch (_step) {
      case _Step.cards:
        _go(_Step.capture);
      case _Step.capture:
        _go(_Step.statement);
      case _Step.statement:
        _finish();
    }
  }

  Future<void> _setUpAndroid() async {
    final CaptureStatus? s = await showCaptureSetupSheet(context);
    if (s == null || !mounted) return;
    if (s.smsReceive) _connect('sms');
    if (s.notificationAccess) _connect('wallet_notifications');
    if (s.anyCapture) _track('setup_capture');
  }

  Future<void> _setUpIphone() async {
    final done = await context.push<bool>(Routes.applePaySetup);
    if (done == true && mounted) {
      _connect('apple_pay_shortcut');
      _track('setup_capture');
    }
  }

  Future<void> _gmail() async {
    if (await connectGmail(context, ref) && mounted) _connect('gmail');
  }

  Future<void> _statement() async {
    if (await uploadStatement(context, ref) && mounted) {
      _connect('statement_upload');
      _track('setup_statement');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final index = _Step.values.indexOf(_step);
    final page = switch (_step) {
      _Step.cards => _cardsPage(context),
      _Step.capture => _capturePage(context),
      _Step.statement => _statementPage(context),
    };
    return Scaffold(
      // The step's button sits in the bottom bar, so a note ("Added 7
      // payments · Start fresh") floats above it instead of covering it
      // (release QA, 2026-12-09). Lifted with the keyboard like the body.
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(top: false, child: page.footer),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.lg,
                Space.gutter,
                0,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < _Step.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: Space.xs),
                    Expanded(
                      child: AnimatedContainer(
                        duration: Motion.base,
                        height: 4,
                        decoration: BoxDecoration(
                          color: i <= index ? c.accent : c.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: Space.md),
                  Text(
                    'Step ${index + 1} of ${_Step.values.length}',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.base,
                child: KeyedSubtree(key: ValueKey(_step), child: page.body),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Page frame ---------------------------------------------------------

  _Page _frame(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<Widget> slivers,
    required PrimaryButton primary,
    String? skipLabel,
  }) {
    final c = context.pc;
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.xl,
        Space.gutter,
        Space.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.tt.displayMedium),
          const SizedBox(height: Space.sm),
          Text(
            subtitle,
            style: context.tt.bodyLarge!.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
    return (
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: head),
          ...slivers,
        ],
      ),
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          Space.sm,
          Space.gutter,
          Space.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            primary,
            if (skipLabel != null) ...[
              const SizedBox(height: Space.sm),
              TextAction(skipLabel, color: c.textSecondary, onTap: _next),
            ],
          ],
        ),
      ),
    );
  }

  // ---- 1. Cards -----------------------------------------------------------

  _Page _cardsPage(BuildContext context) {
    final c = context.pc;
    final catalog = ref.watch(catalogProvider).value ?? const <CreditCard>[];
    final held = {
      for (final k in ref.watch(myCardsProvider).value ?? const <CreditCard>[])
        k.catalogId,
    };
    final shown = [
      for (final k in catalog)
        if (!held.contains(k.id) &&
            (_query.isEmpty ||
                '${k.issuer} ${k.name}'.toLowerCase().contains(_query)))
          k,
    ];
    final n = _picked.length;
    return _frame(
      context,
      title: 'Which cards do you hold?',
      subtitle: 'Tap each one. Last digits and limits can wait.',
      primary: PrimaryButton(
        key: const Key('setup-cards-next'),
        label: n == 0 ? 'Next' : (n == 1 ? 'Add 1 card' : 'Add $n cards'),
        secondary: n == 0,
        loading: _busy,
        onPressed: _saveCards,
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          sliver: SliverToBoxAdapter(
            child: TextField(
              key: const Key('setup-card-search'),
              decoration: const InputDecoration(
                hintText: 'Search by bank or card',
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(Space.gutter),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220,
              mainAxisSpacing: Space.lg,
              crossAxisSpacing: Space.md,
              childAspectRatio: 1.0,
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
                catalog.isEmpty
                    ? 'Loading cards…'
                    : 'No match. You can add any card from the Cards tab.',
                style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
              ),
            ),
          ),
      ],
    );
  }

  // ---- 2. Capture ---------------------------------------------------------

  _Page _capturePage(BuildContext context) {
    final c = context.pc;
    final captured = _connected.any(
      (t) => const {
        'sms',
        'wallet_notifications',
        'apple_pay_shortcut',
      }.contains(t),
    );
    return _frame(
      context,
      title: 'Let Pulse see your payments',
      subtitle: _isIos
          ? 'Two minutes, once. iPhone asks you to confirm each step itself.'
          : 'One tap. Only bank and wallet alerts are read, never one-time codes.',
      primary: PrimaryButton(
        key: const Key('setup-capture-next'),
        label: captured ? 'Continue' : 'Next',
        secondary: !captured,
        onPressed: _next,
      ),
      skipLabel: captured ? null : 'Skip for now',
      slivers: [
        _listSliver([
          RowGroup(
            padding: EdgeInsets.zero,
            indent: ListRow.leadingInset,
            children: [
              if (!_isIos)
                _sourceRow(
                  context,
                  key: const Key('setup-android-capture'),
                  type: 'sms',
                  icon: Icons.sms_rounded,
                  title: _isAndroid
                      ? 'Allow bank alerts'
                      : 'Bank SMS (Android)',
                  subtitle: _isAndroid
                      ? 'Instant capture of every card payment alert.'
                      : 'Available on Android phones.',
                  onTap: _isAndroid ? _setUpAndroid : null,
                  done:
                      _connected.contains('sms') ||
                      _connected.contains('wallet_notifications'),
                ),
              if (!_isAndroid)
                _sourceRow(
                  context,
                  key: const Key('setup-iphone-capture'),
                  type: 'apple_pay_shortcut',
                  icon: Icons.apple,
                  title: 'Set up iPhone capture',
                  subtitle: _isIos
                      ? 'Step by step: Apple Pay, bank SMS, screenshots.'
                      : 'Available on iPhone.',
                  onTap: _isIos ? _setUpIphone : null,
                ),
              _sourceRow(
                context,
                key: const Key('setup-gmail'),
                type: 'gmail',
                icon: Icons.mail_rounded,
                title: 'Fill Pulse from Gmail',
                subtitle:
                    'Reads 6 months of bank emails: your cards and payments '
                    'appear in seconds. Read-only.',
                onTap: _gmail,
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline_rounded, size: 16, color: c.textTertiary),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Everything is read and kept on this phone. You can turn any source off later in Settings.',
                  style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
                ),
              ),
            ],
          ),
        ]),
      ],
    );
  }

  Widget _sourceRow(
    BuildContext context, {
    required Key key,
    required String type,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
    bool? done,
  }) {
    final c = context.pc;
    final ok = done ?? _connected.contains(type);
    return ListRow(
      key: key,
      leading: IconWell(icon, color: c.calm),
      title: title,
      subtitle: subtitle,
      onTap: onTap,
      trailing: AnimatedSwitcher(
        duration: Motion.base,
        child: ok
            ? Icon(
                Icons.check_circle_rounded,
                key: const ValueKey('ok'),
                color: c.positive,
              )
            : Icon(
                Icons.chevron_right_rounded,
                key: const ValueKey('add'),
                color: c.textTertiary,
              ),
      ),
    );
  }

  // ---- 3. Statement -------------------------------------------------------

  _Page _statementPage(BuildContext context) {
    final c = context.pc;
    final done = _connected.contains('statement_upload');
    return _frame(
      context,
      title: 'Fill your first month',
      subtitle: 'Add a card statement and Pulse shows last month straight away. It is read on this phone and never uploaded.',
      primary: PrimaryButton(
        key: const Key('setup-finish'),
        label: done ? 'See my month' : 'Finish',
        secondary: !done,
        onPressed: _finish,
      ),
      skipLabel: null,
      slivers: [
        _listSliver([
          RowGroup(
            padding: EdgeInsets.zero,
            indent: ListRow.leadingInset,
            children: [
              _sourceRow(
                context,
                key: const Key('setup-statement'),
                type: 'statement_upload',
                icon: Icons.upload_file_rounded,
                title: 'Add a statement',
                subtitle: 'PDF, CSV or Excel from your bank. Optional.',
                onTap: _statement,
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          Text(
            done ? 'Added. Your month is ready.' : 'No statement to hand? Finish now. New payments appear as they happen and you can add a statement any time from Settings.',
            style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
          ),
        ]),
      ],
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
                ],
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: AnimatedOpacity(
                duration: Motion.fast,
                opacity: selected ? 1 : 0,
                child: Icon(Icons.check_circle_rounded, color: c.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _listSliver(List<Widget> children) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
  sliver: SliverList(delegate: SliverChildListDelegate(children)),
);

/// A setup step: what scrolls, and the button bar under it.
typedef _Page = ({Widget body, Widget footer});
