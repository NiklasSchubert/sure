import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';

/// Shows what it holds while amounts are hidden only to someone typing in it.
class TransferAmountField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? currency;
  final String? hint;
  final String? error;

  const TransferAmountField({
    super.key,
    required this.controller,
    required this.label,
    required this.currency,
    this.hint,
    this.error,
  });

  @override
  State<TransferAmountField> createState() => _TransferAmountFieldState();
}

class _TransferAmountFieldState extends State<TransferAmountField> {
  late final FocusNode _focus = FocusNode()..addListener(_onFocusChanged);

  void _onFocusChanged() => setState(() {});

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hidesAmount = context.watch<PrivacyProvider>().hidden && !_focus.hasFocus;
    return TextField(
      controller: widget.controller,
      focusNode: _focus,
      obscureText: hidesAmount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: widget.label,
        suffixText: widget.currency,
        helperText: widget.hint,
        helperMaxLines: 4,
        errorText: widget.error,
        errorMaxLines: 3,
      ),
    );
  }
}
