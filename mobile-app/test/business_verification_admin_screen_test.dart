import 'dart:async';

import 'package:customer_business_portal/business/models/business_application.dart';
import 'package:customer_business_portal/business/models/business_kyc.dart';
import 'package:customer_business_portal/business/screens/business_account_screen.dart';
import 'package:customer_business_portal/business/screens/business_bank_review_screen.dart';
import 'package:customer_business_portal/business/screens/business_payment_verification.dart';
import 'package:customer_business_portal/business/screens/business_verification_admin_screen.dart';
import 'package:customer_business_portal/business/services/business_applications.dart';
import 'package:customer_business_portal/portal_theme.dart';
import 'package:customer_business_portal/subberry_theme.dart';
import 'package:customer_business_portal/support/support_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the admin support route uses the Subberry palette', (
    tester,
  ) async {
    const inboxTitle = 'Support Inbox';
    await tester.pumpWidget(
      MaterialApp(
        theme: portalTheme(),
        home: Builder(
          builder: (context) => BusinessVerificationAdminScreen(
            loadApplications: () async => [],
            onSupportInbox: () => openSupportPage(
              context,
              Scaffold(appBar: AppBar(title: const Text(inboxTitle))),
            ),
            reviewApplication: (_, _, _) async {},
            openDocument: (_, _, {profileEditRevision}) async {},
            onSignOut: () {},
          ),
        ),
      ),
    );
    final entry = find.widgetWithIcon(IconButton, Icons.support_agent_outlined);
    expect(tester.widget<IconButton>(entry).color, SubberryPalette.navy);
    await tester.tap(entry);
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.text(inboxTitle)));
    expect(theme.colorScheme.primary, SubberryPalette.navy);
    expect(theme.colorScheme.primaryContainer, SubberryPalette.lavenderTint);
    expect(theme.listTileTheme.iconColor, SubberryPalette.navy);
  });

  testWidgets('the owner profile fills missing fields from registration', (
    tester,
  ) async {
    final contact = Completer<({String? name, String? email})>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BusinessAccountScreen(
            roleLabel: 'Business owner',
            onSignOut: () async {},
            phoneNumber: '+919876543210',
            businessId: 'approved-business',
            loadRegisteredContact: () => contact.future,
          ),
        ),
      ),
    );
    expect(find.text('Loading…'), findsNWidgets(2));
    contact.complete((name: 'Sample Owner', email: 'owner@example.com'));
    await tester.pumpAndSettle();
    expect(find.text('Sample Owner'), findsOneWidget);
    expect(find.text('owner@example.com'), findsOneWidget);
    expect(find.text('+919876543210'), findsOneWidget);
  });

  testWidgets('the bank verification card opens and submits the bank form', (
    tester,
  ) async {
    final applications = _BankVerificationApplications();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return BusinessPaymentVerificationCard(
                payment: null,
                loading: false,
                onOpen: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => BusinessBankVerificationScreen(
                      applications: applications,
                      businessId: 'approved-business',
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('Bank account'), findsOneWidget);
    await tester.tap(find.text('Verify bank account'));
    await tester.pumpAndSettle();
    final values = {
      'Account Holder Name (optional)': 'Sample Owner',
      'Bank Name (optional)': 'Sample Bank',
      'Account Number (optional)': '001234567890',
      'Confirm Account Number (optional)': '001234567891',
      'IFSC Code (optional)': 'hdfc0000053',
    };
    for (final entry in values.entries) {
      await tester.enterText(
        find.widgetWithText(TextFormField, entry.key),
        entry.value,
      );
    }
    final submit = find.text('Submit bank details');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('The account numbers do not match.'), findsOneWidget);
    expect(find.text('Enter your UPI ID.'), findsOneWidget);
    expect(applications.submission, isNull);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm Account Number (optional)'),
      '001234567890',
    );
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter your UPI ID.'), findsOneWidget);
    expect(applications.submission, isNull);

    final upiField = find.widgetWithText(TextFormField, 'UPI ID');
    await tester.enterText(upiField, 'invalid');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid UPI ID.'), findsOneWidget);
    expect(applications.submission, isNull);

    await tester.enterText(upiField, '  sample.owner@bank  ');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(applications.submission, [
      'approved-business',
      'Sample Owner',
      'Sample Bank',
      '001234567890',
      '001234567890',
      'HDFC0000053',
      'sample.owner@bank',
    ]);
  });

  testWidgets('an owner can submit the form with only a UPI ID', (
    tester,
  ) async {
    final applications = _BankVerificationApplications();
    await tester.pumpWidget(
      MaterialApp(
        home: BusinessBankVerificationScreen(
          applications: applications,
          businessId: 'approved-business',
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'UPI ID'),
      'sample.owner@bank',
    );
    final submit = find.text('Submit bank details');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(applications.submission, [
      'approved-business',
      '',
      '',
      '',
      '',
      '',
      'sample.owner@bank',
    ]);
  });

  testWidgets('pending bank verification offers a status check', (
    tester,
  ) async {
    var checks = 0;
    var opens = 0;
    Future<void> showStatus(String status, {bool checking = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BusinessPaymentVerificationCard(
                payment: {'status': status},
                loading: false,
                checking: checking,
                onOpen: () => opens++,
                onRefresh: () => checks++,
              ),
            ),
          ),
        );

    await showStatus('pending');
    expect(find.text('Pending bank verification'), findsOneWidget);
    expect(find.text('Verify bank account'), findsNothing);
    await tester.tap(find.text('Check status'));
    expect(checks, 1);

    await showStatus('pending', checking: true);
    final checkingButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Checking…'),
    );
    expect(checkingButton.onPressed, isNull);

    await showStatus('verified');
    expect(find.text('Verified'), findsOneWidget);
    expect(find.text('View bank details'), findsNothing);
    expect(find.text('Check status'), findsNothing);
    await tester.tap(find.text('Bank account'));
    expect(opens, 1);
  });

  testWidgets('an owner edits verified details and submits them for review', (
    tester,
  ) async {
    final applications = _BankVerificationApplications();
    Future<void> showCard({String? reviewStatus, bool owner = true}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => BusinessPaymentVerificationCard(
                  payment: {
                    'status': 'verified',
                    'accountSummaryAvailable': true,
                    'summaryReviewStatus': reviewStatus,
                    'summaryReviewMessage': 'Please verify the UPI ID.',
                  },
                  loading: false,
                  onOpen: owner
                      ? () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => BusinessBankDetailsScreen(
                              applications: applications,
                              businessId: 'approved-business',
                              reviewPending: reviewStatus == 'pending',
                            ),
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        );

    await showCard(owner: false);
    expect(find.text('View bank details'), findsNothing);
    await tester.tap(find.text('Bank account'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Bank details'), findsNothing);
    await showCard(reviewStatus: 'pending');
    expect(find.text('Your bank details are under review.'), findsOneWidget);
    await tester.tap(find.text('Bank account'));
    await tester.pumpAndSettle();
    expect(find.text('Sample Bank'), findsOneWidget);
    expect(find.text('Edit bank details'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await showCard(reviewStatus: 'rejected');
    expect(find.text('Please verify the UPI ID.'), findsOneWidget);
    expect(find.text('Edit bank details'), findsNothing);
    await tester.tap(find.text('Verified'));
    await tester.pumpAndSettle();
    expect(find.text('•••• 7890'), findsOneWidget);
    expect(find.text('sample.owner@bank'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.text('Edit bank details'));
    await tester.pumpAndSettle();

    expect(find.text('Sample Bank'), findsOneWidget);
    expect(find.text('sample.owner@bank'), findsOneWidget);
    expect(
      find.text(
        'Current account ends in 7890. Enter a new account number to replace it.',
      ),
      findsOneWidget,
    );
    final submit = find.text('Submit changes for verification');
    await tester.drag(find.byType(ListView), const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      find.text('Change a bank detail before submitting.'),
      findsOneWidget,
    );
    expect(applications.submission, isNull);

    final upiField = find.widgetWithText(TextFormField, 'UPI ID');
    final accountField = find.widgetWithText(
      TextFormField,
      'Account Number (optional)',
    );
    await tester.enterText(upiField, 'updated.owner@bank');
    await tester.enterText(accountField, '999988887777');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(find.text('Confirm bank changes'), findsOneWidget);
    expect(find.text('• Account number (ends in 7777)'), findsOneWidget);
    expect(find.text('• UPI ID'), findsOneWidget);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('999988887777'),
      ),
      findsNothing,
    );
    expect(applications.submission, isNull);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('updated.owner@bank'), findsOneWidget);
    await tester.enterText(accountField, '');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('• UPI ID'), findsOneWidget);
    expect(find.textContaining('ends in 7777'), findsNothing);
    await tester.tap(find.text('Confirm and submit'));
    await tester.pumpAndSettle();
    expect(applications.submission, [
      'approved-business',
      'Sample Owner',
      'Sample Bank',
      '',
      '',
      'HDFC0000053',
      'updated.owner@bank',
    ]);
    expect(find.text('Bank account'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('a reviewer opens bank details and records the decision', (
    tester,
  ) async {
    final applications = _BankVerificationApplications();
    await tester.pumpWidget(
      MaterialApp(home: BusinessBankReviewScreen(applications: applications)),
    );
    await tester.pumpAndSettle();
    expect(find.text('001234567890'), findsNothing);
    await tester.tap(find.text('Sample Business'));
    await tester.pumpAndSettle();
    expect(find.text('001234567890'), findsOneWidget);
    expect(find.text('sample.owner@bank'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(applications.decision, 'approved');
    expect(find.text('No bank accounts awaiting review.'), findsOneWidget);
  });

  test('review application parses private PAN and KYC details', () {
    final application = BusinessApplication.fromCallableData({
      'businessId': 'business-1',
      'name': 'Sample Business',
      'category': 'Retail',
      'contactEmail': 'business@example.com',
      'ownerEmail': 'owner@example.com',
      'pan': 'ABCDE1234F',
      'kycDetails': {
        'email': 'kyc@example.com',
        'accountNumber': '00123456789',
      },
      'kycDocuments': ['pan'],
    });

    expect(application.pan, 'ABCDE1234F');
    expect(application.contactEmail, 'business@example.com');
    expect(application.ownerEmail, 'owner@example.com');
    expect(application.kycDetails, {
      'email': 'kyc@example.com',
      'accountNumber': '00123456789',
    });
    expect(application.kycDocuments, [BusinessKycKind.pan]);
  });

  testWidgets(
    'reviewer can open an uploaded KYC document from its eye button',
    (tester) async {
      String? openedDocument;
      await tester.pumpWidget(
        MaterialApp(
          home: BusinessVerificationAdminScreen(
            loadApplications: () async => [
              const BusinessApplication(
                businessId: 'business-1',
                name: 'Sample Business',
                category: 'Retail',
                contactEmail: 'business@example.com',
                ownerEmail: 'owner@example.com',
                pan: 'ABCDE1234F',
                kycDetails: {
                  'email': 'kyc@example.com',
                  'accountNumber': '00123456789',
                },
                kycDocuments: [BusinessKycKind.pan],
              ),
            ],
            reviewApplication: (_, _, _) async {},
            openDocument: (businessId, kind, {profileEditRevision}) async {
              openedDocument = '$businessId:${kind.key}';
            },
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Business ID: business-1'), findsOneWidget);
      expect(find.text('Business email: business@example.com'), findsOneWidget);
      expect(
        find.text('Owner account email: owner@example.com'),
        findsOneWidget,
      );
      expect(find.text('PAN: ABCDE1234F'), findsOneWidget);
      expect(find.text('KYC email: kyc@example.com'), findsOneWidget);
      expect(find.text('Bank account number: 00123456789'), findsOneWidget);
      final eyeButton = find.byTooltip('View PAN');
      expect(eyeButton, findsOneWidget);
      await tester.ensureVisible(eyeButton);
      await tester.tap(eyeButton);
      await tester.pumpAndSettle();

      expect(openedDocument, 'business-1:pan');
    },
  );
}

class _BankVerificationApplications implements BusinessApplications {
  List<String>? submission;
  String? decision;

  @override
  Future<BusinessBankAccountSummary?> loadOwnBankAccount(
    String businessId,
  ) async => (
    accountHolderName: 'Sample Owner',
    bankName: 'Sample Bank',
    accountNumberLast4: '7890',
    ifsc: 'HDFC0000053',
    upiId: 'sample.owner@bank',
  );

  @override
  Future<List<BusinessBankReview>> listBankReviews() async => [
    if (decision == null)
      (
        businessId: 'approved-business',
        businessName: 'Sample Business',
        reference: 'test-reference',
      ),
  ];

  @override
  Future<BusinessBankAccount> loadBankReview(BusinessBankReview review) async =>
      (
        accountHolderName: 'Sample Owner',
        bankName: 'Sample Bank',
        accountNumber: '001234567890',
        ifsc: 'HDFC0000053',
        upiId: 'sample.owner@bank',
      );

  @override
  Future<void> reviewBankAccount(
    BusinessBankReview review, {
    required String decision,
    required String remarks,
  }) async {
    this.decision = decision;
  }

  @override
  Future<void> verifyBankAccount({
    required String businessId,
    required String accountHolderName,
    required String bankName,
    required String accountNumber,
    required String confirmAccountNumber,
    required String ifsc,
    required String upiId,
  }) async {
    submission = [
      businessId,
      accountHolderName,
      bankName,
      accountNumber,
      confirmAccountNumber,
      ifsc,
      upiId,
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
