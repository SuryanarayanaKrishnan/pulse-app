import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'demo_mode.dart';

/// Shown when something real is tapped in the demo: says what the person is
/// about to make theirs, and that nothing from the demo comes along. "Start
/// with my money" leaves the demo; after sign-in the tapped feature opens.
class MakeItYoursScreen extends ConsumerStatefulWidget {
  const MakeItYoursScreen({super.key, required this.action});
  final DemoAction action;

  @override
  ConsumerState<MakeItYoursScreen> createState() => _MakeItYoursScreenState();
}

class _MakeItYoursScreenState extends ConsumerState<MakeItYoursScreen> {
  bool _busy = false;

  void _keepLooking() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.home);
    }
  }

  Future<void> _start({bool restore = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    await leaveDemo(ref, restore ? DemoAction.start : widget.action);
    if (restore && mounted) context.go(Routes.restore);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final a = widget.action;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        key: const Key('make_it_yours_close'),
                        tooltip: 'Keep looking',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: _keepLooking,
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.xl,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'THIS IS THE DEMO',
                              style: context.tt.labelMedium!.copyWith(
                                color: c.textTertiary,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: Space.md),
                            Text(a.title, style: context.tt.displayMedium),
                            const SizedBox(height: Space.md),
                            Text(
                              a.line,
                              style: context.tt.bodyLarge!.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                            const SizedBox(height: Space.lg),
                            Text(
                              'The sample money stays behind. Your data stays on this phone, encrypted.',
                              style: context.tt.bodyMedium!.copyWith(
                                color: c.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(Space.gutter),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PrimaryButton(
                            key: const Key('make_it_yours_start'),
                            label: 'Start with my money',
                            onPressed: _busy ? null : () => _start(),
                          ),
                          const SizedBox(height: Space.md),
                          PrimaryButton(
                            key: const Key('make_it_yours_keep_looking'),
                            label: 'Keep looking',
                            secondary: true,
                            onPressed: _keepLooking,
                          ),
                          const SizedBox(height: Space.sm),
                          TextAction(
                            'Used Pulse before? Restore your backup',
                            color: c.textSecondary,
                            onTap: _busy ? null : () => _start(restore: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
