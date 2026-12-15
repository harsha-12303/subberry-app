import 'package:flutter/material.dart';

import 'accounts.dart';
import 'auth_ui.dart';
import 'subberry_mark.dart';
import 'subberry_theme.dart';

export 'subberry_mark.dart' show SubberryMark;

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, required this.onSelect});

  final ValueChanged<AccountRole> onSelect;

  @override
  Widget build(BuildContext context) => AuthPageScaffold(
    header: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 64,
              height: 64,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SubberryPalette.navy,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const FittedBox(
                child: SubberryMark(
                  lightColor: SubberryPalette.lavender,
                  darkColor: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: const Text(
              'Welcome to Subberry',
              textAlign: TextAlign.center,
              style: authTitleStyle,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Shop. Return. Get rewarded.',
            textAlign: TextAlign.center,
            style: TextStyle(color: authMuted, fontSize: 16, height: 1.4),
          ),
        ],
      ),
    ),
    content: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AuthRoleButton(
              title: "I'm a customer",
              subtitle: 'Discover local shops and earn rewards.',
              icon: Icons.person_outline_rounded,
              onPressed: () => onSelect(AccountRole.customer),
            ),
            const SizedBox(height: 12),
            AuthRoleButton(
              title: "I'm a business",
              subtitle: 'Manage memberships and reward loyal customers.',
              icon: Icons.storefront_outlined,
              onPressed: () => onSelect(AccountRole.business),
            ),
          ],
        ),
      ),
    ),
  );
}
