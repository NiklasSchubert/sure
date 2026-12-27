import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'account_change_publisher.dart';
import 'account_logo.dart';
import 'account_logo_screen.dart';
import 'account_manage_service.dart';
import 'account_pages.dart';
import 'account_recalculation.dart';
import 'account_sharing_screen.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'managed_account.dart';
import 'phone_files.dart';
import 'server_page.dart';
import 'strings/managed_account_strings.dart';

/// Opens everything that can be done to the account. Completes with true once
/// it was deleted.
Future<bool> openAccountManagement(BuildContext context, String accountId) async {
  final isDeleted = await Navigator.of(context).push(
    BankSyncScope.route<bool>(context, (_) => AccountManageScreen(accountId: accountId)),
  );
  return isDeleted ?? false;
}

class AccountManageScreen extends StatelessWidget {
  final String accountId;
  final AccountManageService? service;
  final PhoneFiles files;

  const AccountManageScreen({
    super.key,
    required this.accountId,
    this.service,
    this.files = const PhoneFiles(),
  });

  @override
  Widget build(BuildContext context) {
    final service = this.service ?? AccountManageService();
    final strings = ManagedAccountStrings.of(context);
    return ServerPage<ManagedAccount>(
      title: strings.manageAccount,
      load: (accessToken) => service.fetch(accessToken: accessToken, id: accountId),
      failure: strings.failure,
      builder: (context, account, reload) => _AccountActions(
        account: account,
        service: service,
        files: files,
        publisher: AccountChangePublisher.of(context),
        reload: reload,
      ),
    );
  }
}

class _AccountActions extends StatefulWidget {
  final ManagedAccount account;
  final AccountManageService service;
  final PhoneFiles files;
  final AccountChangePublisher publisher;
  final Future<void> Function() reload;

  const _AccountActions({
    required this.account,
    required this.service,
    required this.files,
    required this.publisher,
    required this.reload,
  });

  @override
  State<_AccountActions> createState() => _AccountActionsState();
}

class _AccountActionsState extends State<_AccountActions> with ServerScreen {
  static const _reconciledStatuses = ['cleared', 'reconciled', 'unreconciled'];

  bool _isBusy = false;

  ManagedAccount get _account => widget.account;

  /// Runs [change], which completes with what to tell the user. The page shows
  /// what became of the account then.
  Future<void> _run(Future<String> Function(String accessToken) change) async {
    if (_isBusy) return;
    final strings = ManagedAccountStrings.of(context);
    setState(() => _isBusy = true);
    try {
      final token = await accessToken();
      if (token == null) return;
      try {
        showMessage(await change(token));
      } on UnconfirmedWriteException {
        showError(strings.unconfirmed);
      } on ForkApiException catch (e) {
        showError(strings.failure(e));
      }
      unawaited(widget.publisher.publish(accessToken: token));
      if (mounted) await widget.reload();
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _runAction(AccountAction action) {
    final strings = ManagedAccountStrings.of(context);
    return _run((token) async {
      await widget.service.run(action, accessToken: token, id: _account.id);
      return strings.changesSaved;
    });
  }

  Future<void> _toggleReports() {
    final strings = ManagedAccountStrings.of(context);
    return _run((token) async {
      await widget.service.update(
        accessToken: token,
        id: _account.id,
        changes: {'exclude_from_reports': !_account.isExcludedFromReports},
      );
      return strings.changesSaved;
    });
  }

  Future<void> _unlink() async {
    final strings = ManagedAccountStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.unlinkQuestion,
      explanation: strings.unlinkExplanation,
      action: strings.unlinkConfirm,
      isDestructive: true,
    );
    if (confirmed && mounted) await _runAction(AccountAction.unlink);
  }

  Future<void> _reconcileAll(String status) async {
    final strings = ManagedAccountStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.markAll(status),
      explanation: strings.reconcileExplanation,
      action: strings.markAll(status),
      isDestructive: status == 'unreconciled',
    );
    if (!confirmed || !mounted) return;
    await _run((token) async {
      final count = await widget.service.reconcileAll(
        accessToken: token,
        id: _account.id,
        status: status,
      );
      return strings.marked(count);
    });
  }

