import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/transactions_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_icon.dart';
import 'strings/not_downloaded_strings.dart';

/// Stands in for a list of transactions that has no rows, but is not known to
/// be empty.
class NotDownloadedView extends StatelessWidget {
  /// The transactions are being loaded without the provider knowing it yet.
  final bool isOpening;
  final VoidCallback onLoad;

  const NotDownloadedView({super.key, required this.isOpening, required this.onLoad});

  @override
  Widget build(BuildContext context) {
    final strings = NotDownloadedStrings.of(context);
    final palette = SureColors.of(context).palette;
    final transactions = context.watch<TransactionsProvider>();
    final isLoading = isOpening || transactions.isLoading;
    final hasFailed = transactions.error != null;
    final outcome = hasFailed ? strings.failed : strings.notLoaded;

    return Padding(
      padding: const EdgeInsets.all(SureSpacing.xxxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: SureSpacing.xl,
        children: [
          if (isLoading)
            const CircularProgressIndicator()
          else
            Icon(
              hasFailed ? Icons.error_outline : Icons.cloud_download_outlined,
              size: 56,
              color: palette.textSubdued,
            ),
          Semantics(
            liveRegion: true,
            child: Text(
              isLoading ? strings.loading : outcome,
              textAlign: TextAlign.center,
              style: isLoading
                  ? TextStyle(color: palette.textSecondary)
                  : Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (!isLoading)
            SureButton(
              label: AppLocalizations.of(context).commonTryAgain,
              variant: SureButtonVariant.outline,
              leading: const SureIcon(SureIcons.refresh, size: SureIconSize.sm),
              onPressed: onLoad,
            ),
        ],
      ),
    );
  }
}
