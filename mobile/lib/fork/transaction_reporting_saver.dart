import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transaction_splits_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/connectivity_service.dart';
import 'api/fork_api_client.dart';
import 'recurring_service.dart';
import 'strings/transaction_reporting_strings.dart';
import 'transaction_edit_publisher.dart';
import 'transaction_edit_service.dart';
import 'transaction_meta_store.dart';

/// What keeps a transaction out of budgets and reports.
enum ReportingSwitch {
  excluded('excluded'),
  oneTime('one_time');

  /// Its name in the API.
  final String field;

  const ReportingSwitch(this.field);

  bool isOnIn(Transaction transaction) => switch (this) {
        excluded => transaction.excluded == true,
        oneTime => transaction.kind == oneTimeKind,
      };
}

/// [current] is the transaction as the server has it now, null when it did not
/// say. [failure] is null when the change was made.
typedef ReportingOutcome = ({Transaction? current, String? failure});

/// Saves one switch and brings the rest of the app up to date, also after the
/// page is gone.
class TransactionReportingSaver {
  final TransactionReportingStrings strings;
  final TransactionEditPublisher publisher;
  final TransactionEditService service;
  final Future<String?> Function() accessToken;
  final bool Function() isOffline;

  /// Editing a split sends back which parts are excluded, so what the app
  /// remembers of it has to be current.
  final void Function(String accessToken, String transactionId) reloadSplit;

  TransactionReportingSaver({
    required this.strings,
    required this.publisher,
    required this.service,
    required this.accessToken,
    required this.isOffline,
    required this.reloadSplit,
  });

  factory TransactionReportingSaver.of(BuildContext context) {
    final connectivity = context.read<ConnectivityService?>();
    final splits = context.read<TransactionSplitsProvider>();
    return TransactionReportingSaver(
      strings: TransactionReportingStrings.of(context),
      publisher: TransactionEditPublisher(
        transactionsProvider: context.read<TransactionsProvider>(),
      ),
      service: TransactionEditService(),
      accessToken: context.read<AuthProvider>().getValidAccessToken,
      isOffline: () => connectivity?.isOffline ?? false,
      reloadSplit: (accessToken, transactionId) {
        if (splits.splitFor(transactionId) == null) return;
        unawaited(splits.loadSplit(accessToken: accessToken, transactionId: transactionId));
      },
    );
  }

  /// [before] is the transaction as the page opened with it.
  Future<ReportingOutcome> save(
    ReportingSwitch changed,
    bool isOn, {
    required String id,
    required Transaction before,
  }) async {
    if (isOffline()) return _failed(strings.offline);
    final token = await accessToken();
    if (token == null) return _failed(strings.signInAgain);

    try {
      final saved = await service.updateReporting(
        accessToken: token,
        id: id,
        changes: {changed.field: isOn},
      );
      await _publish(saved, token: token, id: id, before: before);
      return (current: saved, failure: null);
    } on ForkApiException catch (e) {
      if (RecurringService.mayHaveSucceeded(e)) {
        return _checkOutcome(changed, isOn, token: token, id: id, before: before);
      }
      final isOutdated = e.statusCode == 404 || e.statusCode == 422;
      if (isOutdated) publisher.syncInBackground(accessToken: token);
      return _failed(strings.failure(e));
    }
  }

  Future<ReportingOutcome> _checkOutcome(
    ReportingSwitch changed,
    bool isOn, {
    required String token,
    required String id,
    required Transaction before,
  }) async {
    try {
      final current = await service.fetch(accessToken: token, id: id);
      await _publish(current, token: token, id: id, before: before);
      final isSaved = changed.isOnIn(current) == isOn;
      return (current: current, failure: isSaved ? null : strings.switchUnconfirmed);
    } on ForkApiException {
      publisher
        ..refreshBudgets(accessToken: token, changed: [before])
        ..syncInBackground(accessToken: token);
      return _failed(strings.switchUnconfirmed);
    }
  }

  Future<void> _publish(
    Transaction current, {
    required String token,
    required String id,
    required Transaction before,
  }) {
    reloadSplit(token, id);
    return publisher.publish(
      accessToken: token,
      before: before,
      saved: current,
      // A sync can have changed the switches since the page was opened
      alwaysChangesBudgets: true,
    );
  }

  static ReportingOutcome _failed(String reason) => (current: null, failure: reason);
}
