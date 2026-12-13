import 'package:flutter/material.dart';

import 'subberry_mark.dart';
import 'subberry_theme.dart';

const authTitleStyle = TextStyle(
  color: SubberryPalette.navy,
  fontSize: 25,
  fontWeight: FontWeight.w700,
  letterSpacing: -.55,
  height: 1.2,
);

class AuthPageScaffold extends StatelessWidget {
  const AuthPageScaffold({
    super.key,
    required this.header,
    required this.content,
    this.maxWidth = 460,
  });

  final Widget header;
  final Widget content;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Theme(
    data: subberryTheme(Theme.of(context)),
    child: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [header, const SizedBox(height: 20), content],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class AuthBrandBanner extends StatelessWidget {
  const AuthBrandBanner({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 52),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 32,
                    height: 32,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: SubberryPalette.navy,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const FittedBox(
                      child: SubberryMark(
                        lightColor: SubberryPalette.lavender,
                        darkColor: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                const Text(
                  'subberry',
                  semanticsLabel: 'Subberry',
                  style: TextStyle(
                    color: SubberryPalette.navy,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.45,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (onBack != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: SubberryPalette.navy,
                side: const BorderSide(color: SubberryPalette.line),
              ),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
      ],
    ),
  );
}

class AuthCard extends StatelessWidget {
  const AuthCard({super.key, required this.child, this.padding = 22});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: SubberryPalette.line),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D172554),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: child,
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
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: SubberryPalette.lavender,
        foregroundColor: SubberryPalette.navy,
        disabledBackgroundColor: SubberryPalette.lavenderSoft,
        disabledForegroundColor: SubberryPalette.navy,
        minimumSize: const Size(0, 48),
      ),
      child: busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: 'Working',
              ),
            )
          : Text(label),
    ),
  );
}

class AuthSecondaryButton extends StatelessWidget {
  const AuthSecondaryButton({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onPressed,
    this.actionLabel,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onPressed;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: SubberryPalette.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: SubberryPalette.lavenderTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: SubberryPalette.navy, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: SubberryPalette.navy,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: SubberryPalette.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  if (actionLabel case final action?) ...[
                    const SizedBox(height: 6),
                    Text(
                      action,
                      style: const TextStyle(
                        color: SubberryPalette.navy,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              color: SubberryPalette.navy,
            ),
          ],
        ),
      ),
    ),
  );
}
