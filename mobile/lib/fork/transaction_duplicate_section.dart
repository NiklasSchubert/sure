import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'pending_duplicate_publisher.dart';
import 'pending_duplicate_service.dart';
import 'pending_duplicate_sheet.dart';
import 'strings/pending_duplicate_strings.dart';
import 'snack_bars.dart';
import 'transaction_meta_store.dart';

/// Merges a pending transaction with its booking: the one the server suggests,
/// or one the user finds.
class TransactionDuplicateSection extends StatefulWidget {
  final OfflineTransaction transaction;

  /// Fires once the transaction no longer exists, while its page is on top.
  final VoidCallback onRemoved;

  /// Fires once there is no suggested booking any more.
  final VoidCallback? onSuggestionResolved;

  /// Whether the page holds edits, which a merge would lose.
  final bool Function() hasUnsavedEdits;

  /// Whether the page is saving the transaction.
  final bool isSaving;
  final PendingDuplicateService? service;
  final PendingDuplicatePublisher? publisher;

  const TransactionDuplicateSection({
    super.key,
    required this.transaction,
    required this.onRemoved,
    this.onSuggestionResolved,
    required this.hasUnsavedEdits,
    this.isSaving = false,
    this.service,
    this.publisher,
  });

  @override
  State<TransactionDuplicateSection> createState() => _TransactionDuplicateSectionState();
}

sealed class _Suggestion {
  const _Suggestion();
}

class _NoSuggestion extends _Suggestion {
  const _NoSuggestion();
}

class _LoadingSuggestion extends _Suggestion {
  const _LoadingSuggestion();
}

class _UnavailableSuggestion extends _Suggestion {
  final String reason;
  final bool canRetry;

  const _UnavailableSuggestion(this.reason, {this.canRetry = true});
}

class _OpenSuggestion extends _Suggestion {
  final MergeSide booked;
  final PendingDuplicate duplicate;

  const _OpenSuggestion(this.booked, this.duplicate);
}

/// What an action needs to finish after the user left the page.
class _Surroundings {
  final PendingDuplicateStrings strings;
  final ScaffoldMessengerState messenger;
  final AuthProvider auth;
  final PendingDuplicatePublisher publisher;
  final ModalRoute<Object?>? page;
  final VoidCallback onRemoved;

  const _Surroundings({
    required this.strings,
    required this.messenger,
    required this.auth,
    required this.publisher,
    required this.page,
    required this.onRemoved,
  });

  void say(String message) => messenger.showSnackBar(SnackBar(content: Text(message)));

  void complain(String message) => messenger.showError(message);

  /// False as soon as the page starts to close.
  bool get isPageOpen => page?.isActive ?? false;

  void leavePage() {
    if (!isPageOpen) return;
    page?.navigator?.popUntil((route) => route == page);
    onRemoved();
  }
}

class _TransactionDuplicateSectionState extends State<TransactionDuplicateSection> {
  late final PendingDuplicateService _service = widget.service ?? PendingDuplicateService();
  late _Suggestion _suggestion;
  bool _isBusy = false;
  bool _isSending = false;
  bool _isDismissing = false;

  /// A merge got no answer, so the transaction being gone means it worked.
  bool _isMergeUnconfirmed = false;

  String get _transactionId => widget.transaction.id!;
  TransactionMeta get _meta => TransactionMetaStore.instance.get(_transactionId);

  @override
  void initState() {
    super.initState();
    _suggestion = const _NoSuggestion();
    if (_meta.possibleDuplicate) _loadFirstSuggestion();
  }

  @override
  void didUpdateWidget(TransactionDuplicateSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The page can learn of the possible duplicate while it is open
    final isNewHint = _meta.possibleDuplicate && _suggestion is _NoSuggestion;
    if (isNewHint && !_isBusy) _loadFirstSuggestion();
  }

