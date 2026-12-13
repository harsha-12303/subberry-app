import 'package:flutter/material.dart';

abstract final class SubberryColors {
  static const accent = Color(0xFFB8A5F5);
  static const action = Color(0xFF172554);
  static const selection = Color(0xFFEFEBFD);
  static const selectionBorder = Color(0xFFDDD4F7);
  static const canvas = Color(0xFFF8F7F4);
  static const paper = Colors.white;
  static const surface = Color(0xFFF4F4F4);
  static const plan = Color(0xFFF9F7F9);
  static const ink = action;
  static const muted = Color(0xFF666666);
  static const line = Color(0xFFEEEEEE);
  static const controlBorder = Color(0xFFDDDDDD);
  static const success = Color(0xFF1F6E43);
  static const successSurface = Color(0xFFE6F4EC);
  static const error = Color(0xFFC53030);
  static const errorSurface = Color(0xFFFDE8E8);
  static const expiringSoon = Color(0xFFFEF3C7);
}

abstract final class SubberryStyles {
  static const pageInset = 20.0;
  static const cardRadius = 20.0;
  static const controlRadius = 12.0;
  static const contentWidth = 640.0;
  static const cardBorder = BorderRadius.all(Radius.circular(cardRadius));
  static const cardShape = RoundedRectangleBorder(
    borderRadius: cardBorder,
    side: BorderSide(color: SubberryColors.line),
  );
  static const card = BoxDecoration(
    color: SubberryColors.paper,
    borderRadius: cardBorder,
    border: Border.fromBorderSide(BorderSide(color: SubberryColors.line)),
    boxShadow: [
      BoxShadow(color: Color(0x0A172554), blurRadius: 10, offset: Offset(0, 2)),
    ],
  );
  static const bottomBar = BoxDecoration(
    color: SubberryColors.paper,
    border: Border(top: BorderSide(color: SubberryColors.line)),
  );
}

ThemeData businessTheme(ThemeData base) {
  const ink = SubberryColors.ink;
  const muted = SubberryColors.muted;
  const fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(
      Radius.circular(SubberryStyles.controlRadius),
    ),
    borderSide: BorderSide(color: SubberryColors.controlBorder),
  );
  const buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(
      Radius.circular(SubberryStyles.controlRadius),
    ),
  );
  final colors = ColorScheme.fromSeed(seedColor: SubberryColors.accent)
      .copyWith(
        primary: SubberryColors.accent,
        onPrimary: ink,
        primaryContainer: SubberryColors.selection,
        onPrimaryContainer: ink,
        secondary: ink,
        onSecondary: Colors.white,
        secondaryContainer: SubberryColors.selection,
        onSecondaryContainer: ink,
        surface: SubberryColors.paper,
        surfaceContainerLow: SubberryColors.paper,
        surfaceContainerHighest: SubberryColors.surface,
        onSurface: ink,
        onSurfaceVariant: muted,
        outline: SubberryColors.controlBorder,
        outlineVariant: SubberryColors.line,
        surfaceTint: Colors.transparent,
        error: SubberryColors.error,
        errorContainer: SubberryColors.errorSurface,
        onErrorContainer: const Color(0xFF8F2222),
        inverseSurface: ink,
        onInverseSurface: Colors.white,
        inversePrimary: SubberryColors.accent,
      );
  final text = base.textTheme.apply(
    fontFamily: 'Inter',
    bodyColor: ink,
    displayColor: ink,
  );
  return base.copyWith(
    colorScheme: colors,
    scaffoldBackgroundColor: SubberryColors.canvas,
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 26,
        height: 1.2,
        letterSpacing: -.6,
        fontWeight: FontWeight.w700,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: SubberryColors.canvas,
      foregroundColor: ink,
      iconTheme: const IconThemeData(color: ink),
      actionsIconTheme: const IconThemeData(color: ink),
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    cardTheme: const CardThemeData(
      color: SubberryColors.paper,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: SubberryStyles.cardShape,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: SubberryColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: BoxConstraints(maxWidth: SubberryStyles.contentWidth),
    ),
    listTileTheme: base.listTileTheme.copyWith(iconColor: ink, textColor: ink),
    dividerColor: SubberryColors.line,
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: ink),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: ink,
      selectionColor: SubberryColors.selection,
      selectionHandleColor: ink,
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: SubberryColors.paper,
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: ink),
      ),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.error) ? colors.error : ink,
        ),
      ),
      prefixIconColor: muted,
      suffixIconColor: ink,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 46),
        shape: buttonShape,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 46),
        foregroundColor: ink,
        side: const BorderSide(color: SubberryColors.controlBorder),
        shape: buttonShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

MaterialPageRoute<T> businessPageRoute<T>(WidgetBuilder builder) =>
    MaterialPageRoute<T>(
      builder: (context) => Theme(
        data: businessTheme(Theme.of(context)),
        child: Builder(builder: builder),
      ),
    );
