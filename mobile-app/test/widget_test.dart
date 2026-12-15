import 'dart:async';
import 'dart:typed_data';

import 'package:customer_business_portal/access_page.dart';
import 'package:customer_business_portal/auth_ui.dart';
import 'package:customer_business_portal/business/design/business_registration_theme.dart';
import 'package:customer_business_portal/business/models/business_access.dart';
import 'package:customer_business_portal/business/models/business_kyc.dart';
import 'package:customer_business_portal/business/models/business_management.dart';
import 'package:customer_business_portal/business/screens/business_customers_screen.dart';
import 'package:customer_business_portal/business/screens/business_module_components.dart';
import 'package:customer_business_portal/business/screens/business_dashboard_screen.dart';
import 'package:customer_business_portal/business/screens/business_onboarding_screen.dart';
import 'package:customer_business_portal/business/screens/business_profile_editor.dart';
import 'package:customer_business_portal/business/screens/business_subscriptions_screen.dart';
import 'package:customer_business_portal/business/screens/business_workspace_card.dart';
import 'package:customer_business_portal/business/services/business_applications.dart';
import 'package:customer_business_portal/business/services/firestore_repository.dart';
import 'package:customer_business_portal/business/services/business_reporting_clock.dart';
import 'package:customer_business_portal/portal_theme.dart';
import 'package:customer_business_portal/subberry_mark.dart';
import 'package:customer_business_portal/subberry_theme.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';

Future<void> tapLabel(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> tapBusinessTab(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('subberry-tab-$id')));
  await tester.pumpAndSettle();
}

Future<void> tapRegistrationStep(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('registration-step-$id')));
  await tester.pumpAndSettle();
}

class _DashboardRecords implements FirestoreRepository {
  _DashboardRecords({
    this.transactions,
    this.businessRecords,
    this.customers,
    this.loyaltyMembers,
    this.membershipRecords = const [],
    this.customerRecords = const [],
    this.loyaltyRecords = const [],
  });

  final Stream<List<FirestoreDocument>>? transactions;
  final Stream<FirestoreDocument?>? businessRecords;
  final Stream<List<FirestoreDocument>>? customers;
  final Stream<List<FirestoreDocument>>? loyaltyMembers;
  final List<FirestoreDocument> membershipRecords;
  final List<FirestoreDocument> customerRecords;
  final List<FirestoreDocument> loyaltyRecords;
  String? queriedCustomerId;
  String? queriedMembershipCustomerId;

  @override
  Stream<FirestoreDocument?> watchBusinessRecord(String businessId) =>
      businessRecords ??
      Stream.value(
        FirestoreDocument(
          id: businessId,
          data: const {
            'name': 'Sample Company',
            'published': true,
            'status': 'approved',
          },
        ),
      );

  @override
  Stream<List<FirestoreDocument>> watchBusinessCustomers(String businessId) =>
      customers ?? Stream.value(customerRecords);

  @override
  Stream<List<FirestoreDocument>> watchBusinessLoyaltyMembers(
    String businessId,
  ) => loyaltyMembers ?? Stream.value(loyaltyRecords);

  @override
  Stream<List<FirestoreDocument>> watchBusinessSubscriptions(
    String businessId, {
    String? customerId,
  }) {
    queriedMembershipCustomerId = customerId;
    return Stream.value([
      for (final record in membershipRecords)
        if ((customerId == null || record.data['customerId'] == customerId) &&
            BusinessSubscription.isVerifiedRecord(record.data))
          record,
    ]);
  }

  @override
  Stream<List<FirestoreDocument>> watchBusinessTransactions(
    String businessId, {
    String? customerId,
  }) {
    queriedCustomerId = customerId;
    return transactions ?? Stream.value([]);
  }

  @override
  Stream<List<FirestoreDocument>> watchBusinessPlans(
    String businessId, {
    bool includePurchaseMemberships = false,
  }) => Stream.value([]);

