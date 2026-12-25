import 'package:flutter/material.dart';

import 'app_look.dart';

/// The large title on top of a sheet. The [action] beside it moves below it when
/// there is no room.
class SheetTitle extends StatelessWidget {
  // Larger, a single word can be wider than a small phone
  static const _maxTextScale = 1.34;

  final String title;
  final Widget? action;

  const SheetTitle(this.title, {super.key, this.action});

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            header: true,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: _maxTextScale,
              child: Text(title, style: AppTitles.ofSheet(context, title)),
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }
}