  Future<void> _delete() async {
    if (_isBusy) return;
    final strings = ManagedAccountStrings.of(context);
    final name = _account.account.name;
    final confirmed = await confirmAction(
      context,
      title: strings.deleteQuestion(name),
      explanation: strings.deleteExplanation,
      action: strings.deleteAccount,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isBusy = true);
    final navigator = Navigator.of(context);
    try {
      final token = await accessToken();
      if (token == null) return;
      try {
        await widget.service.delete(accessToken: token, id: _account.id);
        unawaited(
          widget.publisher.publishDeletion(accessToken: token, accountId: _account.id),
        );
        showMessage(strings.deleted(name));
        if (isOnTop) navigator.pop(true);
      } on UnconfirmedWriteException {
        showError(strings.unconfirmed);
        unawaited(widget.publisher.publish(accessToken: token));
        if (mounted) await widget.reload();
      }
    } on ForkApiException catch (e) {
      showError(strings.failure(e));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _open(WidgetBuilder screen) async {
    await Navigator.of(context).push(BankSyncScope.route<void>(context, screen));
    if (mounted) await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    return CollapsingPage(
      title: _account.account.name,
      belowHeader: _isBusy ? const LinearProgressIndicator() : null,
      onRefresh: _isBusy ? null : widget.reload,
      slivers: [
        _buildStatus(strings),
        RowSection(rows: _buildForms(strings)),
        RowSection(rows: _buildSwitches(strings)),
        if (_account.canReconcile)
          RowSection(
            title: strings.reconcile,
            rows: [
              for (final status in _reconciledStatuses)
                _buildRow(
                  Icons.done_all,
                  strings.markAll(status),
                  () => _reconcileAll(status),
                ),
            ],
          ),
        RowSection(rows: _buildEndings(strings)),
        const PageEndGap(),
      ],
    );
  }

  Widget _buildStatus(ManagedAccountStrings strings) {
    final provider = _account.providerName;
    final states = [
      if (_account.isDisabled) strings.disabled,
      if (_account.isDraft) strings.setupIncomplete,
      if (_account.isDefault) strings.defaultAccount,
      if (_account.isExcludedFromReports) strings.excludedFromReports,
      if (_account.isLinked && provider != null) strings.linkedTo(provider),
      if (!_account.canEdit) strings.readOnly,
    ];
    if (states.isEmpty) return const SliverToBoxAdapter();
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SureSpacing.xl,
          vertical: SureSpacing.md,
        ),
        child: Text(
          states.join(' · '),
          style: TextStyle(color: SureColors.of(context).palette.textSecondary),
        ),
      ),
    );
  }

  Widget _buildRow(IconData icon, String title, VoidCallback onTap, {bool isDestructive = false}) {
    final color = isDestructive ? SureColors.of(context).palette.destructive : null;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(title, style: TextStyle(color: color)),
      enabled: !_isBusy,
      onTap: onTap,
    );
  }

  List<Widget> _buildForms(ManagedAccountStrings strings) => [
        if (_account.canEdit)
          _buildRow(
            Icons.edit_outlined,
            strings.editAccount,
            () => _open((_) => AccountEditScreen(accountId: _account.id, service: widget.service)),
          ),
        // As on the web, properties have none
        if (_account.canEdit && !_account.isProperty)
          ListTile(
            leading: AccountLogo(account: _account),
            title: Text(strings.icon),
            enabled: !_isBusy,
            onTap: () => _open(
              (_) => AccountLogoScreen(
                account: _account,
                service: widget.service,
                files: widget.files,
              ),
            ),
          ),
        _buildRow(
          Icons.group_outlined,
          strings.sharing,
          () => _open(
            (_) => AccountSharingScreen(accountId: _account.id, service: widget.service),
          ),
        ),
      ];

  List<Widget> _buildSwitches(ManagedAccountStrings strings) => [
        if (_account.isDefault)
          _buildRow(
            Icons.star,
            strings.removeDefault,
            () => _runAction(AccountAction.removeDefault),
          )
        else if (_account.canSetDefault)
          _buildRow(
            Icons.star_outline,
            strings.setDefault,
            () => _runAction(AccountAction.setDefault),
          ),
        if (_account.canEdit) ...[
          if (_account.isExcludedFromReports)
            _buildRow(Icons.visibility_outlined, strings.includeInReports, _toggleReports)
          else
            _buildRow(Icons.visibility_off_outlined, strings.excludeFromReports, _toggleReports),
          if (_account.isDisabled)
            _buildRow(
              Icons.toggle_on_outlined,
              strings.enable,
              () => _runAction(AccountAction.enable),
            )
          else if (_account.isActive)
            _buildRow(
              Icons.toggle_off_outlined,
              strings.disable,
              () => _runAction(AccountAction.disable),
            ),
        ],
      ];

  List<Widget> _buildEndings(ManagedAccountStrings strings) => [
        if (_account.canUnlink)
          _buildRow(Icons.link_off, strings.unlink, _unlink, isDestructive: true),
        if (_account.canDelete)
          _buildRow(Icons.delete_outline, strings.deleteAccount, _delete, isDestructive: true),
      ];
}
