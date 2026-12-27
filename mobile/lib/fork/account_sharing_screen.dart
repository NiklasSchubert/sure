import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'account_change_publisher.dart';
import 'account_entry_form.dart';
import 'account_manage_service.dart';
import 'form_page.dart';
import 'list_page_parts.dart';
import 'managed_account.dart';
import 'recurring_form_fields.dart';
import 'server_page.dart';
import 'strings/managed_account_strings.dart';
import 'unsaved_edits_guard.dart';

/// Lets the owner choose who may see and change an account, and the others
/// whether it counts in their own finances.
class AccountSharingScreen extends StatelessWidget {
  final String accountId;
  final AccountManageService service;

  const AccountSharingScreen({super.key, required this.accountId, required this.service});

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    return ServerPage<AccountSharing>(
      title: strings.sharing,
      load: (accessToken) => service.fetchSharing(accessToken: accessToken, id: accountId),
      failure: strings.failure,
      builder: (context, sharing, _) => _SharingForm(
        accountId: accountId,
        sharing: sharing,
        service: service,
        publisher: AccountChangePublisher.of(context),
      ),
    );
  }
}

class _SharingForm extends StatefulWidget {
  final String accountId;
  final AccountSharing sharing;
  final AccountManageService service;
  final AccountChangePublisher publisher;

  const _SharingForm({
    required this.accountId,
    required this.sharing,
    required this.service,
    required this.publisher,
  });

  @override
  State<_SharingForm> createState() => _SharingFormState();
}

class _SharingFormState extends State<_SharingForm> with AccountEntryForm {
  /// By user id, null for those who may not see the account.
  late Map<String, String?> _permissions = _storedPermissions;
  late bool _isInFinances = widget.sharing.isInFinances ?? true;

  Map<String, String?> get _storedPermissions => {
        for (final member in widget.sharing.members)
          member.userId: member.isShared ? member.permission : null,
      };

  Set<String> get _changedUserIds {
    final stored = _storedPermissions;
    return {
      for (final MapEntry(key: userId, value: permission) in _permissions.entries)
        if (permission != stored[userId]) userId,
    };
  }

  bool get _hasUnsavedEdits {
    if (isBusy) return false;
    final isInclusionChanged = _isInFinances != (widget.sharing.isInFinances ?? true);
    return isInclusionChanged || _changedUserIds.isNotEmpty;
  }

  Future<void> _save() async {
    if (!_hasUnsavedEdits) return Navigator.of(context).pop();
    final strings = ManagedAccountStrings.of(context);
    void publish(String accessToken) =>
        unawaited(widget.publisher.publish(accessToken: accessToken));

    await submit(
      strings,
      action: EntryAction.save,
      onUncertain: publish,
      (accessToken) async {
        if (widget.sharing.canManage) {
          final changed = _changedUserIds;
          await widget.service.share(
            accessToken: accessToken,
            id: widget.accountId,
            permissions: {
              for (final MapEntry(key: userId, value: permission) in _permissions.entries)
                if (changed.contains(userId)) userId: permission,
            },
          );
        } else {
          await widget.service.includeInFinances(
            accessToken: accessToken,
            id: widget.accountId,
            isIncluded: _isInFinances,
          );
        }
        publish(accessToken);
        return strings.sharingSaved;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    final sharing = widget.sharing;
    final hasNobody = sharing.canManage && sharing.members.isEmpty;
    return UnsavedEditsGuard(
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: FormPage(
        title: strings.sharing,
        isLocked: isBusy,
        saveBar: hasNobody ? const SizedBox.shrink() : EntrySaveBar(form: this, onSave: _save),
        children: [
          if (hasNobody)
            PageMessage(icon: Icons.group_outlined, title: strings.noMembers)
          else if (sharing.canManage)
            for (final member in sharing.members) ...[
              _buildMember(member, strings),
              const SizedBox(height: SureSpacing.xl),
            ]
          else
            ..._buildOwnShare(sharing, strings),
        ],
      ),
    );
  }

  Widget _buildMember(SharingMember member, ManagedAccountStrings strings) {
    return RecurringSelect<String?>(
      label: member.name,
      selected: _permissions[member.userId],
      options: {
        null: strings.notShared,
        for (final permission in widget.sharing.permissions)
          permission: strings.permissionName(permission),
      },
      onSelected: (permission) =>
          setState(() => _permissions = {..._permissions, member.userId: permission}),
    );
  }

  List<Widget> _buildOwnShare(AccountSharing sharing, ManagedAccountStrings strings) {
    final ownerName = sharing.ownerName;
    final permission = sharing.permission;
    return [
      if (ownerName != null)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const RowIcon(Icons.person_outline),
          title: Text(strings.owner(ownerName)),
          subtitle: permission == null ? null : Text(strings.permissionName(permission)),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(strings.includeInFinances),
        subtitle: Text(strings.includeInFinancesHint),
        value: _isInFinances,
        onChanged: (isOn) => setState(() => _isInFinances = isOn),
      ),
    ];
  }
}
