import 'dart:async';
import 'dart:convert';

import 'package:customer_business_portal/accounts.dart';
import 'package:customer_business_portal/customer/customer_view_model.dart';
import 'package:customer_business_portal/customer/data/customer_experience_repository.dart';
import 'package:customer_business_portal/customer/models/customer_membership.dart';
import 'package:customer_business_portal/customer/screens/customer_membership_screens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Pay Bill only shows a total after a valid zero-discount bill', (
    tester,
  ) async {
    final repository = _BillRepository(discountPaise: 0);
    final model = CustomerViewModel(uid: 'customer', repository: repository);
    addTearDown(model.dispose);
    final membership = CustomerMembership.fromMap('active-bill-member', {
      'businessName': 'Blue Sprout Cafe',
      'plan': _BillRepository.plan,
      'status': 'active',
      'currentDiscount': 0,
      'expiryDate': DateTime.now()
          .add(const Duration(days: 1))
          .millisecondsSinceEpoch,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: CustomerPayBillScreen(model: model, membership: membership),
      ),
    );

    final amount = find.widgetWithText(TextField, 'Bill amount');
    expect(find.text('Blue Sprout Cafe'), findsOneWidget);
    expect(find.text('₹'), findsOneWidget);
    expect(find.text('0% off'), findsNothing);
    expect(find.text('Estimated total'), findsNothing);
    expect(find.text('Total payable'), findsNothing);

    await tester.enterText(amount, '100');
    await tester.pump();
    expect(find.text('Estimated total'), findsOneWidget);
    expect(find.text('Payment method'), findsNothing);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Total payable'), findsOneWidget);
    expect(find.text('Membership discount'), findsNothing);
    expect(find.text('Total payable'), findsOneWidget);
    expect(repository.billRequests, isEmpty);

    await tester.enterText(amount, '');
    await tester.pumpAndSettle();
    expect(find.text('Total payable'), findsNothing);
    expect(find.text('Payment method'), findsNothing);
  });

  for (final method in ['upi', 'card', 'netbanking']) {
    testWidgets(
      'Pay Bill uses the Custom SDK for $method',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        tester.view.physicalSize = const Size(900, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = _BillRepository();
        final model = CustomerViewModel(
          uid: 'bill-customer',
          repository: repository,
          profile: AccountProfile(
            role: AccountRole.customer,
            name: 'Priya',
            email: 'priya@example.test',
            mobile: method == 'card' ? '' : '9000000000',
            location: method == 'card' ? '' : 'Mumbai',
          ),
          saveProfile: (_) async {},
        );
        addTearDown(model.dispose);
        final submissions = <Map>[];
        final fallbackCalls = <String>[];
        final appIcons = Completer<Map<String, Uint8List>>();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const upiChannel = MethodChannel('subberry/upi');
        final iconPng = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQAB'
          'DQottAAAAABJRU5ErkJggg==',
        );
        messenger.setMockMethodCallHandler(upiChannel, (call) async {
          fallbackCalls.add(call.method);
          if (call.method == 'appIcons') {
            expect(call.arguments['packages'], [
              'com.google.android.apps.nbu.paisa.user',
            ]);
            return appIcons.future;
          }
          expect(call.method, 'listApps');
          return {'com.google.android.apps.nbu.paisa.user': 'Google Pay'};
        });
        addTearDown(() => messenger.setMockMethodCallHandler(upiChannel, null));
        _mockRazorpay((call) async {
          switch (call.method) {
            case 'getAppsWhichSupportUpi':
              return defaultTargetPlatform == TargetPlatform.iOS
                  ? ['tez']
                  : <String, String>{};
            case 'initilizeSDK':
              return null;
            case 'getPaymentMethods':
              return {
                'netbanking': {'HDFC': 'HDFC Bank'},
              };
            case 'submit':
              submissions.add(call.arguments as Map);
              return {
                'razorpay_order_id': 'order_test',
                'razorpay_payment_id': 'pay_bill',
                'razorpay_signature': 'signed-by-razorpay',
              };
            default:
              fail('Unexpected Custom SDK method ${call.method}');
          }
        });
        _mockRazorpay(
          (call) async => fail('Bill opened managed checkout'),
          managed: true,
        );
        final member = CustomerMembership.fromMap('active-bill-member', {
          'businessId': 'cafe',
          'businessName': 'Blue Sprout Cafe',
          'plan': _BillRepository.plan,
          'status': 'active',
          'currentDiscount': 5,
          'expiryDate': DateTime.now()
              .add(const Duration(days: 1))
              .millisecondsSinceEpoch,
        });
        await tester.pumpWidget(
          MaterialApp(
            home: CustomerPayBillScreen(model: model, membership: member),
          ),
        );
        final pay = find.widgetWithText(FilledButton, 'Pay');
        final amount = find.widgetWithText(TextField, 'Bill amount');
        await tester.enterText(amount, '200');
        await tester.pump();
        expect(tester.widget<FilledButton>(pay).onPressed, isNull);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        expect(find.text('Membership discount'), findsOneWidget);
        expect(find.text('Total payable'), findsOneWidget);
        expect(find.text('Payment method'), findsOneWidget);
        expect(find.text('Pay Bill'), findsOneWidget);
        expect(find.text('Bill checkout'), findsNothing);
        expect(repository.billRequests, isEmpty);
        if (method == 'card') {
          await _tapText(tester, 'Pay ₹190');
          await _tapText(tester, 'Update profile');
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Mobile number'),
            '+91 90000-00000',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Location'),
            'Mumbai',
          );
          await _tapText(tester, 'Save');
          expect(find.text('Pay Bill'), findsOneWidget);
          expect(tester.widget<TextField>(amount).controller?.text, '200');
          expect(repository.billRequests, isEmpty);
        }
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Pay ₹190'),
              )
              .onPressed,
          isNull,
        );
        expect(find.text('Payment verified'), findsNothing);
        expect(find.text('Business UPI ID'), findsNothing);

        switch (method) {
          case 'upi':
            repository.completePayment = false;
            await _tapText(tester, 'UPI');
            final appRow = find.ancestor(
              of: find.text('Google Pay'),
              matching: find.byType(ListTile),
            );
            final appIcon = find.descendant(
              of: appRow,
              matching: find.byType(Image),
            );
            expect(appIcon, findsNothing);
            await _tapText(tester, 'Google Pay');
            if (defaultTargetPlatform == TargetPlatform.android) {
              appIcons.complete({
                'com.google.android.apps.nbu.paisa.user': iconPng,
              });
              await tester.pumpAndSettle();
              expect(appIcon, findsOneWidget);
            }
            expect(submissions, isEmpty);
            await tester.enterText(amount, '250');
            await tester.pump();
            expect(tester.widget<FilledButton>(pay).onPressed, isNull);
            expect(find.text('Pay ₹190'), findsNothing);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
          case 'card':
            await _tapText(tester, 'Credit or debit card');
            expect(submissions, isEmpty);
            await tester.enterText(
              find.widgetWithText(TextFormField, 'Name on card'),
              'Priya',
            );
            await tester.enterText(
              find.widgetWithText(TextFormField, 'Card number'),
              '4100280000001007',
            );
            await tester.enterText(
              find.widgetWithText(TextFormField, 'Expiry (MMYY)'),
              '1235',
            );
            await tester.enterText(
              find.widgetWithText(TextFormField, 'Security code'),
              '123',
            );
          case 'netbanking':
            await _tapText(tester, 'Net banking');
            await tester.tap(find.byKey(const ValueKey('checkout-bank')));
            await tester.pumpAndSettle();
            await _tapText(tester, 'HDFC Bank');
        }
        final isUpi = method == 'upi';
        if (isUpi) repository.orderDiscountPaise = 1500;
        await _tapText(tester, isUpi ? 'Pay ₹240' : 'Pay ₹190');
        if (isUpi) {
          expect(submissions, isEmpty);
          expect(
            find.text('The total changed. Review it before paying.'),
            findsOneWidget,
          );
          await _tapText(tester, 'Pay ₹235');
        }
        final bill = repository.billRequests.single;
        expect(bill.$1, member.id);
        expect(bill.$2, isUpi ? 25000 : 20000);
        expect(bill.$3, matches(RegExp(r'^[0-9a-f]{32}$')));
        final options = submissions.single;
        expect(
          fallbackCalls,
          method == 'upi' && defaultTargetPlatform == TargetPlatform.android
              ? ['listApps', 'appIcons']
              : isEmpty,
        );
        expect(options['method'], method);
        expect(options['key'], 'rzp_live_example');
        expect(options['order_id'], 'order_test');
        expect(options['amount'], isUpi ? 23500 : 19000);
        expect(options['display_logo'], '0');
        expect(
          options['contact'],
          method == 'card' ? '+919000000000' : '9000000000',
        );
        switch (method) {
          case 'upi':
            expect(options['_[flow]'], 'intent');
            expect(
              options['upi_app_package_name'],
              defaultTargetPlatform == TargetPlatform.iOS
                  ? 'tez'
                  : 'com.google.android.apps.nbu.paisa.user',
            );
          case 'card':
            expect(options['card[number]'], '4100280000001007');
            expect(options['card[expiry_year]'], 35);
            expect(options['card[cvv]'], '123');
          case 'netbanking':
            expect(options['bank'], 'HDFC');
        }
        expect(repository.verifiedCallback?.paymentId, 'pay_bill');
        if (method == 'upi') {
          expect(find.text('Payment verified'), findsNothing);
          repository.completePayment = true;
          await _tapText(tester, 'Check payment status');
        }
        expect(find.text('Payment verified'), findsOneWidget);
        expect(find.text('Bill receipt'), findsOneWidget);
        expect(find.text('Spend Rewards credited'), findsOneWidget);
        expect(
          find.text('This bill payment counted toward your streak.'),
          findsOneWidget,
        );
        expect(find.text('6.25%'), findsOneWidget);
        expect(
          find.text('Available on future eligible bills.'),
          findsOneWidget,
        );
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  }
}

