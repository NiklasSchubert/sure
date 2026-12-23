import 'package:flutter/material.dart';

import 'managed_merchant.dart';
import 'merchant_logo.dart';
import 'strings/merchant_strings.dart';

/// Completes with null when dismissed. [merchants] is read again when
/// [updates] fires.
Future<ManagedMerchant?> showMerchantPicker(
  BuildContext context, {
  required List<ManagedMerchant> Function() merchants,
  Listenable? updates,
}) {
  return showModalBottomSheet<ManagedMerchant>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ListenableBuilder(
      listenable: updates ?? const AlwaysStoppedAnimation(0),
      builder: (_, __) => _MerchantPickerSheet(merchants: sortedByName(merchants())),
    ),
  );
}

class _MerchantPickerSheet extends StatefulWidget {
  final List<ManagedMerchant> merchants;

  const _MerchantPickerSheet({required this.merchants});

  @override
  State<_MerchantPickerSheet> createState() => _MerchantPickerSheetState();
}

class _MerchantPickerSheetState extends State<_MerchantPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = MerchantStrings.of(context);
    final needle = _query.trim().toLowerCase();
    final visible = widget.merchants.where((m) => m.name.toLowerCase().contains(needle)).toList();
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
                  hintText: strings.search,
                ),
                onChanged: (query) => setState(() => _query = query),
              ),
            ),
            if (visible.isEmpty)
              Padding(padding: const EdgeInsets.all(16), child: Text(strings.empty)),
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
