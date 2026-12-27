import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'collapsing_page.dart';
import 'list_page_parts.dart';
import 'minor_units.dart';
import 'snack_bars.dart';
import 'strings/transfer_review_strings.dart';
import 'transfer_failure.dart';
import 'transfer_publisher.dart';
import 'transfer_review_service.dart';
import 'transfer_service.dart';
import 'transfer_side_tile.dart';

/// The web's "Auto matches": confirm or reject what the server took for
/// transfers, and switch that matching for the family.
class TransferReviewScreen extends StatefulWidget {
  final TransferReviewService? service;
  final TransferPublisher? publisher;

  const TransferReviewScreen({super.key, this.service, this.publisher});

  @override
  State<TransferReviewScreen> createState() => _TransferReviewScreenState();
}

class _TransferReviewScreenState extends State<TransferReviewScreen> {
  late final TransferReviewService _service = widget.service ?? TransferReviewService();
  late final TransferPublisher _publisher;

  TransferReview? _review;
  Set<String> _selectedIds = const {};
  String? _loadFailure;
  bool _isOffline = false;
  bool _isBusy = false;

  /// The switch as the user has just set it, until the server took it.
  bool? _wantedMatching;

  @override
  void initState() {
    super.initState();
    // Kept, so an answer is still published when the user leaves meanwhile
    _publisher = widget.publisher ?? TransferPublisher.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final strings = TransferReviewStrings.of(context);
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (accessToken == null) {
      _showLoadFailure(strings.signInAgain);
      return;
    }
    await _load(accessToken);
  }

  Future<void> _load(String accessToken) async {
    if (!mounted) return;
    final strings = TransferReviewStrings.of(context);
    try {
      final review = await _service.fetch(accessToken: accessToken);
      if (!mounted) return;
      final answerableIds = {
        for (final match in review.matches)
          if (match.canAnswer) match.id,
      };
      setState(() {
        _review = review;
        _selectedIds = _selectedIds.intersection(answerableIds);
        _loadFailure = null;
        _isOffline = false;
      });
    } on ForkApiException catch (e) {
      _showLoadFailure(
        transferFailure(e, strings, fallback: strings.loadFailed),
        isOffline: e.isNetworkError,
      );
    }
  }

  void _showLoadFailure(String reason, {bool isOffline = false}) {
    if (!mounted) return;
    setState(() {
      _loadFailure = reason;
      _isOffline = isOffline;
    });
  }

