import 'package:flutter/material.dart';

import 'app_look.dart';

/// The large title on top of a sheet.
class SheetTitle extends StatelessWidget {
  // Larger, a single word can be wider than a small phone
  static const _maxTextScale = 1.34;

  final String title;

  const SheetTitle(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        header: true,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: _maxTextScale,
          child: Text(title, style: AppTitles.ofSheet(context, title)),
        ),
      ),
    );
  }
}
