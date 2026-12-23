import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/accounts_provider.dart';
import '../providers/privacy_provider.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'account_statement.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'import_export_widgets.dart';
import 'phone_files.dart';
import 'recurring_service.dart';
import 'strings/account_statement_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

enum _Action { linkSuggestion, linkOther, reject, unlink, delete }

String _periodText(AccountStatement statement, AccountStatementStrings strings) {
  final start = statement.periodStart;
  final end = statement.periodEnd;
  if (start == null || end == null) return strings.unknownPeriod;
  final format = DateFormat.yMMMd(deviceLocale);
  return '${format.format(start)} – ${format.format(end)}';
}

class AccountStatementsScreen extends StatefulWidget {
  final AccountStatementService? service;
  final PhoneFiles files;
  final Future<String?> Function()? accessTokenLoader;

  const AccountStatementsScreen({
    super.key,
    this.service,
    this.files = const PhoneFiles(),
    this.accessTokenLoader,
  });

  @override
  State<AccountStatementsScreen> createState() => _AccountStatementsScreenState();
}

class _AccountStatementsScreenState extends State<AccountStatementsScreen> with ServerScreen {
  // Providers of files disagree on the type of CSV files, so the name decides
  static const _pickedTypes = [
    'application/pdf',
    'text/*',
    'application/csv',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/octet-stream',
  ];

  late final AccountStatementService _service = widget.service ?? AccountStatementService();

  /// Null until loaded once.
  List<AccountStatement>? _statements;
  ForkApiException? _loadError;
  bool _isBusy = false;
  RunningTransfer? _upload;
  int _latestLoad = 0;

