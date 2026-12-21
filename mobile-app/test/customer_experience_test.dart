import 'dart:async';

import 'package:customer_business_portal/customer/customer_view_model.dart';
import 'package:customer_business_portal/accounts.dart';
import 'package:customer_business_portal/business_firebase.dart';
import 'package:customer_business_portal/core/diagnostics/app_diagnostics.dart';
import 'package:customer_business_portal/core/firebase/firebase_bootstrap.dart';
import 'package:customer_business_portal/customer/data/customer_experience_repository.dart';
import 'package:customer_business_portal/customer/models/customer_business.dart';
import 'package:customer_business_portal/customer/models/customer_membership.dart';
import 'package:customer_business_portal/customer/screens/customer_account_screens.dart';
import 'package:customer_business_portal/customer/screens/customer_shell.dart';
import 'package:customer_business_portal/customer/screens/customer_tier_style.dart';
import 'package:customer_business_portal/main.dart';
import 'package:customer_business_portal/portal_theme.dart';
import 'package:customer_business_portal/subberry_tab_navigation.dart';
import 'package:customer_business_portal/subberry_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('first sign-in opens Home and resume keeps the selected tab', (
    tester,
  ) async {
    final repository = _CustomerRepository();
    final account = _StartupAccount();
    final bootstrap = _StartupBootstrap(repository);
    addTearDown(repository.close);
    addTearDown(account.changes.close);
    var readyCount = 0;

    await tester.pumpWidget(
      AccountPortal(bootstrap: bootstrap, onStartupReady: () => readyCount++),
    );
    expect(find.text('Subberry'), findsNothing);
    expect(find.bySemanticsLabel('Loading Subberry'), findsNothing);
    expect(readyCount, 0);

    bootstrap.connection.complete(account);
    await tester.pumpAndSettle();
    account.changes.add(account.currentUser);
    await tester.pumpAndSettle();
    expect(find.byType(CustomerShell), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(readyCount, 0);

    account.profile.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(CustomerShell), findsOneWidget);
    expect(find.text('Explore Businesses'), findsOneWidget);
    expect(find.text('Complete your profile'), findsNothing);
    expect(account.profileCreates, 1);
    expect(readyCount, 1);
    await _tapTab(tester, 'subscriptions');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    account.changes.add(account.currentUser);
    await tester.pumpAndSettle();
    expect(find.text('Membership Wallet'), findsOneWidget);
    expect(account.profileReads, 1);
    expect(readyCount, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('live account activity hides test purchases and linked notices', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final repository = _CustomerRepository(
      testMode: false,
      billPayments: [
        CustomerBillPayment.fromMap({
          'businessName': 'Sample Cafe',
          'finalAmountPaise': 5000,
          'paymentVerificationStatus': 'verified',
          'status': 'successful',
        }),
      ],
    );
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

    Widget transactions() => MaterialApp(
      theme: subberryTheme(portalTheme()),
      home: Scaffold(body: CustomerTransactionsScreen(model: model)),
    );

    await tester.pumpWidget(transactions());
    await tester.pumpAndSettle();
    expect(find.text('Live purchase'), findsOneWidget);
    expect(find.text('Sandbox purchase'), findsNothing);
    expect(find.text('Bill payment'), findsNothing);
    expect(find.text('All Transactions'), findsNothing);
    await _tapText(tester, 'Pay Bill Transactions');
    expect(find.text('Bill payment'), findsOneWidget);
    expect(
      IconTheme.of(tester.element(find.byIcon(Icons.receipt_long_outlined)))
          .color,
      SubberryPalette.navy,
    );
    expect(find.text('Live purchase'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(transactions());
    await tester.pumpAndSettle();
    expect(find.text('Bill payment'), findsOneWidget);
    expect(find.text('Live purchase'), findsNothing);

    await _tapText(tester, 'Membership Transactions');
    expect(find.text('Live purchase'), findsOneWidget);
    expect(find.text('Sandbox purchase'), findsNothing);
    expect(find.text('Bill payment'), findsNothing);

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

  test('test bill amounts convert to whole paise', () {
    expect(parseCustomerBill(' 123.4 '), 12340);
    expect(parseCustomerBill('0.01'), 1);
    expect(parseCustomerBill('0'), isNull);
    expect(parseCustomerBill('10.001'), isNull);
    expect(parseCustomerBill('1000000.01'), isNull);
  });

  testWidgets(
    'membership checkout returns to the same payment after profile setup',
    (tester) async {
      final repository = _CustomerRepository();
      addTearDown(repository.close);
      final savedProfiles = <AccountProfile>[];
      await tester.pumpWidget(
        MaterialApp(
          home: _shell(
            repository,
            mobile: '',
            location: '',
            saveProfile: (profile) async => savedProfiles.add(profile),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tapText(tester, 'Blue Sprout Cafe');
      await _tapText(tester, 'Join for ₹1');
      await _tapCheckoutOption(tester, 'Credit or debit card');
      final cardName = find.widgetWithText(TextFormField, 'Name on card');
      await tester.enterText(cardName, 'Priya Rao');
      await _tapText(tester, 'Pay ₹1');
      expect(find.text('Update your profile to continue'), findsOneWidget);
      expect(repository.upiStarts, isEmpty);
      await _tapText(tester, 'Cancel');
      expect(find.text('Membership checkout'), findsOneWidget);
      await _tapText(tester, 'Pay ₹1');
      await _tapText(tester, 'Update profile');
      expect(find.widgetWithText(AppBar, 'Edit profile'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await _tapText(tester, 'Save');
      expect(savedProfiles, isEmpty);
      expect(find.text('Enter a valid Indian mobile number.'), findsOneWidget);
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
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Location'),
        'Mumbai',
      );
      await _tapText(tester, 'Save');
      expect(savedProfiles.single.name, 'Priya Rao');
      expect(savedProfiles.single.email, 'receipts@example.test');
      expect(savedProfiles.single.location, 'Mumbai');
      expect(savedProfiles.single.mobile, '+919000000000');
      expect(find.text('Membership checkout'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(cardName).controller?.text,
        'Priya Rao',
      );
      expect(find.widgetWithText(TextFormField, 'Mobile number'), findsNothing);
      expect(repository.upiStarts, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tapTab(tester, 'profile');
      expect(find.text('Priya Rao'), findsOneWidget);
      expect(find.text('receipts@example.test'), findsOneWidget);
      expect(find.text('Mumbai'), findsOneWidget);
      expect(find.text('+919000000000'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit Profile'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Edit profile'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Mumbai'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, '+919000000000'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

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
    'Load more reuses a prefetched page and keeps it hidden until requested',
    () async {
      final pendingPage = Completer<CustomerCatalogPage>();
      final cursors = <String?>[];
      final initial = _catalogBusiness('initial');
      final next = _catalogBusiness('next');
      final repository = _CustomerRepository(
        catalogLoader: (cursor) async {
          cursors.add(cursor);
          if (cursor != null) return pendingPage.future;
          return (businesses: [initial], cursor: 'next');
        },
      );
      addTearDown(repository.close);
      final model = CustomerViewModel(uid: 'customer', repository: repository);
      addTearDown(model.dispose);

      await model.reloadCatalog();
      model.prefetchNextCatalogPage();
      model.prefetchNextCatalogPage();
      expect(cursors, [null, 'next']);
      expect(model.loadingCatalog, isFalse);
      pendingPage.complete((businesses: [next], cursor: null));
      await Future<void>.value();
      expect(model.businesses(), [initial]);

      await model.loadMore();
      expect(cursors, [null, 'next']);
      expect(model.businesses(), [initial, next]);
    },
  );

  test(
    'catalog search continues after an in-flight Load more request',
    () async {
      final pendingPage = Completer<CustomerCatalogPage>();
      final cursors = <String?>[];
      final initial = _catalogBusiness('initial');
      final middle = _catalogBusiness('middle');
      final last = _catalogBusiness('last');
      final repository = _CustomerRepository(
        catalogLoader: (cursor) async {
          cursors.add(cursor);
          return switch (cursor) {
            null => (businesses: [initial], cursor: 'middle'),
            'middle' => await pendingPage.future,
            'last' => (businesses: [last], cursor: null),
            _ => throw StateError('Unexpected catalog cursor $cursor'),
          };
        },
      );
      addTearDown(repository.close);
      final model = CustomerViewModel(uid: 'customer', repository: repository);
      addTearDown(model.dispose);

      await model.reloadCatalog();
      final more = model.loadMore();
      final search = model.completeCatalog();
      pendingPage.complete((businesses: [middle], cursor: 'last'));
      await Future.wait([more, search]);

      expect(cursors, [null, 'middle', 'last']);
      expect(model.businesses(), unorderedEquals([initial, middle, last]));
    },
  );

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

  testWidgets('Home wallet shortcut shows the active membership count', (
    tester,
  ) async {
    final repository = _CustomerRepository();
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();

    final walletShortcut = find.byTooltip('Wallet');
    expect(
      find.descendant(
        of: walletShortcut,
        matching: find.byIcon(Icons.account_balance_wallet_outlined),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: walletShortcut, matching: find.text('Wallet')),
      findsOneWidget,
    );

    repository._records.add([
      _CustomerRepository._membership,
      CustomerMembership.fromMap('expired', {
        'plan': _CustomerRepository._plan,
        'status': 'expired',
      }),
    ]);
    await tester.pumpAndSettle();
    final activeWalletShortcut = find.byTooltip('Wallet, 1 active membership');
    expect(
      find.descendant(
        of: activeWalletShortcut,
        matching: find.text('Wallet (1)'),
      ),
      findsOneWidget,
    );

    await tester.tap(activeWalletShortcut);
    await tester.pumpAndSettle();
    expect(find.text('Membership Wallet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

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
      'Wallet',
      'Transactions',
      'Profile',
    ]);
    expect(find.text('subberry'), findsOneWidget);
    expect(find.text('Hi, Priya'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    expect(find.byTooltip('Set your location'), findsNothing);
    final categoryRail = find.byKey(const ValueKey('customer-category-rail'));
    expect(
      find
          .descendant(of: categoryRail, matching: find.text('Food & Dining'))
          .hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Retail & Shopping').hitTestable(), findsOneWidget);
    final categoryPhotos = find.descendant(
      of: categoryRail,
      matching: find.byType(CircleAvatar),
    );
    expect(categoryPhotos, findsNWidgets(7));
    final photoPaths = <String>{};
    for (final photo in tester.widgetList<CircleAvatar>(categoryPhotos)) {
      final size = tester.getSize(find.byWidget(photo));
      expect(size.width, size.height);
      photoPaths.add((photo.backgroundImage! as AssetImage).assetName);
    }
    expect(photoPaths, hasLength(7));

    expect(find.text('More'), findsNothing);
    final movies = find.text('Movies & Entertainment');
    expect(movies.hitTestable(), findsNothing);
    await tester.drag(categoryRail, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(movies.hitTestable(), findsOneWidget);
    await _tapText(tester, 'Movies & Entertainment');
    final moviesFilter = find.widgetWithText(
      InputChip,
      'Movies & Entertainment',
    );
    final photo = tester.widget<CircleAvatar>(
      find.descendant(of: moviesFilter, matching: find.byType(CircleAvatar)),
    );
    expect(
      photo.backgroundImage,
      const AssetImage('assets/category_photos/movies-entertainment.jpg'),
    );
    expect(find.text('No businesses found'), findsOneWidget);
    expect(find.text('Blue Sprout Cafe'), findsNothing);
    await tester.tap(find.byTooltip('Clear category filter'));
    await tester.pumpAndSettle();
    expect(moviesFilter, findsNothing);
    expect(find.text('Blue Sprout Cafe'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.drag(categoryRail, const Offset(500, 0));
    await tester.pumpAndSettle();

    await _tapText(tester, 'Pet Care');
    expect(find.widgetWithText(AppBar, 'Explore Businesses'), findsOneWidget);
    expect(find.text('No businesses found'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapText(tester, 'Food & Dining');
    expect(find.widgetWithText(InputChip, 'Food & Dining'), findsOneWidget);
    expect(find.text('Blue Sprout Cafe'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('You’re all caught up'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    final businessRow = find.byKey(const ValueKey('discover-cafe'));
    await tester.ensureVisible(businessRow);
    await tester.pumpAndSettle();
    expect(tester.getSize(businessRow).height, lessThan(140));
    expect(find.textContaining('20%'), findsNothing);
    expect(
      find.descendant(
        of: businessRow,
        matching: find.text('₹1 / yr · View rewards'),
      ),
      findsOneWidget,
    );
    await tester.tap(businessRow);
    await tester.pumpAndSettle();
    expect(find.text('Membership details'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await _tapText(tester, 'Explore Businesses');
    expect(find.widgetWithText(AppBar, 'Explore Businesses'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Sprout');
    await tester.pumpAndSettle();
    await _tapText(tester, 'Blue Sprout Cafe');
    expect(find.text('Membership details'), findsOneWidget);
    expect(find.text('Cafe Membership'), findsOneWidget);
    expect(find.text('Minimum bill for a discount'), findsOneWidget);
    expect(find.text('Starting discount'), findsOneWidget);
    expect(find.text('1 year'), findsOneWidget);
    expect(find.text('Tier journey'), findsOneWidget);
    expect(find.text('20 visits'), findsOneWidget);
    await _tapText(tester, 'Membership rules');
    expect(find.text('One redemption per visit.'), findsOneWidget);
    expect(find.text('Show your membership before billing.'), findsOneWidget);
    expect(find.text('Join for ₹1').hitTestable(), findsOneWidget);
    _mockRazorpay((call) async {
      if (call.method == 'getAppsWhichSupportUpi') {
        return {'com.google.android.apps.nbu.paisa.user': 'Google Pay'};
      }
      expect(call.method, 'submit');
      final options = call.arguments as Map;
      expect(options['amount'], 100);
      expect(options['email'], 'priya@example.test');
      expect(options['method'], 'upi');
      expect(
        options['upi_app_package_name'],
        'com.google.android.apps.nbu.paisa.user',
      );
      expect(repository.activations, 0);
      return {
        'razorpay_order_id': 'order_test',
        'razorpay_payment_id': 'pay_test',
        'razorpay_signature': 'signed-by-razorpay',
      };
    });
    await _tapText(tester, 'Join for ₹1');
    expect(find.text('Membership checkout'), findsOneWidget);
    expect(find.text('Total payable'), findsOneWidget);
    expect(find.text('Test checkout'), findsOneWidget);
    expect(
      find.textContaining(RegExp('razorpay', caseSensitive: false)),
      findsNothing,
    );
    await _tapCheckoutOption(tester, 'UPI');
    await _tapCheckoutOption(tester, 'Google Pay');
    await _tapText(tester, 'Pay ₹1');
    expect(repository.verifiedCallback?.paymentId, 'pay_test');
    expect(find.text('Membership activated'), findsOneWidget);
    await _tapText(tester, 'Go to My Subscriptions');
    expect(repository.activations, 1);
    expect(find.text('Blue Sprout Cafe'), findsOneWidget);
    await tester.tap(find.byTooltip('Filter memberships'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('Expired')));
    await tester.pumpAndSettle();
    expect(find.text('No matching memberships'), findsOneWidget);
    await tester.tap(find.byTooltip('Filter memberships: Expired'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('Active')));
    await tester.pumpAndSettle();
    await _tapText(tester, 'View passport');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Loyalty Streak journey'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Loyalty Streak journey'), findsOneWidget);
    expect(find.text('5 qualifying visits to upgrade'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Membership Benefits & Rules'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tapText(tester, 'Membership Benefits & Rules');
    expect(find.text('subscription-1'), findsOneWidget);
    await _tapText(tester, 'Pay Bill');
    await tester.enterText(find.byType(EditableText), '200');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('₹190'), findsOneWidget);
    expect(find.text('Continue to payment'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapTab(tester, 'transactions');
    expect(find.text('All Transactions'), findsNothing);
    expect(find.text('No membership purchases'), findsOneWidget);
    await _tapTab(tester, 'home');
    await _tapText(tester, 'Blue Sprout Cafe');
    expect(find.text('Business details'), findsOneWidget);
    expect(find.text('Your membership'), findsOneWidget);
    expect(find.text('View Membership Passport'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Your discount today'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Ink &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).gradient ==
                  customerTierStyles.first.gradient,
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Join for ₹1'), findsNothing);
    expect(find.text('Pay Bill').hitTestable(), findsOneWidget);
    await _tapText(tester, 'Your discount today');
    expect(find.widgetWithText(AppBar, 'Membership'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'public membership offer uses catalog values and keeps Subscribe visible',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      CustomerBusiness offer(int minimum) => CustomerBusiness.fromMap({
        'id': 'sample',
        'name': 'Sample Market',
        'category': 'Retail and Shopping',
        'phone': '+91 98765 43210',
        'latitude': 12.97,
        'longitude': 77.59,
        'about': 'A neighborhood market.',
        'plans': [
          {
            'id': 'annual',
            'name': 'Annual Membership',
            'pricePaise': 12300,
            'minimumBillPaise': minimum,
            'maximumDiscount': 20,
            'validity': {'value': 1, 'unit': 'years'},
            'rewardTerms': {
              'version': 1,
              'annualSpendingTargetPaise': 7200000,
              'totalValueWeight': 75,
            },
          },
        ],
      });
      final catalog = Completer<CustomerCatalogPage>();
      final repository = _CustomerRepository(
        cachedCatalog: [offer(15000)],
        catalogLoader: (_) => catalog.future,
      );
      addTearDown(repository.close);
      await tester.pumpWidget(MaterialApp(home: _shell(repository)));
      await tester.pumpAndSettle();
      await _tapText(tester, 'Sample Market');
      expect(find.text('A neighborhood market.'), findsOneWidget);
      final contact = find.widgetWithText(OutlinedButton, '+91 98765 43210');
      final directions = find.widgetWithText(OutlinedButton, 'Get Directions');
      expect(contact.hitTestable(), findsOneWidget);
      expect(directions.hitTestable(), findsOneWidget);
      expect(tester.getCenter(contact).dy, tester.getCenter(directions).dy);
      expect(
        tester.getRect(contact).right,
        lessThan(tester.getRect(directions).left),
      );
      expect(
        tester.getTopLeft(contact).dy,
        lessThan(tester.getTopLeft(find.text('Annual Membership')).dy),
      );
      expect(find.text('₹150'), findsOneWidget);
      catalog.complete((businesses: [offer(27500)], cursor: null));
      await tester.pumpAndSettle();
      expect(find.text('₹275'), findsOneWidget);
      expect(find.text('₹150'), findsNothing);
      expect(find.text('How to earn'), findsOneWidget);
      expect(find.textContaining('Annual target ₹72,000'), findsOneWidget);
      expect(find.textContaining('Every ₹6,000'), findsOneWidget);
      expect(find.text('+1.25%'), findsOneWidget);
      expect(find.text('+0.42%'), findsOneWidget);
      final tierJourney = find.text('Tier journey');
      expect(
        tester.getTopLeft(find.text('Top discount')).dy,
        lessThan(tester.getTopLeft(tierJourney).dy),
      );
      expect(find.text('Everyone starts at Bronze'), findsOneWidget);
      expect(find.text('15 to 20%'), findsOneWidget);
      expect(find.text('Total saved'), findsNothing);
      await _tapText(tester, 'Membership rules');
      expect(
        find.text(
          'Your first bill payment each calendar month through Subberry advances your streak.',
        ),
        findsOneWidget,
      );
      expect(find.text('Missed months'), findsOneWidget);
      expect(find.text('Join for ₹123').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('returning members see Pay Bill after membership verification', (
    tester,
  ) async {
    final membershipLoaded = Completer<void>();
    final repository = _CustomerRepository(membershipLoaded: membershipLoaded);
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Blue Sprout Cafe');

    expect(find.text('Checking your membership'), findsOneWidget);
    expect(find.text('Join for ₹1'), findsNothing);

    membershipLoaded.complete();
    await tester.pumpAndSettle();
    expect(find.text('Join for ₹1'), findsNothing);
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
      await _tapText(tester, 'Blue Sprout Cafe');
      await _tapText(tester, 'Join for ₹1');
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

  testWidgets('membership requires a UPI app selection before paying', (
    tester,
  ) async {
    final repository = _CustomerRepository(liveCheckout: true);
    addTearDown(repository.close);
    _mockRazorpay((call) async {
      expect(call.method, 'getAppsWhichSupportUpi');
      return {'com.phonepe.app': 'PhonePe'};
    });

    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Blue Sprout Cafe');
    await _tapText(tester, 'Join for ₹1');
    await _tapCheckoutOption(tester, 'UPI');
    final pay = find.widgetWithText(FilledButton, 'Pay ₹1');
    expect(tester.widget<FilledButton>(pay).onPressed, isNull);
    await _tapCheckoutOption(tester, 'PhonePe');
    expect(tester.widget<FilledButton>(pay).onPressed, isNotNull);
  });

  testWidgets('membership payment method can be chosen while preparing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final checkoutPrepared = Completer<void>();
    final repository = _CustomerRepository(
      liveCheckout: true,
      checkoutPrepared: checkoutPrepared,
    );
    addTearDown(repository.close);

    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Blue Sprout Cafe');
    await tester.tap(find.text('Join for ₹1').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Credit or debit card').hitTestable());
    await tester.pump();
    final cardName = find.widgetWithText(TextFormField, 'Name on card');
    expect(tester.widget<TextFormField>(cardName).enabled, isTrue);
    await tester.enterText(cardName, 'Priya');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed,
      isNull,
    );

    checkoutPrepared.complete();
    await tester.pumpAndSettle();
    final pay = find.widgetWithText(FilledButton, 'Pay ₹1');
    expect(tester.widget<FilledButton>(pay).onPressed, isNotNull);
  });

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
    await _tapText(tester, 'Blue Sprout Cafe');
    await _tapText(tester, 'Join for ₹1');
    await tester.scrollUntilVisible(
      find.text('Net banking'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Net banking'));
    await tester.pumpAndSettle();
    final bankSelector = find.byKey(const ValueKey('checkout-bank'));
    await Scrollable.ensureVisible(tester.element(bankSelector), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(bankSelector);
    await tester.pumpAndSettle();
    await _tapText(tester, 'HDFC Bank');
    await _tapText(tester, 'Pay ₹1');
    expect(find.text('Payment cancelled'), findsNothing);
    expect(repository.activations, 0);
    await _tapCheckoutOption(tester, 'Credit or debit card');
    for (final (field, value) in [
      ('Name on card', 'Test Customer'),
      ('Card number', '4100280000001007'),
      ('Expiry (MMYY)', '1299'),
      ('Security code', '123'),
    ]) {
      final input = find.widgetWithText(TextFormField, field);
      await Scrollable.ensureVisible(tester.element(input), alignment: .5);
      await tester.pumpAndSettle();
      await tester.enterText(input, value);
    }
    await _tapText(tester, 'Pay ₹1');
    expect(find.text('Payment confirmation pending'), findsOneWidget);
    expect(find.text('Pay ₹1'), findsNothing);
    expect(repository.activations, 0);
    repository.completePayment = true;
    await _tapText(tester, 'Check payment status');
    expect(find.text('Membership activated'), findsOneWidget);
    expect(repository.activations, 1);
    await _tapText(tester, 'Continue Exploring');
    expect(_tabIsSelected(tester, 'home'), isTrue);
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

    expect(_tabIsSelected(tester, 'home'), isTrue);
    expect(
      find.byKey(const ValueKey('customer-category-rail')).hitTestable(),
      findsOneWidget,
    );
    await _tapText(tester, 'Explore Businesses');
    final filters = find.byTooltip('Filters');
    expect(filters, findsOneWidget);
    expect(tester.getCenter(filters).dx, greaterThan(160));
    for (final label in ['All', 'New', 'Top Picks', 'Trending']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'More'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'More'), findsOneWidget);
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Food & Dining'),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Food & Dining'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).hitTestable(), 'Sprout');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Sprout').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Clear search'), findsOneWidget);
    expect(filters.hitTestable(), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await swipe(-275);
    expect(_tabIsSelected(tester, 'subscriptions'), isTrue);
    await swipe(-275);
    expect(_tabIsSelected(tester, 'transactions'), isTrue);
    await _tapText(tester, 'Pay Bill Transactions');
    expect(find.text('No bill payments').hitTestable(), findsOneWidget);
    await swipe(-275);
    expect(_tabIsSelected(tester, 'profile'), isTrue);
    expect(find.text('priya@example.test').hitTestable(), findsOneWidget);
    await swipe(275);
    expect(_tabIsSelected(tester, 'transactions'), isTrue);
    expect(find.text('No bill payments').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Top Memberships cards match with or without a category', (
    tester,
  ) async {
    final repository = _CustomerRepository(
      catalogLoader: (_) async => (
        businesses: [_CustomerRepository._business, _catalogBusiness('Bakery')],
        cursor: null,
      ),
    );
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();

    final withCategory = find.byKey(const ValueKey('top-cafe'));
    final withoutCategory = find.byKey(const ValueKey('top-Bakery'));
    expect(tester.getSize(withCategory), tester.getSize(withoutCategory));
    expect(
      tester.getTopLeft(withCategory).dy,
      tester.getTopLeft(withoutCategory).dy,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Home business badges follow active memberships', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _CustomerRepository(
      catalogLoader: (_) async => (
        businesses: [_CustomerRepository._business, _catalogBusiness('Bakery')],
        cursor: null,
      ),
    );
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();

    Finder onCard(String key, Finder matching) =>
        find.descendant(of: find.byKey(ValueKey(key)), matching: matching);
    final badge = find.text('Active Membership');
    expect(badge, findsNothing);

    final membership = _CustomerRepository._membership;
    repository._records.add([
      CustomerMembership.fromMap(membership.id, {
        'businessId': membership.businessId,
        'status': 'active',
        'testMode': membership.testMode,
        'subscriptionDate': membership.start!.millisecondsSinceEpoch,
        'expiryDate': membership.expiry!.millisecondsSinceEpoch,
        'totalSpendingPaise': 50000,
        'plan': {
          ..._CustomerRepository._plan,
          'rewardTerms': {
            'version': 1,
            'totalValueWeight': 75,
            'annualSpendingTargetPaise': 1000000,
          },
        },
      }),
    ]);
    await tester.pumpAndSettle();
    final nextReward = find.text('₹333.34 to next reward');
    for (final section in ['top', 'discover']) {
      expect(onCard('$section-cafe', badge), findsOneWidget);
      expect(onCard('$section-cafe', nextReward), findsOneWidget);
      expect(
        onCard('$section-cafe', find.byIcon(Icons.check_circle_rounded)),
        findsOneWidget,
      );
      expect(find.byKey(ValueKey('$section-Bakery')), findsOneWidget);
      expect(onCard('$section-Bakery', badge), findsNothing);
      expect(
        onCard('$section-Bakery', find.textContaining('to next reward')),
        findsNothing,
      );
    }

    await _tapText(tester, 'Explore Businesses');
    expect(onCard('discover-cafe', badge), findsOneWidget);
    expect(onCard('discover-cafe', nextReward), findsOneWidget);
    expect(onCard('discover-Bakery', badge), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    repository._records.add([
      CustomerMembership.fromMap('subscription-1', {
        'businessId': 'cafe',
        'plan': _CustomerRepository._plan,
        'status': 'expired',
        'testMode': true,
      }),
    ]);
    await tester.pumpAndSettle();
    expect(badge, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('catalog error uses readable copy and can retry', (tester) async {
    final repository = _CustomerRepository(failCatalogFirst: true);
    addTearDown(repository.close);
    await tester.pumpWidget(MaterialApp(home: _shell(repository)));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load businesses').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('NOT_FOUND'), findsNothing);
    await _tapText(tester, 'Try again');
    expect(
      find.byKey(const ValueKey('top-cafe')).hitTestable(),
      findsOneWidget,
    );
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
        expect(
          find.text('No memberships yet').hitTestable(),
          error == null ? findsOneWidget : findsNothing,
        );
        expect(find.byType(TextField), findsOneWidget);
        expect(
          find.text('Could not load memberships').hitTestable(),
          error == null ? findsNothing : findsOneWidget,
        );
        if (error == null) {
          await _tapText(tester, 'Browse Businesses');
          expect(_tabIsSelected(tester, 'home'), isTrue);
        }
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

Future<void> _tapCheckoutOption(WidgetTester tester, String label) async {
  final option = find.text(label);
  await tester.scrollUntilVisible(
    option,
    150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await _tapText(tester, label);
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
  String location = 'Mumbai',
  Future<void> Function(AccountProfile)? saveProfile,
}) => CustomerShell(
  repository: repository,
  uid: 'customer',
  profile: AccountProfile(
    role: AccountRole.customer,
    name: 'Priya',
    email: 'priya@example.test',
    mobile: mobile,
    location: location,
  ),
  photo: '',
  saveProfile: saveProfile ?? (_) async {},
  signOut: () async {},
);

class _StartupBootstrap extends FirebaseBootstrap {
  _StartupBootstrap(this.repository) : super(AppDiagnostics());

  final CustomerExperienceRepository repository;
  final connection = Completer<AccountSession>();

  @override
  Future<AccountSession> connectCustomer() => connection.future;

  @override
  Future<BusinessFirebase> connectBusiness() =>
      Completer<BusinessFirebase>().future;

  @override
  late final customerExperience = Future.value(repository);
}

class _StartupAccount extends Fake implements AccountSession {
  final changes = StreamController<User?>();
  final profile = Completer<AccountProfile?>();
  int profileReads = 0;
  int profileCreates = 0;

  @override
  final User currentUser = _StartupUser();

  @override
  Stream<User?> get authChanges => changes.stream;

  @override
  Future<AccountProfile?> readProfile(String uid) {
    profileReads++;
    return profile.future;
  }

  @override
  Future<AccountProfile> createCustomerProfile(
    User user, {
    String? name,
  }) async {
    profileCreates++;
    return AccountProfile(
      role: AccountRole.customer,
      name: name ?? 'Priya',
      email: user.email!,
    );
  }
}

class _StartupUser extends Fake implements User {
  @override
  String get uid => 'customer';

  @override
  String? get email => 'priya@example.test';

  @override
  String? get photoURL => null;
}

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
    this.checkoutPrepared,
    this.liveCheckout = false,
    this.membershipLoaded,
    this.billPayments = const [],
  });

  static const _plan = {
    'id': 'annual',
    'name': 'Cafe Membership',
    'pricePaise': 100,
    'startingDiscount': 5,
    'maximumDiscount': 20,
    'tierVisits': {'silver': 5, 'gold': 5, 'platinum': 10},
    'minimumBillPaise': 10000,
    'validity': {'value': 1, 'unit': 'years'},
    'benefits': ['Valid on dine-in orders.'],
    'usageRules': ['One redemption per visit.'],
    'terms': ['Show your membership before billing.'],
  };
  static final _business = CustomerBusiness.fromMap({
    'id': 'cafe',
    'name': 'Blue Sprout Cafe',
    'category': 'Cafés',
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
    'currentTier': 'bronze',
    'loyaltyProgress': 0,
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
  final Completer<void>? checkoutPrepared;
  final bool liveCheckout;
  final Completer<void>? membershipLoaded;
  bool failCatalogFirst;
  final Object? membershipLoadError;
  final Future<CustomerCatalogPage> Function(String?)? catalogLoader;
  final List<CustomerBusiness> cachedCatalog;
  final List<CustomerBillPayment> billPayments;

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
      Stream.value(billPayments);

  @override
  Future<void> abandonBillCheckout(
    String membershipId,
    String attemptId,
  ) async {
    fail('The test did not change the bill amount.');
  }

  @override
  Future<CustomerMembership> getMembership(String uid, String id) async =>
      _membership;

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
    await checkoutPrepared?.future;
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
      activations++;
      _records.add([_membership]);
    }
    return _checkout();
  }

  @override
  Future<MembershipCheckout> prepareBillCheckout(
    String membershipId,
    int amountPaise,
    String attemptId,
  ) async => fail('Unexpected bill checkout.');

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
