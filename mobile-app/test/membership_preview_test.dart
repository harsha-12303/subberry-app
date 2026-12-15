import 'package:customer_business_portal/business/models/business_management.dart';
import 'package:customer_business_portal/business/screens/business_subscriptions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('membership preview shows calculated tier thresholds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final plan = BusinessMembershipPlan.fromFirestore(
      id: 'plan',
      data: {
        'name': 'Membership',
        'enabled': true,
        'planType': 'purchaseMembership',
        'basePricePaise': 0,
        'validity': {'value': 1, 'unit': 'years'},
        'minimumBillPaise': 1000,
        'startingDiscountPercent': 5,
        'maximumDiscountPercent': 20,
        'inactivityPeriodDays': 30,
        'tierVisits': {'silver': 5, 'gold': 5, 'platinum': 10},
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMembershipPlanPreview(
                context,
                plan,
                business: {'name': 'Star'},
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Bronze'), findsOneWidget);
    expect(find.text('Star'), findsOneWidget);
    expect(find.text('₹10'), findsOneWidget);
    expect(tester.getBottomRight(find.text('₹10')).dx, closeTo(370, 1));
    expect(find.text('Silver'), findsOneWidget);
    expect(find.text('Gold'), findsOneWidget);
    expect(find.text('Platinum'), findsOneWidget);
    expect(find.text('After 5 visits'), findsOneWidget);
    expect(find.text('After 10 visits'), findsOneWidget);
    expect(find.text('After 20 visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
