import 'package:flutter/material.dart';

import 'list_page_parts.dart';
import 'managed_merchant.dart';
import 'merchant_logo.dart';
import 'sheet_body.dart';
import 'strings/merchant_strings.dart';

/// Completes with null when dismissed. Give a [title] where the choice means
/// something else. [merchants] is read again when
/// [updates] fires.
Future<ManagedMerchant?> showMerchantPicker(
  BuildContext context, {
  required List<ManagedMerchant> Function() merchants,
  Listenable? updates,
  String? title,
}) {
  return showModalBottomSheet<ManagedMerchant>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ListenableBuilder(
      listenable: updates ?? const AlwaysStoppedAnimation(0),
      builder: (_, __) =>
          _MerchantPickerSheet(merchants: sortedByName(merchants()), title: title),
    ),
  );
}

class _MerchantPickerSheet extends StatefulWidget {
  final List<ManagedMerchant> merchants;
  final String? title;

  const _MerchantPickerSheet({required this.merchants, required this.title});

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

    return SheetBody(
      title: widget.title ?? strings.chooseMerchant,
      slivers: [
        SheetRows(
          count: visible.length,
          rowBuilder: (context, index) {
            final merchant = visible[index];
            return ListTile(
              leading: MerchantAvatar(merchant: merchant),
              title: Text(merchant.name),
              onTap: () => Navigator.of(context).pop(merchant),
            );
          },
        ),
      ],
      children: [
        TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: strings.search,
          ),
          onChanged: (query) => setState(() => _query = query),
        ),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(strings.empty, textAlign: TextAlign.center),
          ),
      ],
    );
  }
}
