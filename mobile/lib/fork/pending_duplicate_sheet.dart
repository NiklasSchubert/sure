import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'device_locale.dart';
import 'list_page_parts.dart';
import 'minor_units.dart';
import 'pending_duplicate_service.dart';
import 'sheet_body.dart';
import 'strings/pending_duplicate_strings.dart';

String pendingDuplicateFailure(
  ForkApiException error,
  PendingDuplicateStrings strings, {
  required String fallback,
}) {
  final status = error.statusCode;
  if (error.isUnsentWrite) return strings.neverSent;
  if (status == null) return strings.offline;
  if (error.isUnauthorized) return strings.signInAgain;
  if (PendingDuplicateService.isUnsupported(error)) return strings.unsupported;
  if (status >= 500) return fallback;
  return error.message ?? fallback;
}

String _formatDate(String isoDate) {
  final date = DateTime.tryParse(isoDate);
  return date == null ? isoDate : DateFormat.yMMMd(deviceLocale).format(date);
}

/// A transaction's name, date and amount.
class MergeSideTile extends StatelessWidget {
  final MergeSide side;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  const MergeSideTile({
    super.key,
    required this.side,
    this.padding = EdgeInsets.zero,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final amount = formatMinorUnits(-side.amountCents, side.currency);

    return ListTile(
      contentPadding: padding,
      title: Text(side.name),
      subtitle: Text(_formatDate(side.date)),
      trailing: Text(
        MoneyMasker.mask(amount, hidden: hideAmounts),
        style: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
      ),
      onTap: onTap,
    );
  }
}

/// From here on the server, too, calls a suggestion uncertain.
const _clearDifferencePercent = 30;

String? _amountWarning(MergeSide pending, MergeSide booked, PendingDuplicateStrings strings) {
  final hasOppositeSigns = pending.amountCents.sign * booked.amountCents.sign < 0;
  if (hasOppositeSigns) return strings.oppositeSigns;

  final difference = (booked.amountCents - pending.amountCents).abs();
  final differsClearly = difference * 100 > pending.amountCents.abs() * _clearDifferencePercent;
  return differsClearly ? strings.amountsDiffer : null;
}

/// Asks before the pending transaction of [duplicate] is deleted in favour of
/// [booked].
Future<bool> confirmPendingDuplicateMerge(
  BuildContext context, {
  required PendingDuplicate duplicate,
  required MergeSide booked,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = PendingDuplicateStrings.of(context);
      final labelStyle = Theme.of(context).textTheme.labelLarge;
      final warnings = [
        _amountWarning(duplicate.pending, booked, strings),
        if (duplicate.isInTransfer) strings.transferIsDeleted,
      ].whereType<String>();
      return AlertDialog(
        title: Text(strings.confirmTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.stays, style: labelStyle),
              MergeSideTile(side: booked),
              const SizedBox(height: 8),
              Text(strings.isDeleted, style: labelStyle),
              MergeSideTile(side: duplicate.pending),
              for (final warning in warnings) _MergeWarning(warning),
              const SizedBox(height: 8),
              Text(strings.whatCarriesOver),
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
            child: Text(strings.merge),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}

class _MergeWarning extends StatelessWidget {
  final String text;

  const _MergeWarning(this.text);

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: color))),
        ],
      ),
    );
  }
}

sealed class BookingChoice {}

class BookingPicked extends BookingChoice {
  final MergeSide booked;
  final PendingDuplicate duplicate;

  BookingPicked(this.booked, this.duplicate);
}

/// The pending transaction itself turned out to be gone.
class PendingTransactionGone extends BookingChoice {}

/// Lets the user pick the booking from the pages [loadPage] returns. Completes
/// with null when they back out.
Future<BookingChoice?> showBookingSheet(
  BuildContext context, {
  required Future<PendingDuplicate> Function(int page) loadPage,
}) {
  return showModalBottomSheet<BookingChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _BookingSheet(loadPage: loadPage),
  );
}

class _BookingSheet extends StatefulWidget {
  final Future<PendingDuplicate> Function(int page) loadPage;

  const _BookingSheet({required this.loadPage});

  @override
  State<_BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends State<_BookingSheet> {
  List<MergeSide> _candidates = const [];
  int _loadedPages = 0;
  PendingDuplicate? _latest;
  bool _isLoading = true;
  ForkApiException? _error;

  bool get _hasMore => _loadedPages < (_latest?.totalPages ?? 1);

  @override
  void initState() {
    super.initState();
    _requestNextPage();
  }

  void _loadMore() {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    _requestNextPage();
  }

  Future<void> _requestNextPage() async {
    final page = _loadedPages + 1;
    try {
      final answer = await widget.loadPage(page);
      if (!mounted) return;
      setState(() {
        _candidates = [..._candidates, ...answer.candidates];
        _loadedPages = page;
        _latest = answer;
        _isLoading = false;
      });
    } on ForkApiException catch (e) {
      if (!mounted) return;
      final isOpen = ModalRoute.of(context)?.isCurrent ?? false;
      if (PendingDuplicateService.isGone(e) && isOpen) {
        Navigator.of(context).pop(PendingTransactionGone());
        return;
      }
      setState(() {
        _error = e;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = PendingDuplicateStrings.of(context);
    final navigator = Navigator.of(context);
    final error = _error;
    final latest = _latest;
    final canMerge = latest != null && latest.canMerge;
    final isEmpty = _loadedPages > 0 && _candidates.isEmpty;

    return SheetBody(
      title: strings.chooseBooking,
      slivers: [
        SheetRows(
          count: _candidates.length,
          rowBuilder: (_, index) {
            final booked = _candidates[index];
            return MergeSideTile(
              side: booked,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              onTap: canMerge ? () => navigator.pop(BookingPicked(booked, latest)) : null,
            );
          },
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.list(
            children: [
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(pendingDuplicateFailure(error, strings, fallback: strings.loadFailed)),
                if (!PendingDuplicateService.isUnsupported(error))
                  TextButton(onPressed: _loadMore, child: Text(strings.tryAgain)),
              ],
              if (!_isLoading && error == null && _hasMore)
                TextButton(onPressed: _loadMore, child: Text(strings.loadMore)),
            ],
          ),
        ),
      ],
      children: [
        if (isEmpty) Text(strings.noBookings),
        if (_candidates.isNotEmpty && !canMerge) Text(strings.readOnly),
      ],
    );
  }
}
