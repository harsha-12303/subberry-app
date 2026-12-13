import 'package:flutter/material.dart';

import 'accounts.dart';
import 'auth_ui.dart';
import 'subberry_theme.dart';

export 'subberry_mark.dart' show SubberryMark;

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, required this.onSelect});

  final ValueChanged<AccountRole> onSelect;

  @override
  Widget build(BuildContext context) => AuthPageScaffold(
    maxWidth: 440,
    header: const AuthBrandBanner(),
    content: AuthCard(
      padding: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Welcome to Subberry',
            textAlign: TextAlign.center,
            style: authTitleStyle,
          ),
          const SizedBox(height: 6),
          const Text(
            'Choose how you want to continue.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: SubberryPalette.muted,
              fontSize: 14,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          AuthSecondaryButton(
            title: 'Customer Login',
            subtitle: 'Discover businesses, memberships and rewards.',
            actionLabel: 'Continue as Customer',
            icon: Icons.person_outline_rounded,
            onPressed: () => onSelect(AccountRole.customer),
          ),
          const SizedBox(height: 12),
          AuthSecondaryButton(
            title: 'Business Login',
            subtitle: 'Manage your business, customers, subscriptions and loyalty programs.',
            actionLabel: 'Continue as Business',
            icon: Icons.storefront_outlined,
            onPressed: () => onSelect(AccountRole.business),
          ),
        ],
      ),
    ),
  );
}
