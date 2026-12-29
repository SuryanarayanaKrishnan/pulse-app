import 'dart:io';

import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../core/router/router.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/local/attachments.dart';
import '../../data/providers.dart';

double? parseNumber(String s) {
  return Money.parseTyped(s, allowZero: true);
}

/// The largest amount a money field takes, in major units (one trillion).
/// Far above any real holding, and far inside what the app can store and
/// add up without overflowing (#611).
const maxMoneyMajor = 1000000000000.0;

/// AED text to fils, or null when empty, invalid or above [maxMoneyMajor]
/// (a 20 digit amount used to round to int64 max and save as that).
int? parseMinor(String s) {
  final v = parseNumber(s);
  if (v == null || v > maxMoneyMajor) return null;
  return (v * 100).round();
}

/// A plain message for a money field whose text is too big to store, else
/// null. Sheets show it as the field's error so the refusal is not silent.
String? moneyTooBigError(String s) {
  final v = parseNumber(s);
  return v != null && v > maxMoneyMajor ? 'That amount is too big' : null;
}

String formatDate(CalDate d) {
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

/// "+4.2%" / "-1.0%".
String pctText(double p) =>
    '${p >= 0 ? '+' : '−'}${p.abs().toStringAsFixed(1)}%';

/// Opens a date picker. Without [future] it is for a date that has already
/// happened (a purchase, a claim, a start date), so it ends today (#612);
/// with [future] it runs from last year to 30 years ahead. [lastDate]
/// overrides the end, for a past date that may also be a little ahead.
Future<CalDate?> pickDate(
  BuildContext context, {
  CalDate? initial,
  bool future = false,
  CalDate? lastDate,
}) async {
  final now = AppClock.now();
  final today = DateTime(now.year, now.month, now.day);
  final first = DateTime(future ? now.year - 1 : 1990);
  final last = lastDate != null
      ? DateTime(lastDate.year, lastDate.month, lastDate.day)
      : future
      ? DateTime(now.year + 30)
      : today;
  var init = initial == null
      ? (today.isAfter(last) ? last : today)
      : DateTime(initial.year, initial.month, initial.day);
  // A saved date outside the range (say a purchase saved in the future
  // before this limit) must not crash the picker: start at the nearest end.
  if (init.isAfter(last)) init = last;
  if (init.isBefore(first)) init = first;
  final d = await showDatePicker(
    context: context,
    initialDate: init,
    firstDate: first,
    lastDate: last,
  );
  return d == null ? null : CalDate(d.year, d.month, d.day);
}

/// A photo from the app's encrypted storage (decrypted in memory only), or a
/// drawn placeholder for the demo (`demo:n`) and the web build, where files
/// do not exist.
class AttachmentImage extends ConsumerWidget {
  const AttachmentImage(
    this.path, {
    super.key,
    this.fit = BoxFit.cover,
    this.document = false,
  });
  final String path;
  final BoxFit fit;
  final bool document;

  Widget _broken(BuildContext context) => ColoredBox(
    color: context.pc.surfaceElevated,
    child: Center(
      child: Icon(Icons.broken_image_outlined, color: context.pc.textTertiary),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (path.startsWith('demo:') || kIsWeb) {
      final n = int.tryParse(path.split(':').last) ?? 0;
      return CustomPaint(
        painter: _DemoPhotoPainter(n, document, context.pc),
        child: const SizedBox.expand(),
      );
    }
    final bytes = ref.watch(attachmentBytesProvider(path));
    return bytes.when(
      loading: () => ColoredBox(color: context.pc.surfaceElevated),
      error: (_, _) => _broken(context),
      data: (b) => b == null
          // A storage that keeps nothing (the demo ledger) hands back the
          // picked file's own path.
          ? Image.file(
              File(path),
              fit: fit,
              errorBuilder: (_, _, _) => _broken(context),
            )
          : Image.memory(
              b,
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _broken(context),
            ),
    );
  }
}

class _DemoPhotoPainter extends CustomPainter {
  _DemoPhotoPainter(this.n, this.document, this.c);
  final int n;
  final bool document;

  /// Every colour comes from the theme, so the drawing sits right on both the
  /// light and the dark page.
  final PulseColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (document) {
      canvas.drawRect(
        rect,
        // Paper: a step off the page in either mode so the sheet still reads.
        Paint()
          ..color = c.isDark
              ? c.surfaceElevated
              : Color.lerp(c.surface, c.surfaceElevated, 0.6)!,
      );
      final ink = Paint()..color = c.textSecondary.withValues(alpha: 0.55);
      final w = size.width, h = size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * .12, h * .12, w * .5, h * .06),
          const Radius.circular(3),
        ),
        ink,
      );
      for (var i = 0; i < 7; i++) {
        final len = (i % 3 == 2) ? .5 : .76;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * .12, h * (.28 + i * .075), w * len, h * .022),
            const Radius.circular(2),
          ),
          ink..color = ink.color.withValues(alpha: 0.35),
        );
      }
      canvas.drawCircle(
        Offset(w * .74, h * .8),
        w * .1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = c.negative.withValues(alpha: 0.45),
      );
      return;
    }
    // Warm, soft backdrop with a golden arc: reads as "a photo of a piece".
    // The warmth is the chart palette's ochre, mixed into the page surfaces.
    final gold = c.seriesAt(6);
    final hue = [0.0, 0.12, 0.2, 0.06, 0.16][n % 5];
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(
              c.isDark ? c.surfaceElevated : c.surface,
              gold,
              0.12 + hue * 0.5,
            )!,
            Color.lerp(
              c.isDark ? c.bg : c.surfaceElevated,
              gold,
              c.isDark ? 0.05 : 0.35,
            )!,
          ],
        ).createShader(rect),
    );
    final o = Offset(size.width * (.5 + (n % 3 - 1) * .04), size.height * .52);
    final r = size.shortestSide * (.26 + (n % 4) * .02);
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        o,
        r - i * r * .09,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * (.2 - i * .05)
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(gold, c.surface, 0.45)!,
              gold,
              Color.lerp(gold, c.surface, 0.3)!,
            ],
          ).createShader(Rect.fromCircle(center: o, radius: r)),
      );
    }
    canvas.drawCircle(
      Offset(o.dx + r * .62, o.dy - r * .72),
      r * .09,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_DemoPhotoPainter old) =>
      old.n != n || old.document != document || old.c != c;
}

