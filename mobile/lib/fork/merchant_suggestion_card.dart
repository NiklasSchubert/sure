import 'package:flutter/material.dart';

import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'list_page_parts.dart';
import 'merchant_logo.dart';
import 'merchant_suggestion.dart';
import 'strings/merchant_suggestion_strings.dart';

/// Asks whether two merchants are the same.
class MerchantSuggestionCard extends StatelessWidget {
  final MerchantSuggestion suggestion;

  /// Whether the answers can be given now.
  final bool isEnabled;
  final VoidCallback onMerge;
  final VoidCallback onChooseAnother;
  final VoidCallback onReject;

  const MerchantSuggestionCard({
    super.key,
    required this.suggestion,
    required this.isEnabled,
    required this.onMerge,
    required this.onChooseAnother,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final strings = MerchantSuggestionStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final palette = SureColors.of(context).palette;
    final secondary = textTheme.bodySmall?.copyWith(color: palette.textSecondary);
    return SureCard(
      margin: pageCardMargin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MerchantAvatar(merchant: suggestion.target),
              const SizedBox(width: SureSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      suggestion.merchant.name,
                      style: textTheme.titleSmall?.copyWith(
                        color: palette.textPrimary,
                        fontWeight: SureTokens.weightSemibold,
                      ),
                    ),
                    Text(
                      strings.question(suggestion),
                      style: textTheme.bodyMedium?.copyWith(color: palette.textPrimary),
                    ),
                    Text(strings.transactions(suggestion.transactionsCount), style: secondary),
                    Text(strings.isFinal, style: secondary),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: SureSpacing.lg),
          Wrap(
            spacing: SureSpacing.md,
            runSpacing: SureSpacing.md,
            children: [
              _button(strings.merge, SureButtonVariant.primary, onMerge),
              _button(strings.chooseAnother, SureButtonVariant.outline, onChooseAnother),
              _button(strings.reject, SureButtonVariant.outline, onReject),
            ],
          ),
        ],
      ),
    );
  }

  Widget _button(String label, SureButtonVariant variant, VoidCallback onPressed) => SureButton(
        label: label,
        variant: variant,
        size: SureButtonSize.sm,
        onPressed: isEnabled ? onPressed : null,
      );
}
