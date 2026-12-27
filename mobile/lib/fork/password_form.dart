import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/sure_spacing.dart';
import 'account_security_service.dart';
import 'api/fork_api_client.dart';
import 'form_page.dart';
import 'password_field.dart';
import 'recurring_form_fields.dart';
import 'saving_sheet.dart';
import 'strings/account_settings_strings.dart';
import 'strings/security_strings.dart';
import 'unsaved_edits_guard.dart';

class PasswordForm extends StatefulWidget {
  final AccountSecurityService service;

  const PasswordForm({super.key, required this.service});

  @override
  State<PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<PasswordForm> with SavingSheet {
  // Of User in the server
  static const _minLength = 8;

  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _repeated = TextEditingController();

  List<TextEditingController> get _entries => [_current, _new, _repeated];

  @override
  void dispose() {
    for (final entry in _entries) {
      entry.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!validateInView(_formKey)) return;
    final strings = SecurityStrings.of(context);
    final settingsStrings = AccountSettingsStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthProvider>();
    await closeOnceSaved(() async {
      try {
        await auth.replaceTokens(
          (accessToken) => widget.service.changePassword(
            accessToken: accessToken,
            currentPassword: _current.text,
            newPassword: _new.text,
            confirmation: _repeated.text,
          ),
        );
      } on ForkApiException catch (e) {
        return e.mayHaveSucceeded ? strings.passwordUnanswered : settingsStrings.failure(e);
      }
      messenger.showSnackBar(SnackBar(content: Text(strings.passwordChanged)));
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = SecurityStrings.of(context);
    return UnsavedEditsGuard(
      entries: _entries,
      hasUnsavedEdits: () => _entries.any((entry) => entry.text.isNotEmpty),
      staysOpen: isSaving,
      child: Form(
        key: _formKey,
        child: FormPage(
          title: strings.changePassword,
          isLocked: isSaving,
          saveBar: RecurringSaveBar(error: failure, isSaving: isSaving, onSave: _submit),
          children: [
            Text(strings.changePasswordHint),
            const SizedBox(height: SureSpacing.xl),
            PasswordField(controller: _current, label: strings.currentPassword),
            const SizedBox(height: SureSpacing.xl),
            PasswordField(
              controller: _new,
              label: strings.newPassword,
              hint: strings.newPasswordHint,
              isNew: true,
              validator: (entered) =>
                  (entered ?? '').length < _minLength ? strings.passwordTooShort : null,
            ),
            const SizedBox(height: SureSpacing.xl),
            PasswordField(
              controller: _repeated,
              label: strings.repeatPassword,
              isNew: true,
              validator: (entered) => entered == _new.text ? null : strings.passwordsDiffer,
            ),
          ],
        ),
      ),
    );
  }
}
