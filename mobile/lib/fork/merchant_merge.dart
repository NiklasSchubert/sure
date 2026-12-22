import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'managed_merchant.dart';
import 'merchant_logo.dart';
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

  final target = await showModalBottomSheet<ManagedMerchant>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TargetSheet(targets: sortedByName(targets)),
  );
  if (target == null || !context.mounted) return null;

  final confirmed = await _confirmMerge(context, sources, target);
  return confirmed ? target : null;
}

Future<bool> _confirmMerge(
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

class _TargetSheet extends StatefulWidget {
  final List<ManagedMerchant> targets;

  const _TargetSheet({required this.targets});

  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final needle = _query.trim().toLowerCase();
    final visible = widget.targets.where((m) => m.name.toLowerCase().contains(needle)).toList();
    final media = MediaQuery.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.75),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: MerchantStrings.of(context).search,
                ),
                onChanged: (query) => setState(() => _query = query),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final merchant = visible[index];
                  return ListTile(
                    leading: MerchantAvatar(merchant: merchant),
                    title: Text(merchant.name),
                    onTap: () => Navigator.of(context).pop(merchant),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
