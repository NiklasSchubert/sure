import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/sure_colors.dart';

/// Sure design-system text field — a tokenized [TextFormField] wrapper mirroring
/// the web DS form field: a filled `bg-container` input with a hairline border,
/// rounded corners, a `textSubdued` placeholder, a stronger border on focus, and
/// the destructive token for errors.
///
/// The chrome comes from the `inputDecorationTheme` of `SureTheme`, so the field
/// matches the selects and date fields it shares a form with.
///
/// ```dart
/// SureTextField(
///   controller: _email,
///   label: 'Email',
///   hint: 'you@example.com',
///   keyboardType: TextInputType.emailAddress,
///   prefixIcon: const Icon(Icons.mail_outline),
///   validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
/// )
/// ```
class SureTextField extends StatelessWidget {
  const SureTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.helperText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
    this.onTap,
    this.focusNode,
    this.autovalidateMode,
  });

  final TextEditingController? controller;

  /// Optional label, floating like that of every other field.
  final String? label;

  /// Placeholder text shown when empty (rendered in `textSubdued`).
  final String? hint;

  /// Optional helper text below the field.
  final String? helperText;

  final Widget? prefixIcon;
  final Widget? suffixIcon;

  final bool obscureText;
  final bool enabled;
  final bool readOnly;
  final bool autofocus;

  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;

  final int maxLines;
  final int? minLines;
  final int? maxLength;

  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final AutovalidateMode? autovalidateMode;

  @override
  Widget build(BuildContext context) {
    // An obscured field is single-line by definition; otherwise grow maxLines to
    // cover minLines so a caller passing only minLines can't trip Flutter's
    // `minLines <= maxLines` assert.
    final resolvedMinLines = obscureText ? null : minLines;
    final resolvedMaxLines = obscureText
        ? 1
        : (minLines != null && minLines! > maxLines ? minLines : maxLines);

    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      readOnly: readOnly,
      autofocus: autofocus,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      inputFormatters: inputFormatters,
      maxLines: resolvedMaxLines,
      minLines: resolvedMinLines,
      maxLength: maxLength,
      validator: validator,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      onTap: onTap,
      autovalidateMode: autovalidateMode,
      cursorColor: SureColors.of(context).palette.textPrimary,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helperText,
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
      ),
    );
  }
}
