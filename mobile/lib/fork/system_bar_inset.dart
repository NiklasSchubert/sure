import 'package:flutter/widgets.dart';

/// What a list leaves free below its last entry for a floating button: the
/// button, its margin and a gap.
const floatingButtonClearance = 88.0;

extension SystemBarInset on EdgeInsets {
  /// For the `padding` of a scroll view, which replaces the inset it would keep
  /// by itself. The content still scrolls behind the system's navigation bar,
  /// but its end can be scrolled clear of it. Adds nothing where a bottom bar or
  /// the open keyboard already covers the inset.
  EdgeInsets aboveSystemBar(BuildContext context) =>
      copyWith(bottom: bottom + MediaQuery.paddingOf(context).bottom);
}
