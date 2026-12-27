import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'managed_merchant.dart';
import 'merchant_picker_sheet.dart';
import 'strings/merchant_strings.dart';

/// Lets the user pick which of [merchants] takes over [sources] and confirm it.
/// Completes with null when the user backs out or no merchant is left.
Future<ManagedMerchant?> chooseMergeTarget(
  BuildContext context, {
  required List<ManagedMerchant> sources,
  required List<ManagedMerchant> merchants,
}) async {
  final sourceIds = {for (final source in sources) source.id};
  final targets = merchants.where((merchant) => !sourceIds.contains(merchant.id)).toList();
  if (targets.isEmpty) {
    final noTarget = MerchantStrings.of(context).noTarget;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(noTarget)));
    return null;
  }

  final target = await showMerchantPicker(
    context,
    merchants: () => targets,
    title: MerchantStrings.of(context).chooseRemaining,
  );
  if (target == null || !context.mounted) return null;

  final confirmed = await confirmMerge(context, sources, target);
  return confirmed ? target : null;
}

/// Asks whether [target] shall take over [sources].
Future<bool> confirmMerge(
  BuildContext context,
  List<ManagedMerchant> sources,
  ManagedMerchant target,
) async {
  final deletesOwn = sources.any((source) => !source.isFromProvider);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = MerchantStrings.of(context);
      return AlertDialog(
        title: Text(strings.mergeQuestion(target.name)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.mergeExplanation),
              const SizedBox(height: 8),
              for (final source in sources) Text('• ${source.name}'),
              if (deletesOwn) ...[
                const SizedBox(height: 8),
                Text(strings.mergeDeletesOwn),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.merge),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
