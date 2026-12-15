import 'package:flutter/material.dart';

import 'subberry_theme.dart';

const authCanvas = SubberryPalette.ivory;
const authSurface = Colors.white;
const authInk = SubberryPalette.navy;
const authMuted = SubberryPalette.muted;
const authLine = SubberryPalette.line;
const authIconSize = 20.0;
const _roleLavender = Color(0xFFC9C0F8);
const _roleDescription = Color(0xFF454567);

const authTitleStyle = TextStyle(
  color: authInk,
  fontFamily: 'Inter',
  fontSize: 32,
  fontWeight: FontWeight.w700,
  letterSpacing: -.8,
  height: 1.16,
);

const _controlShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(28)),
);

const _fieldBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(14)),
  borderSide: BorderSide(color: authLine),
);

class AuthPageScaffold extends StatelessWidget {
  const AuthPageScaffold({
    super.key,
    required this.header,
    required this.content,
    this.transitionKey,
  });

  final Widget header;
  final Widget content;
  final Object? transitionKey;

  @override
  Widget build(BuildContext context) {
    final theme = subberryTheme(Theme.of(context));
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: authInk,
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        inputDecorationTheme: const InputDecorationThemeData(
          filled: true,
          fillColor: authSurface,
          isDense: true,
          floatingLabelStyle: TextStyle(color: authInk),
          hintStyle: TextStyle(color: authMuted, fontSize: 14),
          prefixIconColor: authMuted,
          suffixIconColor: authMuted,
          prefixIconConstraints: BoxConstraints(minWidth: 44, minHeight: 48),
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 17),
          border: _fieldBorder,
          enabledBorder: _fieldBorder,
          disabledBorder: _fieldBorder,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
            borderSide: BorderSide(color: authInk, width: 2),
          ),
          errorMaxLines: 3,
        ),
      ),
      child: Scaffold(
        backgroundColor: authCanvas,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, viewport) {
              final inset = viewport.maxWidth < 360 ? 16.0 : 24.0;
              final columnWidth = (viewport.maxWidth - inset * 2).clamp(
                0.0,
                400.0,
              );
              return TweenAnimationBuilder<double>(
                key: ValueKey(transitionKey),
                tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                builder: (context, progress, child) => Opacity(
                  opacity: progress,
                  child: Transform.translate(
                    offset: Offset(0, (1 - progress) * 8),
                    child: child,
                  ),
                ),
                child: CustomScrollView(
                  primary: false,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Center(
                          child: SizedBox(width: columnWidth, child: header),
                        ),
                      ),
                    ),
                    SliverLayoutBuilder(
                      builder: (context, constraints) => SliverToBoxAdapter(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight:
                                (constraints.viewportMainAxisExtent -
                                        constraints.precedingScrollExtent)
                                    .clamp(0.0, double.infinity),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Align(
                              alignment: const Alignment(0, -.45),
                              child: SizedBox(
                                width: columnWidth,
                                child: content,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class AuthFormHeader extends StatelessWidget {
  const AuthFormHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.busy = false,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final bool busy;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (onBack != null) ...[
        IconButton(
          tooltip: 'Back',
          onPressed: busy ? null : onBack,
          style: IconButton.styleFrom(
            alignment: AlignmentDirectional.centerStart,
            minimumSize: const Size.square(48),
            padding: EdgeInsets.zero,
            foregroundColor: authInk,
          ),
          icon: const Icon(Icons.arrow_back_rounded, size: authIconSize),
        ),
        const SizedBox(height: 8),
      ],
      Semantics(header: true, child: Text(title, style: authTitleStyle)),
      if (subtitle case final message?) ...[
        const SizedBox(height: 8),
        Text(
          message,
          style: const TextStyle(color: authMuted, fontSize: 14, height: 1.45),
        ),
      ],
    ],
  );
}

class AuthPrimaryButton extends StatelessWidget {
  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: authInk,
      foregroundColor: authSurface,
      disabledBackgroundColor: authInk.withValues(alpha: .64),
      disabledForegroundColor: authSurface,
      minimumSize: const Size.fromHeight(54),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      textStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      shape: _controlShape,
    ),
    child: busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: 'Working',
            ),
          )
        : Text(label, textAlign: TextAlign.center),
  );
}

ButtonStyle authSecondaryButtonStyle() => OutlinedButton.styleFrom(
  minimumSize: const Size.fromHeight(54),
  foregroundColor: authInk,
  backgroundColor: authSurface,
  side: const BorderSide(color: authLine),
  shape: _controlShape,
);

class AuthRoleButton extends StatelessWidget {
  const AuthRoleButton({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: _roleLavender,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onPressed,
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return authInk.withValues(alpha: .16);
        }
        return authInk.withValues(alpha: .08);
      }),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 44,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: authSurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: authInk, size: 22),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: authInk,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: _roleDescription,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const SizedBox.square(
              dimension: 32,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: authSurface,
                ),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: authIconSize,
                  color: authInk,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
