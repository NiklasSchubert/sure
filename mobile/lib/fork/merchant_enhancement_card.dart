import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'list_page_parts.dart';
import 'managed_merchant.dart';
import 'merchant_enhancement_service.dart';
import 'snack_bars.dart';
import 'strings/merchant_enhancement_strings.dart';

/// Has AI look up the websites of merchants from a bank. Takes no room when
/// there is nothing to look up or the user may not.
class MerchantEnhancementCard extends StatefulWidget {
  /// The card asks the server again whenever this list was loaded again.
  final List<ManagedMerchant> merchants;
  final Future<String?> Function() accessToken;
  final MerchantEnhancementService? service;

  const MerchantEnhancementCard({
    super.key,
    required this.merchants,
    required this.accessToken,
    this.service,
  });

  @override
  State<MerchantEnhancementCard> createState() => _MerchantEnhancementCardState();
}

class _MerchantEnhancementCardState extends State<MerchantEnhancementCard> {
  late final MerchantEnhancementService _service = widget.service ?? MerchantEnhancementService();
  MerchantEnhancement? _enhancement;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(MerchantEnhancementCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.merchants, widget.merchants)) unawaited(_load());
  }

  Future<void> _load() async {
    final token = await widget.accessToken();
    if (token == null) return;
    final enhancement = await _service.fetch(accessToken: token);
    if (mounted) setState(() => _enhancement = enhancement);
  }

  Future<void> _start() async {
    final strings = MerchantEnhancementStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final token = await widget.accessToken();
    if (token == null) {
      messenger.showError(strings.signInAgain);
      return;
    }
    try {
      await _service.start(accessToken: token);
    } on ForkApiException catch (e) {
      messenger.showError(strings.failure(e));
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final enhancement = _enhancement;
    if (enhancement == null || !enhancement.isAvailable) return const SizedBox.shrink();

    final strings = MerchantEnhancementStrings.of(context);
    if (enhancement.isRunning) {
      return PageNotice(icon: Icons.auto_awesome, text: strings.running);
    }
    if (enhancement.merchantCount == 0) return const SizedBox.shrink();

    return SureCard(
      margin: pageCardMargin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SureSpacing.lg,
        children: [
          Text(strings.missingWebsites(enhancement.merchantCount)),
          BusyAction(
            action: _start,
            builder: (_, start) => OutlinedButton.icon(
              icon: const Icon(Icons.auto_awesome),
              onPressed: start,
              label: BusyLabel(strings.enhance, isBusy: start == null),
            ),
          ),
        ],
      ),
    );
  }
}
