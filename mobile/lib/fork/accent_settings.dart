import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/theme_provider.dart';
import '../theme/sure_spacing.dart';
import 'app_accent.dart';
import 'strings/appearance_strings.dart';

/// Chooses between the phone's colors, where it offers them, and an own accent.
class AccentSettings extends StatelessWidget {
  const AccentSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = AppearanceStrings.of(context);
    final themeProvider = context.watch<ThemeProvider>();

    return Column(
      children: [
        if (themeProvider.supportsSystemColors)
          SwitchListTile(
            secondary: const Icon(Icons.wallpaper),
            title: Text(strings.useSystemColors),
            subtitle: Text(strings.useSystemColorsHint),
            value: themeProvider.usesSystemColors,
            onChanged: themeProvider.setUsesSystemColors,
          ),
        if (!themeProvider.usesSystemColors)
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: Text(strings.accentColor),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: SureSpacing.md),
              child: Wrap(
                children: [
                  for (final accent in AppAccent.values)
                    _AccentButton(
                      accent: accent,
                      name: strings.accentName(accent),
                      isSelected: accent == themeProvider.accent,
                      onChosen: () => themeProvider.setAccent(accent),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _AccentButton extends StatelessWidget {
  final AppAccent accent;
  final String name;
  final bool isSelected;
  final VoidCallback onChosen;

  const _AccentButton({
    required this.accent,
    required this.name,
    required this.isSelected,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeData.estimateBrightnessForColor(accent.color) == Brightness.dark;
    return MergeSemantics(
      child: Semantics(
        selected: isSelected,
        inMutuallyExclusiveGroup: true,
        child: IconButton(
          tooltip: name,
          onPressed: onChosen,
          style: IconButton.styleFrom(
            backgroundColor: accent.color,
            foregroundColor: isDark ? Colors.white : Colors.black,
          ),
          icon: Icon(isSelected ? Icons.check : null),
        ),
      ),
    );
  }
}
