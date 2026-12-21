import 'package:customer_business_portal/customer/customer_view_model.dart';
import 'package:customer_business_portal/customer/data/customer_experience_repository.dart';
import 'package:customer_business_portal/customer/models/customer_membership.dart';
import 'package:customer_business_portal/customer/screens/customer_subscriptions_wallet.dart';
import 'package:customer_business_portal/customer/screens/customer_wallet_card.dart';
import 'package:customer_business_portal/customer/screens/customer_tier_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements CustomerExperienceRepository {
  @override
  bool get testMode => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Preferences implements WalletPreferenceStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

CustomerMembership _membership(
  String id,
  String name,
  int savings,
  int discount,
  DateTime expiry, {
  String tier = 'bronze',
}) => CustomerMembership.fromMap(id, {
  'businessId': id,
  'businessName': name,
  'status': 'active',
  'currentTier': tier,
  'currentDiscount': discount,
  'totalSavingsPaise': savings,
  'expiryDate': expiry.millisecondsSinceEpoch,
  'plan': {'name': 'Membership', 'startingDiscount': 5, 'maximumDiscount': 20},
});

void main() {
  testWidgets('wallet search filters by status and keeps saved favorites', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime(2026, 1, 1);
    final model =
        CustomerViewModel(
            uid: 'customer',
            repository: _Repository(),
            clock: () => now,
          )
          ..loadingMemberships = false
          ..memberships = [
            _membership(
              'one',
              'Alpha',
              100,
              5,
              now.add(const Duration(days: 5)),
            ),
            _membership(
              'two',
              'Beta',
              500,
              15,
              now.add(const Duration(days: 20)),
            ),
            _membership(
              'old',
              'Old Shop',
              200,
              10,
              now.subtract(const Duration(days: 1)),
            ),
          ];
    addTearDown(model.dispose);
    final preferences = _Preferences()
      ..values['membership_wallet_v1_customer'] =
          '{"view":"list","favorites":["two"]}';
    Widget screen() => MaterialApp(
      home: Scaffold(
        body: CustomerSubscriptionsScreen(
          model: model,
          onExplore: () {},
          preferenceStore: preferences,
        ),
      ),
    );
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.byType(CustomerWalletCard), findsNWidgets(3));
    expect(
      tester.getTopLeft(find.text('Beta')).dy,
      lessThan(tester.getTopLeft(find.text('Alpha')).dy),
    );
    expect(find.byTooltip('List view'), findsNothing);
    expect(find.byTooltip('Wallet view'), findsNothing);
    expect(find.byTooltip('Sort memberships'), findsNothing);
    expect(find.byTooltip('Remove favorite').hitTestable(), findsOneWidget);

    Future<void> filter(String label, {String? selected}) async {
      final field = find.byType(TextField);
      await tester.tap(
        find.descendant(
          of: field,
          matching: find.byTooltip(
            selected == null
                ? 'Filter memberships'
                : 'Filter memberships: $selected',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final items = find.byWidgetPredicate(
        (widget) => widget is CheckedPopupMenuItem,
      );
      expect(items, findsNWidgets(2));
      final item = find.descendant(of: items, matching: find.text(label));
      await tester.tapAt(tester.getCenter(item));
      await tester.pumpAndSettle();
    }

    await filter('Expired');
    expect(find.text('Old Shop'), findsOneWidget);
    expect(find.byType(CustomerWalletCard), findsOneWidget);

    await filter('Active', selected: 'Expired');
    expect(find.byType(CustomerWalletCard), findsNWidgets(2));
    expect(find.text('Old Shop'), findsNothing);
    await tester.enterText(find.byType(TextField), 'beta');
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    await filter('Expired', selected: 'Active');
    expect(find.text('No matching memberships'), findsOneWidget);
    await filter('Expired', selected: 'Expired');
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove favorite'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.byType(CustomerWalletCard), findsNWidgets(3));
    expect(find.byTooltip('Remove favorite'), findsNothing);
  });

  testWidgets('wallet stacks membership cards in separate rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime(2026, 1, 1);
    final model =
        CustomerViewModel(
            uid: 'customer',
            repository: _Repository(),
            clock: () => now,
          )
          ..loadingMemberships = false
          ..memberships = [
            _membership(
              'one',
              'Alpha',
              100,
              5,
              now.add(const Duration(days: 5)),
            ),
            _membership(
              'two',
              'Beta',
              500,
              15,
              now.add(const Duration(days: 20)),
            ),
          ];
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerSubscriptionsScreen(
            model: model,
            onExplore: () {},
            preferenceStore: _Preferences(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final cards = find.byType(CustomerWalletCard);
    expect(cards, findsNWidgets(2));
    final firstRow = tester.getRect(cards.first);
    final secondRow = tester.getRect(cards.last);
    expect(secondRow.left, firstRow.left);
    expect(secondRow.width, firstRow.width);
    expect(firstRow.height, inInclusiveRange(145, 170));
    expect(secondRow.height, firstRow.height);
    expect(secondRow.top - firstRow.bottom, 20);
    final passportButtons = find.widgetWithText(FilledButton, 'View passport');
    expect(passportButtons, findsNWidgets(2));
    expect(tester.getSize(passportButtons.first).width, firstRow.width - 40);
    expect(find.byType(PageView), findsNothing);
    expect(find.widgetWithText(TextButton, 'Previous'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Next'), findsNothing);

    await tester.enterText(find.byType(TextField), 'alpha');
    await tester.pumpAndSettle();
    expect(cards, findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wallet reflects each stored tier gradient when it changes', (
    tester,
  ) async {
    final now = DateTime(2026, 1, 1);
    final model = CustomerViewModel(
      uid: 'customer',
      repository: _Repository(),
      clock: () => now,
    )..loadingMemberships = false;
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerSubscriptionsScreen(
            model: model,
            onExplore: () {},
            preferenceStore: _Preferences(),
          ),
        ),
      ),
    );
    for (final (tier, index) in [
      ('bronze', 0),
      ('silver', 1),
      ('gold', 2),
      ('platinum', 3),
    ]) {
      model.memberships = [
        _membership(
          'one',
          'Alpha',
          100,
          5,
          now.add(const Duration(days: 5)),
          tier: tier,
        ),
      ];
      model.setArea(tier);
      await tester.pumpAndSettle();
      final card = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: find.byType(CustomerWalletCard),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect(
        (card.decoration! as BoxDecoration).gradient,
        customerTierStyles[index].gradient,
      );
    }
  });
}
