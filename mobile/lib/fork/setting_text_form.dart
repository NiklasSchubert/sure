import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'form_page.dart';
import 'recurring_form_fields.dart';
import 'snack_bars.dart';
import 'strings/account_settings_strings.dart';
import 'unsaved_edits_guard.dart';

class SettingText {
  final String label;
  final String? initial;
  final String? hint;
  final bool isEmail;

  const SettingText({required this.label, required this.initial, this.hint, this.isEmail = false});
}

/// Changes one setting that is typed, such as a name of several parts.
class SettingTextForm extends StatefulWidget {
  final String title;
  final List<SettingText> texts;

  /// Gets what was entered for each of [texts]. May throw [ForkApiException],
  /// which the form shows.
  final Future<void> Function(List<String> entered) onSave;

  const SettingTextForm({
    super.key,
    required this.title,
    required this.texts,
    required this.onSave,
  });

  @override
  State<SettingTextForm> createState() => _SettingTextFormState();
}

class _SettingTextFormState extends State<SettingTextForm> {
  final _formKey = GlobalKey<FormState>();
  late final _controllers = [
    for (final text in widget.texts) TextEditingController(text: text.initial),
  ];
  bool _isSaving = false;
  String? _error;

  List<String> get _entered => [for (final controller in _controllers) controller.text.trim()];

  bool get _hasUnsavedEdits {
    final initial = widget.texts.map((text) => text.initial ?? '');
    return !_isSaving && _entered.join('\n') != initial.join('\n');
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !validateInView(_formKey)) return;
    final navigator = Navigator.of(context);
    if (!_hasUnsavedEdits) return navigator.pop();

    final strings = AccountSettingsStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final route = ModalRoute.of(context);
    // Not once the user went back, even while the form still slides out
    bool isOpen() => mounted && (route?.isCurrent ?? false);

    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSave(_entered);
      if (isOpen()) navigator.pop();
    } on ForkApiException catch (e) {
      if (isOpen()) {
        setState(() => _error = strings.failure(e));
      } else {
        messenger.showError(strings.failure(e));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AccountSettingsStrings.of(context);
    return UnsavedEditsGuard(
      entries: _controllers,
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: Form(
        key: _formKey,
        child: FormPage(
          title: widget.title,
          isLocked: _isSaving,
          saveBar: RecurringSaveBar(error: _error, isSaving: _isSaving, onSave: _save),
          children: [
            for (final (index, text) in widget.texts.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: SureSpacing.xl),
                child: TextFormField(
                  controller: _controllers[index],
                  decoration: InputDecoration(
                    labelText: text.label,
                    helperText: text.hint,
                    helperMaxLines: 4,
                  ),
                  keyboardType: text.isEmail ? TextInputType.emailAddress : TextInputType.name,
                  textCapitalization:
                      text.isEmail ? TextCapitalization.none : TextCapitalization.words,
                  autocorrect: !text.isEmail,
                  validator: (entered) {
                    final isMissing = text.isEmail && !(entered ?? '').contains('@');
                    return isMissing ? strings.emailInvalid : null;
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
