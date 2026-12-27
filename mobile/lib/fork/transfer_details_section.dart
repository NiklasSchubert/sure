import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../services/connectivity_service.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'minor_units.dart';
import 'strings/recurring_strings.dart';
import 'strings/tag_strings.dart';
import 'strings/transfer_strings.dart';
import 'snack_bars.dart';
import 'transfer_edit_sheet.dart';
import 'transfer_failure.dart';
import 'transfer_publisher.dart';
import 'transfer_service.dart';
import 'transfer_side_tile.dart';
import 'unsaved_edits_guard.dart';

/// Both sides of the confirmed transfer a transaction belongs to, with what
/// the web's transfer drawer lets the user change.
class TransferDetailsSection extends StatefulWidget {
  final String transactionId;
  final String transferId;

  /// Fires once the transaction itself is another one than its page shows,
  /// while that page is on top.
  final VoidCallback onTransactionChanged;

  /// Whether the page holds edits, which closing it would lose.
  final bool Function()? hasUnsavedEdits;

  /// Whether the page is saving the transaction.
  final bool isSaving;
  final TransferService? service;
  final TransferPublisher? publisher;
  final AccountRecalculations? recalculations;

  const TransferDetailsSection({
    super.key,
    required this.transactionId,
    required this.transferId,
    required this.onTransactionChanged,
    this.hasUnsavedEdits,
    this.isSaving = false,
    this.service,
    this.publisher,
    this.recalculations,
  });

  @override
  State<TransferDetailsSection> createState() => _TransferDetailsSectionState();
}

/// What an action needs to finish after the user left the page.
class _Surroundings {
  final TransferStrings strings;
  final ScaffoldMessengerState messenger;
  final AuthProvider auth;
  final TransferPublisher publisher;
  final ModalRoute<Object?>? page;
  final bool Function() isOffline;
  final VoidCallback onTransactionChanged;

  const _Surroundings({
    required this.strings,
    required this.messenger,
    required this.auth,
    required this.publisher,
    required this.page,
    required this.isOffline,
    required this.onTransactionChanged,
  });

  void say(String message) => messenger.showSnackBar(SnackBar(content: Text(message)));

  void complain(String message) => messenger.showError(message);

  void leavePage() {
    final isPageOpen = page?.isActive ?? false;
    if (!isPageOpen) return;
    page?.navigator?.popUntil((route) => route == page);
    onTransactionChanged();
  }
}

class _TransferDetailsSectionState extends State<TransferDetailsSection> {
  late final TransferService _service = widget.service ?? TransferService();
  TransferDetails? _details;
  String? _loadError;
  bool _isGone = false;
  bool _isBusy = false;
  bool _isRemoving = false;
  bool _isMarking = false;
  bool _isRecurring = false;

