import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:customer_business_portal/customer/customer_view_model.dart';
import 'package:customer_business_portal/customer/data/customer_experience_repository.dart';
import 'package:customer_business_portal/customer/models/customer_membership.dart';
import 'package:customer_business_portal/customer/models/customer_passport_progress.dart';
import 'package:customer_business_portal/customer/screens/customer_components.dart';
import 'package:customer_business_portal/customer/screens/customer_membership_screens.dart';
import 'package:customer_business_portal/customer/screens/customer_passport_sections.dart';
import 'package:customer_business_portal/customer/screens/customer_tier_style.dart';
import 'package:customer_business_portal/customer/screens/customer_subscriptions_wallet.dart';
import 'package:customer_business_portal/subberry_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _start = DateTime.utc(2026, 1, 31, 10);
final _expiry = DateTime.utc(2027, 1, 31, 10);

CustomerMembership _member(
  String id,
  String business, {
  int spending = 1250000,
  int level = 0,
  num lastVisit = -1,
  DateTime? start,
  DateTime? expiry,
  bool calendarMonths = false,
  Map<String, dynamic>? savedPlan,
  String? savedTier,
}) => CustomerMembership.fromMap(id, {
  'businessId': business,
  'businessName': business,
  'status': 'active',
  'subscriptionDate': Timestamp.fromDate(start ?? _start),
  'expiryDate': Timestamp.fromDate(expiry ?? _expiry),
  'totalSpendingPaise': spending,
  'loyaltyLevel': level,
  'lastLoyaltyVisitMonth': lastVisit,
  'loyaltyCalendarMonths': calendarMonths,
  'completedVisits': level,
  'currentTier': ?savedTier,
  'plan':
      savedPlan ??
      {
        'name': 'Annual membership',
        'minimumBillPaise': 50000,
        'maximumDiscount': 20,
        'rewardTerms': {
          'version': 1,
          'totalValueWeight': 60,
          'annualSpendingTargetPaise': 6000000,
        },
      },
});

CustomerPassportProgress _progress(CustomerMembership member, DateTime now) =>
    CustomerPassportProgress(member, now, member.plan.rewards!);

class _Preferences implements WalletPreferenceStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}

class _Repository implements CustomerExperienceRepository {
  @override
  bool get testMode => false;

  @override
  Stream<List<CustomerBillPayment>> watchBillPayments(String uid) =>
      Stream.value([
        _bill('b', 'Beta', 43200, 7300),
        _bill('b', 'Beta', 100, 0),
        _bill('a', 'Alpha', 99900, 9800),
        _bill('other-beta', 'Beta', 88800, 8700),
        _bill('b', 'Alpha', 77700, 7600),
        _bill('b', 'Beta', 66600, 6500, verified: false),
        _bill('b', '', 55500, 5400),
      ]);

