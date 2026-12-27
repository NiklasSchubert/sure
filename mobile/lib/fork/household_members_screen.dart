import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'device_locale.dart';
import 'household_members_service.dart';
import 'import_export_widgets.dart';
import 'invitation_form.dart';
import 'list_page_parts.dart';
import 'server_details_page.dart';
import 'strings/account_settings_strings.dart';
import 'strings/household_members_strings.dart';

typedef _Household = ({List<HouseholdMember> members, HouseholdInvitations invitations});

class HouseholdMembersScreen extends StatefulWidget {
  final http.Client? client;

  const HouseholdMembersScreen({super.key, this.client});

  @override
  State<HouseholdMembersScreen> createState() => _HouseholdMembersScreenState();
}

class _HouseholdMembersScreenState extends State<HouseholdMembersScreen>
    with ServerScreen, ServerDetailsPage<HouseholdMembersScreen, _Household> {
  late final _service = HouseholdMembersService(client: widget.client);

  @override
  Future<_Household> fetchDetails(String accessToken) async {
    final fetchingMembers = _service.fetchMembers(accessToken: accessToken);
    final fetchingInvitations = _service.fetchInvitations(accessToken: accessToken);
    await Future.wait([fetchingMembers, fetchingInvitations]);
    return (members: await fetchingMembers, invitations: await fetchingInvitations);
  }

  Future<void> _remove(HouseholdMember member) async {
    final strings = HouseholdMembersStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.removeMemberQuestion(member.name),
      explanation: strings.removeMemberExplanation,
      action: strings.remove,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await change(
      (token) => _service.removeMember(accessToken: token, memberId: member.id),
      doneMessage: strings.memberRemoved(member.name),
    );
  }

  Future<void> _cancel(HouseholdInvitation invitation) async {
    final strings = HouseholdMembersStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.cancelInvitationQuestion(invitation.email),
      explanation: strings.cancelInvitationExplanation,
      action: strings.cancelInvitation,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await change(
      (token) => _service.cancelInvitation(accessToken: token, invitationId: invitation.id),
      doneMessage: strings.invitationCancelled,
    );
  }

  Future<void> _copyLink(String link) async {
    final copied = HouseholdMembersStrings.of(context).linkCopied;
    await Clipboard.setData(ClipboardData(text: link));
    showMessage(copied);
  }

  Future<void> _openInvitationForm(List<String> offeredRoles) async {
    await Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => InvitationForm(offeredRoles: offeredRoles, onInvite: _invite),
      ),
    );
    await reload();
  }

  Future<List<InvitationResult>> _invite(String emails, String role) async {
    final strings = HouseholdMembersStrings.of(context);
    final token = await accessToken();
    if (token == null) throw const ForkApiException(401);

    final results = await _service.invite(accessToken: token, emails: emails, role: role);
    final hasFailures = results.any((result) => result.hasFailed);
    if (!hasFailures) {
      final needsLink = results.any((result) => result.needsLink);
      showMessage(needsLink ? strings.passOnLinks : strings.invited(results.length));
    }
    return results;
  }

  @override
  Widget build(BuildContext context) {
    final strings = HouseholdMembersStrings.of(context);
    final settingsStrings = AccountSettingsStrings.of(context);
    final ownId = context.watch<AuthProvider>().user?.id;
    return buildPage(
      context,
      title: strings.title,
      actionButton: (household) {
        final offeredRoles = household.invitations.offeredRoles;
        if (offeredRoles.isEmpty) return null;
        return PageActionButton(
          icon: Icons.person_add_alt,
          label: strings.invite,
          onPressed: () => unawaited(_openInvitationForm(offeredRoles)),
        );
      },
      sections: (household) => [
        RowSection(
          rows: [
            for (final member in household.members)
              _memberRow(strings, settingsStrings, member, isSelf: member.id == ownId),
          ],
        ),
        RowSection(
          title: strings.pendingInvitations,
          rows: [
            for (final invitation in household.invitations.pending)
              _invitationRow(
                strings,
                settingsStrings,
                invitation,
                isManageable: household.invitations.isManageable,
              ),
          ],
        ),
      ],
    );
  }

  Widget _memberRow(
    HouseholdMembersStrings strings,
    AccountSettingsStrings settingsStrings,
    HouseholdMember member, {
    required bool isSelf,
  }) =>
      ListTile(
        title: Text(isSelf ? strings.withYou(member.name) : member.name),
        subtitle: Text(settingsStrings.roleName(member.role)),
        trailing: member.isRemovable
            ? IconButton(
                icon: const Icon(Icons.person_remove_outlined),
                tooltip: strings.removeMember,
                onPressed: canChange ? () => _remove(member) : null,
              )
            : null,
      );

  Widget _invitationRow(
    HouseholdMembersStrings strings,
    AccountSettingsStrings settingsStrings,
    HouseholdInvitation invitation, {
    required bool isManageable,
  }) {
    final link = invitation.link;
    final expiry = DateFormat.yMMMd(deviceLocale).format(invitation.expiresAt);
    return ListTile(
      title: Text(invitation.email),
      subtitle: Text(strings.pendingSubtitle(settingsStrings.roleName(invitation.role), expiry)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (link != null)
            IconButton(
              icon: const Icon(Icons.copy),
              tooltip: strings.copyLink,
              onPressed: () => _copyLink(link),
            ),
          if (isManageable)
            IconButton(
              icon: const Icon(Icons.cancel_outlined),
              tooltip: strings.cancelInvitation,
              onPressed: canChange ? () => _cancel(invitation) : null,
            ),
        ],
      ),
    );
  }
}
