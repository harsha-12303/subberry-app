import 'dart:async';

import 'package:customer_business_portal/customer/customer_view_model.dart';
import 'package:customer_business_portal/accounts.dart';
import 'package:customer_business_portal/customer/data/customer_experience_repository.dart';
import 'package:customer_business_portal/customer/models/customer_business.dart';
import 'package:customer_business_portal/customer/models/customer_membership.dart';
import 'package:customer_business_portal/customer/screens/customer_account_screens.dart';
import 'package:customer_business_portal/customer/screens/customer_components.dart';
import 'package:customer_business_portal/customer/screens/customer_shell.dart';
import 'package:customer_business_portal/customer/screens/customer_membership_screens.dart';
import 'package:customer_business_portal/subberry_tab_navigation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('live account activity hides test purchases and linked notices', (
    tester,
  ) async {
    final repository = _CustomerRepository(testMode: false);
    final model = CustomerViewModel(uid: 'customer', repository: repository);
    addTearDown(repository.close);
    addTearDown(model.dispose);

    final liveMembership = CustomerMembership.fromMap('live', {
      'plan': {..._CustomerRepository._plan, 'name': 'Live purchase'},
      'paidAmountPaise': 100,
    });
    final testMembership = CustomerMembership.fromMap('sandbox', {
      'plan': {..._CustomerRepository._plan, 'name': 'Sandbox purchase'},
      'paidAmountPaise': 100,
      'testMode': true,
    });
    model
      ..loadingMemberships = false
      ..loadingNotifications = false
      ..memberships = [liveMembership, testMembership]
      ..notifications = [
        CustomerNotice.fromMap('sandbox-activated', {
          'membershipId': testMembership.id,
          'title': 'Test membership activated',
        }),
        CustomerNotice.fromMap('sandbox-expiry', {
          'membershipId': testMembership.id,
          'title': 'Sandbox expiry reminder',
        }),
        CustomerNotice.fromMap('live-activated', {
          'membershipId': liveMembership.id,
          'title': 'Membership activated',
        }),
        CustomerNotice.fromMap('profile', {'title': 'Profile name updated'}),
      ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CustomerTransactionsScreen(model: model)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Live purchase'), findsOneWidget);
    expect(find.text('Sandbox purchase'), findsNothing);
    await _tapText(tester, 'Membership Purchases');
    expect(find.text('Live purchase'), findsOneWidget);
    expect(find.text('Sandbox purchase'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(home: CustomerNotificationsScreen(model: model)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test membership activated'), findsNothing);
    expect(find.text('Sandbox expiry reminder'), findsNothing);
    expect(find.text('Membership activated'), findsOneWidget);
    expect(find.text('Profile name updated'), findsOneWidget);
    expect(model.unreadCount, 2);

    final emulatorRepository = _CustomerRepository();
    final emulator =
        CustomerViewModel(uid: 'customer', repository: emulatorRepository)
          ..memberships = model.memberships
          ..notifications = model.notifications;
    addTearDown(emulatorRepository.close);
    addTearDown(emulator.dispose);
    expect(emulator.membershipPurchases, contains(testMembership));
    expect(emulator.visibleNotifications, hasLength(4));
  });

  testWidgets('Pay Bill opens the business UPI payment without a checkout', (
    tester,
  ) async {
    final repository = _CustomerRepository(testMode: false);
    final model = CustomerViewModel(
      uid: 'bill-customer',
      repository: repository,
    );
    addTearDown(repository.close);
    addTearDown(model.dispose);
    final handoffs = <Uri>[];
    var hasUpiApp = false;
    const upiChannel = MethodChannel('subberry/upi');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(upiChannel, (call) async {
      expect(call.method, 'openBill');
      handoffs.add(Uri.parse(call.arguments['url'] as String));
      return hasUpiApp
          ? {'opened': true, 'failed': true, 'responseCode': 'U16'}
          : {'opened': false};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(upiChannel, null));
    _mockRazorpay((call) async => fail('Pay Bill called the payment SDK'));
    _mockRazorpay(
      (call) async => fail('Pay Bill opened hosted checkout'),
      managed: true,
    );
    final member = CustomerMembership.fromMap('active-bill-member', {
      'businessId': 'cafe',
      'businessName': 'Blue Sprout Cafe',
      'plan': _CustomerRepository._plan,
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
    final pay = find.widgetWithText(FilledButton, 'Pay with UPI');
    final amount = find.widgetWithText(TextField, 'Bill amount');
    await tester.enterText(amount, '200');
    await tester.pump();
    expect(tester.widget<FilledButton>(pay).onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await _tapText(tester, 'Pay with UPI');
    expect(handoffs, isEmpty);
    expect(find.text('blue.sprout@bank'), findsOneWidget);
    await _tapText(tester, 'Open UPI app');
    expect(find.text('Could not open a UPI app.'), findsOneWidget);

    hasUpiApp = true;
    await _tapText(tester, 'Open UPI app');
    expect(repository.directBillRequests.last.$1, member.id);
    final quote = repository.directBillRequests.last.$2;
    expect(quote.amountPaise, 20000);
    expect(quote.payablePaise, 19000);
    expect(handoffs.last.scheme, 'upi');
    expect(handoffs.last.queryParameters['pa'], 'blue.sprout@bank');
    expect(handoffs.last.queryParameters['am'], '190.00');
    expect(
      find.text('The UPI app declined the payment. Code: U16.'),
      findsOneWidget,
    );
    expect(find.text('Payment verified'), findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  test('test bill amounts convert to whole paise', () {
    expect(parseCustomerBill(' 123.4 '), 12340);
    expect(parseCustomerBill('0.01'), 1);
    expect(parseCustomerBill('0'), isNull);
    expect(parseCustomerBill('10.001'), isNull);
    expect(parseCustomerBill('1000000.01'), isNull);
  });

  testWidgets('membership checkout uses contact details saved in Profile', (
    tester,
  ) async {
    final repository = _CustomerRepository();
    addTearDown(repository.close);
    final savedProfiles = <AccountProfile>[];
    await tester.pumpWidget(
      MaterialApp(
        home: _shell(
          repository,
          mobile: '',
          saveProfile: (profile) async => savedProfiles.add(profile),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tapTab(tester, 'explore');
    await _tapText(tester, 'Blue Sprout Cafe');
    await _tapText(tester, 'Subscribe Now');
    expect(find.text('Update your profile to pay'), findsOneWidget);
    expect(find.text('Pay ₹1'), findsNothing);
    expect(repository.upiStarts, isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapTab(tester, 'profile');
    await tester.tap(find.byTooltip('Edit Profile'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Save');
    expect(find.text('Enter a valid Indian mobile number.'), findsOneWidget);
    expect(savedProfiles, isEmpty);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full name'),
      'Priya Rao',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'receipts@example.test',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile number'),
      '+91 90000-00000',
    );
    await _tapText(tester, 'Save');
    expect(savedProfiles.single.name, 'Priya Rao');
    expect(savedProfiles.single.email, 'receipts@example.test');
    expect(savedProfiles.single.mobile, '+919000000000');
    expect(find.text('Priya Rao'), findsOneWidget);
    expect(find.text('receipts@example.test'), findsOneWidget);
    await _tapTab(tester, 'explore');
    await _tapText(tester, 'Blue Sprout Cafe');
    await _tapText(tester, 'Subscribe Now');
    expect(find.text('Pay ₹1'), findsOneWidget);
    expect(find.text('Update your profile to pay'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Mobile number'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Receipt email'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('catalog shows cached businesses while the first page loads', () async {
    final response = Completer<CustomerCatalogPage>();
    final cached = _catalogBusiness('cached');
    final fresh = _catalogBusiness('fresh');
    final repository = _CustomerRepository(
      cachedCatalog: [cached],
      catalogLoader: (_) => response.future,
    );
    addTearDown(repository.close);
    final model = CustomerViewModel(uid: 'customer', repository: repository);
    addTearDown(model.dispose);

    model.start();
    await Future<void>.value();
    expect(model.businesses(), [cached]);
    expect(model.loadingCatalog, isTrue);

    response.complete((businesses: [fresh], cursor: 'next'));
    await model.reloadCatalog();
    expect(model.businesses(), [fresh]);
    expect(model.hasMore, isTrue);
    expect(model.loadingCatalog, isFalse);
  });

  test('catalog keeps its last good page and coalesces refreshes', () async {
    final pendingRefresh = Completer<CustomerCatalogPage>();
    final cursors = <String?>[];
    final initial = _catalogBusiness('initial');
    final latest = _catalogBusiness('latest');
    final responses = <FutureOr<CustomerCatalogPage>>[
      (businesses: [initial], cursor: 'initial-next'),
      pendingRefresh.future,
      (businesses: [latest], cursor: null),
    ];
    final repository = _CustomerRepository(
      catalogLoader: (cursor) async {
        cursors.add(cursor);
        return responses.removeAt(0);
      },
    );
    addTearDown(repository.close);
    final model = CustomerViewModel(uid: 'customer', repository: repository);
    addTearDown(model.dispose);

    await model.reloadCatalog();
    final refresh = model.reloadCatalog();
    expect(model.reloadCatalog(), same(refresh));
    await Future<void>.value();
    expect(cursors, [null, null]);
    expect(model.businesses(), [initial]);

    pendingRefresh.completeError(const AccountException('Connection lost.'));
    await refresh;
    expect(model.catalogError, 'Connection lost.');
    expect(model.businesses(), [initial]);
    expect(model.hasMore, isTrue);

    await model.loadMore();
    expect(cursors, [null, null, null]);
    expect(model.catalogError, isNull);
    expect(model.businesses(), [latest]);
    expect(model.hasMore, isFalse);
  });

  test(
    'late pagination cannot bring back businesses removed by refresh',
    () async {
      final pendingPage = Completer<CustomerCatalogPage>();
      final cursors = <String?>[];
      final initial = _catalogBusiness('initial');
      final stale = _catalogBusiness('stale');
      final latest = _catalogBusiness('latest');
      final responses = <FutureOr<CustomerCatalogPage>>[
        (businesses: [initial], cursor: 'next'),
        pendingPage.future,
        (businesses: [latest], cursor: null),
      ];
      final repository = _CustomerRepository(
        catalogLoader: (cursor) async {
          cursors.add(cursor);
          return responses.removeAt(0);
        },
      );
      addTearDown(repository.close);
      final model = CustomerViewModel(uid: 'customer', repository: repository);
      addTearDown(model.dispose);

      await model.reloadCatalog();
      final more = model.loadMore();
      await model.reloadCatalog();
      pendingPage.complete((businesses: [stale], cursor: 'stale-next'));
      await more;

      expect(cursors, [null, 'next', null]);
      expect(model.businesses(), [latest]);
      expect(model.hasMore, isFalse);
    },
  );

  testWidgets('customer discovers, activates, and estimates a bill', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _CustomerRepository();
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();

    final navigation = tester.widget<SubberryTabNavigation>(
      find.byType(SubberryTabNavigation),
    );
    expect(navigation.tabs.map((item) => item.label), [
      'Home',
      'Explore',
      'My Subscriptions',
      'Transactions',
      'Profile',
    ]);
    expect(find.text('subberry'), findsOneWidget);
    expect(find.text('Hi, Priya'), findsOneWidget);
    expect(find.text('My Discounts'), findsOneWidget);
    final topRow = [
      'Food & Dining',
      'Fitness',
      'Pet Care',
      'Salon & Grooming',
      'Retail & Shopping',
    ];
    double tileTop(String label) => tester
        .getTopLeft(
          find
              .ancestor(of: find.text(label), matching: find.byType(Material))
              .first,
        )
        .dy;
    final rowTop = tileTop(topRow.first);
    for (final label in topRow.skip(1)) {
      expect(tileTop(label), rowTop);
    }
    final moreButton = find.byTooltip('More categories');
    expect(tester.getTopLeft(moreButton).dy, greaterThan(rowTop));
    expect(find.text('More'), findsNothing);
    for (final (label, asset) in [
      ('Food & Dining', 'food-dining'),
      ('Fitness', 'fitness'),
      ('Pet Care', 'pet-care'),
      ('Salon & Grooming', 'salon-grooming'),
    ]) {
      final photo = find.byWidgetPredicate(
        (widget) =>
            widget is Ink &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).image?.image ==
                AssetImage('assets/category_photos/$asset.jpg'),
      );
      final tile = find
          .ancestor(of: photo, matching: find.byType(Material))
          .first;
      final tileSize = tester.getSize(tile);
      expect(tileSize.width, tileSize.height);
      expect(tester.getSize(photo).width, lessThan(tileSize.width));
      expect(
        tester.getBottomRight(photo).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text(label)).dy),
      );
    }
    await _tapText(tester, 'Pet Care');
    expect(find.text('No businesses found'), findsOneWidget);
    await _tapText(tester, 'Food & Dining');
    expect(find.text('No businesses found'), findsNothing);
    await tester.tap(find.byTooltip('Set your location'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'City or area'),
      'Kondapur',
    );
    await _tapText(tester, 'Save location');
    expect(find.text('Kondapur'), findsOneWidget);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('You’re all caught up'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Blue Sprout Cafe'),
      120,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .hitTestable(),
    );
    await tester.pumpAndSettle();
    final businessRow = find.byType(CustomerBusinessCard).hitTestable();
    expect(tester.getSize(businessRow).height, lessThan(100));
    final price = find.descendant(
      of: businessRow,
      matching: find.text('₹1 / yr'),
    );
    expect(
      tester.getRect(businessRow).right - tester.getRect(price).right,
      inInclusiveRange(12, 16),
    );
    await _tapText(tester, 'Blue Sprout Cafe');
    expect(find.text('5%–20%').hitTestable(), findsOneWidget);
    await _tapText(tester, 'View business');
    expect(find.text('Business details'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapTab(tester, 'explore');
    await tester.enterText(find.byType(EditableText), 'Sprout');
    await tester.pumpAndSettle();
    expect(tester.getSize(businessRow).height, lessThan(100));
    await _tapText(tester, 'Blue Sprout Cafe');
    final about = find.text('A neighbourhood cafe serving coffee and lunch.');
    final membership = find.text('Cafe Membership');
    expect(find.text('Business details'), findsOneWidget);
    expect(find.text('Minimum eligible bill'), findsOneWidget);
    expect(
      tester.getTopLeft(about).dy,
      lessThan(tester.getTopLeft(membership).dy),
    );
    expect(find.text('Starting discount'), findsOneWidget);
    expect(find.text('Valid for 1 year'), findsOneWidget);
    expect(find.text('View Membership'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Valid on dine-in orders.'),
      200,
      scrollable: find.byType(Scrollable).hitTestable(),
    );
    expect(find.text('One redemption per visit.'), findsOneWidget);
    expect(find.text('Show your membership before billing.'), findsOneWidget);
    expect(find.text('Subscribe Now').hitTestable(), findsOneWidget);
    _mockRazorpay((call) async => fail('Test UPI opened the payment SDK'));
    _mockRazorpay(
      (call) async => fail('Test UPI opened hosted checkout'),
      managed: true,
    );
    await _tapText(tester, 'Subscribe Now');
    expect(find.text('Membership checkout'), findsOneWidget);
    expect(find.text('Total payable'), findsOneWidget);
    expect(find.text('Test checkout'), findsOneWidget);
    expect(
      find.textContaining(RegExp('razorpay', caseSensitive: false)),
      findsNothing,
    );
    await _tapText(tester, 'Pay ₹1');
    expect(repository.upiStarts.single.email, 'priya@example.test');
    expect(repository.verifiedCallback, isNull);
    expect(find.text('Membership activated'), findsOneWidget);
    await _tapText(tester, 'Go to My Subscriptions');
    expect(repository.activations, 1);
    expect(find.text('Blue Sprout Cafe'), findsOneWidget);
    await _tapText(tester, 'View Details');
    expect(find.text('subscription-1'), findsOneWidget);
    await _tapText(tester, 'Pay Bill');
    await tester.enterText(find.byType(EditableText), '200');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('₹190'), findsOneWidget);
    expect(find.text('Pay with UPI'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapTab(tester, 'transactions');
    expect(find.text('No transactions yet'), findsOneWidget);
    await _tapTab(tester, 'explore');
    await _tapText(tester, 'Blue Sprout Cafe');
    expect(find.text('Business details'), findsOneWidget);
    expect(find.text('Your membership'), findsOneWidget);
    expect(find.text('subscription-1'), findsOneWidget);
    expect(find.text('Subscribe Now'), findsNothing);
    expect(find.text('Pay Bill').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('returning members see Pay Bill after membership verification', (
    tester,
  ) async {
    final membershipLoaded = Completer<void>();
    final repository = _CustomerRepository(membershipLoaded: membershipLoaded);
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    await _tapTab(tester, 'explore');
    await _tapText(tester, 'Blue Sprout Cafe');

    expect(find.text('Checking your membership'), findsOneWidget);
    expect(find.text('Subscribe Now'), findsNothing);

    membershipLoaded.complete();
    await tester.pumpAndSettle();
    expect(find.text('Subscribe Now'), findsNothing);
    expect(find.text('Pay Bill').hitTestable(), findsOneWidget);
    await _tapText(tester, 'Pay Bill');
    expect(find.text('Test bill amount'), findsOneWidget);
    expect(repository.activations, 0);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (backendMessage, customerMessage) in const [
    (
      'Test payments are currently unavailable.',
      'Test payments are currently unavailable.',
    ),
    (
      'Could not confirm with Razorpay. Try again.',
      'Could not complete this payment request.',
    ),
  ]) {
    testWidgets('checkout displays "$customerMessage" when the backend fails', (
      tester,
    ) async {
      final repository = _CustomerRepository(
        testMode: false,
        checkoutError: AccountException(backendMessage),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(MaterialApp(home: _shell(repository)));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'explore');
      await _tapText(tester, 'Blue Sprout Cafe');
      await _tapText(tester, 'Subscribe Now');
      expect(find.text(customerMessage), findsOneWidget);
      expect(
        find.textContaining(RegExp('razorpay', caseSensitive: false)),
        findsNothing,
      );
      expect(find.text('Retry checkout'), findsOneWidget);
      expect(repository.activations, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'live UPI opens the payment app directly and verifies on return',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _CustomerRepository(liveCheckout: true)
        ..completePayment = false;
      addTearDown(repository.close);
      final openedLinks = <String?>[];
      var hasUpiApp = false;
      const urlChannel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(urlChannel, (call) async {
        if (call.method == 'canLaunch') return hasUpiApp;
        expect(call.method, 'launch');
        openedLinks.add(call.arguments['url'] as String?);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(urlChannel, null));
      final managed = <Map<dynamic, dynamic>>[];
      _mockRazorpay((call) async => fail('Live UPI opened the payment SDK'));
      _mockRazorpay((call) async {
        expect(call.method, 'open');
        managed.add(call.arguments as Map);
        return {
          'type': 1,
          'data': {'code': 2},
        };
      }, managed: true);

      await tester.pumpWidget(MaterialApp(home: _shell(repository)));
      await tester.pumpAndSettle();
      await _tapTab(tester, 'explore');
      await _tapText(tester, 'Blue Sprout Cafe');
      await _tapText(tester, 'Subscribe Now');
      expect(find.text('Payment method'), findsOneWidget);
      expect(
        find.textContaining(RegExp('razorpay', caseSensitive: false)),
        findsNothing,
      );
      expect(find.text('Test UPI scenario'), findsNothing);
      await _tapText(tester, 'Pay ₹1');
      expect(
        find.text('Install a UPI app or choose another payment method.'),
        findsOneWidget,
      );
      expect(repository.upiStarts, isEmpty);
      expect(managed, isEmpty);
      hasUpiApp = true;
      await _tapText(tester, 'Pay ₹1');
      expect(openedLinks, [_CustomerRepository.upiLink]);
      expect(managed, isEmpty);
      expect(repository.upiStarts.single.contact, '9000000000');
      expect(find.text('Payment confirmation pending'), findsOneWidget);

      repository.checkoutStatus = 'cancelled';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Payment cancelled'), findsNothing);

      final card = find.text('Credit or debit card');
      await tester.scrollUntilVisible(
        card,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Continue to enter your card details.'), findsOneWidget);
      expect(find.text('Test card'), findsNothing);
      await _tapText(tester, 'Pay ₹1');
      expect(managed.single['order_id'], 'order_test');
      expect(managed.single['name'], 'Subberry');
      expect(managed.single['theme'], {'color': '#172554'});
      expect(
        managed.single.keys.where((key) => key.toString().startsWith('card[')),
        isEmpty,
      );
      expect(repository.activations, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('checkout reconciles a cancellation and a pending payment', (
    tester,
  ) async {
    final repository = _CustomerRepository();
    addTearDown(repository.close);
    var attempt = 0;
    _mockRazorpay((call) async {
      if (call.method == 'getPaymentMethods') {
        return {
          'netbanking': {'HDFC': 'HDFC Bank'},
        };
      }
      if (call.method != 'submit') return null;
      final options = call.arguments as Map;
      attempt++;
      if (attempt == 1) {
        expect(options['method'], 'netbanking');
        expect(options['bank'], 'HDFC');
        return {
          'type': 1,
          'data': {'code': 2},
        };
      }
      expect(options['method'], 'card');
      expect(options['card[number]'], '4100280000001007');
      return {
        'razorpay_order_id': 'order_test',
        'razorpay_payment_id': 'pay_test',
        'razorpay_signature': 'signed-by-razorpay',
      };
    });
    repository.completePayment = false;
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    await _tapTab(tester, 'explore');
    await _tapText(tester, 'Blue Sprout Cafe');
    await _tapText(tester, 'Subscribe Now');
    await tester.scrollUntilVisible(
      find.text('Net banking'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Net banking'));
    await tester.pumpAndSettle();
    final bankSelector = find.byKey(const ValueKey('checkout-bank'));
    await tester.ensureVisible(bankSelector);
    await tester.tap(bankSelector);
    await tester.pumpAndSettle();
    await _tapText(tester, 'HDFC Bank');
    await _tapText(tester, 'Pay ₹1');
    expect(find.text('Payment cancelled'), findsNothing);
    expect(repository.activations, 0);
    await tester.scrollUntilVisible(
      find.text('Credit or debit card'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Credit or debit card'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Pay ₹1');
    expect(find.text('Payment confirmation pending'), findsOneWidget);
    expect(find.text('Pay ₹1'), findsNothing);
    expect(repository.activations, 0);
    repository.completePayment = true;
    await _tapText(tester, 'Check payment status');
    expect(find.text('Membership activated'), findsOneWidget);
    expect(repository.activations, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('all customer tabs swipe and retain their selections', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _CustomerRepository();
    addTearDown(repository.close);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.2)),
          child: child!,
        ),
        home: _shell(repository),
      ),
    );
    await tester.pumpAndSettle();

    final homeTab = find.byKey(const ValueKey('subberry-tab-customer-home'));
    final profileTab = find.byKey(
      const ValueKey('subberry-tab-customer-profile'),
    );
    expect(tester.getTopLeft(homeTab).dx, greaterThan(0));
    expect(tester.getBottomRight(profileTab).dx, lessThan(320));
    expect(tester.getBottomRight(profileTab).dy, lessThan(720));
    final bar = tester.getRect(find.byType(BackdropFilter));
    final scrollView = find.byType(ListView).hitTestable();
    final list = tester.getRect(scrollView);
    expect(list.bottom, greaterThan(bar.bottom));
    final padding = tester.widget<ListView>(scrollView).padding! as EdgeInsets;
    expect(padding.bottom, greaterThan(list.bottom - bar.top));

    Future<void> swipe(double horizontal) async {
      await tester.drag(
        find.byKey(const ValueKey('subberry-page-view')),
        Offset(horizontal, 0),
      );
      await tester.pumpAndSettle();
    }

    await swipe(-275);
    expect(_tabIsSelected(tester, 'explore'), isTrue);
    for (final label in [
      'Food & Dining',
      'Fitness',
      'Pet Care',
      'Salon & Grooming',
      'Retail & Shopping',
      'Health & Wellness',
      'Cafés',
      'Dining',
      'Wellness',
      'Shopping',
    ]) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    expect(find.byTooltip('More categories').hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(EditableText).hitTestable(), 'Sprout');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await swipe(-275);
    expect(_tabIsSelected(tester, 'subscriptions'), isTrue);
    await swipe(-275);
    expect(_tabIsSelected(tester, 'transactions'), isTrue);
    await _tapText(tester, 'Bill Payments');
    expect(find.text('No bill payments yet').hitTestable(), findsOneWidget);
    await swipe(-275);
    expect(_tabIsSelected(tester, 'profile'), isTrue);
    expect(find.text('priya@example.test').hitTestable(), findsOneWidget);
    await swipe(275);
    expect(_tabIsSelected(tester, 'transactions'), isTrue);
    expect(find.text('No bill payments yet').hitTestable(), findsOneWidget);
    await _tapTab(tester, 'explore');
    expect(find.text('Sprout').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('catalog error uses readable copy and can retry', (tester) async {
    final repository = _CustomerRepository(failCatalogFirst: true);
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    await _tapTab(tester, 'explore');
    expect(
      find.text('Could not load businesses').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('NOT_FOUND'), findsNothing);
    await _tapText(tester, 'Try again');
    expect(find.text('Blue Sprout Cafe').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'live subscriptions show the empty state when no memberships are available',
    (tester) async {
      for (final error in [
        null,
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      ]) {
        final repository = _CustomerRepository(
          testMode: false,
          membershipLoadError: error,
        );
        addTearDown(repository.close);
        await tester.pumpWidget(MaterialApp(home: _shell(repository)));
        await tester.pumpAndSettle();
        await _tapTab(tester, 'subscriptions');
        expect(find.text('No memberships yet').hitTestable(), findsOneWidget);
        expect(
          find.text('Search subscribed businesses').hitTestable(),
          findsNothing,
        );
        expect(
          find.text('Could not load memberships').hitTestable(),
          findsNothing,
        );
        await _tapText(tester, 'Explore Businesses');
        expect(_tabIsSelected(tester, 'explore'), isTrue);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('a live membership connection failure keeps the retry action', (
    tester,
  ) async {
    final repository = _CustomerRepository(
      testMode: false,
      membershipLoadError: FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      ),
    );
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    await _tapTab(tester, 'subscriptions');
    expect(
      find.text('Could not load memberships').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Try again').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

Finder _tab(String id) => find.byKey(ValueKey('subberry-tab-customer-$id'));

CustomerBusiness _catalogBusiness(String id) => CustomerBusiness.fromMap({
  'id': id,
  'name': id,
  'plans': [_CustomerRepository._plan],
});

bool _tabIsSelected(WidgetTester tester, String id) =>
    tester.widget<Semantics>(_tab(id)).properties.selected == true;

Future<void> _tapTab(WidgetTester tester, String id) async {
  await tester.tap(_tab(id));
  await tester.pumpAndSettle();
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

CustomerShell _shell(
  _CustomerRepository repository, {
  String mobile = '9000000000',
  Future<void> Function(AccountProfile)? saveProfile,
}) => CustomerShell(
  repository: repository,
  uid: 'customer',
  profile: AccountProfile(
    role: AccountRole.customer,
    name: 'Priya',
    email: 'priya@example.test',
    mobile: mobile,
  ),
  photo: '',
  saveProfile: saveProfile ?? (_) async {},
  signOut: () async {},
);

class _CustomerRepository
    implements CustomerExperienceRepository, CustomerCatalogCache {
  static const upiLink =
      'upi://pay?pa=subberry%40bank&tr=order_test&am=1.00&cu=INR';
  final upiStarts = <MembershipUpiContact>[];
  _CustomerRepository({
    this.testMode = true,
    this.failCatalogFirst = false,
    this.membershipLoadError,
    this.catalogLoader,
    this.cachedCatalog = const [],
    this.checkoutError,
    this.liveCheckout = false,
    this.membershipLoaded,
  });

  static const _plan = {
    'id': 'annual',
    'name': 'Cafe Membership',
    'pricePaise': 100,
    'startingDiscount': 5,
    'maximumDiscount': 20,
    'minimumBillPaise': 10000,
    'validity': {'value': 1, 'unit': 'years'},
    'benefits': ['Valid on dine-in orders.'],
    'usageRules': ['One redemption per visit.'],
    'terms': ['Show your membership before billing.'],
  };
  static final _business = CustomerBusiness.fromMap({
    'id': 'cafe',
    'name': 'Blue Sprout Cafe',
    'category': 'Food & Dining',
    'city': 'Hyderabad',
    'about': 'A neighbourhood cafe serving coffee and lunch.',
    'plans': [_plan],
  });
  static final _membership = CustomerMembership.fromMap('subscription-1', {
    'businessId': 'cafe',
    'businessName': 'Blue Sprout Cafe',
    'plan': _plan,
    'status': 'active',
    'testMode': true,
    'currentDiscount': 5,
    'subscriptionDate': DateTime.now().millisecondsSinceEpoch,
    'expiryDate': DateTime.now()
        .add(const Duration(days: 365))
        .millisecondsSinceEpoch,
  });
  final _records = StreamController<List<CustomerMembership>>.broadcast();
  int activations = 0;
  MembershipPaymentCallback? verifiedCallback;
  String checkoutStatus = 'ready';
  bool completePayment = true;
  final AccountException? checkoutError;
  final bool liveCheckout;
  final Completer<void>? membershipLoaded;
  bool failCatalogFirst;
  final Object? membershipLoadError;
  final Future<CustomerCatalogPage> Function(String?)? catalogLoader;
  final List<CustomerBusiness> cachedCatalog;

  @override
  final bool testMode;

  Future<void> close() => _records.close();

  @override
  Future<List<CustomerBusiness>> readCachedCatalog() async => cachedCatalog;

  @override
  Future<CustomerCatalogPage> loadCatalog({String? cursor}) async {
    if (catalogLoader case final load?) return load(cursor);
    if (failCatalogFirst) {
      failCatalogFirst = false;
      throw const AccountException('NOT_FOUND');
    }
    return (businesses: [_business], cursor: null);
  }

  @override
  Stream<CustomerMembershipSnapshot> watchMemberships(String uid) async* {
    if (membershipLoadError case final error?) throw error;
    if (membershipLoaded case final loaded?) {
      yield (records: <CustomerMembership>[], fromCache: true);
      await loaded.future;
      yield (records: [_membership], fromCache: false);
    } else {
      yield (records: <CustomerMembership>[], fromCache: false);
    }
    yield* _records.stream.map(
      (records) => (records: records, fromCache: false),
    );
  }

  @override
  Stream<List<CustomerNotice>> watchNotifications(String uid) =>
      Stream.value([]);

  @override
  Stream<List<CustomerBillPayment>> watchBillPayments(String uid) =>
      Stream.value([]);

  @override
  Future<void> abandonBillCheckout(
    String membershipId,
    String attemptId,
  ) async {
    fail('Pay Bill tried to abandon a legacy checkout.');
  }

  @override
  Future<CustomerMembership> getMembership(String uid, String id) async =>
      _membership;

  @override
  Future<MembershipActivation> activate(
    String businessId,
    String planId,
  ) async {
    activations++;
    _records.add([_membership]);
    return (membershipId: _membership.id, alreadyActive: false);
  }

  MembershipCheckout _checkout({String? intentUrl}) =>
      MembershipCheckout.fromMap({
        'checkoutId': 'checkout-1',
        'orderId': 'order_test',
        'status': checkoutStatus,
        'keyId': liveCheckout ? 'rzp_live_example' : 'rzp_test_example',
        'upiIntentUrl': intentUrl,
        'supportsDirectUpi': true,
        'testMode': !liveCheckout,
        'amountPaise': 100,
        'businessName': _business.name,
        'plan': _plan,
        'membershipId': checkoutStatus == 'succeeded' ? _membership.id : null,
      });

  @override
  Future<MembershipCheckout> prepareCheckout(
    String businessId,
    String planId,
  ) async {
    if (checkoutError case final error?) throw error;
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
    expect(checkoutId, 'checkout-1');
    if (upi != null) {
      expect(starting, isTrue);
      upiStarts.add(upi);
      checkoutStatus = 'pending';
      return _checkout(intentUrl: liveCheckout ? upiLink : null);
    }
    if (callback != null) {
      verifiedCallback = callback;
      checkoutStatus = 'pending';
    } else if (outcome != null) {
      checkoutStatus = outcome;
    }
    if (checkoutStatus == 'pending' && completePayment) {
      checkoutStatus = 'succeeded';
      await activate(_business.id, 'annual');
    }
    return _checkout();
  }

  @override
  Future<MembershipCheckout> prepareBillCheckout(
    String membershipId,
    int amountPaise,
    String attemptId,
  ) async => fail('Pay Bill prepared a legacy checkout.');

  final directBillRequests = <(String, CustomerBillQuote)>[];

  @override
  Future<Uri> prepareDirectBillPayment(
    String membershipId,
    CustomerBillQuote quote,
  ) async {
    directBillRequests.add((membershipId, quote));
    return Uri.parse('upi://pay?pa=blue.sprout%40bank&am=190.00&cu=INR');
  }

  @override
  Future<CustomerBillQuote> quoteBill(
    String membershipId,
    int amountPaise,
  ) async => (
    amountPaise: amountPaise,
    discountPaise: 1000,
    payablePaise: amountPaise - 1000,
    eligible: true,
  );

  @override
  Future<void> markRead(String uid, String id) async {}
}