  @override
  Future<String?> Function()? get accessTokenLoader => widget.accessTokenLoader;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _upload?.cancellation.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final token = await accessToken();
    if (!mounted) return;
    if (token == null) {
      setState(() => _loadError = const ForkApiException(401));
      return;
    }
    await _load(token);
  }

  Future<void> _load(String token) async {
    final load = ++_latestLoad;
    try {
      final statements = await _service.fetchAll(accessToken: token);
      if (!mounted || load != _latestLoad) return;
      setState(() {
        _statements = statements;
        _loadError = null;
      });
    } on ForkApiException catch (e) {
      if (!mounted || load != _latestLoad) return;
      setState(() => _loadError = e);
    }
  }

  void _apply(
    String token,
    List<AccountStatement> Function(List<AccountStatement> statements) change,
  ) {
    // A list requested before the change would undo it
    _latestLoad++;
    if (!mounted) return;
    setState(() => _statements = change(_statements ?? const []));
    unawaited(_load(token));
  }

  Future<void> _pickAndUpload() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = AccountStatementStrings.of(context);
    PickedFile? picked;
    try {
      picked = await widget.files.pick(
        mimeTypes: _pickedTypes,
        maxBytes: AccountStatementService.maxBytes,
      );
      if (picked == null || !mounted || !isOnTop) return;
      if (!AccountStatementService.contentTypes.containsKey(picked.extension)) {
        return showMessage(strings.wrongType);
      }
      if (picked.size == 0) return showMessage(strings.emptyFile);

      final choice = await chooseAccount(
        context,
        accounts: context.read<AccountsProvider>().accounts,
        none: (title: strings.leaveUnassigned, subtitle: strings.leaveUnassignedHint),
      );
      if (choice == null || !mounted) return;
      await _send(picked, choice.accountId, strings);
    } on PhoneFilesException catch (e) {
      showMessage(
        strings.fileFailure(e.reason, maxMegabytes: AccountStatementService.maxMegabytes),
      );
    } on FileSystemException {
      showMessage(strings.fileFailed);
    } finally {
      if (picked != null) await widget.files.delete(picked.file);
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _send(PickedFile picked, String? accountId, AccountStatementStrings strings) async {
    final token = await accessToken();
    if (token == null || !mounted) return;
    final transfer = RunningTransfer();
    setState(() => _upload = transfer);

    try {
      final (:statement, :isDuplicate) = await _service.upload(
        accessToken: token,
        picked: picked,
        accountId: accountId,
        onProgress: (progress) => transfer.progress.value = progress,
        cancellation: transfer.cancellation,
      );
      _apply(token, (all) => [statement, ...all.where((other) => other.id != statement.id)]);
      showMessage(isDuplicate ? strings.duplicate : strings.uploaded);
    } on TransferCancelledException {
      // The server may have had all of it already
      if (mounted) await _load(token);
    } on ForkApiException catch (e) {
      final isUncertain = RecurringService.mayHaveSucceeded(e);
      final isUnreadable = e.errorCode == 'validation_failed';
      if (isUncertain) {
        showMessage(strings.uploadUncertain);
      } else {
        showMessage(isUnreadable ? strings.unreadable : strings.failure(e));
      }
      if (mounted) await _load(token);
    } finally {
      if (mounted) setState(() => _upload = null);
    }
  }

  Future<void> _run(
    Future<void> Function(String token, AccountStatementStrings strings) action,
  ) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final strings = AccountStatementStrings.of(context);
    final token = await accessToken();
    try {
      if (token != null) await action(token, strings);
    } on ForkApiException catch (e) {
      final isUncertain = RecurringService.mayHaveSucceeded(e);
      showMessage(isUncertain ? strings.noAnswer : strings.failure(e));
      if (mounted) unawaited(_load(token!));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _replace(String token, AccountStatement changed) =>
      _apply(token, (all) => [for (final s in all) s.id == changed.id ? changed : s]);

  Future<void> _link(AccountStatement statement, String accountId) => _run((token, strings) async {
        final linked =
            await _service.link(accessToken: token, id: statement.id, accountId: accountId);
        _replace(token, linked);
        showMessage(strings.linked(linked.account?.name ?? ''));
      });

  Future<void> _linkOther(AccountStatement statement) async {
    final choice = await chooseAccount(
      context,
      accounts: context.read<AccountsProvider>().accounts,
    );
    final accountId = choice?.accountId;
    if (accountId != null && mounted) await _link(statement, accountId);
  }

  Future<void> _reject(AccountStatement statement) => _run((token, strings) async {
        _replace(token, await _service.rejectSuggestion(accessToken: token, id: statement.id));
        showMessage(strings.rejected);
      });

  Future<void> _unlink(AccountStatement statement) => _run((token, strings) async {
        _replace(token, await _service.unlink(accessToken: token, id: statement.id));
        showMessage(strings.unlinked);
      });

  Future<void> _delete(AccountStatement statement) async {
    final strings = AccountStatementStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.deleteQuestion(statement.filename),
      explanation: strings.deleteExplanation,
      action: AppLocalizations.of(context).commonDelete,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    await _run((token, strings) async {
      await _service.delete(accessToken: token, id: statement.id);
      _apply(token, (all) => all.where((other) => other.id != statement.id).toList());
      showMessage(strings.deleted);
    });
  }

  Future<void> _open(AccountStatement statement) async {
    final action = await showModalBottomSheet<_Action>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _StatementSheet(statement: statement),
    );
    if (action == null || !mounted) return;

    final suggested = statement.suggestedAccount;
    await switch (action) {
      _Action.linkSuggestion when suggested != null => _link(statement, suggested.id),
      _Action.linkSuggestion || _Action.linkOther => _linkOther(statement),
      _Action.reject => _reject(statement),
      _Action.unlink => _unlink(statement),
      _Action.delete => _delete(statement),
    };
  }

  @override
  Widget build(BuildContext context) {
    final strings = AccountStatementStrings.of(context);
    final upload = _upload;
    final canChange = !_isBusy && _statements != null && _loadError == null;

    return Scaffold(
      appBar: AppBar(title: SyncStatusTitle(title: strings.title)),
      body: Column(
        children: [
          if (upload != null)
            TransferBar(transfer: upload, label: strings.uploading, doneLabel: strings.processing)
          else if (_isBusy)
            const LinearProgressIndicator(),
          Expanded(child: _buildBody(strings, canChange)),
        ],
      ),
      floatingActionButton: canChange
          ? FloatingActionButton.extended(
              onPressed: _pickAndUpload,
              icon: const Icon(Icons.upload_file),
              label: Text(strings.upload),
            )
          : null,
    );
  }

  Widget _buildBody(AccountStatementStrings strings, bool canChange) {
    final statements = _statements;
    final error = _loadError;
    if (statements == null) {
      if (error == null) return const Center(child: CircularProgressIndicator());
      return LoadFailedView(
        message: strings.failure(error, fallback: strings.loadFailed),
        onRetry: _refresh,
      );
    }

    final unassigned = statements.where((statement) => statement.account == null).toList();
    final linked = statements.where((statement) => statement.account != null).toList();
    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverList.list(
            children: [
              if (error != null)
                OutdatedNotice(
                  message: strings.failure(error, fallback: strings.loadFailed),
                  onRetry: _refresh,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(strings.archiveHint),
              ),
              if (statements.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(child: Text(strings.empty)),
                ),
            ],
          ),
          ..._buildGroup(strings.unassignedTitle, unassigned, strings, canChange),
          ..._buildGroup(strings.linkedTitle, linked, strings, canChange),
          SliverPadding(
            padding: const EdgeInsets.only(bottom: floatingButtonClearance).aboveSystemBar(context),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGroup(
    String title,
    List<AccountStatement> statements,
    AccountStatementStrings strings,
    bool canChange,
  ) {
    if (statements.isEmpty) return const [];
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(title, style: Theme.of(context).textTheme.labelMedium),
        ),
      ),
      SliverList.builder(
        itemCount: statements.length,
        itemBuilder: (_, index) {
          final statement = statements[index];
          return ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(statement.filename),
            subtitle: Text('${_assignment(statement, strings)}\n${_periodText(statement, strings)}'),
            onTap: canChange ? () => _open(statement) : null,
          );
        },
      ),
    ];
  }

  static String _assignment(AccountStatement statement, AccountStatementStrings strings) {
    final account = statement.account;
    if (account != null) return account.name;
    final suggested = statement.suggestedAccount;
    if (suggested != null) return strings.suggestion(suggested.name);
    return statement.isRejected ? strings.rejected : strings.noSuggestion;
  }
}

