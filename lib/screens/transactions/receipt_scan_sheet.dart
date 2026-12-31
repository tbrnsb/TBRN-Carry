import 'package:daily_companion/services/photo_picker.dart';
import 'package:daily_companion/widgets/photo_viewer.dart'
    show choosePhotoSource;
import 'package:flutter/material.dart';

import '../../models/currency.dart';
import '../../services/receipt_scanner.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../utils/number_style.dart';
import '../../widgets/app_button.dart';

/// Both entry forms keep the scanner at the trailing edge of the form.
class ReceiptDetailsHeader extends StatelessWidget {
  const ReceiptDetailsHeader({
    super.key,
    required this.showScanner,
    required this.onScan,
  });

  final bool showScanner;
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(
        child: Semantics(
          header: true,
          child: Text(
            'Details',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      if (showScanner)
        Flexible(
          flex: 2,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsetsDirectional.only(start: 8),
              alignment: AlignmentDirectional.centerEnd,
            ),
            icon: const Icon(Icons.document_scanner_outlined),
            label: const Text('Scan receipt', textAlign: TextAlign.end),
            onPressed: onScan,
          ),
        ),
    ],
  );
}

Future<double?> showReceiptScanSheet(
  BuildContext context, {
  required Future<List<String>?> scan,
  required Currency currency,
  VoidCallback? onRetry,
  VoidCallback? onManualEntry,
}) {
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: FutureBuilder<List<String>?>(
          future: scan,
          builder: (context, snapshot) {
            final lines = snapshot.data;
            final totals = lines == null ? null : parseReceiptTotals(lines);
            final waiting = snapshot.connectionState != ConnectionState.done;
            final status = waiting
                ? 'Reading receipt…'
                : totals == null
                ? 'Couldn’t read this photo. Keep the full receipt in focus.'
                : totals.isEmpty
                ? lines!.isEmpty
                      ? 'No total found. Try a clearer photo.'
                      : 'No total found. Check the text or try a clearer photo.'
                : 'Choose a total to fill the amount in ${currency.code}.';
            final style =
                AppFormat.numberStyle == NumberStyle.commaDotNoDecimals
                ? NumberStyle.commaDot
                : AppFormat.numberStyle;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Receipt total',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Semantics(liveRegion: true, child: Text(status)),
                const SizedBox(height: AppSpacing.sm),
                if (waiting) const LinearProgressIndicator(),
                if (totals != null && totals.isEmpty && lines!.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('View receipt text'),
                    expandedAlignment: Alignment.centerLeft,
                    children: [SelectableText(lines.join('\n'))],
                  ),
                for (final total in totals ?? const <ReceiptTotal>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      borderRadius: AppRadii.controlRadius,
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: Icon(
                          Icons.document_scanner_outlined,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        titleTextStyle: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(
                              fontFeatures: AppType.tabularFigures,
                              fontWeight: FontWeight.bold,
                            ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        title: Text(
                          formatWith(
                            style,
                            total.amount,
                            currencyCode: currency.code,
                          ),
                        ),
                        subtitle: Text(total.receiptLine),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.pop(context, total.amount),
                      ),
                    ),
                  ),
                if (!waiting &&
                    (totals == null || totals.isEmpty) &&
                    onRetry != null) ...[
                  const SizedBox(height: 12),
                  AppButton.primary(
                    icon: Icons.add_a_photo_outlined,
                    label: 'Try another photo',
                    onPressed: () {
                      onRetry();
                      Navigator.pop(context);
                    },
                  ),
                  if (onManualEntry != null)
                    AppButton.tertiary(
                      label: 'Enter amount manually',
                      onPressed: () {
                        onManualEntry();
                        Navigator.pop(context);
                      },
                    ),
                ] else
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AppButton.tertiary(
                      label: waiting || totals?.isNotEmpty == true
                          ? 'Cancel'
                          : 'Close',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

Future<double?> scanTransactionReceipt(
  BuildContext context,
  Currency currency, {
  required FocusNode amountFocus,
}) async {
  while (context.mounted && ModalRoute.isCurrentOf(context) == true) {
    final source = await choosePhotoSource(
      context,
      const PlatformPhotoPicker(),
    );
    if (!context.mounted || source == null) return null;
    final path = await ReceiptScanner.pickPhoto(source);
    if (path == null ||
        !context.mounted ||
        ModalRoute.isCurrentOf(context) != true) {
      return null;
    }
    var retry = false;
    var manual = false;
    final amount = await showReceiptScanSheet(
      context,
      scan: ReceiptScanner.readLines(path)
          .timeout(const Duration(seconds: 30), onTimeout: () => null),
      currency: currency,
      onRetry: () => retry = true,
      onManualEntry: () => manual = true,
    );
    if (!context.mounted || ModalRoute.isCurrentOf(context) != true) {
      return null;
    }
    if (manual) amountFocus.requestFocus();
    if (!retry) return amount;
  }
  return null;
}