  /// A removal got no answer, so the transfer being gone means it worked.
  bool _isRemovalUnconfirmed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _exclusively(_load);
    });
  }

  _Surroundings _surroundings() {
    final connectivity = context.read<ConnectivityService?>();
    return _Surroundings(
      strings: TransferStrings.of(context),
      messenger: ScaffoldMessenger.of(context),
      auth: context.read<AuthProvider>(),
      publisher: widget.publisher ?? TransferPublisher.of(context),
      page: ModalRoute.of(context),
      isOffline: () => connectivity?.isOffline ?? false,
      onTransactionChanged: widget.onTransactionChanged,
    );
  }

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

  Future<void> _load(_Surroundings around) async {
    _update(() => _loadError = null);
    final accessToken = await around.auth.getValidAccessToken();
    if (accessToken == null) {
      _update(() => _loadError = around.strings.signInAgain);
      return;
    }
    await _reload(around, accessToken);
  }

  /// Returns whether it is known that the transfer still exists.
  Future<bool> _reload(_Surroundings around, String accessToken) async {
    final strings = around.strings;
    try {
      final details =
          await _service.fetchDetails(accessToken: accessToken, id: widget.transferId);
      _isRemovalUnconfirmed = false;
      _update(() => _details = details);
      return true;
    } on ForkApiException catch (e) {
      if (!TransferService.isGone(e)) {
        final reason = _isRemovalUnconfirmed
            ? strings.maybeRemoved
            : transferFailure(e, strings, fallback: strings.detailsFailed);
        _update(() {
          _details = null;
          _loadError = reason;
        });
        return false;
      }
      final wasRemovedHere = _isRemovalUnconfirmed;
      await _publishRemoval(around, accessToken);
      if (wasRemovedHere) {
        around.say(strings.removed);
        around.leavePage();
      }
      return false;
    }
  }

  Future<void> _publishRemoval(
    _Surroundings around,
    String accessToken, {
    TransferRemoval? removal,
  }) async {
    _update(() {
      _isGone = true;
      _details = null;
    });
    await around.publisher.publishRemoval(
      accessToken: accessToken,
      transferId: widget.transferId,
      removal: removal,
    );
  }

  Future<void> _edit(_Surroundings around, TransferDetails details) async {
    if (isBlockedByUnsavedEdits(context, widget.hasUnsavedEdits)) return;
    await showTransferEditSheet(
      context,
      details: details,
      save: (fields) async {
        if (around.isOffline()) return around.strings.offline;
        final accessToken = await around.auth.getValidAccessToken();
        if (accessToken == null) return around.strings.signInAgain;
        final failure = await _saveDetails(around, accessToken, fields);
        final isPageOutdated = changesTransaction(
          fields,
          details: details,
          transactionId: widget.transactionId,
        );
        if (failure == null && isPageOutdated) around.leavePage();
        return failure;
      },
    );
  }

  /// Returns what went wrong.
  Future<String?> _saveDetails(
    _Surroundings around,
    String accessToken,
    Map<String, Object?> fields,
  ) async {
    final strings = around.strings;
    try {
      final saved = await _service.updateDetails(
        accessToken: accessToken,
        id: widget.transferId,
        fields: fields,
      );
      _update(() => _details = saved);
      await around.publisher.publish(accessToken: accessToken, details: saved);
      around.say(strings.updated);
      return null;
    } on ForkApiException catch (e) {
      if (TransferService.isGone(e)) {
        await _publishRemoval(around, accessToken);
        return strings.alreadyGone;
      }
      if (e.mayHaveSucceeded) {
        await around.publisher.publishUnanswered(accessToken: accessToken);
        return strings.maybeUpdated;
      }
      return transferFailure(e, strings, fallback: strings.actionFailed);
    }
  }

  Future<void> _markAsRecurring(_Surroundings around) async {
    if (around.isOffline()) {
      around.complain(around.strings.offline);
      return;
    }
    final strings = RecurringStrings.of(context);
    _update(() => _isMarking = true);
    try {
      final accessToken = await around.auth.getValidAccessToken();
      if (accessToken == null) {
        around.complain(strings.signInAgain);
        return;
      }
      final isNew = await _service.markAsRecurring(accessToken: accessToken, id: widget.transferId);
      _update(() => _isRecurring = true);
      around.say(isNew ? strings.markedAsRecurring : strings.alreadyRecurring);
    } on ForkApiException catch (e) {
      around.complain(transferFailure(e, around.strings, fallback: strings.markFailed));
    } finally {
      _update(() => _isMarking = false);
    }
  }

  Future<void> _confirmAndRemove(_Surroundings around, TransferDetails details) async {
    if (isBlockedByUnsavedEdits(context, widget.hasUnsavedEdits)) return;
    if (around.isOffline()) {
      around.complain(around.strings.offline);
      return;
    }
    final recalculations = widget.recalculations ?? AccountRecalculations.of(context);
    final confirmed = await _confirmRemoval(context, details);
    if (!confirmed) return;

    _update(() => _isRemoving = true);
    try {
      final accessToken = await around.auth.getValidAccessToken();
      if (accessToken == null) {
        around.complain(around.strings.signInAgain);
        return;
      }
      await _remove(around, accessToken, details, recalculations);
    } finally {
      _update(() => _isRemoving = false);
    }
  }

  Future<void> _remove(
    _Surroundings around,
    String accessToken,
    TransferDetails details,
    AccountRecalculations recalculations,
  ) async {
    final strings = around.strings;
    try {
      // Without a fee no balance changes
      final removal = await recalculations.write(
        accessToken: accessToken,
        accountIds: {for (final fee in details.fees) fee.accountId},
        request: () => _service.remove(accessToken: accessToken, id: widget.transferId),
      );
      await _publishRemoval(around, accessToken, removal: removal);
      around.say(strings.removed);
      around.leavePage();
    } on ForkApiException catch (e) {
      if (TransferService.isGone(e)) {
        await _publishRemoval(around, accessToken);
        around.say(strings.alreadyGone);
        around.leavePage();
        return;
      }
      around.complain(transferFailure(e, strings, fallback: strings.removeFailed));
    } on UnconfirmedWriteException {
      _isRemovalUnconfirmed = true;
      final stillExists = await _reload(around, accessToken);
      if (stillExists) around.complain(strings.removeFailed);
      final isUnknown = _isRemovalUnconfirmed && !_isGone;
      if (isUnknown && !mounted) around.complain(strings.maybeRemoved);
      if (isUnknown) await around.publisher.publishUnanswered(accessToken: accessToken);
    }
  }

  List<Widget> _content(TransferStrings strings) {
    final loadError = _loadError;
    final details = _details;
    if (_isGone) return [Text(strings.alreadyGone)];
    if (loadError != null) {
      return [
        Text(loadError),
        const SizedBox(height: SureSpacing.lg),
        SureButton(
          label: AppLocalizations.of(context).commonTryAgain,
          variant: SureButtonVariant.outline,
          size: SureButtonSize.sm,
          onPressed: () => _exclusively(_load),
        ),
      ];
    }
    if (details == null) return const [LinearProgressIndicator()];

    final notes = details.notes ?? '';
    final tagNames = details.tagNamesById.values.join(', ');
    final isBlocked = _isRemoving || _isMarking || widget.isSaving;
    final recurringStrings = RecurringStrings.of(context);
    final canEdit = details.canUpdate || details.canUpdateTags;
    return [
      _TransferSideTile(label: strings.from, side: details.outflow),
      _TransferSideTile(label: strings.to, side: details.inflow),
      for (final fee in details.fees) _TransferSideTile(label: strings.fee, side: fee),
      if (details.takesCategory)
        _LabelledText(
          label: strings.category,
          text: details.categoryName ?? strings.uncategorized,
        ),
      if (tagNames.isNotEmpty) _LabelledText(label: TagStrings.of(context).title, text: tagNames),
      if (notes.isNotEmpty) _LabelledText(label: strings.notes, text: notes),
      const SizedBox(height: SureSpacing.lg),
      if (!canEdit) Text(strings.readOnly),
      Wrap(
        spacing: SureSpacing.md,
        runSpacing: SureSpacing.md,
        children: [
          if (canEdit)
            SureButton(
              label: strings.edit,
              variant: SureButtonVariant.outline,
              size: SureButtonSize.sm,
              onPressed:
                  isBlocked ? null : () => _exclusively((around) => _edit(around, details)),
            ),
          if (details.canMarkAsRecurring)
            SureButton(
              label: _isRecurring
                  ? recurringStrings.alreadyRecurring
                  : recurringStrings.markAsRecurring,
              variant: SureButtonVariant.outline,
              size: SureButtonSize.sm,
              loading: _isMarking,
              onPressed:
                  isBlocked || _isRecurring ? null : () => _exclusively(_markAsRecurring),
            ),
          if (details.canRemove)
            SureButton(
              label: strings.remove,
              variant: SureButtonVariant.ghost,
              size: SureButtonSize.sm,
              loading: _isRemoving,
              onPressed: isBlocked
                  ? null
                  : () => _exclusively((around) => _confirmAndRemove(around, details)),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strings = TransferStrings.of(context);
    final palette = SureColors.of(context).palette;

    return SureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.swap_horiz, size: 18, color: palette.textSecondary),
              const SizedBox(width: SureSpacing.md),
              Expanded(
                child: Text(
                  strings.transfer,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: palette.textPrimary,
                        fontWeight: SureTokens.weightSemibold,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SureSpacing.sm),
          ..._content(strings),
        ],
      ),
    );
  }
}

