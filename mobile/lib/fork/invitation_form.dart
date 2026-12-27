import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'form_page.dart';
import 'household_members_service.dart';
import 'recurring_form_fields.dart';
import 'saving_sheet.dart';
import 'strings/account_settings_strings.dart';
import 'strings/household_members_strings.dart';
import 'unsaved_edits_guard.dart';

class InvitationForm extends StatefulWidget {
  final List<String> offeredRoles;

  /// May throw [ForkApiException], which the form shows.
  final Future<List<InvitationResult>> Function(String emails, String role) onInvite;

  const InvitationForm({super.key, required this.offeredRoles, required this.onInvite});

  @override
  State<InvitationForm> createState() => _InvitationFormState();
}

class _InvitationFormState extends State<InvitationForm> with SavingSheet {
  static const _defaultRole = 'member';

  final _formKey = GlobalKey<FormState>();
  final _emails = TextEditingController();
  String _role = _defaultRole;

  @override
  void dispose() {
    _emails.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!validateInView(_formKey)) return;
    final strings = HouseholdMembersStrings.of(context);
    final settingsStrings = AccountSettingsStrings.of(context);
    await closeOnceSaved(() async {
      try {
        final results = await widget.onInvite(_emails.text, _role);
        return _describeFailures(strings, results);
      } on ForkApiException catch (e) {
        return e.mayHaveSucceeded ? strings.inviteUnanswered : settingsStrings.failure(e);
      }
    });
  }

  /// Leaves the addresses to correct in the field. Null when there are none.
  String? _describeFailures(HouseholdMembersStrings strings, List<InvitationResult> results) {
    final failed = results.where((result) => result.hasFailed).toList();
    if (failed.isEmpty) return null;

    final invited = results.where((result) => !result.hasFailed).toList();
    final needsLink = invited.any((result) => result.needsLink);
    if (mounted) _emails.text = failed.map((result) => result.email).join('\n');
    return [
      if (needsLink) strings.passOnLinks,
      if (invited.isNotEmpty && !needsLink) '${strings.invited(invited.length)}.',
      for (final result in failed) '${result.email}: ${result.reason ?? strings.inviteFailed}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final strings = HouseholdMembersStrings.of(context);
    final settingsStrings = AccountSettingsStrings.of(context);
    return UnsavedEditsGuard(
      entries: [_emails],
      hasUnsavedEdits: () => _emails.text.trim().isNotEmpty,
      staysOpen: isSaving,
      child: Form(
        key: _formKey,
        child: FormPage(
          title: strings.inviteTitle,
          isLocked: isSaving,
          saveBar: RecurringSaveBar(
            label: strings.invite,
            error: failure,
            isSaving: isSaving,
            onSave: _submit,
          ),
          children: [
            TextFormField(
              controller: _emails,
              minLines: 2,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: strings.emails,
                helperText: strings.emailsHint,
                helperMaxLines: 3,
              ),
              validator: (entered) =>
                  (entered ?? '').contains('@') ? null : strings.emailsMissing,
            ),
            const SizedBox(height: SureSpacing.xl),
            RecurringSelect<String>(
              label: strings.role,
              selected: _role,
              options: {
                for (final role in widget.offeredRoles) role: settingsStrings.roleName(role),
              },
              onSelected: (role) => setState(() => _role = role),
            ),
            const SizedBox(height: SureSpacing.md),
            RecurringHint(strings.adminHint),
          ],
        ),
      ),
    );
  }
}
