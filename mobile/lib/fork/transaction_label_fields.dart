import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'managed_merchant.dart';
import 'recurring_form_fields.dart';
import 'strings/transaction_edit_strings.dart';
import 'tag_cache.dart';
import 'tag_change_publisher.dart';
import 'tag_creation.dart';
import 'tag_picker_sheet.dart';
import 'transaction_merchant_field.dart';

/// The merchant and tags picked for a transaction.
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

/// Merchant and tags in the form of a transaction. The choices come from this
/// device, so that they can be picked offline, and are brought up to date once
/// their sheet opens.
class TransactionLabelFields extends StatefulWidget {
  final ValueNotifier<TransactionLabels> labels;
  final bool isEnabled;

  const TransactionLabelFields({super.key, required this.labels, this.isEnabled = true});

  @override
  State<TransactionLabelFields> createState() => _TransactionLabelFieldsState();
}

class _TransactionLabelFieldsState extends State<TransactionLabelFields> {
  final _tagCache = TagCache.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_tagCache.load());
  }

  Future<void> _pickTags() async {
    final auth = context.read<AuthProvider>();
    final tagChangePublisher = TagChangePublisher.of(context);
    Future<void> refresh() async {
      final accessToken = await auth.getValidAccessToken();
      if (accessToken == null) throw const ForkApiException(401);
      await tagChangePublisher.refresh(accessToken: accessToken);
    }

    final chosen = widget.labels.value.tagNamesById;
    final created = <String, String>{};
    final pickedIds = await showTagPicker(
      context,
      tagNamesById: {...chosen, for (final tag in _tagCache.tags) tag.id: tag.name},
      selectedIds: chosen.keys.toSet(),
      refresh: refresh,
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
        return Column(
          spacing: 16,
          children: [
            TransactionMerchantField(labels: widget.labels, isEnabled: widget.isEnabled),
            RecurringTapField(
              label: strings.tags,
              text: labels.tagNamesById.isEmpty ? strings.noTags : labels.tagNames.join(', '),
              leadingIcon: Icons.sell_outlined,
              icon: Icons.arrow_drop_down,
              onTap: widget.isEnabled ? _pickTags : null,
            ),
          ],
        );
      },
    );
  }
}
