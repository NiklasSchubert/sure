import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'merchant_edit_service.dart';
import 'merchant_picker_sheet.dart';
import 'recurring_form_fields.dart';
import 'strings/merchant_strings.dart';
import 'strings/transaction_edit_strings.dart';
import 'tag_cache.dart';
import 'tag_change_publisher.dart';
import 'tag_creation.dart';
import 'tag_picker_sheet.dart';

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
  /// Kept by the form, which can hide these fields.
  final ValueNotifier<TransactionLabels> labels;
  final bool isEnabled;

  const TransactionLabelFields({super.key, required this.labels, this.isEnabled = true});

  @override
  State<TransactionLabelFields> createState() => _TransactionLabelFieldsState();
}

class _TransactionLabelFieldsState extends State<TransactionLabelFields> {
  final _merchantCache = MerchantCache.instance;
  final _tagCache = TagCache.instance;
  bool _isLoadingMerchants = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadChoices());
  }

  Future<void> _loadChoices() async {
    if (_merchantCache.merchants.isEmpty) await _merchantCache.load();
    await _tagCache.load();
  }

  /// Returns why the merchants could not be loaded.
  Future<ForkApiException?> _refreshMerchants() async {
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (accessToken == null) return const ForkApiException(401);

    ForkApiException? failure;
    await _merchantCache.refresh(() async {
      try {
        return await MerchantEditService().fetchAll(accessToken: accessToken);
      } on ForkApiException catch (e) {
        failure = e;
        rethrow;
      }
    });
    return failure;
  }

  /// Without any merchant the sheet would claim that there are none, so it
  /// waits for the first ones. Returns whether it can open.
  Future<bool> _loadFirstMerchants() async {
    if (_isLoadingMerchants) return false;
    final strings = MerchantStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final page = ModalRoute.of(context);
    setState(() => _isLoadingMerchants = true);
    final failure = await _refreshMerchants();
    if (!mounted) return false;
    setState(() => _isLoadingMerchants = false);

    final isStillWanted = widget.isEnabled && (page?.isCurrent ?? true);
    if (!isStillWanted) return false;
    if (failure == null || _merchantCache.merchants.isNotEmpty) return true;

    final hasOwnReason = failure.isUnauthorized || failure.isNetworkError;
    final reason = hasOwnReason ? strings.failure(failure) : strings.loadFailed;
    messenger.showSnackBar(SnackBar(content: Text(reason)));
    return false;
  }

  Future<void> _pickMerchant() async {
    if (_merchantCache.merchants.isEmpty) {
      final canOpen = await _loadFirstMerchants();
      if (!canOpen || !mounted) return;
    } else {
      unawaited(_refreshMerchants());
    }
    final picked = await showMerchantPicker(
      context,
      merchants: () => _merchantCache.merchants,
      updates: _merchantCache,
    );
    if (picked != null && mounted) widget.labels.value = widget.labels.value.withMerchant(picked);
  }

  void _removeMerchant() => widget.labels.value = widget.labels.value.withMerchant(null);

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

  Widget? _merchantTrailing(TransactionEditStrings strings, {required bool hasMerchant}) {
    if (_isLoadingMerchants) return const Center(widthFactor: 1, child: BusySpinner());
    if (!hasMerchant || !widget.isEnabled) return null;
    return IconButton(
      icon: const Icon(Icons.clear),
      tooltip: strings.removeMerchant,
      onPressed: _removeMerchant,
    );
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
              onTap: widget.isEnabled ? _pickMerchant : null,
              trailing: _merchantTrailing(strings, hasMerchant: merchant != null),
            ),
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