/// Completes with what the user wants to do with [statement].
class _StatementSheet extends StatelessWidget {
  final AccountStatement statement;

  const _StatementSheet({required this.statement});

  @override
  Widget build(BuildContext context) {
    final strings = AccountStatementStrings.of(context);
    final account = statement.account;
    final suggested = statement.suggestedAccount;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 24).aboveSystemBar(context),
      children: [
        ListTile(
          title: Text(statement.filename, style: Theme.of(context).textTheme.titleMedium),
          subtitle: Text(
            '${formatFileSize(statement.byteSize)} · ${_periodText(statement, strings)}',
          ),
        ),
        _buildBalance(context, strings.openingBalance, statement.openingBalance),
        _buildBalance(context, strings.closingBalance, statement.closingBalance),
        const Divider(),
        if (account != null)
          _buildAction(context, _Action.unlink, Icons.link_off, strings.unlink)
        else ...[
          if (suggested != null) ...[
            _buildAction(
              context,
              _Action.linkSuggestion,
              Icons.link,
              strings.linkTo(suggested.name),
            ),
            _buildAction(context, _Action.reject, Icons.close, strings.reject),
          ],
          _buildAction(
            context,
            _Action.linkOther,
            Icons.account_balance_outlined,
            strings.linkOther,
          ),
        ],
        _buildAction(
          context,
          _Action.delete,
          Icons.delete_outline,
          AppLocalizations.of(context).commonDelete,
        ),
      ],
    );
  }

  Widget _buildBalance(BuildContext context, String label, String? amount) {
    final currency = statement.currency;
    if (amount == null || currency == null) return const SizedBox.shrink();
    final isHidden = context.watch<PrivacyProvider>().hidden;
    return ListTile(
      dense: true,
      title: Text(label),
      trailing: Text(
        MoneyMasker.mask(formatDecimalMoney(amount, currency), hidden: isHidden),
        style: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
      ),
    );
  }

  Widget _buildAction(BuildContext context, _Action action, IconData icon, String label) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      onTap: () => Navigator.pop(context, action),
    );
  }
}
