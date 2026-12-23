import 'package:flutter/material.dart';

import 'sure_colors.dart';
import 'sure_spacing.dart';
import 'sure_tokens.dart';
import 'sure_typography.dart';

class SureTheme {
  const SureTheme._();

  static ThemeData get light => _build(SureTokens.light, Brightness.light);

  static ThemeData get dark => _build(SureTokens.dark, Brightness.dark);

  static ThemeData _build(SureTokenPalette tokens, Brightness brightness) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: tokens.link,
      onPrimary: tokens.textInverse,
      // The container roles were unset, so on screens not yet redesigned with
      // SureColors (e.g. Chats) Material defaulted them to a blue that read as
      // off-brand on FAB/badge/avatar surfaces. Pin them to a neutral Sure
      // surface with primary text on top. `primary`/`secondary` stay link/info so
      // existing link/accent callers are unchanged; the prominent neutral primary
      // action color is applied to FABs via floatingActionButtonTheme below.
      primaryContainer: tokens.surfaceInset,
      onPrimaryContainer: tokens.textPrimary,
      secondary: tokens.info,
      onSecondary: tokens.textInverse,
      secondaryContainer: tokens.surfaceInset,
      onSecondaryContainer: tokens.textPrimary,
      error: tokens.destructive,
      onError: tokens.textInverse,
      errorContainer: tokens.destructiveSubtle,
      onErrorContainer: tokens.textPrimary,
      surface: tokens.surface,
      onSurface: tokens.textPrimary,
      surfaceContainerHighest: tokens.surfaceInset,
      outline: tokens.borderSecondary,
      outlineVariant: tokens.borderSubdued,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SureTokens.radiusLg),
      borderSide: BorderSide(color: tokens.borderSecondary),
    );

    // One look for every kind of field: the label rests in the empty field and
    // moves onto the border, in the muted text of the web's field labels.
    final fieldLabelStyle = WidgetStateTextStyle.resolveWith((states) {
      if (states.contains(WidgetState.error)) return TextStyle(color: tokens.destructive);
      if (states.contains(WidgetState.disabled)) return TextStyle(color: tokens.textSubdued);
      if (states.contains(WidgetState.focused)) return TextStyle(color: tokens.link);
      return TextStyle(color: tokens.textSecondary);
    });
    OutlineInputBorder fieldBorder(Color color, {double width = 1}) =>
        inputBorder.copyWith(borderSide: BorderSide(color: color, width: width));

    final base = ThemeData(
      fontFamily: SureTokens.fontSans,
      fontFamilyFallback: SureTokens.fontFallback,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.surface,
      useMaterial3: true,
      extensions: <ThemeExtension<dynamic>>[SureColors(tokens)],
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        backgroundColor: tokens.surface,
        foregroundColor: tokens.textPrimary,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: tokens.container,
        surfaceTintColor: Colors.transparent,
        shadowColor: tokens.shadow,
        elevation: 2,
        // Cards line up with the page margin of their screen
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SureTokens.radiusLg),
        ),
      ),
      // Material leaves more room at the end than at the start of a row
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: SureSpacing.xl),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: fieldBorder(tokens.borderPrimary, width: 1.5),
        disabledBorder: fieldBorder(tokens.borderSubdued),
        errorBorder: fieldBorder(tokens.destructive),
        focusedErrorBorder: fieldBorder(tokens.destructive, width: 1.5),
        filled: true,
        fillColor: tokens.container,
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
      // The FAB is Sure's primary action surface — use the neutral brand primary
      // (near-black in light, white in dark) so it reads as the prominent action
      // instead of the subtle primaryContainer the Material 3 default would use.
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: tokens.buttonPrimary,
        foregroundColor: tokens.textInverse,
        shape: const RoundedRectangleBorder(borderRadius: _radius),
      ),
    );

    return _withControls(base, tokens).copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: tokens.textPrimary,
        displayColor: tokens.textPrimary,
      ),
      primaryTextTheme: base.primaryTextTheme.apply(
        bodyColor: tokens.textPrimary,
        displayColor: tokens.textPrimary,
      ),
    );
  }

  static const _radius = BorderRadius.all(Radius.circular(SureTokens.radiusLg));

  /// That of a large `SureButton`.
  static const _buttonHeight = 48.0;

  /// A Material button in the look of a `SureButton` variant.
  static ButtonStyle _buttonStyle({
    required Color background,
    required Color pressedBackground,
    required Color foreground,
    Color? border,
  }) {
    Color halvedWhenDisabled(Set<WidgetState> states, Color color) =>
        states.contains(WidgetState.disabled) ? color.withValues(alpha: color.a / 2) : color;

    final hasFill = background.a > 0;
    // On a fill that is half transparent itself, half transparent text is hard to read
    final foregroundColor = WidgetStateProperty.resolveWith(
      (states) => hasFill ? foreground : halvedWhenDisabled(states, foreground),
    );
    return ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(64, _buttonHeight)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.md),
      ),
      elevation: const WidgetStatePropertyAll(0),
      shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: _radius)),
      side: border == null
          ? null
          : WidgetStateProperty.resolveWith(
              (states) => BorderSide(color: halvedWhenDisabled(states, border)),
            ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.pressed)
            ? pressedBackground
            : halvedWhenDisabled(states, background),
      ),
      foregroundColor: foregroundColor,
      iconColor: foregroundColor,
      // A spinner in the button would else be link blue on its fill
      foregroundBuilder: (_, __, child) => ProgressIndicatorTheme(
        data: ProgressIndicatorThemeData(color: foreground),
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }

  /// Material's own controls in the look of Sure's components.
  static ThemeData _withControls(ThemeData base, SureTokenPalette tokens) {
    final isLight = base.brightness == Brightness.light;
    const shape = RoundedRectangleBorder(borderRadius: _radius);
    final primaryButton = _buttonStyle(
      background: tokens.buttonPrimary,
      pressedBackground: tokens.buttonPrimaryHover,
      foreground: tokens.textInverse,
    );

    WidgetStateProperty<Color> whenSelected(Color selected, Color otherwise) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? selected : otherwise,
        );

    return base.copyWith(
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
          border: tokens.borderSecondary,
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: shape)),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: whenSelected(
            isLight ? tokens.container : tokens.containerInsetHover,
            tokens.surfaceInset,
          ),
          foregroundColor: whenSelected(tokens.textPrimary, tokens.textSecondary),
          iconColor: whenSelected(tokens.textPrimary, tokens.textSecondary),
          side: WidgetStatePropertyAll(BorderSide(color: tokens.borderSecondary)),
          shape: const WidgetStatePropertyAll(shape),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: WidgetStateBorderSide.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? const BorderSide(color: Colors.transparent)
              : BorderSide(color: tokens.borderSecondary),
        ),
        color: whenSelected(tokens.buttonPrimary, Colors.transparent),
        labelStyle: base.textTheme.labelLarge?.copyWith(
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? tokens.textInverse
                : tokens.textSecondary,
          ),
        ),
        checkmarkColor: tokens.textInverse,
        deleteIconColor: tokens.textSecondary,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) {
          final track = states.contains(WidgetState.selected)
              ? tokens.success
              : _toggleTrack(isLight: isLight);
          return states.contains(WidgetState.disabled) ? track.withValues(alpha: 0.7) : track;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: whenSelected(tokens.buttonPrimary, Colors.transparent),
        checkColor: WidgetStatePropertyAll(tokens.textInverse),
        side: BorderSide(color: tokens.textSubdued, width: 1.5),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.container,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        titleTextStyle: base.textTheme.titleMedium?.copyWith(
          color: tokens.textPrimary,
          fontSize: SureTypography.lg,
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: tokens.container,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: tokens.container,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
    );
  }

  /// `toggle-track` of the web's tokens, which the generated palette leaves out.
  static Color _toggleTrack({required bool isLight}) =>
      isLight ? const Color(0xFFCFCFCF) : const Color(0xFF363636);
}
