import 'package:customer_business_portal/customer/models/customer_membership.dart';
import 'package:customer_business_portal/customer/screens/customer_wallet_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('older tier memberships at their starting level display Bronze', () {
    final base = {
      'plan': {
        'startingDiscount': 5,
        'tierVisits': {'silver': 5, 'gold': 5, 'platinum': 10},
      },
      'currentDiscount': 5,
      'completedVisits': 0,
    };
    expect(CustomerMembership.fromMap('old', base).tierIndex, 0);
    expect(
      CustomerMembership.fromMap('unknown', {
        ...base,
        'completedVisits': 2,
      }).tierIndex,
      isNull,
    );
    expect(
      CustomerMembership.fromMap('saved', {
        ...base,
        'currentTier': 'gold',
      }).tierIndex,
      2,
    );
  });

  testWidgets('wallet card follows the stored membership tier', (tester) async {
    final now = DateTime(2026, 1, 1);
    Future<void> showTier(String tier) async {
      final membership = CustomerMembership.fromMap('member', {
        'businessName': 'Shop',
        'status': 'active',
        'expiryDate': now.add(const Duration(days: 30)).millisecondsSinceEpoch,
        'currentTier': tier,
        'currentDiscount': 10,
        'plan': <String, dynamic>{'name': 'Annual rewards'},
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 215,
              child: CustomerWalletCard(membership: membership, now: now),
            ),
          ),
        ),
      );
    }

    for (final (tier, label, colors) in [
      ('bronze', 'Bronze level', [0xFFF5E5D5, 0xFFE9C5A5, 0xFFD9AA82]),
      ('silver', 'Silver level', [0xFFF4F6F8, 0xFFE1E6EC, 0xFFC5CED8]),
      ('gold', 'Gold level', [0xFFFFF6DA, 0xFFF5E4AC, 0xFFE6CB7C]),
      ('platinum', 'Platinum level', [0xFFF0F1FA, 0xFFDDE2F0, 0xFFC1CBE0]),
    ]) {
      await showTier(tier);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text('Shop'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Valid until'), findsOneWidget);
      final card = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: find.byType(CustomerWalletCard),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      final decoration = card.decoration! as BoxDecoration;
      expect(decoration.gradient?.colors, colors.map(Color.new).toList());
    }
  });

  testWidgets('wallet card derives the tier and discount from reward totals', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 1, 31);
    final membership = CustomerMembership.fromMap('reward-member', {
      'businessName': 'Shop',
      'status': 'active',
      'subscriptionDate': now.millisecondsSinceEpoch,
      'expiryDate': DateTime.utc(2027, 1, 31).millisecondsSinceEpoch,
      'totalSpendingPaise': 1000000,
      'loyaltyLevel': 1,
      'lastLoyaltyVisitMonth': 0,
      'plan': {
        'name': 'Annual rewards',
        'minimumBillPaise': 50000,
        'rewardTerms': {
          'version': 1,
          'totalValueWeight': 60,
          'annualSpendingTargetPaise': 6000000,
        },
      },
    });
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 290,
              child: CustomerWalletCard(
                membership: membership,
                now: now,
                onTap: () => opened = true,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Bronze level'), findsOneWidget);
    expect(find.text('2.67%'), findsOneWidget);
    expect(find.text('Valid until'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'View passport');
    await tester.tap(button);
    expect(opened, isTrue);
  });
}
