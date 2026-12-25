import 'package:flutter/material.dart';

import '../fork/accent_scheme.dart';
import '../fork/app_accent.dart';
import '../fork/app_look.dart';
import '../fork/page_transition.dart';
import 'sure_colors.dart';
import 'sure_spacing.dart';
import 'sure_tokens.dart';

class SureTheme {
  const SureTheme._();

  static ThemeData get light => fromAccent(AppAccent.standard.color, Brightness.light);

  static ThemeData get dark => fromAccent(AppAccent.standard.color, Brightness.dark);

  static ThemeData fromAccent(Color accent, Brightness brightness) {
    final colorScheme = schemeFromAccent(accent, brightness);
    final tokens = paletteFromScheme(colorScheme);

    // The fill marks the field, so only a focus or an error draws a border
    FilledFieldBorder fieldBorder(Color color, {double width = 1}) =>
        FilledFieldBorder(borderSide: BorderSide(color: color, width: width));
    final restingBorder = fieldBorder(Colors.transparent);

    // One look for every kind of field: the label rests in the empty field and
    // moves above the text inside it.
    final fieldLabelStyle = WidgetStateTextStyle.resolveWith((states) {
      if (states.contains(WidgetState.error)) return TextStyle(color: tokens.destructive);
      if (states.contains(WidgetState.disabled)) return TextStyle(color: tokens.textSubdued);
      if (states.contains(WidgetState.focused)) return TextStyle(color: tokens.link);
      return TextStyle(color: tokens.textSecondary);
    });

    final base = ThemeData(
      fontFamily: SureTokens.fontSans,
      fontFamilyFallback: SureTokens.fontFallback,
      colorScheme: colorScheme,
      useMaterial3: true,
    );
    final primaryButton = _buttonStyle(
      background: tokens.buttonPrimary,
      pressedBackground: tokens.buttonPrimaryHover,
      foreground: tokens.textInverse,
      onSurface: colorScheme.onSurface,
    );

    return base.copyWith(
      textTheme: AppTitles.strengthen(base.textTheme),
      extensions: <ThemeExtension<dynamic>>[SureColors(tokens)],
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          ...base.pageTransitionsTheme.builders,
          TargetPlatform.android: const RisingPageTransitionsBuilder(),
        },
      ),
      appBarTheme: const AppBarTheme(centerTitle: false),
      cardTheme: CardThemeData(
        color: tokens.container,
        elevation: 0,
        // Cards line up with the page margin of their screen
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.cardBorder),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.controlBorder),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppSurfaces.of(colorScheme).sheet,
      ),
      // Material leaves more room at the end than at the start of a row
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: SureSpacing.xl),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: restingBorder,
        enabledBorder: restingBorder,
        focusedBorder: fieldBorder(tokens.link, width: 2),
        disabledBorder: restingBorder,
        errorBorder: fieldBorder(tokens.destructive),
        focusedErrorBorder: fieldBorder(tokens.destructive, width: 2),
        filled: true,
        fillColor: tokens.surfaceInset,
        // Fills the height of an icon with one line of text, which keeps the text of
        // a field without a label in the middle
        contentPadding: const EdgeInsets.all(SureSpacing.lg),
        labelStyle: fieldLabelStyle,
        floatingLabelStyle: fieldLabelStyle,
        hintStyle: TextStyle(color: tokens.textSubdued),
        helperStyle: TextStyle(color: tokens.textSecondary),
        helperMaxLines: 4,
        prefixIconColor: tokens.textSecondary,
        suffixIconColor: tokens.textSecondary,
        errorStyle: TextStyle(color: tokens.destructive),
        errorMaxLines: 3,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: tokens.buttonPrimary,
        foregroundColor: tokens.textInverse,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.cardBorder),
      ),
      filledButtonTheme: FilledButtonThemeData(style: primaryButton),
      // Fills the width, which the forms rely on. In rows and dialogs use a
      // FilledButton.
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: primaryButton.copyWith(
          minimumSize: const WidgetStatePropertyAll(Size(double.infinity, _buttonHeight)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _buttonStyle(
          background: Colors.transparent,
          pressedBackground: tokens.surfaceHover,
          foreground: tokens.textPrimary,
          onSurface: colorScheme.onSurface,
          border: tokens.borderPrimary,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const RoundedRectangleBorder(borderRadius: AppRadii.controlBorder),
          foregroundBuilder: _withSpinnerColor(tokens.link, whileDisabled: colorScheme.onSurface),
        ),
      ),
    );
  }

  /// That of a large `SureButton`.
  static const _buttonHeight = 48.0;

  /// A Material button in the look of a `SureButton` variant.
  static ButtonStyle _buttonStyle({
    required Color background,
    required Color pressedBackground,
    required Color foreground,
    required Color onSurface,
    Color? border,
  }) {
    Color faded(double opacity) => onSurface.withValues(alpha: opacity);
    final hasFill = background.a > 0;
    final disabledBackground = hasFill ? faded(AppDisabled.fill) : background;
    final foregroundColor = WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.disabled) ? faded(AppDisabled.content) : foreground,
    );
    return ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(64, _buttonHeight)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.md),
      ),
      elevation: const WidgetStatePropertyAll(0),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: AppRadii.controlBorder),
      ),
      side: border == null
          ? null
          : WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                color: states.contains(WidgetState.disabled) ? faded(AppDisabled.fill) : border,
              ),
            ),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return disabledBackground;
        return states.contains(WidgetState.pressed) ? pressedBackground : background;
      }),
      foregroundColor: foregroundColor,
      iconColor: foregroundColor,
      foregroundBuilder: _withSpinnerColor(foreground, whileDisabled: onSurface),
    );
  }

  /// A spinner would else have the color of the fill. It runs while the button is
  /// disabled, so it does not fade.
  static ButtonLayerBuilder _withSpinnerColor(Color color, {required Color whileDisabled}) =>
      (_, states, child) => ProgressIndicatorTheme(
            data: ProgressIndicatorThemeData(
              color: states.contains(WidgetState.disabled) ? whileDisabled : color,
            ),
            child: child ?? const SizedBox.shrink(),
          );
}
