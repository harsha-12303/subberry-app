import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class SubberryPalette {
  static const ivory = Color(0xFFF8F7F4);
  static const navy = Color(0xFF172554);
  static const lavender = Color(0xFFB8A5F5);
  static const lavenderTint = Color(0xFFF3EFFE);
  static const lavenderSoft = Color(0xFFE0D6FB);
  static const muted = Color(0xFF6B7280);
  static const line = Color(0xFFE5E7EB);
}

const _cardRadius = 16.0;
const _controlRadius = 12.0;
const _contentWidth = 680.0;

const _buttonText = TextStyle(
  fontFamily: 'Inter',
  fontSize: 13,
  fontWeight: FontWeight.w700,
);

ThemeData subberryTheme(ThemeData base) => base.copyWith(
  colorScheme: base.colorScheme.copyWith(
    primary: SubberryPalette.navy,
    onPrimary: Colors.white,
    primaryContainer: SubberryPalette.lavenderTint,
    onPrimaryContainer: SubberryPalette.navy,
    secondary: SubberryPalette.navy,
    onSecondary: Colors.white,
    secondaryContainer: SubberryPalette.lavenderTint,
    onSecondaryContainer: SubberryPalette.navy,
    surface: Colors.white,
    surfaceContainerHigh: SubberryPalette.lavenderTint,
    surfaceContainerHighest: SubberryPalette.ivory,
    onSurface: SubberryPalette.navy,
    onSurfaceVariant: SubberryPalette.muted,
    outline: SubberryPalette.line,
    outlineVariant: SubberryPalette.line,
  ),
  scaffoldBackgroundColor: SubberryPalette.ivory,
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    modalBarrierColor: Color(0x52172554),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    constraints: BoxConstraints(maxWidth: _contentWidth),
  ),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: SubberryPalette.navy,
    selectionColor: SubberryPalette.lavenderSoft,
    selectionHandleColor: SubberryPalette.navy,
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(
    color: SubberryPalette.navy,
  ),
  listTileTheme: base.listTileTheme.copyWith(iconColor: SubberryPalette.navy),
  appBarTheme: const AppBarThemeData(
    backgroundColor: SubberryPalette.ivory,
    foregroundColor: SubberryPalette.navy,
    surfaceTintColor: Colors.transparent,
    toolbarHeight: 53,
    centerTitle: false,
    scrolledUnderElevation: 0,
    systemOverlayStyle: SystemUiOverlayStyle.dark,
    iconTheme: IconThemeData(color: SubberryPalette.navy, size: 23),
    titleTextStyle: TextStyle(
      fontFamily: 'Inter',
      color: SubberryPalette.navy,
      fontSize: 17,
      fontWeight: FontWeight.w700,
    ),
  ),
  textTheme: base.textTheme.apply(
    fontFamily: 'Inter',
    bodyColor: SubberryPalette.navy,
    displayColor: SubberryPalette.navy,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(_controlRadius),
      borderSide: const BorderSide(color: SubberryPalette.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(_controlRadius),
      borderSide: const BorderSide(color: SubberryPalette.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(_controlRadius),
      borderSide: const BorderSide(color: SubberryPalette.navy),
    ),
    floatingLabelStyle: WidgetStateTextStyle.resolveWith(
      (states) => TextStyle(
        color: states.contains(WidgetState.error)
            ? base.colorScheme.error
            : SubberryPalette.navy,
      ),
    ),
    prefixIconColor: SubberryPalette.navy,
    hintStyle: const TextStyle(color: SubberryPalette.muted, fontSize: 13),
    contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: SubberryPalette.navy,
      textStyle: _buttonText,
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: SubberryPalette.navy,
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 44),
      textStyle: _buttonText,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_controlRadius),
      ),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: SubberryPalette.navy,
      side: const BorderSide(color: SubberryPalette.line),
      minimumSize: const Size(0, 44),
      textStyle: _buttonText,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_controlRadius),
      ),
    ),
  ),
  dialogTheme: const DialogThemeData(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(_cardRadius)),
    ),
  ),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: SubberryPalette.navy,
    contentTextStyle: TextStyle(color: Colors.white, fontFamily: 'Inter'),
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(_controlRadius)),
    ),
  ),
);
