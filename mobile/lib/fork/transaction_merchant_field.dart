import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'merchant_cache.dart';
import 'merchant_edit_service.dart';
import 'merchant_picker_sheet.dart';
import 'recurring_form_fields.dart';
import 'snack_bars.dart';
import 'strings/merchant_strings.dart';
import 'strings/transaction_edit_strings.dart';
import 'transaction_label_fields.dart';

/// The merchant among [labels]. The choices come from this device and are
/// brought up to date once their sheet opens.
class TransactionMerchantField extends StatefulWidget {
  final ValueNotifier<TransactionLabels> labels;
  final bool isEnabled;

  /// Instead of "No merchant", where none means something else.
  final String? emptyText;

  const TransactionMerchantField({
    super.key,
    required this.labels,
    this.isEnabled = true,
    this.emptyText,
  });

  @override
  State<TransactionMerchantField> createState() => _TransactionMerchantFieldState();
}

class _TransactionMerchantFieldState extends State<TransactionMerchantField> {
  final _merchantCache = MerchantCache.instance;
  bool _isLoadingMerchants = false;

  @override
  void initState() {
    super.initState();
    if (_merchantCache.merchants.isEmpty) unawaited(_merchantCache.load());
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
    messenger.showError(reason);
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
        return RecurringTapField(
          label: strings.merchant,
          text: merchant?.name ?? widget.emptyText ?? strings.noMerchant,
          leadingIcon: Icons.storefront,
          icon: Icons.arrow_drop_down,
          onTap: widget.isEnabled ? _pickMerchant : null,
          trailing: _merchantTrailing(strings, hasMerchant: merchant != null),
        );
      },
    );
  }
}
