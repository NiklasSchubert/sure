import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'merchant_edit_service.dart';
import 'merchant_picker_sheet.dart';
import 'recurring_form_fields.dart';
import 'strings/transaction_edit_strings.dart';
import 'tag_cache.dart';
import 'tag_change_publisher.dart';
import 'tag_creation.dart';
import 'tag_picker_sheet.dart';

/// The merchant and tags picked for a new transaction.
class TransactionLabels {
  final ManagedMerchant? merchant;
  final Map<String, String> tagNamesById;

  const TransactionLabels({this.merchant, this.tagNamesById = const {}});

  List<String> get tagIds => tagNamesById.keys.toList();
  List<String> get tagNames => tagNamesById.values.toList();

  TransactionLabels withMerchant(ManagedMerchant? merchant) =>
      TransactionLabels(merchant: merchant, tagNamesById: tagNamesById);

  TransactionLabels withTags(Map<String, String> tagNamesById) =>
      TransactionLabels(merchant: merchant, tagNamesById: tagNamesById);
}

/// Merchant and tags in the form of a new transaction. They come from this
/// device first, so that they can be picked offline.
class TransactionLabelFields extends StatefulWidget {
  /// Kept by the form, which can hide these fields.
  final ValueNotifier<TransactionLabels> labels;

  const TransactionLabelFields({super.key, required this.labels});

  @override
  State<TransactionLabelFields> createState() => _TransactionLabelFieldsState();
}

class _TransactionLabelFieldsState extends State<TransactionLabelFields> {
  final _merchantCache = MerchantCache.instance;
  final _tagCache = TagCache.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadChoices());
  }

  Future<void> _loadChoices() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final tagChangePublisher = TagChangePublisher.of(context);
    if (_merchantCache.merchants.isEmpty) await _merchantCache.load();
    await _tagCache.load();

    final accessToken = await auth.getValidAccessToken();
    if (accessToken == null) return;
    unawaited(
      _merchantCache.refresh(() => MerchantEditService().fetchAll(accessToken: accessToken)),
    );
    try {
      await tagChangePublisher.refresh(accessToken: accessToken);
    } on ForkApiException {
      // The tags kept on this device can still be picked
    }
  }

  Future<void> _pickMerchant() async {
    final picked = await showMerchantPicker(
      context,
      merchants: () => _merchantCache.merchants,
      updates: _merchantCache,
    );
    if (picked != null && mounted) widget.labels.value = widget.labels.value.withMerchant(picked);
  }

  void _removeMerchant() => widget.labels.value = widget.labels.value.withMerchant(null);

  Future<void> _pickTags() async {
    final chosen = widget.labels.value.tagNamesById;
    final created = <String, String>{};
    final pickedIds = await showTagPicker(
      context,
      tagNamesById: {...chosen, for (final tag in _tagCache.tags) tag.id: tag.name},
      selectedIds: chosen.keys.toSet(),
      onNewTag: (onCreated) => openNewTagForm(
        context,
        onCreated: (tag) {
          created[tag.id] = tag.name;
          onCreated(tag);
        },
      ),
    );
    if (pickedIds == null || !mounted) return;

    final namesById = {
      ...chosen,
      ...created,
      for (final tag in _tagCache.tags) tag.id: tag.name,
    };
    widget.labels.value = widget.labels.value.withTags({
      for (final id in pickedIds) id: namesById[id] ?? '',
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = TransactionEditStrings.of(context);

    return ValueListenableBuilder(
      valueListenable: widget.labels,
      builder: (context, labels, _) {
        final merchant = labels.merchant;
        return Column(
          spacing: 16,
          children: [
            RecurringTapField(
              label: strings.merchant,
              text: merchant?.name ?? strings.noMerchant,
              leadingIcon: Icons.storefront,
              icon: Icons.arrow_drop_down,
              onTap: _pickMerchant,
              trailing: merchant == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: strings.removeMerchant,
                      onPressed: _removeMerchant,
                    ),
            ),
            RecurringTapField(
              label: strings.tags,
              text: labels.tagNamesById.isEmpty ? strings.noTags : labels.tagNames.join(', '),
              leadingIcon: Icons.sell_outlined,
              icon: Icons.arrow_drop_down,
              onTap: _pickTags,
            ),
          ],
        );
      },
    );
  }
}