Future<void> _tapText(WidgetTester tester, String label) async {
  final text = find.text(label).hitTestable();
  if (text.evaluate().isEmpty) {
    await tester.ensureVisible(find.text(label).first);
    await tester.pumpAndSettle();
  }
  await tester.tap(text.first);
  await tester.pumpAndSettle();
}

void _mockRazorpay(
  Future<dynamic> Function(MethodCall) handler, {
  bool managed = false,
}) {
  final channel = MethodChannel(
    managed ? 'razorpay_flutter' : 'razorpay_flutter_customui',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

class _BillRepository implements CustomerExperienceRepository {
  _BillRepository({this.discountPaise = 1000});

  static const plan = {'id': 'annual', 'name': 'Annual', 'pricePaise': 100};
  final int discountPaise;
  int? orderDiscountPaise;
  final billRequests = <(String, int, String)>[];
  MembershipPaymentCallback? verifiedCallback;
  bool completePayment = true;
  String _status = 'ready';
  late CustomerBillQuote _bill;

  @override
  bool get testMode => false;

  @override
  Future<CustomerBillQuote> quoteBill(
    String membershipId,
    int amountPaise,
  ) async => (
    amountPaise: amountPaise,
    discountPaise: discountPaise,
    payablePaise: amountPaise - discountPaise,
    eligible: true,
  );

  @override
  Future<MembershipCheckout> prepareBillCheckout(
    String membershipId,
    int amountPaise,
    String attemptId,
  ) async {
    billRequests.add((membershipId, amountPaise, attemptId));
    final discount = orderDiscountPaise ?? discountPaise;
    _bill = (
      amountPaise: amountPaise,
      discountPaise: discount,
      payablePaise: amountPaise - discount,
      eligible: true,
    );
    return _checkout();
  }

  @override
  Future<MembershipCheckout> verifyCheckout(
    String checkoutId, {
    MembershipPaymentCallback? callback,
    MembershipUpiContact? upi,
    String? outcome,
    bool starting = false,
  }) async {
    expect(checkoutId, 'bill-checkout');
    expect(upi, isNull);
    if (callback != null) {
      verifiedCallback = callback;
      _status = 'pending';
    }
    if (_status == 'pending' && completePayment) _status = 'succeeded';
    return _checkout();
  }

  MembershipCheckout _checkout() => MembershipCheckout.fromMap({
    'checkoutId': 'bill-checkout',
    'orderId': 'order_test',
    'status': _status,
    'keyId': 'rzp_live_example',
    'testMode': false,
    'amountPaise': _bill.payablePaise,
    'businessName': 'Blue Sprout Cafe',
    'plan': plan,
    if (_status == 'succeeded')
      'rewardProgress': {
        'spendPaise': _bill.payablePaise,
        'visit': 'counted',
        'discountBefore': 5,
        'discountAfter': 6.25,
      },
    'bill': {
      'amountPaise': _bill.amountPaise,
      'discountPaise': _bill.discountPaise,
      'payablePaise': _bill.payablePaise,
      'eligible': _bill.eligible,
    },
  });

  @override
  Object? noSuchMethod(Invocation invocation) =>
      fail('Unexpected bill repository call: ${invocation.memberName}');
}
