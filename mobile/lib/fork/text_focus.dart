import 'package:flutter/widgets.dart';

/// Takes the focus from a text field once something opens on top of its page.
/// The page would otherwise hand it back on return, and the keyboard would open
/// by itself.
class TextFocusRelease extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final focused = FocusManager.instance.primaryFocus;
    final isTextField = focused?.context?.findAncestorStateOfType<EditableTextState>() != null;
    if (isTextField) focused?.unfocus();
  }
}