class _TransferSideTile extends StatelessWidget {
  final String label;

  /// Null when its account is not shared with the user.
  final TransferSide? side;

  const _TransferSideTile({required this.label, required this.side});

  @override
  Widget build(BuildContext context) {
    final shown = side;
    if (shown == null) {
      return _LabelledText(label: label, text: TransferStrings.of(context).hiddenSide);
    }

    return TransferSideTile(
      label: label,
      accountName: shown.accountName,
      name: shown.name,
      isoDate: shown.date,
      amount: formatMinorUnits(-shown.amountCents, shown.currency),
    );
  }
}

class _LabelledText extends StatelessWidget {
  final String label;
  final String text;

  const _LabelledText({required this.label, required this.text});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(text),
    );
  }
}

Future<bool> _confirmRemoval(BuildContext context, TransferDetails details) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = TransferStrings.of(context);
      final notes = details.notes ?? '';
      return AlertDialog(
        title: Text(strings.removeQuestion),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(strings.bothStay),
              _TransferSideTile(label: strings.from, side: details.outflow),
              _TransferSideTile(label: strings.to, side: details.inflow),
              if (details.fees.isNotEmpty) Text(strings.feesAreDeleted),
              for (final fee in details.fees) _TransferSideTile(label: strings.fee, side: fee),
              if (notes.isNotEmpty) ...[
                Text(strings.notesAreDeleted),
                Text(notes, maxLines: 4, overflow: TextOverflow.ellipsis),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: Text(strings.remove),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
