import 'package:flutter/material.dart';

import 'text_width.dart';

extension ErrorMessages on ScaffoldMessengerState {
  // Beside a wider action the text would have too little room
  static const _maxActionShare = 1 / 3;

  /// Says what went wrong. For everything else show a plain [SnackBar], which takes its
  /// look from the theme.
  void showError(
    String message, {
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 4),
  }) {
    final colors = Theme.of(context).colorScheme;
    showSnackBar(
      SnackBar(
        content: Text(message, style: TextStyle(color: colors.onErrorContainer)),
        backgroundColor: colors.errorContainer,
        action: action == null
            ? null
            : SnackBarAction(
                label: action.label,
                onPressed: action.onPressed,
                textColor: colors.onErrorContainer,
              ),
        actionOverflowThreshold: action != null && _isWide(action) ? 0 : null,
        duration: duration,
      ),
    );
  }

  // The snack bar itself measures without the text size of the phone
  bool _isWide(SnackBarAction action) {
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final labelWidth = widthOnOneLine(context, action.label, labelStyle);
    return labelWidth > MediaQuery.sizeOf(context).width * _maxActionShare;
  }
}
