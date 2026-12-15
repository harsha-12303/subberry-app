import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const portalGreen = Color(0xFF76B900);
const portalGreenDark = Color(0xFF5A8F00);
const portalOnGreen = Color(0xFF000000);
const portalBackground = Color(0xFFF5F6F8);
const portalSurface = Color(0xFFFFFFFF);
const portalLine = Color(0xFFE0E2E7);
const portalInk = Color(0xFF1E1E1E);
const portalMuted = Color(0xFF666666);
const portalExpiringSoon = Color(0xFFD97706);
const portalAccentTint = Color(0xFFECF5DB);
const portalError = Color(0xFFA62723);

ThemeData portalTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: portalGreen).copyWith(
      primary: portalGreen,
      onPrimary: portalOnGreen,
      primaryContainer: portalAccentTint,
      onPrimaryContainer: portalInk,
      secondary: portalGreenDark,
      onSecondary: portalOnGreen,
      secondaryContainer: portalAccentTint,
      onSecondaryContainer: portalInk,
      tertiary: portalGreenDark,
      onTertiary: portalOnGreen,
      tertiaryContainer: portalAccentTint,
      onTertiaryContainer: portalInk,
      onSurface: portalInk,
      onSurfaceVariant: portalMuted,
      surface: portalSurface,
      surfaceBright: portalSurface,
      surfaceDim: portalBackground,
      surfaceContainerLowest: portalSurface,
      surfaceContainerLow: portalSurface,
      surfaceContainer: portalSurface,
      surfaceContainerHigh: portalBackground,
      surfaceContainerHighest: portalBackground,
      surfaceTint: Colors.transparent,
      outline: portalLine,
      outlineVariant: portalLine,
      inverseSurface: portalInk,
      onInverseSurface: portalSurface,
      inversePrimary: portalGreen,
      error: portalError,
    ),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: portalLine),
  );

  return base.copyWith(
    scaffoldBackgroundColor: portalBackground,
    appBarTheme: const AppBarThemeData(
      backgroundColor: portalBackground,
      foregroundColor: portalInk,
      iconTheme: IconThemeData(color: portalGreenDark),
      actionsIconTheme: IconThemeData(color: portalGreenDark),
      systemOverlayStyle: SystemUiOverlayStyle.dark,
    ),
    cardTheme: const CardThemeData(
      color: portalSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: portalLine),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: portalSurface,
      indicatorColor: portalAccentTint,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? portalGreenDark
              : portalMuted,
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(iconColor: portalGreenDark),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: portalGreenDark,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: portalGreenDark,
      selectionColor: portalAccentTint,
      selectionHandleColor: portalGreenDark,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: portalInk,
      displayColor: portalInk,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: portalSurface,
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: portalGreenDark, width: 2),
      ),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.error)
              ? portalError
              : portalGreenDark,
        ),
      ),
      prefixIconColor: portalGreenDark,
      suffixIconColor: portalGreenDark,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: portalGreenDark,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: portalGreenDark),
    ),
  );
}

class PortalScaffold extends StatelessWidget {
  const PortalScaffold({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _PortalBrand(),
                  const SizedBox(height: 24),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PortalBrand extends StatelessWidget {
  const _PortalBrand();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: portalInk,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.space_dashboard_rounded,
            color: portalGreen,
            size: 21,
          ),
        ),
        const SizedBox(width: 12),
        const Flexible(
          child: Text(
            'Subberry',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -.35,
            ),
          ),
        ),
      ],
    );
  }
}

class PortalNotice extends StatelessWidget {
  const PortalNotice(this.message, {super.key, this.isError = true});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fg = isError ? colors.onErrorContainer : colors.onPrimaryContainer;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isError ? colors.errorContainer : colors.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.check_circle_outline,
              color: fg,
              size: 19,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(message, style: TextStyle(color: fg)),
            ),
          ],
        ),
      ),
    );
  }
}

String? validateName(String? value, String label) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return 'Enter your ${label.toLowerCase()}.';
  if (name.runes.length > 80) return 'Use 80 characters or fewer.';
  return null;
}

String? validateEmail(String? value) {
  final email = value?.trim() ?? '';
  return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)
      ? null
      : 'Enter a valid email address.';
}

class PortalButton extends StatelessWidget {
  const PortalButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: 'Working',
              ),
            )
          : Text(label),
    );
  }
}
