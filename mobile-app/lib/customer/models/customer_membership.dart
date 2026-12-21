import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/membership_rewards.dart';

String textValue(Object? value) => value is String ? value.trim() : '';
int intValue(Object? value) =>
    value is num && value.isFinite ? value.toInt() : 0;
double decimalValue(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : 0;
Map<String, dynamic> objectMap(Object? value) =>
    Map<String, dynamic>.from(value as Map);
List<String> textList(Object? value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];
DateTime? dateValue(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  int milliseconds => DateTime.fromMillisecondsSinceEpoch(milliseconds),
  _ => null,
};

class CustomerPlan {
  CustomerPlan.fromMap(Map<String, dynamic> data)
    : id = textValue(data['id']),
      name = textValue(data['name']),
      pricePaise = intValue(data['pricePaise']),
      validity = _validity(data['validity']),
      description = textValue(data['description']),
      benefits = textList(data['benefits']),
      usageRules = textList(data['usageRules']),
      terms = textList(data['terms']),
      startingDiscount = decimalValue(data['startingDiscount']),
      maximumDiscount = decimalValue(data['maximumDiscount']),
      minimumBillPaise = intValue(data['minimumBillPaise']),
      maximumDiscountPaise = data['maximumDiscountPaise'] == null
          ? null
          : intValue(data['maximumDiscountPaise']),
      discountIncrease = data['discountIncrease'] == null
          ? null
          : decimalValue(data['discountIncrease']),
      qualifyingPurchases = data['qualifyingPurchases'] == null
          ? null
          : intValue(data['qualifyingPurchases']),
      inactivityDays = data['inactivityDays'] == null
          ? null
          : intValue(data['inactivityDays']),
      tierVisits = _tierVisits(data['tierVisits']),
      rewards = MembershipRewards.fromPlan(data),
      discountDecrease = data['discountDecrease'] == null
          ? null
          : decimalValue(data['discountDecrease']);

  final String id, name, description, validity;
  final List<String> benefits, usageRules, terms;
  final int pricePaise, minimumBillPaise;
  final double startingDiscount, maximumDiscount;
  final int? maximumDiscountPaise, qualifyingPurchases, inactivityDays;
  final double? discountIncrease, discountDecrease;
  final List<int>? tierVisits;
  final MembershipRewards? rewards;

  static List<int>? _tierVisits(Object? value) {
    if (value is! Map) return null;
    final visits = [value['silver'], value['gold'], value['platinum']];
    if (visits.any((v) => v is! int || v <= 0)) return null;
    return visits.cast<int>();
  }

  static String _validity(Object? value) {
    if (value is! Map) return '';
    final amount = intValue(value['value']);
    final unit = textValue(value['unit']);
    return unit.isEmpty || amount <= 0
        ? ''
        : '$amount ${amount == 1 && unit.endsWith('s') ? unit.substring(0, unit.length - 1) : unit}';
  }
}

class CustomerMembership {
  CustomerMembership.fromMap(this.id, Map<String, dynamic> data)
    : businessId = textValue(data['businessId']),
      businessName = textValue(data['businessName']),
      businessLogo = textValue(data['businessLogo']),
      plan = CustomerPlan.fromMap(objectMap(data['plan'])),
      start = dateValue(data['subscriptionDate']),
      expiry = dateValue(data['expiryDate']),
      status = textValue(data['status']),
      testMode = data['testMode'] == true,
      currentDiscount = decimalValue(data['currentDiscount']),
      discountLastActivityAt = dateValue(data['discountLastActivityAt']),
      savingsPaise = intValue(data['totalSavingsPaise']),
      paidAmountPaise = intValue(data['paidAmountPaise']),
      refundedAmountPaise = intValue(data['refundedAmountPaise']),
      completedVisits = intValue(data['completedVisits']),
      totalSpendingPaise = intValue(data['totalSpendingPaise']),
      _loyaltyLevel = intValue(data['loyaltyLevel']),
      loyaltyCalendarMonths =
          data['loyaltyCalendarMonths'] == true ||
          data['lastLoyaltyVisitMonth'] == -1,
      _lastLoyaltyVisitMonth = switch (data['lastLoyaltyVisitMonth']) {
        num month
            when month >= 0 &&
                month <= MembershipRewards.steps &&
                month == month.toInt() =>
          month.toInt(),
        _ => -1,
      },
      _hasRecordedZeroVisits = data['completedVisits'] == 0,
      _hasRecordedDiscount = data['currentDiscount'] is num,
      loyaltyProgress =
          data['loyaltyProgress'] is int &&
              (data['loyaltyProgress'] as int) >= 0
          ? data['loyaltyProgress'] as int
          : null,
      currentTier = textValue(data['currentTier']).toLowerCase();

  final String id, businessId, businessName, businessLogo, status;
  final CustomerPlan plan;
  final DateTime? start, expiry, discountLastActivityAt;
  final bool testMode, loyaltyCalendarMonths;
  final double currentDiscount;
  final int savingsPaise, paidAmountPaise, refundedAmountPaise, completedVisits;
  final int? loyaltyProgress;
  final int totalSpendingPaise, _loyaltyLevel, _lastLoyaltyVisitMonth;
  final String currentTier;
  final bool _hasRecordedZeroVisits, _hasRecordedDiscount;

  int? get tierIndex {
    final index = const [
      'bronze',
      'silver',
      'gold',
      'platinum',
    ].indexOf(currentTier);
    if (index >= 0) return index;
    if (currentTier.isEmpty &&
        plan.tierVisits != null &&
        _hasRecordedZeroVisits &&
        _hasRecordedDiscount &&
        currentDiscount == plan.startingDiscount) {
      return 0;
    }
    return null;
  }

  int? get displayedLoyaltyProgress =>
      loyaltyProgress ?? (tierIndex == 0 && _hasRecordedZeroVisits ? 0 : null);

  List<int>? get loyaltyThresholds {
    final visits = plan.tierVisits;
    if (visits == null) return null;
    return [
      0,
      visits[0],
      visits[0] + visits[1],
      visits[0] + visits[1] + visits[2],
    ];
  }

  int? loyaltyProgressAt(DateTime now) {
    final progress = displayedLoyaltyProgress;
    final thresholds = loyaltyThresholds;
    final lastActivity = discountLastActivityAt ?? start;
    final days = plan.inactivityDays;
    if (testMode ||
        progress == null ||
        thresholds == null ||
        lastActivity == null ||
        days == null ||
        days <= 0) {
      return progress;
    }
    final periods = now.difference(lastActivity).inDays ~/ days;
    if (periods < 1) return progress;
    final tier = thresholds.lastIndexWhere(
      (threshold) => progress >= threshold,
    );
    return thresholds[(tier - periods).clamp(0, tier)];
  }

  int? tierIndexAt(DateTime now) {
    final thresholds = loyaltyThresholds;
    final progress = loyaltyProgressAt(now);
    if (thresholds == null || progress == null) return tierIndex;
    return thresholds.lastIndexWhere((threshold) => progress >= threshold);
  }

  int get lastLoyaltyVisitMonth => _lastLoyaltyVisitMonth;

  int loyaltyMonthAt(DateTime now) => start == null
      ? -1
      : MembershipRewards.monthAt(
          start!,
          now,
          calendarMonths: loyaltyCalendarMonths,
        );

  DateTime loyaltyMonthBoundary(int offset) => MembershipRewards.monthBoundary(
    start!,
    offset,
    calendarMonths: loyaltyCalendarMonths,
  );

  int loyaltyLevelAt(DateTime now) {
    if (start == null) return 0;
    final end = expiry;
    final date = loyaltyCalendarMonths && end != null && !now.isBefore(end)
        ? end.subtract(const Duration(microseconds: 1))
        : now;
    return MembershipRewards.loyaltyAt(
      loyaltyMonthAt(date),
      _loyaltyLevel,
      _lastLoyaltyVisitMonth,
    );
  }

  double discountAt(DateTime now) {
    if (plan.rewards case final rewards?) {
      return rewards.discount(
        rewards.spendingCheckpoint(totalSpendingPaise),
        loyaltyLevelAt(now),
      );
    }
    if (!testMode && plan.tierVisits != null && loyaltyProgress != null) {
      final tier = tierIndexAt(now)!;
      return (plan.startingDiscount +
              (plan.maximumDiscount - plan.startingDiscount) * tier / 3)
          .roundToDouble();
    }
    final activity = discountLastActivityAt ?? start;
    final days = plan.inactivityDays;
    final decrease = plan.discountDecrease;
    if (testMode ||
        activity == null ||
        days == null ||
        decrease == null ||
        now.difference(activity).inDays < days) {
      return currentDiscount;
    }
    final decreased = currentDiscount - decrease;
    return decreased < plan.startingDiscount
        ? plan.startingDiscount
        : decreased;
  }

  CustomerBillQuote estimateBill(int amountPaise, DateTime now) {
    final eligible = amountPaise >= plan.minimumBillPaise;
    final savings = eligible
        ? (amountPaise * discountAt(now) / 100).round()
        : 0;
    final cap = plan.maximumDiscountPaise;
    final discount = cap != null && cap < savings ? cap : savings;
    return (
      amountPaise: amountPaise,
      discountPaise: discount,
      payablePaise: amountPaise - discount,
      eligible: eligible,
    );
  }

  bool isActiveAt(DateTime now) =>
      status == 'active' && expiry?.isAfter(now) == true;
  String statusAt(DateTime now) => isActiveAt(now)
      ? 'Active'
      : status == 'active' || status == 'expired'
      ? 'Expired'
      : status == 'cancelled'
      ? 'Cancelled'
      : status == 'refunded'
      ? 'Refunded'
      : 'Inactive';
}

class CustomerBillPayment {
  CustomerBillPayment.fromMap(Map<String, dynamic> data)
    : membershipId = textValue(data['membershipId']),
      businessId = textValue(data['businessId']),
      verified =
          data['paymentVerificationStatus'] == 'verified' &&
          const [
            'successful',
            'refunded',
            'partially_refunded',
          ].contains(data['status']),
      businessName = textValue(data['businessName']),
      paidAt = dateValue(data['createdAt']),
      amountPaise = intValue(data['finalAmountPaise']),
      refundedAmountPaise = intValue(data['amountRefundedPaise']),
      savingsPaise = intValue(data['discountPaise']),
      rewardProgress = BillRewardProgress.read(data['rewardProgress']);

  final String membershipId, businessId, businessName;
  final bool verified;
  final DateTime? paidAt;
  final int amountPaise, refundedAmountPaise, savingsPaise;
  final BillRewardProgress? rewardProgress;
}

class CustomerNotice {
  CustomerNotice.fromMap(this.id, Map<String, dynamic> data)
    : title = textValue(data['title']),
      body = textValue(data['body']),
      membershipId = textValue(data['membershipId']),
      ticketId = textValue(data['ticketId']),
      type = textValue(data['type']),
      visibleAt = dateValue(data['visibleAt']),
      read = data['read'] == true;

  final String id, title, body, membershipId, ticketId, type;
  final DateTime? visibleAt;
  final bool read;
}

enum MembershipCheckoutStatus { ready, pending, failed, cancelled, succeeded }

class MembershipCheckout {
  MembershipCheckout.fromMap(Map<String, dynamic> data)
    : id = textValue(data['checkoutId']),
      orderId = textValue(data['orderId']),
      membershipId = textValue(data['membershipId']),
      keyId = textValue(data['keyId']),
      upiIntentUrl = textValue(data['upiIntentUrl']),
      businessName = textValue(data['businessName']),
      amountPaise = intValue(data['amountPaise']),
      refundedAmountPaise = intValue(data['refundedAmountPaise']),
      testMode = data['testMode'] != false,
      supportsDirectUpi = data['supportsDirectUpi'] == true,
      bill = data['bill'] is Map
          ? billQuoteFromMap(objectMap(data['bill']))
          : null,
      rewardProgress = BillRewardProgress.read(data['rewardProgress']),
      plan = CustomerPlan.fromMap(objectMap(data['plan'])),
      status = MembershipCheckoutStatus.values.byName(data['status'] as String);

  final String id, orderId, membershipId, keyId, businessName, upiIntentUrl;
  final int amountPaise, refundedAmountPaise;
  final bool testMode, supportsDirectUpi;
  final CustomerBillQuote? bill;
  final BillRewardProgress? rewardProgress;
  final CustomerPlan plan;
  final MembershipCheckoutStatus status;
}

class BillRewardProgress {
  static BillRewardProgress? read(Object? value) =>
      value is Map ? BillRewardProgress.fromMap(objectMap(value)) : null;

  BillRewardProgress.fromMap(Map<String, dynamic> data)
    : spendPaise = data['spendPaise'] is num
          ? intValue(data['spendPaise'])
          : null,
      visit = textValue(data['visit']),
      discountBefore = (data['discountBefore'] as num?)?.toDouble(),
      discountAfter = (data['discountAfter'] as num?)?.toDouble();

  final int? spendPaise;
  final String visit;
  final double? discountBefore, discountAfter;

  bool get unlockedDiscount =>
      discountBefore != null &&
      discountAfter != null &&
      discountAfter! > discountBefore!;
}

typedef MembershipPaymentCallback = ({
  String orderId,
  String paymentId,
  String signature,
});

typedef MembershipUpiContact = ({String email, String contact});

typedef CustomerBillQuote = ({
  int amountPaise,
  int discountPaise,
  int payablePaise,
  bool eligible,
});

CustomerBillQuote billQuoteFromMap(Map<String, dynamic> data) => (
  amountPaise: data['amountPaise'] as int,
  discountPaise: data['discountPaise'] as int,
  payablePaise: data['payablePaise'] as int,
  eligible: data['eligible'] == true,
);