  @override
  Stream<Map<String, dynamic>?> watchStandardMembershipLevels() =>
      Stream.value(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MembershipRecords extends _DashboardRecords {
  _MembershipRecords({
    this.plans = const [],
    this.subscriptions = const [],
    this.receipts = const [],
    this.receiptUpdates,
  });

  final List<FirestoreDocument> plans;
  final List<FirestoreDocument> subscriptions;
  final List<FirestoreDocument> receipts;
  final Stream<List<FirestoreDocument>>? receiptUpdates;
  BusinessMembershipPlan? savedPlan;
  String? editedPlanId;

  @override
  Stream<List<FirestoreDocument>> watchBusinessPlans(
    String businessId, {
    bool includePurchaseMemberships = false,
  }) => Stream.value(plans);

  @override
  Stream<List<FirestoreDocument>> watchBusinessSubscriptions(
    String businessId, {
    String? customerId,
  }) => Stream.value([
    for (final record in subscriptions)
      if (customerId == null || record.data['customerId'] == customerId) record,
  ]);

  @override
  Stream<List<FirestoreDocument>> watchBusinessTransactions(
    String businessId, {
    String? customerId,
  }) => receiptUpdates ?? Stream.value(receipts);

  @override
  Future<void> createBusinessMembership({
    required String businessId,
    required BusinessMembershipPlan plan,
  }) async {
    savedPlan = plan;
  }

  @override
  Future<void> saveBusinessPlan({
    required String businessId,
    required String planId,
    required BusinessMembershipPlan plan,
  }) async {
    editedPlanId = planId;
    savedPlan = plan;
  }
}

void main() {
  testWidgets('membership management uses verified business records', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const plan = FirestoreDocument(
      id: 'membership',
      data: {
        'name': 'Member Rewards',
        'planType': 'purchaseMembership',
        'enabled': true,
        'minimumBillPaise': 1000,
        'rewardTerms': {
          'version': 1,
          'totalValueWeight': 50,
          'annualSpendingTargetPaise': 1200000,
        },
      },
    );
    FirestoreDocument member(
      String id,
      String customerId,
      String status, {
      String planId = 'membership',
    }) => FirestoreDocument(
      id: id,
      data: {
        'planId': planId,
        'customerId': customerId,
        'customerName': customerId,
        'status': status,
      },
    );
    Future<void> show(_MembershipRecords repository, String key) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: portalTheme(),
          home: Scaffold(
            body: BusinessSubscriptionsScreen(
              key: ValueKey(key),
              onSwitchToCustomer: () {},
              businessId: 'owner-business',
              canManage: true,
              canPublish: true,
              plansOnly: true,
              repository: repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(
      _MembershipRecords(
        plans: const [plan],
        subscriptions: [
          member('renewed', 'Member One', 'expired'),
          member('active', 'Member One', 'active'),
          member('former', 'Member Two', 'expired'),
          member('other', 'Excluded Member', 'active', planId: 'other-plan'),
        ],
        receipts: const [
          FirestoreDocument(
            id: 'bill',
            data: {
              'source': 'subberry_bill_checkout',
              'paymentVerificationStatus': 'verified',
              'status': 'partially_refunded',
              'membershipId': 'active',
              'finalAmountPaise': 90000,
              'amountRefundedPaise': 20000,
              'discountPaise': 6240,
            },
          ),
          FirestoreDocument(
            id: 'other-plan-bill',
            data: {
              'source': 'subberry_bill_checkout',
              'paymentVerificationStatus': 'verified',
              'status': 'successful',
              'planId': 'other-plan',
              'finalAmountPaise': 50000,
              'amountRefundedPaise': 0,
              'discountPaise': 1000,
            },
          ),
          FirestoreDocument(
            id: 'unverified',
            data: {
              'source': 'subberry_bill_checkout',
              'paymentVerificationStatus': 'pending',
              'status': 'successful',
              'planId': 'membership',
              'finalAmountPaise': 20000,
              'amountRefundedPaise': 0,
              'discountPaise': 200,
            },
          ),
        ],
      ),
      'populated',
    );
    expect(find.text('Membership Overview'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('₹700'), findsOneWidget);
    expect(find.text('₹62.40'), findsOneWidget);
    expect(find.text('₹200'), findsOneWidget);
    expect(find.text('Verified bills'), findsOneWidget);
    expect(find.text('Refunds'), findsOneWidget);
    expect(find.text('Membership Analytics'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is BusinessDetailRow &&
            widget.label == 'Unassigned bills' &&
            widget.value == '1',
      ),
      findsOneWidget,
    );
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(3));
    expect(find.byKey(const ValueKey('Spend checkpoint 1')), findsNothing);
    await tapLabel(tester, 'View Members');
    expect(find.text('Member One'), findsNWidgets(2));
    expect(find.text('Excluded Member'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Membership Settings');
    expect(find.text('Bank verification'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Preview');
    expect(find.byKey(const ValueKey('Spend checkpoint 12')), findsOneWidget);
    await tapLabel(tester, 'Edit Details');
    expect(find.text('Edit Membership'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await show(_MembershipRecords(plans: const [plan]), 'empty');
    expect(find.text('0'), findsNWidgets(3));
    expect(find.text('₹0'), findsNWidgets(3));
    expect(find.text('Unavailable'), findsNothing);

    final receipts = StreamController<List<FirestoreDocument>>();
    addTearDown(receipts.close);
    await show(
      _MembershipRecords(plans: const [plan], receiptUpdates: receipts.stream),
      'error',
    );
    expect(find.text('Loading…'), findsNWidgets(4));
    receipts.addError(StateError('Bill records unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('0'), findsNWidgets(2));
    expect(find.text('Unavailable'), findsNWidgets(4));

    await show(
      _MembershipRecords(
        plans: [
          plan,
          FirestoreDocument(
            id: 'second-plan',
            data: {...plan.data, 'name': 'Second Plan'},
          ),
        ],
        subscriptions: [member('old-bill-membership', 'Member One', 'active')],
        receipts: const [
          FirestoreDocument(
            id: 'old-bill',
            data: {
              'membershipId': 'old-bill-membership',
              'source': 'subberry_bill_checkout',
              'paymentVerificationStatus': 'verified',
              'status': 'partially_refunded',
              'finalAmountPaise': 100002,
              'amountRefundedPaise': 50001,
              'discountPaise': 1234,
            },
          ),
          FirestoreDocument(
            id: 'second-plan-bill',
            data: {
              'planId': 'second-plan',
              'source': 'subberry_bill_checkout',
              'paymentVerificationStatus': 'verified',
              'status': 'successful',
              'finalAmountPaise': 40000,
              'amountRefundedPaise': 0,
              'discountPaise': 0,
            },
          ),
        ],
      ),
      'two-plans',
    );
    final first = find.byKey(const ValueKey('business-plan-membership'));
    final second = find.byKey(const ValueKey('business-plan-second-plan'));
    expect(
      find.descendant(of: first, matching: find.text('₹500.01')),
      findsNWidgets(2),
    );
    expect(
      find.descendant(of: second, matching: find.text('₹400')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: second, matching: find.text('₹500.01')),
      findsNothing,
    );
    expect(find.text('Unassigned bills'), findsNothing);
  });

  for (final editing in [false, true]) {
    testWidgets(
      '${editing ? 'editing' : 'creating'} a membership saves the annual reward terms',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 680);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = _MembershipRecords(
          plans: editing
              ? const [
                  FirestoreDocument(
                    id: 'existing-plan',
                    data: {
                      'name': 'Annual membership',
                      'planType': 'purchaseMembership',
                      'enabled': true,
                      'basePricePaise': 9900,
                      'validity': {'value': 1, 'unit': 'years'},
                      'minimumBillPaise': 10000,
                      'startingDiscountPercent': 5,
                      'maximumDiscountPercent': 20,
                      'discountIncreasePercent': 2,
                      'qualifyingPurchasesPerIncrease': 1,
                      'inactivityPeriodDays': 30,
                      'discountDecreasePercent': 2,
                    },
                  ),
                ]
              : const [],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: portalTheme(),
            home: Scaffold(
              body: BusinessSubscriptionsScreen(
                onSwitchToCustomer: () {},
                businessId: 'owner-business',
                canManage: true,
                plansOnly: true,
                repository: repository,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final createButton = find.widgetWithText(
          FilledButton,
          'Create membership',
        );
        expect(tester.widget<FilledButton>(createButton).enabled, !editing);
        await tapLabel(tester, editing ? 'Edit' : 'Create membership');

        expect(find.text('Annual membership fee: ₹1'), findsOneWidget);
        expect(find.text('Membership validity: 1 year'), findsOneWidget);
        expect(find.text('Discount rules'), findsOneWidget);
        expect(find.text('Reward distribution'), findsOneWidget);
        expect(find.text('Inactivity rule'), findsNothing);
        final availability = find.byType(Switch);
        await tester.ensureVisible(availability);
        expect(tester.widget<Switch>(availability).onChanged, isNull);
        expect(find.text('Membership Availability'), findsOneWidget);

        for (final (title, detail) in [
          ('Discount rules', 'A bill must meet the minimum purchase amount'),
          ('Reward distribution', 'they add up to 100%'),
          ('Spend Rewards', 'Refunds reduce the spending that counts'),
          ('Loyalty Streak', 'with a minimum of level 0'),
        ]) {
          expect(find.textContaining(detail), findsNothing);
          final infoButton = find.byTooltip('About $title');
          await tester.ensureVisible(infoButton);
          await tester.tap(infoButton);
          await tester.pumpAndSettle();
          final sheet = find.byType(BottomSheet);
          expect(
            find.descendant(of: sheet, matching: find.text(title)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: sheet, matching: find.textContaining(detail)),
            findsOneWidget,
          );
          await tester.tap(
            find.descendant(of: sheet, matching: find.text('Close')),
          );
          await tester.pumpAndSettle();
          expect(sheet, findsNothing);
        }

        final distribution = find.byKey(const ValueKey('Reward distribution'));
        final spendWeight = find.byKey(const ValueKey('Spend Rewards weight'));
        final streakWeight = find.byKey(
          const ValueKey('Loyalty Streak weight'),
        );
        String inputValue(Finder field) =>
            tester.widget<TextFormField>(field).controller!.text;
        Finder spend(int step) =>
            find.byKey(ValueKey('Spend checkpoint $step'));
        Finder streak(int step) => find.byKey(ValueKey('Loyalty level $step'));
        expect(find.text('Up to 12%'), findsOneWidget);
        expect(find.text('Up to 8%'), findsOneWidget);
        expect(find.text('+1% discount per checkpoint'), findsOneWidget);
        expect(
          find.descendant(of: spend(12), matching: find.text('12%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: streak(12), matching: find.text('8%')),
          findsOneWidget,
        );
        await tester.ensureVisible(spendWeight);
        expect(inputValue(spendWeight), '60');
        expect(inputValue(streakWeight), '40');
        await tester.enterText(spendWeight, '101');
        await tester.pumpAndSettle();
        expect(find.text('Enter 0–100.'), findsOneWidget);
        expect(tester.widget<Slider>(distribution).value, 60);
        await tester.enterText(spendWeight, '75');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(inputValue(streakWeight), '25');
        expect(tester.widget<Slider>(distribution).value, 75);
        expect(find.text('Up to 15%'), findsOneWidget);
        await tester.ensureVisible(distribution);
        final slider = tester.getRect(distribution);
        await tester.tapAt(slider.centerLeft + const Offset(16, 0));
        await tester.pumpAndSettle();
        expect(find.text('Up to 0% off'), findsOneWidget);
        expect(find.text('Up to 0%'), findsOneWidget);
        expect(inputValue(spendWeight), '0');
        expect(inputValue(streakWeight), '100');
        expect(find.text('Up to 20% off'), findsOneWidget);
        expect(find.text('Up to 20%'), findsOneWidget);
        expect(find.text('+0% discount per checkpoint'), findsOneWidget);
        expect(
          find.descendant(of: spend(12), matching: find.text('0%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: streak(12), matching: find.text('20%')),
          findsOneWidget,
        );

        final target = find.byKey(const ValueKey('Annual spending target'));
        await tester.ensureVisible(target);
        await tester.tapAt(
          tester.getRect(target).centerRight - const Offset(16, 0),
        );
        await tester.pumpAndSettle();
        final amount = find.byKey(
          const ValueKey('Annual spending target amount'),
        );
        expect(
          tester.getBottomLeft(amount).dy,
          lessThanOrEqualTo(tester.getTopLeft(target).dy),
        );
        expect(tester.getSize(target).width, greaterThan(260));
        expect(tester.widget<TextFormField>(amount).controller!.text, '120000');

        await tester.enterText(amount, '999');
        await tester.pumpAndSettle();
        expect(find.text('Enter ₹1,000–₹1,20,000.'), findsOneWidget);
        await tester.enterText(amount, '61500');
        await tester.pumpAndSettle();
        expect(tester.widget<Slider>(target).value, 61500);
        final spendCenters = [
          for (var step = 1; step <= 12; step++) tester.getCenter(spend(step)),
        ];
        expect(spendCenters.map((point) => point.dy).toSet(), hasLength(3));
        expect(spendCenters.map((point) => point.dx).toSet(), hasLength(4));
        for (final (step, threshold) in [
          (1, '₹5,125'),
          (4, '₹20,500'),
          (12, '₹61,500'),
        ]) {
          expect(
            find.descendant(of: spend(step), matching: find.text(threshold)),
            findsOneWidget,
          );
        }
        final streakCenters = [
          for (var step = 1; step <= 12; step++) tester.getCenter(streak(step)),
        ];
        expect(streakCenters.map((point) => point.dy).toSet(), hasLength(2));
        expect(streakCenters.map((point) => point.dx).toSet(), hasLength(6));
        expect(streakCenters[5].dx, streakCenters[6].dx);
        expect(streakCenters[0].dx, streakCenters[11].dx);
        expect(find.text('Visit once a month'), findsOneWidget);
        expect(find.text('+1 level'), findsOneWidget);
        expect(find.text('Miss a month'), findsOneWidget);
        expect(find.text('−1 level'), findsOneWidget);
        expect(find.text('Eligible visits only'), findsOneWidget);

        await tester.ensureVisible(streakWeight);
        await tester.enterText(streakWeight, '35');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(inputValue(spendWeight), '65');
        expect(tester.widget<Slider>(distribution).value, 65);
        expect(find.text('Up to 13%'), findsOneWidget);

        final minimumBill = find.byKey(
          const ValueKey('Minimum Purchase Amount'),
        );
        final minimumBillSlider = find.byKey(
          const ValueKey('Minimum purchase amount slider'),
        );
        final save = find.widgetWithText(
          FilledButton,
          editing ? 'Save Membership' : 'Create Membership',
        );
        await tester.ensureVisible(minimumBill);
        expect(inputValue(minimumBill), editing ? '100' : '0');
        expect(
          tester.widget<Slider>(minimumBillSlider).value,
          editing ? 100 : 0,
        );
        await tester.ensureVisible(minimumBillSlider);
        final billSlider = tester.getRect(minimumBillSlider);
        await tester.tapAt(billSlider.centerRight - const Offset(12, 0));
        await tester.pumpAndSettle();
        expect(inputValue(minimumBill), '5000');

        await tester.enterText(minimumBill, '5000.01');
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(
          find.text('Enter ₹0–₹5,000 with up to two decimal places.'),
          findsOneWidget,
        );
        expect(repository.savedPlan, isNull);

        final minimumPurchase = editing ? '200.50' : '0';
        await tester.enterText(minimumBill, minimumPurchase);
        await tester.pumpAndSettle();
        expect(
          tester.widget<Slider>(minimumBillSlider).value,
          double.parse(minimumPurchase),
        );
        await tapLabel(tester, 'Preview');
        expect(find.text('Membership Preview'), findsOneWidget);
        expect(find.text('Sample Company'), findsOneWidget);
        expect(find.text('20% OFF'), findsOneWidget);
        expect(find.text('₹1 membership'), findsOneWidget);
        expect(find.text('12 months'), findsOneWidget);
        expect(find.text('1 eligible visit'), findsOneWidget);
        expect(find.text('₹5,125'), findsOneWidget);
        expect(find.text('12 Loyalty Streak levels'), findsOneWidget);
        expect(streak(12), findsOneWidget);
        expect(repository.savedPlan, isNull);

        if (editing) {
          await tapLabel(tester, 'Save Membership');
        } else {
          await tapLabel(tester, 'Edit Details');
          await tester.tap(save);
          await tester.pumpAndSettle();
        }
        final terms = repository.savedPlan?.rewards;
        expect(repository.editedPlanId, editing ? 'existing-plan' : null);
        expect(tester.widget<FilledButton>(createButton).enabled, isFalse);
        expect(repository.savedPlan?.enabled, isFalse);
        expect(terms?.minimumBillPaise, editing ? 20050 : 0);
        expect(terms?.totalValueWeight, 65);
        expect(terms?.annualSpendingTargetPaise, 6150000);
        final saved = repository.savedPlan!.toFirestore();
        expect(saved['basePricePaise'], 0);
        expect(saved['validity'], {'value': 1, 'unit': 'years'});
        expect(saved['tierVisits'], isNull);
        expect(saved['inactivityPeriodDays'], isNull);
        final reloaded = BusinessMembershipPlan.fromFirestore(
          id: 'membership',
          data: saved,
        ).rewards;
        expect(reloaded?.annualSpendingTargetPaise, 6150000);
        expect(reloaded?.minimumBillPaise, terms?.minimumBillPaise);
      },
    );
  }

  testWidgets(
    'registration keeps the active section usable with the keyboard open',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          theme: portalTheme(),
          home: BusinessOnboardingScreen(
            resolution: const BusinessWorkspaceResolution(
              status: BusinessWorkspaceStatus.registrationRequired,
              businessId: 'owner-business',
            ),
            onRefresh: () async => throw StateError('Unexpected refresh'),
            onSubmit: (_, _, _, _) async =>
                throw StateError('Unexpected submit'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final name = find.widgetWithText(TextFormField, 'Legal business name');
      final email = find.widgetWithText(
        TextFormField,
        'Business email address',
      );
      expect(name.hitTestable(), findsOneWidget);
      expect(find.text('Owner Details'), findsNothing);
      expect(find.text('Business Address'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      await tester.enterText(name, 'Sample Company');
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(name.hitTestable(), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Next'), findsNothing);
      expect(find.text('Owner Details'), findsNothing);
      expect(find.text('Review Application'), findsNothing);

      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final emailInput = tester.widget<EditableText>(
        find.descendant(of: email, matching: find.byType(EditableText)),
      );
      expect(emailInput.focusNode.hasFocus, isTrue);
      expect(email.hitTestable(), findsOneWidget);
      await tester.enterText(email, 'owner@example.com');
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -50),
      );
      await tester.pumpAndSettle();
      expect(emailInput.focusNode.hasFocus, isTrue);
      tester.view.resetViewInsets();
      await tapLabel(tester, 'Next');
      expect(find.text('1 of 4 completed'), findsOneWidget);
      expect(find.text('Business Details'), findsNothing);
      await tapRegistrationStep(tester, 'business');
      expect(find.text('Sample Company'), findsOneWidget);
      expect(find.text('owner@example.com'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('registration stepper animates completion and keeps edits', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var clearCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: BusinessOnboardingScreen(
          resolution: const BusinessWorkspaceResolution(
            status: BusinessWorkspaceStatus.registrationRequired,
            businessId: 'owner-business',
          ),
          onRefresh: () async => throw StateError('Unexpected refresh'),
          onSubmit: (_, _, _, _) async => throw StateError('Unexpected submit'),
          onClearDraft: () async {
            clearCount++;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder step(String id) => find.byKey(ValueKey('registration-step-$id'));
    SemanticsProperties status(String id) =>
        tester.widget<Semantics>(step(id)).properties;
    Color? markerColor(String id) {
      final marker = find.descendant(
        of: step(id),
        matching: find.byType(AnimatedContainer),
      );
      return (tester.widget<AnimatedContainer>(marker).decoration
              as BoxDecoration)
          .color;
    }

    double fieldHeight(String label) =>
        InputDecorator.containerOf(tester.element(find.text(label)))!
            .size
            .height;

    final expectedFieldHeight = fieldHeight('Legal business name');
    expect(fieldHeight('Business email address'), expectedFieldHeight);
    expect(fieldHeight('Business mobile number'), expectedFieldHeight);
    expect(fieldHeight('Business category'), expectedFieldHeight);

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(status('business').selected, isTrue);
    expect(markerColor('business'), registrationAccent);
    expect(markerColor('owner'), registrationPending);
    expect(
      tester.getCenter(step('business')).dx,
      lessThan(tester.getCenter(step('kyc')).dx),
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Legal business name'),
      'Sample Company',
    );
    final fill = find
        .descendant(
          of: find.byKey(const ValueKey('registration-connector-business')),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    expect(tester.getSize(fill).width, 0);
    await tester.tap(step('owner'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final intermediateWidth = tester.getSize(fill).width;
    await tester.pumpAndSettle();
    expect(intermediateWidth, greaterThan(0));
    expect(tester.getSize(fill).width, greaterThan(intermediateWidth));
    expect(markerColor('business'), registrationInk);
    expect(
      find.descendant(
        of: step('business'),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    expect(status('owner').selected, isTrue);
    expect(markerColor('owner'), registrationAccent);
    expect(fieldHeight('Designation'), expectedFieldHeight);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'invalid',
    );
    await tapLabel(tester, 'Next');
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.tap(step('address'));
    await tester.pumpAndSettle();
    expect(find.text('Registered business address'), findsOneWidget);
    expect(fieldHeight('Registered business address'), expectedFieldHeight);
    expect(fieldHeight('PIN / Postal code'), expectedFieldHeight);
    expect(
      tester.getTopLeft(find.widgetWithText(FilledButton, 'Next')).dy,
      greaterThan(
        tester
            .getBottomLeft(
              find.widgetWithText(TextFormField, 'PIN / Postal code'),
            )
            .dy,
      ),
    );
    expect(status('owner').value, 'Pending');
    await tester.tap(step('kyc'));
    await tester.pumpAndSettle();
    expect(find.text('Upload'), findsNWidgets(5));
    await tester.tap(step('business'));
    await tester.pumpAndSettle();
    expect(find.text('Sample Company'), findsOneWidget);
    await tester.tap(step('owner'));
    await tester.pumpAndSettle();
    expect(find.text('invalid'), findsOneWidget);
    expect(find.text('Enter a valid email address.'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      '',
    );
    await tapLabel(tester, 'Next');
    expect(status('address').selected, isTrue);
    await tapLabel(tester, 'Next');
    expect(status('kyc').selected, isTrue);
    await tapLabel(tester, 'Done');
    expect(find.text('4 of 4 completed'), findsOneWidget);
    await tapLabel(tester, 'Clear draft');
    final dialog = find.byType(AlertDialog);
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Clear draft')),
    );
    await tester.pumpAndSettle();
    expect(clearCount, 1);
    expect(find.text('Sample Company'), findsNothing);
    expect(find.text('0 of 4 completed'), findsOneWidget);
    expect(status('business').selected, isTrue);
  });

  testWidgets('KYC shows only the five available document uploads', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var picked = XFile.fromData(
      Uint8List.fromList([0xff, 0xd8, 0xff, 1]),
      path: 'pan.pdf',
      name: 'pan.pdf',
    );
    final uploads = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: BusinessOnboardingScreen(
          resolution: const BusinessWorkspaceResolution(
            status: BusinessWorkspaceStatus.registrationRequired,
            businessId: 'owner-business',
          ),
          onRefresh: () async => throw StateError('Unexpected refresh'),
          pickDocument: () async => picked,
          onSaveAttachment: (kind, name, bytes) async =>
              uploads.add('$kind/$name'),
          onSubmit: (_, _, _, _) async =>
              throw StateError('Unexpected application'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 of 4 completed'), findsOneWidget);
    expect(find.text('Legal business name'), findsOneWidget);
    expect(find.text('PAN number'), findsNothing);
    await tapRegistrationStep(tester, 'kyc');
    expect(find.text('Legal business name'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Authorization letter'), findsNothing);
    expect(find.text('Upload'), findsNWidgets(5));
    expect(
      find.text('Business registration certificate / business license'),
      findsOneWidget,
    );
    expect(find.text('GST registration certificate'), findsOneWidget);
    expect(
      find.text('Owner / authorized representative ID proof'),
      findsOneWidget,
    );
    final choosePan = find.byTooltip('Upload PAN card');
    await tester.ensureVisible(choosePan);
    await tester.tap(choosePan);
    await tester.pumpAndSettle();
    expect(
      find.text('Choose a valid PDF, JPG, JPEG, or PNG file.'),
      findsOneWidget,
    );
    expect(uploads, isEmpty);

    picked = XFile.fromData(
      Uint8List.fromList('%PDF-sample'.codeUnits),
      path: 'pan.PDF',
      name: 'pan.PDF',
    );
    await tester.tap(choosePan);
    await tester.pumpAndSettle();
    expect(uploads, ['pan/pan.PDF']);
    expect(find.text('pan.PDF'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);

    picked = XFile.fromData(
      Uint8List.fromList([0xff, 0xd8, 0xff, 1]),
      path: 'representative.jpg',
      name: 'representative.jpg',
    );
    final chooseIdentity = find.byTooltip(
      'Upload Owner / authorized representative ID proof',
    );
    await tester.ensureVisible(chooseIdentity);
    await tester.tap(chooseIdentity);
    await tester.pumpAndSettle();
    expect(uploads, ['pan/pan.PDF', 'ownerIdentity/representative.jpg']);
    expect(find.text('Preview'), findsOneWidget);
  });

  testWidgets('pending applications can be withdrawn and resumed', (
    tester,
  ) async {
    var workspace = const BusinessWorkspaceResolution(
      status: BusinessWorkspaceStatus.pending,
      businessId: 'owner-business',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return SingleChildScrollView(
                child: BusinessWorkspaceCard(
                  workspace: workspace,
                  hasDraft: workspace.withdrawn,
                  onOpenRegistration: () {},
                  onRefresh: () {},
                  onWithdraw: () => setState(() {
                    workspace =
                        BusinessWorkspaceResolution.fromCallableResponse({
                          'status': 'registration_required',
                          'businessId': 'owner-business',
                          'withdrawn': true,
                          'registrationRevision': 'previous-revision',
                        });
                  }),
                ),
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('Pending verification'), findsOneWidget);
    expect(find.text('Application submitted.'), findsOneWidget);
    await tapLabel(tester, 'Withdraw application');
    expect(workspace.registrationRevision, 'previous-revision');
    expect(find.text('Application withdrawn'), findsOneWidget);
    expect(find.text('Continue registration'), findsOneWidget);
    expect(find.text('Withdraw application'), findsNothing);
  });

  testWidgets('Business Overview opens while status and metrics are loading', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final transactions = StreamController<List<FirestoreDocument>>();
    addTearDown(transactions.close);
    final repository = _DashboardRecords(transactions: transactions.stream);
    var access = const BusinessAccess.none();
    late StateSetter updateAccess;
    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: StatefulBuilder(
          builder: (context, setState) {
            updateAccess = setState;
            return BusinessDashboardScreen(
              access: access,
              checkingWorkspace: !access.canAccessBusiness,
              onSwitchToCustomer: () {},
              onSignOut: () async {},
              repository: repository,
            );
          },
        ),
      ),
    );

    expect(find.text('Business overview'), findsOneWidget);
    expect(find.text('Checking business status…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      find.byKey(const ValueKey('subberry-tab-business-overview')),
      findsOneWidget,
    );
    expect(transactions.hasListener, isFalse);

    updateAccess(() {
      access = BusinessAccess.fromClaims({
        'businessId': 'owner-business',
        'businessRole': 'owner',
      });
    });
    await tester.pumpAndSettle();
    expect(transactions.hasListener, isTrue);
    expect(find.text('Sample Company'), findsOneWidget);
    expect(find.text('Total revenue'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading total revenue'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('₹0'), findsNothing);

    transactions.add(BusinessRecords([], isFromCache: true, lastSynced: null));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading total revenue'), findsOneWidget);
    expect(find.text('₹0'), findsNothing);
    expect(find.text('Waiting for Firebase · No saved totals'), findsOneWidget);

    transactions.add(
      BusinessRecords([], isFromCache: false, lastSynced: DateTime.now()),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading total revenue'), findsNothing);
    expect(find.text('₹0'), findsWidgets);
    expect(find.textContaining('Showing saved data'), findsNothing);
    transactions.add(
      BusinessRecords([], isFromCache: true, lastSynced: DateTime.now()),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Showing saved data · Last synced'),
      findsOneWidget,
    );
    expect(find.text('₹0'), findsWidgets);
    await tapLabel(tester, 'Revenue analytics');

    Future<void> showBill(
      String status,
      int discountPaise,
      int refundPaise,
      String expectedDiscount,
      String expectedRedemptions,
    ) async {
      transactions.add([
        FirestoreDocument(
          id: 'same-bill',
          data: {
            'source': 'subberry_bill_checkout',
            'status': status,
            'billAmountPaise': 100000,
            'finalAmountPaise': 90000,
            'originalDiscountPaise': 10000,
            'discountPaise': discountPaise,
            if (refundPaise > 0)
              'refunds': [
                {'amountPaise': refundPaise, 'status': 'completed'},
              ],
          },
        ),
      ]);
      await tester.pumpAndSettle();
      for (final (label, value) in [
        ('Total business discounts', expectedDiscount),
        ('Discount redemptions', expectedRedemptions),
      ]) {
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is BusinessDetailRow &&
                widget.label == label &&
                widget.value == value,
          ),
          findsOneWidget,
        );
      }
    }

    await showBill('successful', 10000, 0, '₹100', '1');
    await showBill('partially_refunded', 5000, 45000, '₹50', '1');
    await showBill('partially_refunded', 4975, 45225, '₹49.75', '1');
    await showBill('refunded', 0, 90000, '₹0', '0');
    transactions.add(const [
      FirestoreDocument(
        id: 'first-fractional',
        data: {'status': 'successful', 'finalAmountPaise': 1050},
      ),
      FirestoreDocument(
        id: 'second-fractional',
        data: {
          'status': 'partially_refunded',
          'finalAmountPaise': 1050,
          'amountRefundedPaise': 25,
        },
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('₹20.75'), findsOneWidget);
  });

  testWidgets(
    'business report refreshes at the earlier expiry or India midnight',
    (tester) async {
      var refreshes = 0;
      final clock = BusinessReportingClock(() => refreshes++);
      addTearDown(clock.dispose);
      final now = DateTime.utc(2026, 12, 15, 18, 29, 55);
      expect(
        BusinessReportingClock.indiaMidnight(2026, 12, 16),
        DateTime.utc(2026, 12, 15, 18, 30),
      );
      clock.schedule(now, [now.add(const Duration(seconds: 2))]);
      await tester.pump(const Duration(seconds: 2));
      expect(refreshes, 1);
      clock.schedule(now.add(const Duration(seconds: 2)), const []);
      await tester.pump(const Duration(seconds: 3));
      expect(refreshes, 2);
      clock.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(refreshes, 3);
    },
  );

  testWidgets('an owner can submit a registration with only a business name', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    BusinessWorkspaceResolution? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context)
                    .push<BusinessWorkspaceResolution>(
                      MaterialPageRoute(
                        builder: (_) => BusinessOnboardingScreen(
                          resolution: const BusinessWorkspaceResolution(
                            status:
                                BusinessWorkspaceStatus.registrationRequired,
                            businessId: 'owner-business',
                          ),
                          onRefresh: () async =>
                              throw StateError('Unexpected refresh'),
                          loadDraft: () async =>
                              const BusinessRegistrationDraft(
                                exists: true,
                                registration: {
                                  'country': 'India',
                                  'pan': 'ABCDE1234F',
                                  'gstin': '36ABCDE1234F1Z7',
                                  'businessRegistrationNumber': 'BR-123',
                                },
                                documentNames: {
                                  BusinessKycKind.authorization:
                                      'legacy-authorization.pdf',
                                },
                              ),
                          onSubmit:
                              (registration, documents, details, logo) async {
                                expect(
                                  registration['businessName'],
                                  'Name Only Business',
                                );
                                expect(registration['businessEmail'], isEmpty);
                                expect(registration['category'], isEmpty);
                                for (final field in const [
                                  'country',
                                  'pan',
                                  'gstin',
                                  'businessRegistrationNumber',
                                ]) {
                                  expect(
                                    registration.containsKey(field),
                                    isFalse,
                                  );
                                }
                                expect(documents, isEmpty);
                                expect(details.values, everyElement(isEmpty));
                                expect(logo, isNull);
                                return const BusinessWorkspaceResolution(
                                  status: BusinessWorkspaceStatus.pending,
                                  businessId: 'owner-business',
                                );
                              },
                        ),
                      ),
                    );
              },
              child: const Text('Open registration'),
            ),
          ),
        ),
      ),
    );
    await tapLabel(tester, 'Open registration');
    final category = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Business category',
    );
    await tester.ensureVisible(category);
    await tester.tap(category);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
          .items!
          .map((item) => item.value),
      [
        'Food & Dining',
        'Fitness',
        'Pet Care',
        'Salon & Grooming',
        'Retail and Shopping',
        'Health & Wellness',
        'Cafés',
        'Dining',
        'Wellness',
        'Shopping',
        'More',
      ],
    );
    await tapLabel(tester, 'Fitness');
    await tester.tap(find.byTooltip('Clear category'));
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Next');
    expect(find.text('Enter your business name.'), findsOneWidget);
    expect(find.text('Submit for verification'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Legal business name'),
      'Name Only Business',
    );
    await tapLabel(tester, 'Next');
    expect(find.text('1 of 4 completed'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.text('Owner Details'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'invalid',
    );
    await tapRegistrationStep(tester, 'address');
    expect(find.text('Country'), findsNothing);
    await tapLabel(tester, 'Next');
    await tapLabel(tester, 'Done');
    await tapLabel(tester, 'Review Application');
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      '',
    );
    await tapLabel(tester, 'Done');
    await tapLabel(tester, 'Review Application');
    expect(
      find.text('Confirm accuracy and accept both policies to continue.'),
      findsOneWidget,
    );
    expect(find.text('Declaration'), findsNothing);
    expect(find.byType(Checkbox), findsNWidgets(3));
    expect(find.text('Submit for verification'), findsNothing);
    await tapLabel(tester, 'Terms & Conditions.');
    expect(
      find.text('The Terms & Conditions link is not available yet.'),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .every((box) => box.value == false),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Privacy Policy.');
    expect(
      find.text('The Privacy Policy link is not available yet.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    for (final label in const [
      'I confirm that the information is accurate.',
      'I accept the Terms & Conditions.',
      'I accept the Privacy Policy.',
    ]) {
      final checkbox = find.byWidgetPredicate(
        (widget) => widget is Checkbox && widget.semanticLabel == label,
      );
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
    }
    await tapLabel(tester, 'Review Application');
    expect(find.text('Review Your Details'), findsOneWidget);
    expect(find.text('India'), findsNothing);
    expect(find.text('legacy-authorization.pdf'), findsNothing);
    expect(find.text('BR-123'), findsNothing);
    final edit = find.bySemanticsLabel('Edit Business Details');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('Legal business name'), findsOneWidget);
    await tapLabel(tester, 'Done');
    await tapLabel(tester, 'Review Application');
    await tapLabel(tester, 'Submit for verification');
    expect(result?.status, BusinessWorkspaceStatus.pending);
  });

  testWidgets('business phone fills a dummy code and checks it before login', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? signedInMobile;
    (String, String)? businessEmailCredentials;
    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: AccessPage(
          authenticate: ({required email, required password, name}) async =>
              fail('Business must not use Customer Login.'),
          authenticateBusiness: (email, password) async =>
              businessEmailCredentials = (email, password),
          authenticateBusinessMobile: (mobile) async => signedInMobile = mobile,
          resetBusinessPassword: (_) async {},
          resetPassword: (_) async {},
        ),
      ),
    );
    await tapLabel(tester, "I'm a business");
    final mobile = find.byKey(const ValueKey('business-phone'));
    final code = find.byKey(const ValueKey('business-otp'));
    await tester.enterText(mobile, '9876543210');
    await tapLabel(tester, 'Get OTP');
    expect(tester.widget<TextFormField>(code).controller!.text, '123456');

    await tapLabel(tester, 'Change number');
    expect(code, findsNothing);
    await tester.enterText(mobile, '9123456789');
    await tapLabel(tester, 'Get OTP');
    await tester.enterText(code, '654321');
    await tapLabel(tester, 'Login');
    expect(find.text('Enter the demo code 123456.'), findsOneWidget);
    expect(signedInMobile, isNull);
    await tester.enterText(code, '123456');
    await tapLabel(tester, 'Login');
    expect(signedInMobile, '9123456789');

    await tapLabel(tester, 'Sign in with email');
    expect(find.text('Business email login'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'reviewer@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'example-password',
    );
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Sign in');
    expect(businessEmailCredentials, (
      'reviewer@example.com',
      'example-password',
    ));
  });

  testWidgets('business edits require one confirmation before submitting', (
    tester,
  ) async {
    const workspace = BusinessWorkspaceResolution(
      status: BusinessWorkspaceStatus.approved,
      businessId: 'owner-business',
      business: {'name': 'Sample Company'},
    );
    final submissions = <Map<String, String>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => BusinessOnboardingScreen(
                    resolution: workspace,
                    editingProfile: true,
                    onRefresh: () async => workspace,
                    onSubmit: (values, _, _, _) async {
                      submissions.add(values);
                      return workspace;
                    },
                  ),
                ),
              ),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tapLabel(tester, 'Open editor');
    for (var step = 0; step < 3; step++) {
      await tapLabel(tester, 'Next');
    }
    await tapLabel(tester, 'Done');
    for (final label in const [
      'I confirm that the information is accurate.',
      'I accept the Terms & Conditions.',
      'I accept the Privacy Policy.',
    ]) {
      final checkbox = find.byWidgetPredicate(
        (widget) => widget is Checkbox && widget.semanticLabel == label,
      );
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
    }
    await tapLabel(tester, 'Review Application');
    expect(
      find.text('Change a business detail before submitting.'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(submissions, isEmpty);

    await tapRegistrationStep(tester, 'business');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Legal business name'),
      'Updated Company',
    );
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Done');
    await tapLabel(tester, 'Review Application');
    await tapLabel(tester, 'Submit for verification');
    expect(find.text('Confirm business changes'), findsOneWidget);
    final dialogTheme = Theme.of(tester.element(find.byType(AlertDialog)));
    expect(dialogTheme.colorScheme.primary, registrationAccent);
    expect(dialogTheme.textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(find.text('• Legal business name'), findsOneWidget);
    expect(
      find.textContaining('bank verification stay active'),
      findsOneWidget,
    );
    expect(submissions, isEmpty);
    await tapLabel(tester, 'Keep editing');
    expect(find.text('Review Your Details'), findsNothing);
    expect(find.text('Review Application'), findsOneWidget);
    expect(submissions, isEmpty);

    await tapLabel(tester, 'Review Application');
    expect(find.text('Updated Company'), findsOneWidget);
    await tapLabel(tester, 'Submit for verification');
    await tapLabel(tester, 'Confirm and submit');
    expect(submissions.single['businessName'], 'Updated Company');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets(
    'approved owner sees business records and can open each section',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: portalTheme(),
          home: BusinessDashboardScreen(
            access: BusinessAccess.fromClaims({
              'businessId': 'owner-business',
              'businessRole': 'owner',
            }),
            onSwitchToCustomer: () {},
            onSignOut: () async {},
            repository: _DashboardRecords(
              customerRecords: const [
                FirestoreDocument(id: 'customer-1', data: {}),
              ],
              loyaltyRecords: const [
                FirestoreDocument(id: 'customer-1', data: {}),
                FirestoreDocument(id: 'loyalty-only', data: {}),
              ],
              membershipRecords: [
                for (final number in [1, 2, 3])
                  FirestoreDocument(
                    id: 'membership-$number',
                    data: {
                      'customerId': 'customer-$number',
                      'planId': 'annual',
                      'startedAt': DateTime.now().subtract(
                        const Duration(days: 1),
                      ),
                      'expiresAt': DateTime.now().add(const Duration(days: 20)),
                      'source': 'subberry_customer_membership',
                      'status': 'active',
                    },
                  ),
                FirestoreDocument(
                  id: 'expired',
                  data: {
                    'customerId': 'customer-1',
                    'planId': 'annual',
                    'source': 'subberry_customer_membership',
                    'status': 'active',
                    'startedAt': DateTime.now().subtract(
                      const Duration(days: 365),
                    ),
                    'expiresAt': DateTime.now().subtract(
                      const Duration(days: 2),
                    ),
                  },
                ),
                FirestoreDocument(
                  id: 'cancelled',
                  data: {
                    'customerId': 'customer-4',
                    'planId': 'annual',
                    'source': 'subberry_customer_membership',
                    'status': 'refunded',
                    'cancelledAt': DateTime.now().subtract(
                      const Duration(days: 2),
                    ),
                  },
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sample Company'), findsWidgets);
      expect(find.text('Business overview'), findsOneWidget);
      expect(find.text('Active members'), findsWidgets);
      expect(find.text('3'), findsWidgets);
      await tapLabel(tester, 'Membership growth');
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is BusinessDetailRow &&
              widget.label == 'Total customers' &&
              widget.value == '2',
        ),
        findsOneWidget,
      );
      await tapLabel(tester, 'Membership performance');
      expect(
        find.byWidgetPredicate(
          (widget) => widget is BusinessDetailRow && widget.label == 'Active',
        ),
        findsNothing,
      );
      for (final label in [
        'Membership renewals',
        'Cancelled · 30 days',
        'Expired',
      ]) {
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is BusinessDetailRow &&
                widget.label == label &&
                widget.value == '1',
          ),
          findsOneWidget,
        );
      }
      final overviewTab = find.byKey(
        const ValueKey('subberry-tab-business-overview'),
      );
      final plansTab = find.byKey(
        const ValueKey('subberry-tab-business-plans'),
      );
      expect(tester.getTopLeft(overviewTab).dx, greaterThan(0));
      expect(tester.getBottomRight(plansTab).dx, lessThan(430));
      expect(tester.getBottomRight(plansTab).dy, lessThan(900));
      for (final (label, id) in [
        ('Customers', 'business-customers'),
        ('Plans', 'business-plans'),
        ('Overview', 'business-overview'),
      ]) {
        final destination = find.byKey(ValueKey('subberry-tab-$id'));
        expect(destination, findsOneWidget);
        await tester.tap(destination);
        await tester.pumpAndSettle();
        expect(
          tester.widget<Semantics>(destination).properties.selected,
          isTrue,
          reason: '$label should be selected after tapping its tab.',
        );
      }

      final pageView = find.byKey(const ValueKey('subberry-page-view'));
      await tester.drag(pageView, const Offset(-300, 0));
      await tester.pumpAndSettle();
      final customersTab = find.byKey(
        const ValueKey('subberry-tab-business-customers'),
      );
      expect(
        tester.widget<Semantics>(customersTab).properties.selected,
        isTrue,
      );
      final searchField = find.byType(TextField);
      await tester.enterText(searchField, 'keep this search');
      await tester.drag(pageView, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Semantics>(
              find.byKey(const ValueKey('subberry-tab-business-plans')),
            )
            .properties
            .selected,
        isTrue,
      );
      await tester.drag(pageView, const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(searchField).controller!.text,
        'keep this search',
      );
      expect(
        tester.widget<Semantics>(customersTab).properties.selected,
        isTrue,
      );

      await tapBusinessTab(tester, 'business-overview');
      await tester.ensureVisible(find.text('Sample Company').first);
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Sample Company');
      expect(find.text('Business profile'), findsOneWidget);
      expect(find.text('Published'), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.text('Business profile'))),
        isA<PageRoute<void>>(),
      );
      expect(find.byType(BottomSheet), findsNothing);
    },
  );

  testWidgets(
    'business profile shows available data while starting both editor reads',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final pendingWorkspace = Completer<BusinessWorkspaceResolution>();
      final pendingDraft = Completer<BusinessRegistrationDraft>();
      var draftRequested = false;
      final businessRecords = StreamController<FirestoreDocument?>.broadcast();
      addTearDown(businessRecords.close);
      final repository = _DashboardRecords(
        businessRecords: businessRecords.stream,
      );
      const accessClaims = {
        'businessId': 'owner-business',
        'businessRole': 'owner',
      };
      const details = {
        'name': 'Sample Company',
        'category': 'Retail and Shopping',
        'about': 'Independent shop in Hyderabad.',
        'address': 'Hyderabad',
        'phone': '+919000657769',
        'published': true,
        'status': 'active',
        'openingHours': {'Mon – Fri': '10 am to 6 pm'},
      };
      const workspace = BusinessWorkspaceResolution(
        status: BusinessWorkspaceStatus.approved,
        businessId: 'owner-business',
        business: details,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: portalTheme(),
          home: Builder(
            builder: (context) => BusinessDashboardScreen(
              access: BusinessAccess.fromClaims(accessClaims),
              initialBusiness: details,
              repository: repository,
              onSwitchToCustomer: () {},
              onSignOut: () async {},
              onEditRegistration: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => BusinessProfileEditor(
                      loadWorkspace: () => pendingWorkspace.future,
                      loadDraft: () {
                        draftRequested = true;
                        return pendingDraft.future;
                      },
                      buildForm: (resolved, draft) => BusinessOnboardingScreen(
                        resolution: resolved,
                        initialDraft: draft,
                        editingProfile: true,
                        onRefresh: () async => workspace,
                        onSubmit: (_, _, _, _) async => workspace,
                      ),
                    ),
                  ),
                );
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Sample Company');
      expect(find.text('Retail and Shopping'), findsOneWidget);
      expect(find.text('Contact'), findsOneWidget);
      expect(find.text('Email'), findsNothing);
      expect(find.text('Monday to Friday'), findsOneWidget);
      businessRecords.add(
        FirestoreDocument(
          id: 'owner-business',
          data: {...details, 'about': 'Updated profile description'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Updated profile description'), findsOneWidget);
      final edit = find.text('Edit details');
      final position = tester.getCenter(edit);
      expect(edit.hitTestable(), findsOneWidget);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -350),
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(edit), position);
      expect(
        find.widgetWithText(SelectableText, 'owner-business').hitTestable(),
        findsOneWidget,
      );

      await tester.tap(edit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Edit business details').hitTestable(), findsOneWidget);
      expect(find.bySemanticsLabel('Loading business details'), findsOneWidget);
      expect(find.text('Legal business name'), findsNothing);
      expect(draftRequested, isTrue);
      pendingDraft.complete(
        const BusinessRegistrationDraft(
          exists: true,
          registration: {'businessName': 'Draft business name'},
        ),
      );
      await tester.pump();
      expect(find.text('Legal business name'), findsNothing);

      pendingWorkspace.complete(workspace);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Loading business details'), findsNothing);
      expect(
        find.widgetWithText(TextFormField, 'Legal business name').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Draft business name').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Business profile').hitTestable(), findsOneWidget);
      expect(edit.hitTestable(), findsOneWidget);
    },
  );

  test(
    'business membership records accept server sync and legacy verification',
    () {
      expect(
        BusinessSubscription.isVerifiedRecord({
          'source': 'subberry_customer_membership',
          'status': 'active',
        }),
        isTrue,
      );
      expect(
        BusinessSubscription.isVerifiedRecord({
          'paymentVerificationStatus': 'verified',
        }),
        isTrue,
      );
      expect(
        BusinessSubscription.isVerifiedRecord({'status': 'active'}),
        isFalse,
      );
    },
  );

  testWidgets(
    'customers render before loyalty and load scoped memberships and history',
    (tester) async {
      final customers = StreamController<List<FirestoreDocument>>();
      addTearDown(customers.close);
      final loyalty = StreamController<List<FirestoreDocument>>();
      addTearDown(loyalty.close);
      final repository = _DashboardRecords(
        customers: customers.stream,
        loyaltyMembers: loyalty.stream,
        membershipRecords: const [
          FirestoreDocument(
            id: 'membership-1',
            data: {
              'customerId': 'customer-1',
              'source': 'subberry_customer_membership',
              'status': 'active',
              'loyaltyLevel': 4,
              'totalSpendingPaise': 54000,
            },
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BusinessCustomersScreen(
              businessId: 'owner-business',
              repository: repository,
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Loading customers'), findsOneWidget);
      customers.add(const [
        FirestoreDocument(id: 'customer-1', data: {'name': 'Sample Customer'}),
      ]);
      await tester.pump();
      expect(find.text('Sample Customer'), findsOneWidget);
      expect(find.bySemanticsLabel('Loading customers'), findsNothing);

      loyalty.add(const [
        FirestoreDocument(id: 'customer-1', data: {'currentTier': 'Silver'}),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Tier: Silver'), findsOneWidget);
      await tapLabel(tester, 'Sample Customer');
      expect(find.text('Purchase history'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Level 4/12'), findsOneWidget);
      expect(find.text('₹540'), findsOneWidget);
      expect(repository.queriedCustomerId, 'customer-1');
      expect(repository.queriedMembershipCustomerId, 'customer-1');
    },
  );

  testWidgets(
    'OTP opens Business Home and email is collected in registration',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? signedInMobile;
      var signedIn = false;
      var draft = const BusinessRegistrationDraft();
      await tester.pumpWidget(
        MaterialApp(
          theme: portalTheme(),
          home: StatefulBuilder(
            builder: (context, setState) {
              if (signedIn) {
                const workspace = BusinessWorkspaceResolution(
                  status: BusinessWorkspaceStatus.registrationRequired,
                  businessId: 'owner-business',
                );
                return BusinessDashboardScreen(
                  access: const BusinessAccess.none(),
                  repository: _DashboardRecords(),
                  onSignOut: () async => setState(() => signedIn = false),
                  onSwitchToCustomer: () {},
                  setupStatus: BusinessWorkspaceCard(
                    workspace: workspace,
                    hasDraft: draft.exists,
                    onRefresh: () {},
                    onOpenRegistration: () async {
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => BusinessOnboardingScreen(
                            resolution: workspace,
                            onSubmit: (_, _, _, _) async =>
                                throw StateError('Unexpected application'),
                            onRefresh: () async => workspace,
                            loadDraft: () async => draft,
                            onSaveDetails: (details) async {
                              draft = BusinessRegistrationDraft(
                                exists: true,
                                registration: details,
                              );
                            },
                          ),
                        ),
                      );
                      setState(() {});
                    },
                  ),
                );
              }
              return AccessPage(
                authenticate:
                    ({required email, required password, name}) async {
                      fail('Business must use its own sign-in.');
                    },
                authenticateBusiness: (_, _) async =>
                    fail('Owner login must not ask for email.'),
                authenticateBusinessMobile: (mobile) async {
                  signedInMobile = mobile;
                  setState(() => signedIn = true);
                },
                resetBusinessPassword: (_) async {},
                resetPassword: (_) async {},
              );
            },
          ),
        ),
      );

      await tapLabel(tester, "I'm a business");
      expect(find.text('Email address'), findsNothing);
      final mobile = find.byKey(const ValueKey('business-phone'));
      await tester.enterText(mobile, '9876543210');
      await tapLabel(tester, 'Get OTP');
      await tapLabel(tester, 'Login');
      expect(signedInMobile, '9876543210');
      final overview = find.text('Business overview');
      final register = find.text('Register your business');
      expect(overview, findsOneWidget);
      expect(find.text('SETUP CHECKLIST'), findsOneWidget);
      expect(find.text('Bank verification'), findsOneWidget);
      expect(find.text('Customer insights'), findsOneWidget);
      expect(find.text('Total revenue'), findsNothing);
      expect(
        tester.getTopLeft(register).dy,
        greaterThan(tester.getBottomLeft(overview).dy),
      );
      expect(find.text('Sample Company'), findsNothing);
      await tapBusinessTab(tester, 'business-customers');
      expect(
        find.text(
          'Customer records and purchase history become available after business verification.',
        ),
        findsOneWidget,
      );
      await tapBusinessTab(tester, 'business-plans');
      expect(
        find.text(
          'You can create and manage membership plans after business verification.',
        ),
        findsOneWidget,
      );
      await tapBusinessTab(tester, 'business-overview');
      expect(find.byType(TextFormField), findsNothing);

      await tapLabel(tester, 'Register your business');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Legal business name'),
        'Sample Company',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Business email address'),
        'owner@example.com',
      );
      await tapLabel(tester, 'Next');
      await tapLabel(tester, 'Next');
      await tapLabel(tester, 'Next');
      await tapLabel(tester, 'Done');
      await tapLabel(tester, 'Save as Draft');
      expect(draft.registration['businessName'], 'Sample Company');
      expect(draft.registration['businessEmail'], 'owner@example.com');
      expect(find.text('Continue registration'), findsOneWidget);
      expect(find.text('SETUP CHECKLIST'), findsOneWidget);
      final profileAction = find.byTooltip('Profile');
      await tester.ensureVisible(profileAction);
      await tester.pumpAndSettle();
      await tester.tap(profileAction);
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Sign out');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Sign out'),
        ),
      );
      await tester.pumpAndSettle();
      await tapLabel(tester, "I'm a business");
      await tester.enterText(mobile, '9876543210');
      await tapLabel(tester, 'Get OTP');
      await tapLabel(tester, 'Login');
      await tapLabel(tester, 'Continue registration');
      expect(find.text('Sample Company'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Business email address'),
        'updated@example.com',
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Continue registration'), findsOneWidget);
      expect(draft.registration['businessEmail'], 'updated@example.com');
    },
  );

  testWidgets('verification status and approval appear inside Overview', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var workspace = const BusinessWorkspaceResolution(
      status: BusinessWorkspaceStatus.rejected,
      businessId: 'owner-business',
      message: 'Upload a clearer proof of registration.',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: StatefulBuilder(
          builder: (context, setState) {
            final approved =
                workspace.status == BusinessWorkspaceStatus.approved;
            return BusinessDashboardScreen(
              access: approved
                  ? BusinessAccess.fromClaims({
                      'businessId': 'owner-business',
                      'businessRole': 'owner',
                    })
                  : const BusinessAccess.none(),
              onSignOut: () async {},
              onSwitchToCustomer: () {},
              repository: _DashboardRecords(),
              setupStatus: approved
                  ? null
                  : BusinessWorkspaceCard(
                      workspace: workspace,
                      onOpenRegistration: () async {
                        final result = await Navigator.of(context)
                            .push<BusinessWorkspaceResolution>(
                              MaterialPageRoute(
                                builder: (_) => BusinessOnboardingScreen(
                                  resolution: workspace,
                                  onSubmit: (_, _, _, _) async =>
                                      throw StateError(
                                        'Unexpected application',
                                      ),
                                  onRefresh: () async => workspace,
                                ),
                              ),
                            );
                        if (result != null) setState(() => workspace = result);
                      },
                      onRefresh: () => setState(() {
                        workspace = const BusinessWorkspaceResolution(
                          status: BusinessWorkspaceStatus.approved,
                          businessId: 'owner-business',
                        );
                      }),
                    ),
            );
          },
        ),
      ),
    );
    expect(find.text('Business overview'), findsOneWidget);
    expect(
      find.text('Upload a clearer proof of registration.'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
    await tapLabel(tester, 'Update and resubmit');
    expect(find.text('Update business registration'), findsOneWidget);

    // Simulate the result returned by KYC after successful resubmission.
    Navigator.of(tester.element(find.byType(BusinessOnboardingScreen))).pop(
      const BusinessWorkspaceResolution(
        status: BusinessWorkspaceStatus.pending,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Business overview'), findsOneWidget);
    expect(find.text('Pending verification'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    await tapLabel(tester, 'Check verification status');
    expect(find.text('Pending verification'), findsNothing);
    expect(find.text('SETUP CHECKLIST'), findsNothing);
    expect(find.text('Sample Company'), findsOneWidget);
    await tapLabel(tester, 'Revenue analytics');
    expect(find.text('Discount redemptions'), findsOneWidget);
  });

  testWidgets('customer can sign in, reset a password, and register', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final methods = <String>[];
    (String, String)? customerEmailCredentials;
    (String, String?)? registration;
    String? resetEmail;

    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.2)),
          child: child!,
        ),
        home: AccessPage(
          authenticate: ({required email, required password, name}) async {
            if (name == null) {
              customerEmailCredentials = (email, password);
            } else {
              registration = (email, name);
            }
          },
          authenticateBusiness: (_, _) async {},
          authenticateBusinessMobile: (_) async {},
          resetBusinessPassword: (_) async {},
          resetPassword: (email) async => resetEmail = email,
          signInWithGoogle: () async => methods.add('google'),
          signInWithApple: () async => methods.add('apple'),
        ),
      ),
    );
    await tapLabel(tester, "I'm a customer");
    final emailTop = tester.getTopLeft(find.text('Email address')).dy;
    final passwordTop = tester.getTopLeft(find.text('Password')).dy;
    final googleTop = tester.getTopLeft(find.text('Continue with Google')).dy;
    expect(passwordTop, greaterThan(emailTop));
    expect(googleTop, greaterThan(passwordTop));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'customer@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'example-password',
    );
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Sign in');
    expect(customerEmailCredentials, (
      'customer@example.com',
      'example-password',
    ));
    await tapLabel(tester, 'Continue with Google');
    await tapLabel(tester, 'Sign in with Apple');
    expect(methods, ['google', 'apple']);
    await tapLabel(tester, 'Forgot password?');
    expect(find.text('Reset your password'), findsOneWidget);
    await tapLabel(tester, 'Send reset link');
    expect(resetEmail, 'customer@example.com');
    await tapLabel(tester, 'Back to sign in');
    await tapLabel(tester, 'Create an account');
    final fields = find.byType(TextFormField);
    expect(find.text('Full name'), findsOneWidget);
    await tester.enterText(fields.at(0), 'Sample Customer');
    await tester.enterText(fields.at(1), 'customer@example.com');
    await tester.enterText(fields.at(2), 'example-password');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Create account');
    expect(registration, ('customer@example.com', 'Sample Customer'));
  });

  testWidgets('auth headers stay at the top and controls fit or scroll', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final inter = FontLoader('Inter')
        ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
      await inter.load();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1300);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);

    void expectTopHeaderAndCentralControls() {
      final page = tester.widget<AuthPageScaffold>(
        find.byType(AuthPageScaffold),
      );
      final header = tester.getRect(find.byWidget(page.header));
      final content = tester.getRect(find.byWidget(page.content));
      final viewport = tester.getRect(find.byType(CustomScrollView));
      expect(header.top, closeTo(viewport.top + 20, 1));
      expect(content.top, greaterThanOrEqualTo(header.bottom + 24));
      expect(content.center.dx, closeTo(viewport.center.dx, 1));
      expect(
        content.center.dy,
        inInclusiveRange(
          viewport.top + viewport.height * .35,
          viewport.top + viewport.height * .67,
        ),
      );
      final back = find.byTooltip('Back');
      if (back.evaluate().isNotEmpty) {
        expect(tester.getTopLeft(back).dy, closeTo(header.top, 1));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: AccessPage(
          authenticate: ({required email, required password, name}) async =>
              fail('Opening the form must not sign in.'),
          authenticateBusiness: (_, _) async =>
              fail('Opening the form must not sign in.'),
          authenticateBusinessMobile: (_) async =>
              fail('Opening the form must not sign in.'),
          resetBusinessPassword: (_) async {},
          resetPassword: (_) async {},
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Welcome to Subberry'), findsOneWidget);
    expect(find.text('Shop. Return. Get rewarded.'), findsOneWidget);
    expect(find.byType(SubberryMark), findsOneWidget);
    expect(find.text('Local rewards'), findsNothing);
    expect(find.text('Your next local reward'), findsNothing);
    final roleCards = find.byType(AuthRoleButton);
    expect(roleCards, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      final surface = find.descendant(
        of: roleCards.at(index),
        matching: find.byType(Material),
      );
      expect(tester.widget<Material>(surface).color, const Color(0xFFC9C0F8));
    }
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      SubberryPalette.ivory,
    );
    expectTopHeaderAndCentralControls();
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Explore as a guest'), findsNothing);
    await tapLabel(tester, "I'm a customer");
    expect(find.text('Welcome back!'), findsOneWidget);
    expectTopHeaderAndCentralControls();
    expect(
      tester
          .widget<TextField>(find.byType(TextField).first)
          .decoration!
          .enabledBorder,
      isA<OutlineInputBorder>(),
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Subberry'), findsOneWidget);
    await tapLabel(tester, "I'm a business");
    expect(find.byKey(const ValueKey('business-phone')), findsOneWidget);
    expect(find.text('Welcome, partner.'), findsOneWidget);
    expect(find.text('+91'), findsOneWidget);
    expectTopHeaderAndCentralControls();

    tester.view.physicalSize = const Size(1366, 848);
    await tester.pumpAndSettle();
    final desktopPage = tester.widget<AuthPageScaffold>(
      find.byType(AuthPageScaffold),
    );
    final desktopHeader = tester.getRect(find.byWidget(desktopPage.header));
    expect(desktopHeader.width, 400);
    expect(desktopHeader.center.dx, 683);
    expectTopHeaderAndCentralControls();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expectTopHeaderAndCentralControls();
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expectTopHeaderAndCentralControls();
    final scrollView = find.byType(Scrollable);
    expect(
      tester.state<ScrollableState>(scrollView).position.maxScrollExtent,
      0,
    );
    await tapLabel(tester, "I'm a business");

    tester.view.physicalSize = const Size(320, 440);
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final otp = find.text('Get OTP');
    await tester.ensureVisible(otp);
    await tester.pumpAndSettle();
    expect(otp.hitTestable(), findsOneWidget);
    await tapLabel(tester, 'Sign in with email');
    expect(find.text('Business email login'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