/// Thumbnails of an item's photos; tap one to open the full-screen viewer.
class PhotoStrip extends StatelessWidget {
  const PhotoStrip(
    this.paths, {
    super.key,
    this.size = 92,
    this.document = false,
  });
  final List<String> paths;
  final double size;
  final bool document;

  @override
  Widget build(BuildContext context) {
    if (paths.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: size,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        scrollDirection: Axis.horizontal,
        itemCount: paths.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
        itemBuilder: (_, i) => Semantics(
          button: true,
          label: 'Open photo ${i + 1} of ${paths.length}',
          child: Pressable(
            onTap: () => showPhotoViewer(context, paths, i, document: document),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.md),
              child: SizedBox(
                width: size,
                height: size,
                child: AttachmentImage(paths[i], document: document),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showPhotoViewer(
  BuildContext context,
  List<String> paths,
  int index, {
  bool document = false,
}) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<void>(
    opaque: true,
    pageBuilder: (_, _, _) =>
        PhotoViewer(paths: paths, initial: index, document: document),
    transitionsBuilder: (_, a, _, child) =>
        FadeTransition(opacity: a, child: child),
  ),
);

/// Full-screen gallery: swipe between photos, pinch to zoom, tap to close.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({
    super.key,
    required this.paths,
    this.initial = 0,
    this.document = false,
  });
  final List<String> paths;
  final int initial;
  final bool document;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final PageController _page = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        PageView.builder(
          controller: _page,
          itemCount: widget.paths.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (_, i) => InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: AttachmentImage(
                widget.paths[i],
                fit: BoxFit.contain,
                document: widget.document,
              ),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.sm),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                const Spacer(),
                Text(
                  '${_index + 1} / ${widget.paths.length}',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(width: Space.md),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// The editable photo row of an add/edit sheet: existing and new photos with
/// a remove button, plus camera and gallery buttons. New photos are held as
/// temporary picker paths until Save copies them into private storage.
class PhotoPickerRow extends ConsumerWidget {
  const PhotoPickerRow({
    super.key,
    required this.existing,
    required this.added,
    required this.onAdd,
    required this.onRemoveExisting,
    required this.onRemoveAdded,
    this.document = false,
    this.cameraLabel = 'Take photo',
  });
  final List<String> existing, added;
  final ValueChanged<String> onAdd, onRemoveExisting, onRemoveAdded;
  final bool document;
  final String cameraLabel;

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    PhotoSource source,
  ) async {
    try {
      final path = await ref.read(photoPickerProvider).pick(source);
      if (path != null) onAdd(path);
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open the camera or photos. Check the permission in Settings.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget tile(String path, VoidCallback remove) => Padding(
      padding: const EdgeInsets.only(right: Space.sm),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.md),
            child: SizedBox(
              width: 72,
              height: 72,
              child: AttachmentImage(path, document: document),
            ),
          ),
          Positioned(
            top: -6,
            right: -6,
            child: Semantics(
              button: true,
              label: 'Remove photo',
              child: GestureDetector(
                onTap: remove,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: context.pc.textPrimary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: context.pc.bg,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final hasAny = existing.isNotEmpty || added.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasAny)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md, top: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (final p in existing) tile(p, () => onRemoveExisting(p)),
                  for (final p in added) tile(p, () => onRemoveAdded(p)),
                ],
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: PrimaryButton(
                label: cameraLabel,
                icon: Icons.photo_camera_outlined,
                secondary: true,
                onPressed: () => _pick(context, ref, PhotoSource.camera),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: PrimaryButton(
                label: 'Gallery',
                icon: Icons.photo_library_outlined,
                secondary: true,
                onPressed: () => _pick(context, ref, PhotoSource.gallery),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.xs),
        Text(
          'Kept on this phone only. Never uploaded.',
          style: context.tt.bodySmall!.copyWith(color: context.pc.textTertiary),
        ),
      ],
    );
  }
}

/// A small label above a form field group.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.lg, bottom: Space.sm),
    child: Text(text, style: context.tt.labelMedium),
  );
}

/// Back, or to Wealth when there is nothing to go back to (a deep link).
void leave(BuildContext context) {
  if (context.canPop()) {
    context.popOrHome();
  } else {
    context.go('/wealth');
  }
}

/// 12,345.678 style: thousands separators, up to [maxDecimals] decimals,
/// trailing zeros dropped.
String fmtNum(double v, {int maxDecimals = 3}) =>
    NumberFormat('#,##0.${'#' * maxDecimals}', 'en_US').format(v);
