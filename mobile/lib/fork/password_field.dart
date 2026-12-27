import 'package:flutter/material.dart';

import 'strings/security_strings.dart';

class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool isNew;
  final FormFieldValidator<String>? validator;

  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.isNew = false,
    this.validator,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _isShown = false;

  @override
  Widget build(BuildContext context) {
    final strings = SecurityStrings.of(context);
    return TextFormField(
      controller: widget.controller,
      obscureText: !_isShown,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password],
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.hint,
        suffixIcon: IconButton(
          icon: Icon(_isShown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          tooltip: _isShown ? strings.hidePassword : strings.showPassword,
          onPressed: () => setState(() => _isShown = !_isShown),
        ),
      ),
      validator: widget.validator ??
          (entered) => (entered ?? '').isEmpty ? strings.passwordMissing : null,
    );
  }
}
