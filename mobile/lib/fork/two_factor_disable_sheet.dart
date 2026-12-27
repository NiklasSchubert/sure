import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/sure_spacing.dart';
import 'account_security_service.dart';
import 'api/fork_api_client.dart';
import 'form_sheet.dart';
import 'password_field.dart';
import 'saving_sheet.dart';
import 'sheet_body.dart';
import 'strings/account_settings_strings.dart';
import 'strings/security_strings.dart';
import 'unsaved_edits_guard.dart';

Future<void> showTwoFactorDisableSheet(
  BuildContext context, {
  required AccountSecurityService service,
}) =>
    showFormSheet<void>(context, builder: (_) => _TwoFactorDisableSheet(service: service));

class _TwoFactorDisableSheet extends StatefulWidget {
  final AccountSecurityService service;

  const _TwoFactorDisableSheet({required this.service});

  @override
  State<_TwoFactorDisableSheet> createState() => _TwoFactorDisableSheetState();
}

class _TwoFactorDisableSheetState extends State<_TwoFactorDisableSheet> with SavingSheet {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_formKey.currentState?.validate() != true) return;
    final strings = SecurityStrings.of(context);
    final settingsStrings = AccountSettingsStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthProvider>();
    await closeOnceSaved(() async {
      final token = await auth.getValidAccessToken();
      if (token == null) return strings.signInAgain;
      try {
        await widget.service.turnOffTwoFactor(accessToken: token, password: _password.text);
      } on ForkApiException catch (e) {
        return settingsStrings.failure(e);
      }
      messenger.showSnackBar(SnackBar(content: Text(strings.twoFactorTurnedOff)));
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = SecurityStrings.of(context);
    return UnsavedEditsGuard(
      hasUnsavedEdits: () => false,
      staysOpen: isSaving,
      child: Form(
        key: _formKey,
        child: SheetBody(
          title: strings.turnOffTwoFactor,
          footer: SheetSaveButton(
            label: strings.turnOff,
            isSaving: isSaving,
            failure: failure,
            onSave: _submit,
          ),
          children: [
            Text(strings.turnOffExplanation),
            const SizedBox(height: SureSpacing.xl),
            PasswordField(controller: _password, label: strings.password),
          ],
        ),
      ),
    );
  }
}