  void _loadFirstSuggestion() {
    _suggestion = const _LoadingSuggestion();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _exclusively(_loadSuggestion);
    });
  }

  _Surroundings _surroundings() => _Surroundings(
        strings: PendingDuplicateStrings.of(context),
        messenger: ScaffoldMessenger.of(context),
        auth: context.read<AuthProvider>(),
        publisher: widget.publisher ??
            PendingDuplicatePublisher(transactionsProvider: context.read<TransactionsProvider>()),
        page: ModalRoute.of(context),
        onRemoved: widget.onRemoved,
      );

  Future<void> _exclusively(Future<void> Function(_Surroundings around) action) async {
    if (_isBusy) return;
    _isBusy = true;
    try {
      await action(_surroundings());
    } finally {
      _isBusy = false;
    }
  }

  void _update(VoidCallback change) {
    if (mounted) setState(change);
  }

  Future<void> _loadSuggestion(_Surroundings around) async {
    final accessToken = await around.auth.getValidAccessToken();
    if (accessToken == null) {
      _update(() => _suggestion = _UnavailableSuggestion(around.strings.signInAgain));
      return;
    }
    await _reloadSuggestion(around, accessToken);
  }

  /// Returns whether it is known that the transaction still exists. After a
  /// write, a failure is also told to a user who left the page.
  Future<bool> _reloadSuggestion(
    _Surroundings around,
    String accessToken, {
    bool isAfterWrite = false,
  }) async {
    _update(() => _suggestion = const _LoadingSuggestion());
    try {
      final answer = await _service.fetch(accessToken: accessToken, transactionId: _transactionId);
      _isMergeUnconfirmed = false;
      _showAnswer(answer);
      return true;
    } on ForkApiException catch (e) {
      if (PendingDuplicateService.isGone(e)) {
        await _publishRemoval(around, accessToken);
        return false;
      }
      final strings = around.strings;
      final reason = _isMergeUnconfirmed
          ? strings.mergeUnknown
          : pendingDuplicateFailure(e, strings, fallback: strings.loadFailed);
      final canRetry = !PendingDuplicateService.isUnsupported(e);
      _update(() => _suggestion = _UnavailableSuggestion(reason, canRetry: canRetry));
      final isShown = mounted && around.isPageOpen;
      if (isAfterWrite && !isShown) around.complain(reason);
      return false;
    }
  }

  void _showAnswer(PendingDuplicate answer) {
    final booked = answer.suggestion;
    if (booked == null) {
      if (_meta.possibleDuplicate) TransactionMetaStore.instance.resolveDuplicate(_transactionId);
      _dropSuggestion();
      return;
    }
    _update(() => _suggestion = _OpenSuggestion(booked, answer));
  }

  void _dropSuggestion() {
    if (!mounted) return;
    setState(() => _suggestion = const _NoSuggestion());
    widget.onSuggestionResolved?.call();
  }

  Future<void> _publishRemoval(
    _Surroundings around,
    String accessToken, {
    Transaction? booked,
  }) async {
    final wasMerged = booked != null || _isMergeUnconfirmed;
    await around.publisher.publishRemoval(
      accessToken: accessToken,
      removedId: _transactionId,
      booked: booked,
    );
    around.say(wasMerged ? around.strings.merged : around.strings.alreadyGone);
    around.leavePage();
  }

  Future<void> _send(
    _Surroundings around,
    Future<void> Function(String accessToken) request, {
    bool isDismissal = false,
  }) async {
    _update(() {
      _isSending = true;
      _isDismissing = isDismissal;
    });
    try {
      final accessToken = await around.auth.getValidAccessToken();
      if (accessToken == null) {
        around.complain(around.strings.signInAgain);
        return;
      }
      await request(accessToken);
    } finally {
      _update(() => _isSending = false);
    }
  }

  /// Tells the user when edits on the page stand in the way of a merge.
  bool _isBlockedByEdits(_Surroundings around) {
    final isBlocked = widget.hasUnsavedEdits();
    if (isBlocked) around.say(around.strings.unsavedEdits);
    return isBlocked;
  }

  Future<void> _confirmAndMerge(
    _Surroundings around,
    MergeSide booked,
    PendingDuplicate duplicate,
  ) async {
    if (!mounted || _isBlockedByEdits(around)) return;
    final confirmed = await confirmPendingDuplicateMerge(
      context,
      duplicate: duplicate,
      booked: booked,
    );
    if (!confirmed) return;

    await _send(around, (accessToken) async {
      try {
        final merged = await _service.merge(
          accessToken: accessToken,
          transactionId: _transactionId,
          bookedTransactionId: booked.id,
        );
        await _publishRemoval(around, accessToken, booked: merged);
      } on ForkApiException catch (e) {
        await _recoverFromMerge(e, around, accessToken);
      }
    });
  }

  Future<void> _recoverFromMerge(
    ForkApiException error,
    _Surroundings around,
    String accessToken,
  ) async {
    if (PendingDuplicateService.isGone(error)) {
      await _publishRemoval(around, accessToken);
      return;
    }

    final strings = around.strings;
    if (error.mayHaveSucceeded) {
      _isMergeUnconfirmed = true;
      final stillExists = await _reloadSuggestion(around, accessToken, isAfterWrite: true);
      if (stillExists) around.complain(strings.mergeFailed);
      return;
    }

    around.complain(pendingDuplicateFailure(error, strings, fallback: strings.mergeFailed));
    final isOutdated = error.statusCode == 422;
    if (!isOutdated) return;
    around.publisher.syncInBackground(accessToken: accessToken);
    if (_suggestion is _OpenSuggestion) await _reloadSuggestion(around, accessToken);
  }

  Future<void> _dismiss(_Surroundings around) => _send(around, isDismissal: true, (accessToken) async {
        try {
          await _service.dismiss(accessToken: accessToken, transactionId: _transactionId);
        } on ForkApiException catch (e) {
          final isDismissed = await _recoverFromDismissal(e, around, accessToken);
          if (!isDismissed) return;
        }
        TransactionMetaStore.instance.resolveDuplicate(_transactionId);
        _dropSuggestion();
        around.say(around.strings.dismissed);
        await around.publisher.showCached(accessToken: accessToken);
      });

  Future<bool> _recoverFromDismissal(
    ForkApiException error,
    _Surroundings around,
    String accessToken,
  ) async {
    if (PendingDuplicateService.isGone(error)) {
      await _publishRemoval(around, accessToken);
      return false;
    }
    if (error.errorCode == 'no_suggestion') return true;

    final strings = around.strings;
    if (error.mayHaveSucceeded) {
      final stillExists = await _reloadSuggestion(around, accessToken, isAfterWrite: true);
      if (!stillExists) return false;
      final isDismissed = !_meta.possibleDuplicate;
      if (!isDismissed) around.complain(strings.dismissFailed);
      return isDismissed;
    }
    around.complain(pendingDuplicateFailure(error, strings, fallback: strings.dismissFailed));
    return false;
  }

  Future<void> _findBooking(_Surroundings around) async {
    if (_isBlockedByEdits(around)) return;
    String? usedToken;
    final choice = await showBookingSheet(
      context,
      loadPage: (page) async {
        final accessToken = await around.auth.getValidAccessToken();
        if (accessToken == null) throw const ForkApiException(401);
        usedToken = accessToken;
        return _service.fetch(
          accessToken: accessToken,
          transactionId: _transactionId,
          page: page,
        );
      },
    );

    final accessToken = usedToken;
    switch (choice) {
      case BookingPicked(:final booked, :final duplicate):
        await _confirmAndMerge(around, booked, duplicate);
      case PendingTransactionGone() when accessToken != null:
        await _publishRemoval(around, accessToken);
      default:
        return;
    }
  }

  List<Widget> _suggestionDetails(_Suggestion suggestion, PendingDuplicateStrings strings) {
    return switch (suggestion) {
      _NoSuggestion() => const [],
      _LoadingSuggestion() => const [
          SizedBox(height: SureSpacing.lg),
          LinearProgressIndicator(),
        ],
      _UnavailableSuggestion(:final reason) => [
          const SizedBox(height: SureSpacing.lg),
          Text(reason),
        ],
      _OpenSuggestion(:final booked, :final duplicate) => [
          MergeSideTile(side: booked),
          if (!duplicate.canMerge && !duplicate.canDismiss) Text(strings.readOnly),
        ],
    };
  }

  List<Widget> _actions(_Suggestion suggestion, PendingDuplicateStrings strings) {
    VoidCallback? start(Future<void> Function(_Surroundings around) action) =>
        _isSending || widget.isSaving ? null : () => _exclusively(action);

    final isMergeOpen = suggestion is _UnavailableSuggestion && _isMergeUnconfirmed;
    return [
      if (suggestion is _UnavailableSuggestion && suggestion.canRetry)
        SureButton(
          label: strings.tryAgain,
          variant: SureButtonVariant.outline,
          size: SureButtonSize.sm,
          onPressed: start(_loadSuggestion),
        ),
      if (suggestion is _OpenSuggestion && suggestion.duplicate.canMerge)
        SureButton(
          label: strings.merge,
          size: SureButtonSize.sm,
          loading: _isSending && !_isDismissing,
          onPressed: start(
            (around) => _confirmAndMerge(around, suggestion.booked, suggestion.duplicate),
          ),
        ),
      if (suggestion is _OpenSuggestion && suggestion.duplicate.canDismiss)
        SureButton(
          label: strings.notTheSame,
          variant: SureButtonVariant.outline,
          size: SureButtonSize.sm,
          loading: _isSending && _isDismissing,
          onPressed: start(_dismiss),
        ),
      if (_meta.pending && !isMergeOpen)
        SureButton(
          label: strings.findBooking,
          variant: suggestion is _NoSuggestion ? SureButtonVariant.outline : SureButtonVariant.ghost,
          size: SureButtonSize.sm,
          loading: _isSending && suggestion is _NoSuggestion,
          onPressed: suggestion is _LoadingSuggestion ? null : start(_findBooking),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final suggestion = _suggestion;
    final hasSuggestion = suggestion is! _NoSuggestion;
    if (!_meta.pending && !hasSuggestion) return const SizedBox.shrink();

    final strings = PendingDuplicateStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final palette = SureColors.of(context).palette;

    return SureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.merge, size: 18, color: palette.textSecondary),
              const SizedBox(width: SureSpacing.md),
              Expanded(
                child: Text(
                  hasSuggestion ? strings.suggestionTitle : strings.mergerTitle,
                  style: textTheme.titleSmall?.copyWith(
                    color: palette.textPrimary,
                    fontWeight: SureTokens.weightSemibold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SureSpacing.sm),
          Text(
            hasSuggestion ? strings.suggestionDescription : strings.mergerDescription,
            style: textTheme.bodySmall?.copyWith(color: palette.textSecondary),
          ),
          ..._suggestionDetails(suggestion, strings),
          const SizedBox(height: SureSpacing.lg),
          Wrap(
            spacing: SureSpacing.md,
            runSpacing: SureSpacing.md,
            children: _actions(suggestion, strings),
          ),
        ],
      ),
    );
  }
}
