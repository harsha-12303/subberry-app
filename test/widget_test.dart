import 'dart:async';
import 'dart:typed_data';

import 'package:customer_business_portal/access_page.dart';
import 'package:customer_business_portal/business/design/business_registration_theme.dart';
import 'package:customer_business_portal/business/models/business_access.dart';
import 'package:customer_business_portal/business/models/business_kyc.dart';
import 'package:customer_business_portal/business/models/business_management.dart';
import 'package:customer_business_portal/business/screens/business_customers_screen.dart';
import 'package:customer_business_portal/business/screens/business_dashboard_screen.dart';
import 'package:customer_business_portal/business/screens/business_onboarding_screen.dart';
import 'package:customer_business_portal/business/screens/business_profile_editor.dart';
import 'package:customer_business_portal/business/screens/business_subscriptions_screen.dart';
import 'package:customer_business_portal/business/screens/business_workspace_card.dart';
import 'package:customer_business_portal/business/services/business_applications.dart';
import 'package:customer_business_portal/business/services/firestore_repository.dart';
import 'package:customer_business_portal/portal_theme.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter_test/flutter_test.dart';

Future<void> tapLabel(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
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
  });

  final Stream<List<FirestoreDocument>>? transactions;
  final Stream<FirestoreDocument?>? businessRecords;
  final Stream<List<FirestoreDocument>>? customers;
  final Stream<List<FirestoreDocument>>? loyaltyMembers;
  String? queriedCustomerId;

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
      customers ?? Stream.value([]);

  @override
  Stream<List<FirestoreDocument>> watchBusinessLoyaltyMembers(
    String businessId,
  ) => loyaltyMembers ?? Stream.value([]);

  @override
  Stream<List<FirestoreDocument>> watchBusinessSubscriptions(
    String businessId,
  ) => Stream.value([]);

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
  _MembershipRecords({this.plans = const []});

  final List<FirestoreDocument> plans;
  BusinessMembershipPlan? savedPlan;
  String? editedPlanId;

  @override
  Stream<List<FirestoreDocument>> watchBusinessPlans(
    String businessId, {
    bool includePurchaseMemberships = false,
  }) => Stream.value(plans);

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
  for (final editing in [false, true]) {
    testWidgets(
      '${editing ? 'editing' : 'creating'} a membership uses the fixed ₹1 fee',
      (tester) async {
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

        const feeKey = ValueKey('Membership Fee (Annual)');
        expect(find.text('Plan details'), findsNothing);
        expect(find.text('Validity'), findsNothing);
        expect(find.byKey(feeKey), findsNothing);
        expect(find.text('Discount settings'), findsOneWidget);
        expect(find.text('Reward progression'), findsOneWidget);
        expect(find.text('Inactivity rule'), findsOneWidget);
        expect(find.text('Membership Availability'), findsOneWidget);

        final minimumBill = find.byKey(
          const ValueKey('Minimum Purchase Amount'),
        );
        final save = find.widgetWithText(
          FilledButton,
          editing ? 'Save Membership' : 'Create Membership',
        );
        if (!editing) {
          await tester.enterText(minimumBill, '0');
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(
            find.text('Enter an amount greater than zero.'),
            findsOneWidget,
          );
          expect(repository.savedPlan, isNull);
        }
        await tester.enterText(minimumBill, '200');
        await tapLabel(tester, 'Preview');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Membership preview'), findsOneWidget);
        expect(find.text('₹1 / year'), findsOneWidget);
        expect(repository.savedPlan, isNull);
        await tapLabel(tester, 'Close');

        await tester.tap(save);
        await tester.pumpAndSettle();
        final terms = repository.savedPlan?.discountTerms;
        expect(repository.editedPlanId, editing ? 'existing-plan' : null);
        expect(tester.widget<FilledButton>(createButton).enabled, isFalse);
        expect(repository.savedPlan?.enabled, isFalse);
        expect(terms?.basePricePaise, 100);
        expect(terms?.minimumBillPaise, 20000);
        expect(terms?.validity, (value: 1, unit: MembershipDurationUnit.years));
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
      expect(find.text('Done').hitTestable(), findsOneWidget);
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
      await tapLabel(tester, 'Done');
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

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'invalid',
    );
    await tapLabel(tester, 'Done');
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.tap(step('address'));
    await tester.pumpAndSettle();
    expect(find.text('Registered business address'), findsOneWidget);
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
    await tapLabel(tester, 'Done');
    expect(status('address').selected, isTrue);
    await tapLabel(tester, 'Done');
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

    transactions.add([]);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading total revenue'), findsNothing);
    expect(find.text('₹0'), findsWidgets);
  });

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
    await tapLabel(tester, 'Done');
    expect(find.text('Enter your business name.'), findsOneWidget);
    expect(find.text('Submit for verification'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Legal business name'),
      'Name Only Business',
    );
    await tapLabel(tester, 'Done');
    expect(find.text('1 of 4 completed'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.text('Owner Details'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'invalid',
    );
    await tapRegistrationStep(tester, 'address');
    expect(find.text('Country'), findsNothing);
    await tapLabel(tester, 'Done');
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
    await tapLabel(tester, 'Continue as Business');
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

    await tapLabel(tester, 'Email login');
    expect(find.text('Business Email Login'), findsOneWidget);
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
    await tapLabel(tester, 'Sign in');
    expect(businessEmailCredentials, (
      'reviewer@example.com',
      'example-password',
    ));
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
            repository: _DashboardRecords(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sample Company'), findsWidgets);
      expect(find.text('Business overview'), findsOneWidget);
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

  testWidgets(
    'customers render before loyalty and load scoped purchase history',
    (tester) async {
      final customers = StreamController<List<FirestoreDocument>>();
      addTearDown(customers.close);
      final loyalty = StreamController<List<FirestoreDocument>>();
      addTearDown(loyalty.close);
      final repository = _DashboardRecords(
        customers: customers.stream,
        loyaltyMembers: loyalty.stream,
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
      expect(repository.queriedCustomerId, 'customer-1');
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

      await tapLabel(tester, 'Continue as Business');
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
      await tapLabel(tester, 'Done');
      await tapLabel(tester, 'Done');
      await tapLabel(tester, 'Done');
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
      await tapLabel(tester, 'Continue as Business');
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

  testWidgets('customer can use Google, Apple, or email registration', (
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
          resetPassword: (_) async {},
          signInWithGoogle: () async => methods.add('google'),
          signInWithApple: () async => methods.add('apple'),
        ),
      ),
    );
    await tapLabel(tester, 'Continue as Customer');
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
    await tapLabel(tester, 'Sign in');
    expect(customerEmailCredentials, (
      'customer@example.com',
      'example-password',
    ));
    await tapLabel(tester, 'Continue with Google');
    await tapLabel(tester, 'Sign in with Apple');
    expect(methods, ['google', 'apple']);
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

  testWidgets('welcome offers customer and business login', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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

    expect(find.text('Welcome to Subberry'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Explore as a guest'), findsNothing);
    await tapLabel(tester, 'Continue as Customer');
    expect(find.text('Customer Sign In'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Subberry'), findsOneWidget);
    await tapLabel(tester, 'Continue as Business');
    expect(find.byKey(const ValueKey('business-phone')), findsOneWidget);
  });
}