  CustomerBillPayment _bill(
    String membership,
    String business,
    int amount,
    int savings, {
    bool verified = true,
  }) => CustomerBillPayment.fromMap({
    'membershipId': membership,
    'businessId': business,
    'createdAt': _start.millisecondsSinceEpoch,
    'paymentVerificationStatus': verified ? 'verified' : 'pending',
    'status': 'successful',
    'finalAmountPaise': amount,
    'discountPaise': savings,
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('new purchases show saved rewards at zero progress', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 940);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final member = _member(
      'b',
      'Beta',
      spending: 0,
      savedPlan: {
        'name': 'Membership',
        'minimumBillPaise': 50000.0,
        'maximumDiscount': 20,
        'rewardTerms': {
          'version': 1,
          'totalValueWeight': 60.0,
          'annualSpendingTargetPaise': 6000000.0,
        },
      },
    );
    final model = CustomerViewModel(
      uid: 'customer',
      repository: _Repository(),
      clock: () => _start,
    )..memberships = [member];
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ActiveMembershipScreen(model: model, membership: member),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('BETA · BRONZE'), findsOneWidget);
    expect(find.text('SPEND REWARDS'), findsOneWidget);
    expect(find.text('₹0 of ₹5,000'), findsOneWidget);
    expect(find.text('Spend ₹5,000 more for +1% off'), findsOneWidget);
    void expectStartingTrack(Type section) {
      for (var index = 1; index <= 12; index++) {
        expect(
          find.descendant(
            of: find.byType(section),
            matching: find.bySemanticsLabel(
              'Checkpoint $index, ${index == 1 ? 'Upcoming' : 'Locked'}',
            ),
          ),
          findsOneWidget,
        );
      }
    }

    expectStartingTrack(PassportSpendRewards);
    expect(find.text('0 months in your streak'), findsOneWidget);
    expectStartingTrack(PassportLoyaltyStreak);
    expect(find.widgetWithText(FilledButton, 'Pay Bill'), findsOneWidget);
    expect(find.text('Reach Silver'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
  });

  testWidgets('plans without reward terms explain each unavailable track', (
    tester,
  ) async {
    final member = _member(
      'b',
      'Beta',
      spending: 0,
      savedTier: 'bronze',
      savedPlan: {'name': 'Membership', 'maximumDiscount': 0},
    );
    final model = CustomerViewModel(
      uid: 'customer',
      repository: _Repository(),
      clock: () => _start,
    )..memberships = [member];
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ActiveMembershipScreen(model: model, membership: member),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No annual spending target for this purchase.'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('No monthly checkpoints for this purchase.'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('No monthly checkpoints for this purchase.'),
      findsOneWidget,
    );
    expect(find.text('Rewards for this purchase'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Pay Bill'), findsOneWidget);
  });

  test('live legacy bill discounts and displayed tiers decay together', () {
    final lastVisit = DateTime.utc(2026, 1, 5);
    final membership = CustomerMembership.fromMap('legacy-tier', {
      'plan': {
        'startingDiscount': 5,
        'maximumDiscount': 20,
        'inactivityDays': 30,
        'tierVisits': {'silver': 1, 'gold': 1, 'platinum': 1},
      },
      'currentTier': 'gold',
      'currentDiscount': 15,
      'loyaltyProgress': 2,
      'discountLastActivityAt': lastVisit.millisecondsSinceEpoch,
    });
    final afterOnePeriod = lastVisit.add(const Duration(days: 30));
    final afterTwoPeriods = lastVisit.add(const Duration(days: 60));
    expect(membership.discountAt(lastVisit), 15);
    expect(membership.discountAt(afterOnePeriod), 10);
    expect(membership.tierIndexAt(afterOnePeriod), 1);
    expect(membership.loyaltyProgressAt(afterOnePeriod), 1);
    expect(membership.estimateBill(20000, afterTwoPeriods).discountPaise, 1000);
  });

  test('discount tiers change at exactly 5, 10 and 15 percent', () {
    expect(
      [0.0, 4.99, 5.0, 9.99, 10.0, 14.99, 15.0, 20.0].map(passportDiscountTier),
      [0, 0, 1, 1, 2, 2, 3, 3],
    );
  });

  testWidgets('Passport cards match the current and target tiers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = CustomerViewModel(
      uid: 'customer',
      repository: _Repository(),
      clock: () => _start,
    );
    addTearDown(model.dispose);
    Gradient cardGradient(Type card) {
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(card),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).gradient != null,
          ),
        ),
      );
      return (box.decoration as BoxDecoration).gradient!;
    }

    for (final (spending, name, goal, currentTier, goalTier) in [
      (0, 'BRONZE', 'Reach Silver', 0, 1),
      (2500000, 'SILVER', 'Reach Gold', 1, 2),
      (5000000, 'GOLD', 'Reach Platinum', 2, 3),
      (6000000, 'PLATINUM', 'Reach the full Platinum discount', 3, 3),
    ]) {
      final member = _member(
        name,
        'Beta',
        spending: spending,
        level: spending == 6000000 ? 5 : 0,
      );
      model.memberships = [member];
      await tester.pumpWidget(
        MaterialApp(
          home: ActiveMembershipScreen(model: model, membership: member),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('BETA · $name'), findsOneWidget);
      expect(find.text(goal), findsOneWidget);
      expect(
        cardGradient(PassportDiscountSummary),
        customerTierStyles[currentTier].gradient,
      );
      expect(
        cardGradient(PassportNextOpportunity),
        customerTierStyles[goalTier].gradient,
      );
      expect(
        tester.widget<Text>(find.text('BETA · $name')).style?.color,
        customerInk,
      );
      expect(tester.widget<Text>(find.text(goal)).style?.color, customerInk);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a saved monthly visit uses the app palette and shows the next date',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final member = _member(
        'b',
        'Beta',
        spending: 5300000,
        level: 4,
        lastVisit: 3.0,
      );
      final model = CustomerViewModel(
        uid: 'customer',
        repository: _Repository(),
        clock: () => DateTime.utc(2026, 5, 15, 10),
      )..memberships = [member];
      addTearDown(model.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ActiveMembershipScreen(model: model, membership: member),
        ),
      );
      await tester.pumpAndSettle();
      final streak = find.text('4 months in your streak');
      expect(streak, findsOneWidget);
      final context = tester.element(streak);
      final nextDate = MaterialLocalizations.of(context)
          .formatShortMonthDay(DateTime.utc(2026, 5, 31, 10).toLocal());
      final label = find.text('Next bill counts from $nextDate');
      expect(tester.widget<Text>(label).style?.color, customerAction);
      expect(find.textContaining('Miss this month'), findsNothing);
      expect(find.text('NEXT GOAL'), findsOneWidget);
      for (final (section, completed) in [
        (PassportSpendRewards, 10),
        (PassportLoyaltyStreak, 4),
      ]) {
        final track = find.byType(section);
        expect(
          find.descendant(
            of: track,
            matching: find.byIcon(Icons.check_rounded),
          ),
          findsNWidgets(completed),
        );
        expect(
          find.descendant(
            of: track,
            matching: find.bySemanticsLabel('Checkpoint $completed, Completed'),
          ),
          findsOneWidget,
        );
      }
    },
  );

  test('spending position moves between exact reward thresholds', () {
    final progress = _progress(_member('a', 'Alpha'), _start);
    expect(progress.spendLevel, 2);
    expect(progress.nextSpendLevel, 3);
    expect(progress.remainingSpend, 250000);
    expect(progress.spendIntervalProgress, .5);
    expect(progress.spendPosition, 2.5 / 12);
    expect(progress.discount, 2);
    expect(progress.opportunity?.discount, 5);
  });

  test(
    'opportunity combines the next spend and visit when both reach Gold',
    () {
      final progress = _progress(
        _member('a', 'Alpha', spending: 3200000, level: 4, lastVisit: 3),
        DateTime.utc(2026, 6, 12),
      );
      expect(progress.tier, 1);
      expect(progress.opportunity?.spendPaise, 300000);
      expect(progress.opportunity?.visits, 1);
      expect(progress.opportunity?.discount, closeTo(10.33, .01));
    },
  );

  test('legacy visit indexes use UTC anniversaries until recalculated', () {
    final member = _member('a', 'Alpha', level: 1, lastVisit: 0);
    final february = DateTime.utc(2026, 2, 28, 10);
    final march = DateTime.utc(2026, 3, 31, 10);
    final visited = _progress(member, _start);
    expect(visited.visitedThisMonth, isTrue);
    expect(visited.nextEligibleVisit, february);
    final pending = _progress(member, february);
    expect(pending.visitedThisMonth, isFalse);
    expect(pending.monthEnd, march);
    expect(pending.willLoseLoyalty, isTrue);
    expect(_progress(member, march).loyaltyLevel, 0);
    final expiring = _member(
      'a',
      'Alpha',
      level: 1,
      lastVisit: 0,
      expiry: february,
    );
    expect(_progress(expiring, _start).nextEligibleVisit, isNull);
    expect(_progress(expiring, february).opportunity, isNull);
  });

  test('calendar visits open on the first in India and stop at expiry', () {
    final start = DateTime.utc(2026, 11, 29, 3);
    final expiry = DateTime.utc(2027, 11, 29, 3);
    final member = _member(
      'a',
      'Alpha',
      level: 1,
      lastVisit: 0,
      start: start,
      expiry: expiry,
      calendarMonths: true,
    );
    final december = DateTime.utc(2026, 11, 30, 18, 30);
    final january = DateTime.utc(2026, 12, 31, 18, 30);
    expect(_progress(member, start).nextEligibleVisit, december);
    expect(_progress(member, start).remainingVisitWindows, 12);
    final pending = _progress(member, DateTime.utc(2026, 12, 2));
    expect(pending.visitedThisMonth, isFalse);
    expect(pending.monthEnd, january);
    expect(pending.willLoseLoyalty, isTrue);
    expect(_progress(member, january).loyaltyLevel, 0);
    expect(
      _progress(member, DateTime.utc(2027, 11, 28)).monthEnd?.toUtc(),
      expiry,
    );
    expect(_progress(member, expiry).nextEligibleVisit, isNull);
  });

  test(
    'opportunity budgets monthly windows and handles the Platinum maximum',
    () {
      final now = DateTime.utc(2026, 5, 31, 10);
      final progress = _progress(
        _member('a', 'Alpha', spending: 5500000, level: 4, lastVisit: 3),
        now,
      );
      expect(progress.opportunity?.spendPaise, 500000);
      expect(progress.opportunity?.visits, 1);
      expect(progress.opportunity?.discount, closeTo(15.33, .01));

      final max = _progress(
        _member('a', 'Alpha', spending: 6000000, level: 12, lastVisit: 11),
        DateTime.utc(2027, 1, 15, 10),
      );
      expect(max.discount, 20);
      expect(max.tier, 3);
      expect(max.opportunity, isNull);

      final finalMonth = _progress(
        _member('a', 'Alpha', spending: 6000000, level: 10, lastVisit: 11),
        DateTime.utc(2027, 1, 15, 10),
      );
      expect(finalMonth.remainingVisitWindows, 0);
      expect(finalMonth.goalDiscount, 20);
      expect(finalMonth.opportunity, isNull);
    },
  );

  testWidgets(
    'Passport opened from the wallet list isolates verified activity',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model =
          CustomerViewModel(
              uid: 'customer',
              repository: _Repository(),
              clock: () => _start,
            )
            ..loadingMemberships = false
            ..membershipsConfirmed = true
            ..memberships = [
              _member('a', 'Alpha', spending: 5000000),
              _member('b', 'Beta'),
            ];
      addTearDown(model.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: subberryTheme(ThemeData()),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.35)),
            child: child!,
          ),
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
      final beta = find.text('Beta');
      await tester.scrollUntilVisible(
        beta,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(beta.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Membership'), findsOneWidget);
      expect(find.text('Pay Bill'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);

      Future<void> reveal(Finder finder, [double amount = 200]) async {
        await tester.scrollUntilVisible(
          finder.hitTestable(),
          amount,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }

      final upcoming = find.bySemanticsLabel('Checkpoint 3, Upcoming');
      await reveal(upcoming);
      await tester.tap(upcoming);
      await tester.pumpAndSettle();
      expect(find.text('Spend checkpoint 3'), findsOneWidget);
      expect(find.text('₹15000'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('₹2500'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      final activity = find.text('Bill & Reward History');
      await reveal(activity);
      await tester.tap(activity);
      await tester.pumpAndSettle();
      await reveal(find.text('Saved ₹73'));
      expect(find.text('Saved ₹73'), findsOneWidget);
      await reveal(find.text('Verified bill · ₹1 paid'));
      expect(find.text('Verified bill · ₹1 paid'), findsOneWidget);
      for (final savings in [98, 87, 76, 65, 54]) {
        expect(find.text('Saved ₹$savings'), findsNothing);
      }
      await reveal(find.text('Membership Benefits & Rules'));
      expect(find.text('Transaction History'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'spend progress bar animates between checkpoints on membership updates',
    (tester) async {
      final member = _member('b', 'Beta');
      final model =
          CustomerViewModel(
              uid: 'customer',
              repository: _Repository(),
              clock: () => _start,
            )
            ..loadingMemberships = false
            ..memberships = [member];
      addTearDown(model.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: subberryTheme(ThemeData()),
          home: ActiveMembershipScreen(model: model, membership: member),
        ),
      );
      await tester.pumpAndSettle();
      final indicator = find.descendant(
        of: find.byType(PassportSpendRewards),
        matching: find.byType(LinearProgressIndicator),
      );
      double progress() =>
          tester.widget<LinearProgressIndicator>(indicator).value!;
      final before = progress();
      model.memberships = [_member('b', 'Beta', spending: 1375000)];
      model.setArea('Refresh');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final during = progress();
      await tester.pumpAndSettle();
      final after = progress();
      expect(during, greaterThan(before));
      expect(after, greaterThan(during));
      expect(after, closeTo(2.75 / 3, .0001));
      expect(find.text('Pay Bill'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('expired and maximum Platinum Passports show distinct states', (
    tester,
  ) async {
    final now = DateTime.utc(2027, 1, 15, 10);
    final max = _member(
      'a',
      'Alpha',
      spending: 6000000,
      level: 12,
      lastVisit: 11,
    );
    final expired = _member('b', 'Beta', expiry: now);
    final model =
        CustomerViewModel(
            uid: 'customer',
            repository: _Repository(),
            clock: () => now,
          )
          ..loadingMemberships = false
          ..memberships = [max, expired];
    addTearDown(model.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ActiveMembershipScreen(model: model, membership: max),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ALPHA · PLATINUM'), findsOneWidget);
    expect(find.text('Pay Bill'), findsOneWidget);
    final maximum = find.text('Maximum discount unlocked · 20% off');
    await tester.scrollUntilVisible(
      maximum,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(maximum, findsOneWidget);
    expect(
      find.text('No more monthly streak credits available'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ActiveMembershipScreen(model: model, membership: expired),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(FilledButton, 'Pay Bill · Expired'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Pay Bill · Expired'),
          )
          .onPressed,
      isNull,
    );
  });
}
