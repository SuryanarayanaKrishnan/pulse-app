import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../demo/demo_mode.dart';

/// The first thing a new install shows after the launch screen (#214): the
/// Pulse logo, one line on what Pulse does, and two plain notes: setup starts
/// with past months from email or a statement, and Ask Pulse runs on the
/// phone. The main button starts with the person's own money (setup comes
/// first, surya 2026-12-07); the demo on made-up money is the second choice
/// (#426). With a backend, a quiet link goes straight to sign-in for people
/// who already have an account. Shown once: a returning launch opens on Home.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  /// The logo starts where the launch screen drew it (the middle of the
  /// screen) and moves up into place while the words fade in, so the native
  /// launch screen hands over without a jump.
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  final _logo = GlobalKey();
  Offset? _from;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted) return;
    final box = _logo.currentContext?.findRenderObject() as RenderBox?;
    final size = MediaQuery.sizeOf(context);
    final at = box == null || !box.hasSize
        ? null
        : box.localToGlobal(box.size.center(Offset.zero));
    setState(() {
      _from = at == null ? Offset.zero : size.center(Offset.zero) - at;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
    } else {
      _in.forward();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  void _lookAround() {
    if (_busy) return;
    Haptics.tap();
    ref.read(sessionProvider).finishWelcome();
  }

  /// Straight to the person's own money: setup, or sign-in first when this
  /// build has accounts.
  Future<void> _start() => _signIn();

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() => _busy = true);
    Haptics.tap();
    await leaveDemo(ref, DemoAction.start);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final session = ref.read(sessionProvider);
    final measured = _from != null;
    return Scaffold(
      backgroundColor: c.bg,
      body: Opacity(
        // One frame of plain background while the logo is measured: the
        // same colour as the launch screen, so nothing flashes.
        opacity: measured ? 1 : 0,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: AnimatedBuilder(
                    animation: _in,
                    builder: (context, _) {
                      final move = Curves.easeInOutCubic.transform(_in.value);
                      final words = Curves.easeOut.transform(
                        ((_in.value - .35) / .65).clamp(0.0, 1.0),
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                Space.xl,
                                Space.xxxl,
                                Space.xl,
                                Space.xl,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Transform.translate(
                                    offset: (_from ?? Offset.zero) * (1 - move),
                                    child: PulseLogo(
                                      key: _logo,
                                      size: PulseLogo.launchSize,
                                    ),
                                  ),
                                  const SizedBox(height: Space.xxl),
                                  Opacity(
                                    opacity: words,
                                    child: _Words(appName: Env.appName),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Opacity(
                            opacity: words,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                Space.gutter,
                                0,
                                Space.gutter,
                                Space.gutter,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PrimaryButton(
                                    key: const Key('welcome_start'),
                                    label: 'Start with my money',
                                    onPressed: _busy ? null : _start,
                                  ),
                                  const SizedBox(height: Space.sm),
                                  TextAction(
                                    'Look around the demo first',
                                    key: const Key('welcome_demo'),
                                    color: c.accent,
                                    onTap: _busy ? null : _lookAround,
                                  ),
                                  if (session.requireSignIn) ...[
                                    const SizedBox(height: Space.sm),
                                    TextAction(
                                      'I have an account. Sign in',
                                      key: const Key('welcome_sign_in'),
                                      color: c.textSecondary,
                                      onTap: _busy ? null : _signIn,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({required this.appName});
  final String appName;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Welcome to $appName',
            key: const Key('welcome_title'),
            style: context.tt.displayMedium,
          ),
        ),
        const SizedBox(height: Space.md),
        Text(
          'Your budget, your cards and your splits in one place. $appName '
          'fills itself in from your bank texts, Wallet taps and statements, '
          'and tells you which card to pay with.',
          style: context.tt.bodyLarge!.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.xl),
        _Note(
          key: const Key('welcome_history_note'),
          icon: Icons.mail_outline_rounded,
          title: 'See where last month went',
          body:
              'In setup, add your bank emails or a statement, and '
              '$appName shows where your money went. Texts and Wallet taps '
              'log themselves from then on.',
        ),
        const SizedBox(height: Space.md),
        _Note(
          key: const Key('welcome_ai_note'),
          icon: Icons.auto_awesome_rounded,
          title: 'Ask Pulse, on your phone',
          body:
              'With Pulse Plus, ask anything about your spending. The AI '
              'runs on this phone, not on a server.',
        ),
        const SizedBox(height: Space.md),
        Text(
          'Want to look first? The demo uses made-up sample money, and '
          'nothing in it is yours.',
          key: const Key('welcome_demo_note'),
          style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 20, color: c.accent)),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.tt.titleSmall),
                const SizedBox(height: Space.xs),
                Text(body, style: context.tt.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Pulse app icon, drawn: a heartbeat line landing on a coral dot on the
/// green tile (assets/brand/icon_light.svg and icon_dark.svg). The native
/// launch screens show the same tile at [launchSize].
class PulseLogo extends StatelessWidget {
  const PulseLogo({super.key, this.size = launchSize});
  final double size;

  /// The size of the logo on the iOS and Android launch screens, in points.
  static const launchSize = 96.0;

  @override
  Widget build(BuildContext context) {
    final dark = context.pc.isDark;
    return Semantics(
      label: 'Pulse',
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: _LogoPainter(dark: dark),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({required this.dark});
  final bool dark;

  // Brand colours from the app icon, not chart or status tokens.
  static const _lightTop = Color(0xFF1FC088);
  static const _lightBottom = Color(0xFF075A41);
  static const _darkTop = Color(0xFF0E5A42);
  static const _darkBottom = Color(0xFF05261D);
  static const _dot = Color(0xFFFF7E5F);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 1024;
    final rect = Offset.zero & size;
    // The iOS icon corner: about 22.4% of the side.
    final tile = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.width * .224),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark ? [_darkTop, _darkBottom] : [_lightTop, _lightBottom],
        ).createShader(rect),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.5, -.7),
          radius: .7,
          colors: dark
              ? [
                  const Color(0xFF4FD9AE).withValues(alpha: .22),
                  const Color(0x004FD9AE),
                ]
              : [Colors.white.withValues(alpha: .28), const Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    canvas.save();
    canvas.scale(s);
    canvas.translate(0, -30);
    final line = Path()
      ..moveTo(205, 570)
      ..lineTo(365, 570)
      ..lineTo(448, 340)
      ..lineTo(578, 748)
      ..lineTo(655, 530)
      ..lineTo(700, 530);
    canvas.drawPath(
      line,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 76
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(const Offset(812, 530), 58, Paint()..color = _dot);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.dark != dark;
}
