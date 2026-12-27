import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'form_page.dart';
import 'recurring_form_fields.dart';
import 'snack_bars.dart';
import 'strings/account_settings_strings.dart';
import 'unsaved_edits_guard.dart';

enum SettingTextKind { name, technical, number, secret, long }

class SettingText {
  final String label;
  final String? initial;
  final String? hint;
  final String? placeholder;
  final bool isEmail;
  final SettingTextKind kind;
  final int? maxLength;

  const SettingText({
    required this.label,
    required this.initial,
    this.hint,
    this.placeholder,
    this.isEmail = false,
    this.kind = SettingTextKind.name,
    this.maxLength,
  });

  bool get _isProse => !isEmail && kind != SettingTextKind.technical && !_isSecret;
  bool get _isSecret => kind == SettingTextKind.secret;
  bool get _isLong => kind == SettingTextKind.long;

  TextInputType get _keyboard => switch (kind) {
        _ when isEmail => TextInputType.emailAddress,
        SettingTextKind.name => TextInputType.name,
        SettingTextKind.technical => TextInputType.url,
        SettingTextKind.number => const TextInputType.numberWithOptions(decimal: true),
        SettingTextKind.secret => TextInputType.visiblePassword,
        SettingTextKind.long => TextInputType.multiline,
      };

  TextCapitalization get _capitalization => switch (kind) {
        _ when !_isProse => TextCapitalization.none,
        SettingTextKind.name => TextCapitalization.words,
        _ => TextCapitalization.sentences,
      };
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
                    hintText: text.placeholder,
                    helperText: text.hint,
                    helperMaxLines: 12,
                  ),
                  keyboardType: text._keyboard,
                  textCapitalization: text._capitalization,
                  autocorrect: text._isProse,
                  enableSuggestions: !text._isSecret,
                  obscureText: text._isSecret,
                  minLines: text._isLong ? 8 : null,
                  maxLines: text._isLong ? null : 1,
                  maxLength: text.maxLength,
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
