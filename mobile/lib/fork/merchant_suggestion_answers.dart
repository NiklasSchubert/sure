import 'package:flutter/material.dart';

import 'api/fork_api_client.dart';
import 'busy.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'merchant_change_publisher.dart';
import 'merchant_edit_service.dart';
import 'merchant_merge.dart';
import 'merchant_suggestion.dart';
import 'snack_bars.dart';
import 'strings/merchant_suggestion_strings.dart';

/// Carries out what the user answers to a [MerchantSuggestion], to its end even
/// when they leave meanwhile. `onWorkingChanged` leaves out the time the user
/// takes to choose or confirm.
class MerchantSuggestionAnswers {
  final MerchantSuggestionService _service;
  final MerchantEditService _merchants;
  final MerchantChangePublisher _publisher;
  final MerchantCache _cache;
  final Future<String?> Function() _loadAccessToken;

  MerchantSuggestionAnswers({
    required MerchantSuggestionService service,
    required MerchantEditService merchants,
    required MerchantChangePublisher publisher,
    required MerchantCache cache,
    required Future<String?> Function() loadAccessToken,
  })  : _service = service,
        _merchants = merchants,
        _publisher = publisher,
        _cache = cache,
        _loadAccessToken = loadAccessToken;

  /// Completes with whether the merchants were merged.
  Future<bool> merge(
    BuildContext context,
    MerchantSuggestion suggestion,
    ValueChanged<bool> onWorkingChanged,
  ) async {
    final MerchantSuggestion(:merchant, :target) = suggestion;
    final confirmed = merchant.isFromProvider || await confirmMerge(context, [merchant], target);
    if (!confirmed || !context.mounted) return false;
    return _tellingFailure(
      context,
      onWorkingChanged,
      (token) => _mergeInto(token, suggestion, target),
    );
  }

  /// Completes with whether the merchants were merged.
  Future<bool> chooseAnother(
    BuildContext context,
    MerchantSuggestion suggestion,
    ValueChanged<bool> onWorkingChanged,
  ) async {
    var merchants = const <ManagedMerchant>[];
    final hasLoaded = await _tellingFailure(context, onWorkingChanged, (token) async {
      merchants = await _merchants.fetchAll(accessToken: token);
    });
    if (!hasLoaded || !context.mounted) return false;

    final target =
        await chooseMergeTarget(context, sources: [suggestion.merchant], merchants: merchants);
    if (target == null || !context.mounted) return false;
    return _tellingFailure(
      context,
      onWorkingChanged,
      (token) => _mergeInto(token, suggestion, target),
    );
  }

  /// Completes with whether the answer was saved.
  Future<bool> reject(
    BuildContext context,
    MerchantSuggestion suggestion,
    ValueChanged<bool> onWorkingChanged,
  ) =>
      _tellingFailure(
        context,
        onWorkingChanged,
        (token) => _service.reject(accessToken: token, suggestion: suggestion),
      );

  Future<void> _mergeInto(
    String token,
    MerchantSuggestion suggestion,
    ManagedMerchant target,
  ) async {
    final id = suggestion.merchant.id;
    try {
      final merged =
          await _service.merge(accessToken: token, suggestion: suggestion, target: target);
      final replacements = {id: MerchantReplacement.merged(merged)};
      await _cache.load();
      final known = _cache.merchants;
      await _publisher.publish(
        accessToken: token,
        // Without a list yet, the one merchant would look like all there are
        merchants: known.isEmpty ? known : withReplacements(known, replacements),
        replacements: replacements,
      );
    } on ForkApiException catch (e) {
      if (e.mayHaveSucceeded) _publisher.expect({id: MerchantReplacement.merged(target)});
      rethrow;
    }
  }

  Future<bool> _tellingFailure(
    BuildContext context,
    ValueChanged<bool> onWorkingChanged,
    Future<void> Function(String token) action,
  ) {
    final strings = MerchantSuggestionStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    return tellingWork(onWorkingChanged, () async {
      final token = await _loadAccessToken();
      if (token == null) {
        messenger.showError(strings.signInAgain);
        return false;
      }
      try {
        await action(token);
        return true;
      } on ForkApiException catch (e) {
        messenger.showError(strings.failure(e));
        return false;
      }
    });
  }
}

typedef MerchantSuggestionAnswer = Future<bool> Function(
  BuildContext context,
  MerchantSuggestion suggestion,
  ValueChanged<bool> onWorkingChanged,
);
