import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'merchant_suggestion.dart';
import 'merchant_suggestion_answers.dart';
import 'merchant_suggestion_card.dart';
import 'strings/merchant_suggestion_strings.dart';

/// Merchants that are probably the same, for the user to decide.
class MerchantSuggestionsScreen extends StatefulWidget {
  final MerchantSuggestions initial;
  final MerchantSuggestionService service;
  final MerchantSuggestionAnswers answers;

  const MerchantSuggestionsScreen({
    super.key,
    required this.initial,
    required this.service,
    required this.answers,
  });

  @override
  State<MerchantSuggestionsScreen> createState() => _MerchantSuggestionsScreenState();
}

class _MerchantSuggestionsScreenState extends State<MerchantSuggestionsScreen> with ServerScreen {
  late MerchantSuggestions _open = widget.initial;
  ForkApiException? _loadError;
  bool _isBusy = false;

  Future<void> _refresh() async {
    final token = await accessToken();
    if (token == null) return;
    try {
      final loaded = await widget.service.fetchAll(accessToken: token);
      if (!mounted) return;
      setState(() {
        _open = loaded;
        _loadError = null;
      });
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  Future<void> _answer(
    MerchantSuggestionAnswer send,
    MerchantSuggestion suggestion,
    String done,
  ) async {
    final isAnswered = await send(context, suggestion, _setBusy);
    if (isAnswered) showMessage(done);
    if (!mounted) return;

    if (isAnswered) {
      setState(() {
        _open = (
          suggestions: _open.suggestions.where((open) => open != suggestion).toList(),
          totalCount: _open.totalCount - 1,
        );
      });
    }
    // One answer can settle or change other questions, and a refusal means that
    // this one is outdated
    await tellingWork(_setBusy, _refresh);
  }

  void _setBusy(bool isBusy) {
    if (mounted) setState(() => _isBusy = isBusy);
  }

  @override
  Widget build(BuildContext context) {
    final strings = MerchantSuggestionStrings.of(context);
    final (:suggestions, :totalCount) = _open;
    final error = _loadError;
    return CollapsingPage(
      title: strings.title,
      belowHeader: _isBusy ? const LinearProgressIndicator() : null,
      onRefresh: _refresh,
      slivers: [
        PageList(
          children: [
            if (error != null)
              PageNotice(
                icon: Icons.cloud_off,
                text: strings.failure(error, fallback: strings.loadFailed),
                onRetry: _refresh,
              ),
            if (suggestions.isEmpty)
              PageMessage(icon: Icons.check_circle_outline, title: strings.empty),
            for (final suggestion in suggestions)
              MerchantSuggestionCard(
                key: ValueKey(suggestion.merchant.id),
                suggestion: suggestion,
                isEnabled: !_isBusy,
                onMerge: () => _answer(widget.answers.merge, suggestion, strings.merged),
                onChooseAnother: () =>
                    _answer(widget.answers.chooseAnother, suggestion, strings.merged),
                onReject: () => _answer(widget.answers.reject, suggestion, strings.rejected),
              ),
            if (totalCount > suggestions.length)
              Padding(
                padding: const EdgeInsets.all(SureSpacing.xl),
                child: Text(strings.more),
              ),
          ],
        ),
        const PageEndGap(),
      ],
    );
  }
}
