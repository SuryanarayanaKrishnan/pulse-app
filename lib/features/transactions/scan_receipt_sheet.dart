import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/merchants.dart' show guessCategorySlug;
import '../../core/router/router.dart' show rootNavigatorKey;
import '../../core/engine/receipts/receipt_models.dart';
import '../../core/engine/receipts/receipt_parsers.dart' show parsePaperReceipt;
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/local/attachments.dart' show PhotoSource;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../tour/intro/intro_marks.dart';
import 'tx_detail_sheet.dart' show AddManualTxSheet;

/// Scan a paper receipt (#427): photo -> on-device OCR -> review card ->
/// the Type-it sheet prefilled. Nothing is ever booked from the scan
/// itself; saving happens only on the review sheet, after a human look.
/// The photo is read on the phone and never uploaded.
class ScanReceiptSheet extends ConsumerStatefulWidget {
  const ScanReceiptSheet({super.key, this.initialText});

  /// Test seam: synthetic OCR text, as if a receipt had just been read.
  final String? initialText;

  @override
  ConsumerState<ScanReceiptSheet> createState() => _ScanReceiptSheetState();
}

class _ScanReceiptSheetState extends ConsumerState<ScanReceiptSheet> {
  bool _reading = false;
  String? _error;
  ParsedReceipt? _found;

  @override
  void initState() {
    super.initState();
    final t = widget.initialText;
    if (t != null) _found = parsePaperReceipt(t);
  }

  Future<void> _scan(PhotoSource source) async {
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final path = await ref.read(photoPickerProvider).pick(source);
      if (path == null) {
        if (mounted) setState(() => _reading = false);
        return;
      }
      final text = await ref.read(ocrServiceProvider).read(path);
      if (!mounted) return;
      setState(() {
        _reading = false;
        if (text.trim().isEmpty) {
          _error =
              'No text found in that photo. Try a sharper one, '
              'or type it instead.';
          _found = null;
        } else {
          _found = parsePaperReceipt(text);
        }
      });
    } on Object {
      if (mounted) {
        setState(() {
          _reading = false;
          _error =
              'Could not open the camera or photos. '
              'Check the permission in Settings.';
        });
      }
    }
  }

  void _review() {
    final r = _found;
    if (r == null) return;
    final cards = ref.read(myCardsProvider).value ?? const <CreditCard>[];
    final paidWith = r.cardLast4 == null
        ? null
        : cards.where((c) => c.last4 == r.cardLast4).firstOrNull?.id;
    final merchant = r.merchantName == 'Unknown' ? null : r.merchantName;
    final root = rootNavigatorKey.currentContext ?? context;
    // Read now: this sheet is gone by the time the payment is saved.
    final marks = ref.read(introMarksProvider.notifier);
    Navigator.of(context).pop();
    showPulseSheet<void>(
      root,
      builder: (_) => AddManualTxSheet(
        onSaved: () => marks.mark(IntroFact.scannedReceipt),
        initialAmount: r.totalMinor == null ? null : r.totalMinor! / 100,
        initialMerchant: merchant,
        initialCategory: SpendCategory.byId(guessCategorySlug(merchant)),
        initialNote: 'Scanned receipt',
        initialPaidWith: paidWith,
        initialDate: r.when,
      ),
    );
  }

  void _typeInstead() {
    final root = rootNavigatorKey.currentContext ?? context;
    Navigator.of(context).pop();
    showPulseSheet<void>(root, builder: (_) => const AddManualTxSheet());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final ocr = ref.watch(ocrServiceProvider);
    final r = _found;
    return SheetScaffold(
      title: 'Scan a receipt',
      subtitle: 'Read on this phone. Nothing saves until you check it.',
      footer: r == null
          ? null
          : PrimaryButton(
              key: const Key('scan_review'),
              label: 'Check and save',
              onPressed: _review,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ocr.available)
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    key: const Key('scan_camera'),
                    label: 'Camera',
                    icon: Icons.photo_camera_outlined,
                    secondary: true,
                    loading: _reading,
                    onPressed: () => _scan(PhotoSource.camera),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: PrimaryButton(
                    key: const Key('scan_photos'),
                    label: 'Photos',
                    icon: Icons.photo_library_outlined,
                    secondary: true,
                    onPressed: _reading
                        ? null
                        : () => _scan(PhotoSource.gallery),
                  ),
                ),
              ],
            )
          else
            Text(
              'Scanning is not available here. Type the payment instead.',
              style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: Text(
                _error!,
                style: context.tt.bodySmall!.copyWith(color: c.negative),
              ),
            ),
          if (r != null) ...[
            const SizedBox(height: Space.lg),
            Container(
              key: const Key('scan_found'),
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: c.surface,
                border: Border.all(color: c.border, width: 0.5),
                borderRadius: BorderRadius.circular(Radii.md),
              ),
              child: Row(
                children: [
                  MerchantMark(
                    merchant: r.merchantName,
                    category:
                        SpendCategory.byId(guessCategorySlug(r.merchantName)) ??
                        SpendCategory.other,
                    size: 40,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.merchantName == 'Unknown'
                              ? 'Shop not read'
                              : r.merchantName,
                          style: context.tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [
                            DateFormat('EEE d MMM yyyy').format(r.when),
                            if (r.cardLast4 != null) 'card ••${r.cardLast4}',
                          ].join(' · '),
                          style: context.tt.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Flexible so large text wraps the total instead of
                  // overflowing the card (31px at 2x, #427 CI).
                  Flexible(
                    child: Text(
                      r.totalMinor == null
                          ? 'Total not read'
                          : 'AED ${(r.totalMinor! / 100).toStringAsFixed(2)}',
                      textAlign: TextAlign.end,
                      style: context.tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(
              'Check the shop, total and card on the next screen. '
              'Pulse never books a scan on its own.',
              style: context.tt.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          const SizedBox(height: Space.md),
          Center(
            child: TextAction(
              'Type it instead',
              key: const Key('scan_type_instead'),
              onTap: _typeInstead,
            ),
          ),
        ],
      ),
    );
  }
}