  /// Sends [write], which completes with what to tell the user, and loads the
  /// list again unless nothing was sent.
  Future<void> _change(
    Future<String> Function(String accessToken) write, {
    required String failedMessage,
  }) async {
    if (_isBusy) return;
    final strings = TransferReviewStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthProvider>();
    setState(() => _isBusy = true);
    try {
      final accessToken = await auth.getValidAccessToken();
      if (accessToken == null) {
        messenger.showError(strings.signInAgain);
        return;
      }
      try {
        final doneMessage = await write(accessToken);
        messenger.showSnackBar(SnackBar(content: Text(doneMessage)));
      } on ForkApiException catch (e) {
        messenger.showError(transferFailure(e, strings, fallback: failedMessage));
        if (e.mayHaveSucceeded) await _publisher.publishUnanswered(accessToken: accessToken);
        if (e.isUnsentWrite) return;
      }
      await _load(accessToken);
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _wantedMatching = null;
        });
      }
    }
  }

  Future<void> _answerSelected(MatchAnswer answer) async {
    final strings = TransferReviewStrings.of(context);
    final ids = _selectedIds;
    final isRejection = answer == MatchAnswer.rejected;
    final needsQuestion = isRejection || ids.length > 1;
    if (needsQuestion) {
      final confirmed = await _ask(
        question: isRejection
            ? strings.rejectQuestion(ids.length)
            : strings.confirmQuestion(ids.length),
        explanation: isRejection ? strings.rejectExplanation : strings.confirmExplanation,
        action: isRejection ? strings.reject : strings.confirm,
      );
      if (!confirmed || !mounted) return;
    }

    await _change(failedMessage: strings.answerFailed, (accessToken) async {
      final count = await _service.answer(answer, accessToken: accessToken, matchIds: ids);
      // Otherwise it is unknown which of them someone else has confirmed
      final areAllRejected = isRejection && count == ids.length;
      await _publisher.publishReview(
        accessToken: accessToken,
        endedIds: areAllRejected ? ids : const {},
      );
      return isRejection ? strings.rejectedCount(count) : strings.confirmedCount(count);
    });
  }

  Future<void> _switchMatching(bool isOn) async {
    final strings = TransferReviewStrings.of(context);
    final matches = _review?.matches ?? const <AutomaticMatch>[];
    final waitingIds = [for (final match in matches) match.id];
    if (!isOn) {
      final confirmed = await _ask(
        question: strings.switchOffQuestion,
        explanation: strings.switchOffWarning,
        action: strings.switchOff,
      );
      if (!confirmed || !mounted) return;
    }

    setState(() => _wantedMatching = isOn);
    await _change(failedMessage: strings.switchFailed, (accessToken) async {
      await _service.switchMatching(accessToken: accessToken, isOn: isOn);
      await _publisher.publishReview(
        accessToken: accessToken,
        endedIds: isOn ? const [] : waitingIds,
      );
      return isOn ? strings.matchingIsOn : strings.matchingIsOff;
    });
  }

  Future<bool> _ask({
    required String question,
    required String explanation,
    required String action,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        content: Text(explanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).commonCancel),
          ),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _select(String id, bool isSelected) => setState(() {
        _selectedIds = isSelected ? {..._selectedIds, id} : _selectedIds.difference({id});
      });

  @override
  Widget build(BuildContext context) {
    final strings = TransferReviewStrings.of(context);
    final review = _review;
    final canChange = !_isBusy && _loadFailure == null;
    final hasAnswerable = review?.matches.any((match) => match.canAnswer) ?? false;

    return CollapsingPage(
      title: strings.title,
      belowHeader: _isBusy ? const LinearProgressIndicator() : null,
      onRefresh: review == null ? null : _refresh,
      bottomBar: hasAnswerable
          ? _AnswerBar(
              selectedCount: _selectedIds.length,
              onAnswer: canChange && _selectedIds.isNotEmpty ? _answerSelected : null,
            )
          : null,
      slivers: review == null
          ? [PageFill(child: _missing(strings))]
          : _content(strings, review, canChange: canChange),
    );
  }

  Widget _missing(TransferReviewStrings strings) {
    final failure = _loadFailure;
    if (failure == null) return const CircularProgressIndicator();
    return PageMessage.failed(isOffline: _isOffline, message: failure, onRetry: _refresh);
  }

  List<Widget> _content(
    TransferReviewStrings strings,
    TransferReview review, {
    required bool canChange,
  }) {
    final failure = _loadFailure;
    final answerableIds = {
      for (final match in review.matches)
        if (match.canAnswer) match.id,
    };
    final areAllSelected = _selectedIds.length == answerableIds.length;
    final description = [
      strings.matchAutomaticallyDescription,
      if (!review.canSwitchMatching) strings.adminOnly,
    ].join(' ');

    return [
      PageList(
        children: [
          if (failure != null)
            PageNotice(
              icon: _isOffline ? Icons.cloud_off : Icons.error_outline,
              text: failure,
              onRetry: _refresh,
            ),
          const SizedBox(height: SureSpacing.md),
          RowGroup(
            rows: [
              SwitchListTile(
                title: BusySwitchTitle(
                  strings.matchAutomatically,
                  isBusy: _wantedMatching != null,
                ),
                subtitle: Text(description),
                value: _wantedMatching ?? review.isMatchingOn,
                onChanged: canChange && review.canSwitchMatching ? _switchMatching : null,
              ),
            ],
          ),
          if (review.matches.isEmpty)
            PageMessage(
              icon: Icons.swap_horiz,
              title: strings.empty,
              text: strings.emptyExplanation,
            ),
          if (answerableIds.length > 1)
            CheckboxListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: SureSpacing.xxxl),
              title: Text(strings.selectAll),
              value: areAllSelected,
              onChanged: canChange
                  ? (_) => setState(() => _selectedIds = areAllSelected ? const {} : answerableIds)
                  : null,
            ),
        ],
      ),
      SliverList.builder(
        itemCount: review.matches.length,
        itemBuilder: (_, index) {
          final match = review.matches[index];
          return _MatchCard(
            match: match,
            isSelected: _selectedIds.contains(match.id),
            onSelected: canChange && match.canAnswer
                ? (isSelected) => _select(match.id, isSelected)
                : null,
          );
        },
      ),
      const SliverToBoxAdapter(child: SizedBox(height: SureSpacing.xl)),
    ];
  }
}

class _AnswerBar extends StatelessWidget {
  final int selectedCount;
  final void Function(MatchAnswer answer)? onAnswer;

  const _AnswerBar({required this.selectedCount, required this.onAnswer});

  @override
  Widget build(BuildContext context) {
    final strings = TransferReviewStrings.of(context);
    final answer = onAnswer;
    return Padding(
      padding: const EdgeInsets.all(SureSpacing.xl),
      child: OverflowBar(
        alignment: MainAxisAlignment.end,
        spacing: SureSpacing.lg,
        overflowSpacing: SureSpacing.md,
        children: [
          OutlinedButton(
            onPressed: answer == null ? null : () => answer(MatchAnswer.rejected),
            child: Text(strings.rejectCount(selectedCount)),
          ),
          FilledButton(
            onPressed: answer == null ? null : () => answer(MatchAnswer.confirmed),
            child: Text(strings.confirmCount(selectedCount)),
          ),
        ],
      ),
    );
  }
}

class _MatchCard extends StatelessWidget {
  final AutomaticMatch match;
  final bool isSelected;

  /// Null while the match cannot be selected.
  final ValueChanged<bool>? onSelected;

  const _MatchCard({required this.match, required this.isSelected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final strings = TransferReviewStrings.of(context);
    final select = onSelected;
    Widget sideTile(String label, TransferSide side) => TransferSideTile(
          label: label,
          accountName: side.accountName,
          name: side.name,
          isoDate: side.date,
          amount: formatMinorUnits(-side.amountCents, side.currency),
        );

    return SureCard(
      margin: pageCardMargin,
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          value: isSelected,
          onChanged: select == null ? null : (isSelected) => select(isSelected ?? false),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              sideTile(strings.from, match.outflow),
              sideTile(strings.to, match.inflow),
              if (!match.canAnswer) Text(strings.needsBothAccounts),
            ],
          ),
        ),
      ),
    );
  }
}
