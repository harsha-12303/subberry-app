import 'package:customer_business_portal/business/models/business_application.dart';
import 'package:customer_business_portal/business/models/business_kyc.dart';
import 'package:customer_business_portal/business/screens/business_bank_review_screen.dart';
import 'package:customer_business_portal/business/screens/business_payment_verification.dart';
import 'package:customer_business_portal/business/screens/business_verification_admin_screen.dart';
import 'package:customer_business_portal/business/services/business_applications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    Future<void> showStatus(String status, {bool checking = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BusinessPaymentVerificationCard(
                payment: {'status': status},
                loading: false,
                checking: checking,
                onOpen: () {},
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
    expect(find.text('Submit bank details'), findsOneWidget);
    expect(find.text('Check status'), findsNothing);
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
            openDocument: (businessId, kind) async {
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
